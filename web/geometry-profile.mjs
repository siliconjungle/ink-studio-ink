import {point,xyz,vector} from './geometry-values.mjs';

const uv=p=>({x:p[0],y:p[1]});
const pair=p=>[p.x,p.y];
const paths=loops=>loops.map(path=>path.map(uv));
const basis=ax=>ax?{x:point(ax[0]),y:point(ax[1]),z:point(ax[2])}:
  {x:point([1,0,0]),y:point([0,1,0]),z:point([0,0,1])};

export function profiles(I,svgPath){
  const JOIN={};
  for(const key of ['union','cut','common','round','cutRound','commonRound','chamfer','cutChamfer',
    'commonChamfer','stairs','cutStairs','commonStairs','columns','cutColumns','pipe','engrave','groove','tongue'])
    JOIN[key]=(a,b,r=0,n=0)=>I.join(key,a,b,r,n);
  const outline=(n,a,b,rotation,gear=false)=>[I.outline(Math.max(0,Math.trunc(n)),a,b,rotation||0,gear).map(pair)];
  const poly2={
    ngon:(n,r,rot)=>outline(n,r,r,rot),
    star:(n,r0,r1,rot)=>outline(n*2,r0,r1,rot),
    gear:(n,r,tooth)=>outline(n*4,r+tooth,r,0,true),
    rect:(w,h)=>[I.rect(w,h).map(pair)],
    svg:(d,size)=>I.fit(paths(svgPath(d)),size||1).map(path=>path.map(pair)),
    with:(outer,holes)=>I.combine(outer.length,holes.length).map(i=>i<outer.length?outer[i]:holes[i-outer.length])
  };
  const finite=points=>Array.isArray(points)&&points.length>=3&&points.every(p=>vector(p,2));
  const geometry={
    profileDistance(points){
      if(!finite(points)||points.length>4096)throw Error('A profile needs 3 to 4096 finite planar points');
      const edges=I.edges([points.map(uv)]).filter(e=>e.squared!==0);
      if(edges.some(e=>!Number.isFinite(e.squared)))throw Error('Profile edges must have a finite length');
      if(edges.length<3)throw Error('A profile needs at least three nonzero edges');
      return (x,y)=>I.distance(edges,x,y,false);
    },
    triangulate2D(points,{retainBoundary=false}={}){
      if(!finite(points))throw Error('Profile triangulation needs finite 2D vertices');
      const {faces,error}=I.triangulate(points.map(uv),!!retainBoundary);
      if(error===1)throw Error('Profile has no area');
      if(error)throw Error('Profile is not simple or cannot be triangulated');
      return faces.map(({a,b,c})=>[a,b,c]);
    }
  };
  return {JOIN,geometry,poly2,revolvePoint:(c,r,y,t)=>xyz(I.revolvePoint(point(c),r,y,t))};
}

// Retain Studio's extension chain and material callbacks. Sculpt samplers
// emit their points in author order, including the two oppositely wound caps.
export function shapeExtensions(I,extend,meshSolid){
  return function sculpt(input){
    const installed=!!input.join;
    const S=extend(input)||input;
    if(meshSolid)S.mesh=(mesh,mat,o)=>meshSolid(S,mesh,mat,o);
    if(installed)return S;
    function solid(loops,c,depth,mat,options,revolve,puff){
      const o=options||{},rd=o.rd||0;
      const shape=I.shape(paths(loops),point(c),basis(o.ax),depth,rd,puff,o.width||0,o.back??1);
      const {center,radius}=I.bound(shape,revolve);
      return S.add({
        bc:revolve?xyz(center):c,br:radius,
        sd:(x,y,z)=>I.shapeDistance(shape,{x,y,z},revolve,puff),
        sample(f){for(const p of I.shapeSamples(shape,this.res,revolve,puff))f(p.x,p.y,p.z);}
      },mat,revolve?o:puff?{...o,reach:I.reach(depth,o.res||S.res)}:{reach:rd,...o});
    }
    S.extrude=(loops,c,d,mat,o)=>solid(loops,c,d,mat,o,false,false);
    S.puff=(loops,c,d,mat,o)=>solid(loops,c,d,mat,o,false,true);
    S.revolve=Object.assign((loops,c,mat,o)=>solid(loops,c,0,mat,o,true,false),S.revolve);
    function addPoly(c,planes,mat,o){
      const shape=I.poly(point(c),planes),rd=o?.rd||0;
      const faces=shape.faces.map(f=>({n:xyz(f.n),d:f.d,u:xyz(f.u),v:xyz(f.v),c:xyz(f.c),r:f.radius}));
      return S.add({
        bc:c,br:shape.radius,faces,
        sd:(x,y,z)=>I.convex(shape.planes,{x,y,z},shape.center,rd),
        sample(f){for(const p of I.polySamples(shape,this.res))f(p.x,p.y,p.z);}
      },mat,{reach:rd,...o});
    }
    S.poly=(c,planes,mat,o)=>addPoly(c,planes.map(({n,d})=>({n:point(n),d})),mat,o);
    S.regular=(kind,c,r,mat,o)=>{
      const planes=I.regular(kind,r,basis(o?.ax));
      if(!planes.length)throw Error('no regular solid called '+kind);
      return addPoly(c,planes,mat,o);
    };
    const {shell,swell,rough,bubbles,join}=S;
    for(const [key,make] of [['shell',shell],['swell',swell]]){
      S[key]=(source,size,o)=>{
        const p=make(source,size,o);
        p.sd=(x,y,z)=>I.skin(S.psd(source,x,y,z),size,key==='shell');
        return p;
      };
    }
    S.inflate=S.swell;
    S.rough=(source,fn,amount,o)=>{
      const p=rough(source,fn,amount,o);
      p.sd=(x,y,z)=>I.rough(S.psd(source,x,y,z),fn(x,y,z));
      return p;
    };
    S.bubbles=(source,o)=>{
      const p=bubbles(source,o),cell=o?.cell||.4,h=o?.h??cell*.3,fill=o?.fill??.9;
      p.sd=(x,y,z)=>I.bubble({x,y,z},S.psd(source,x,y,z),cell,h,fill,o?.flat||'');
      return p;
    };
    const field=(source,x,y,z)=>Array.isArray(source)?
      I.minField(source.map(s=>S.psd(s,x,y,z))):S.psd(source,x,y,z);
    S.join=(kind,a,b,o)=>{
      const p=join(kind,a,b,o),r=o?.r??.2,n=o?.n||3;
      p.sd=(x,y,z)=>I.join(kind,field(a,x,y,z),field(b,x,y,z),r,n);
      return p;
    };
    return S;
  };
}
