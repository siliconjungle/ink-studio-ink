import {point,xyz,bounds,vector,transform as pose} from './geometry-values.mjs';

const uv=at=>({x:at[0],y:at[1]});
const pair=at=>[at.x,at.y];
const name=value=>typeof value==='string'&&value.length>0;
const within=(n,lo,hi)=>Number.isFinite(n)&&n>=lo&&n<=hi;
const valid=(a,n,limit)=>Array.isArray(a)&&a.length===n&&Array.from(a).every(x=>within(x,-limit,limit));
const check=(ok,why)=>{if(!ok)throw RangeError('Surface chart: '+why);};
const position=s=>({p:xyz(s.p),n:xyz(s.n)});
const frame=s=>({...position(s),tangent:xyz(s.tangent),bitangent:xyz(s.bitangent),uv:pair(s.uv)});
const lifted=s=>({...frame(s.frame),du:xyz(s.du),dv:xyz(s.dv),orientation:s.orientation});
function coords(at){
  if(!vector(at,2))throw Error('Surface coordinates must be two finite numbers');
  return uv(at);
}

export function surfaces(I,{V,M,TAU},T,data,grid){
  const {clone,freeze}=data;
  const {point:world}=T;
  const id=pose(T.local());
  const cylinders=new WeakMap(),joinData=new WeakMap();
  const mesh=sample=>(settings={})=>grid({segments:[96,32],...settings,point:(u,v)=>sample([u,v]).p});

  function plane(raw){
    const d=clone(raw);
    if(!d||!name(d.id)||!vector(d.origin)||!vector(d.u)||!vector(d.v))
      throw Error('A plane needs id, origin and two extent vectors');
    const shape=I.plane(point(d.origin),point(d.u),point(d.v));
    if(shape.det<1e-8*1e-8)throw Error('Plane extent vectors must be independent');
    const sample=at=>frame(I.planeFrame(shape,coords(at)));
    const samplePointNormal=at=>position(I.planeFrame(shape,coords(at)));
    const planePoint=at=>xyz(I.planePoint(shape,coords(at)));
    const project=p=>pair(I.planeProject(shape,point(p)));
    const closest=p=>sample(pair(I.planeClosest(shape,point(p))));
    function raycast(origin,dir,max){
      const hit=I.planeRay(shape,point(origin),point(dir),max===undefined?Infinity:Number(max));
      return hit.found?{...sample(pair(hit.uv)),distance:hit.distance}:null;
    }
    return Object.freeze({id:d.id,kind:'plane',data:freeze(d),bounds:freeze(bounds(I.planeBounds(shape))),
      sample,samplePointNormal,planePoint,project,closest,raycast});
  }

  function cylinderShape(d){
    const radii=d.radii||[d.radius,d.radius],axis=d.axis||[0,1,0],reference=d.reference||[1,0,0];
    if(!vector(radii,2)||!radii.every(n=>n>0)||!vector(axis)||!vector(reference)||V.len(axis)<1e-8)
      throw Error('Invalid cylinder axes or radii');
    const start=d.startAngle??0,sweep=d.sweep===undefined?TAU:d.sweep;
    const shape=I.cylinder(point(d.origin),point(axis),point(reference),uv(radii),d.height,
      Number.isFinite(start)?start:0,Number.isFinite(sweep)?sweep:TAU);
    if(!shape.valid)throw Error('Cylinder reference must differ from its axis');
    if(!Number.isFinite(start)||!Number.isFinite(sweep)||sweep<=0||sweep>TAU+1e-8)
      throw Error('Invalid cylinder angular range');
    return shape;
  }
  function cylinder(raw){
    const d=clone(raw);
    if(!d||!name(d.id)||!vector(d.origin)||!Number.isFinite(d.height)||d.height<=0)
      throw Error('A cylinder needs id, origin and positive height');
    const shape=cylinderShape(d);
    const sample=at=>frame(I.cylinderFrame(shape,coords(at)));
    const samplePointNormal=at=>position(I.cylinderFrame(shape,coords(at)));
    const project=p=>pair(I.cylinderProject(shape,point(p)));
    const closest=p=>sample(pair(I.cylinderClosest(shape,point(p),id,false)));
    function raycast(origin,dir,max){
      const hit=I.cylinderRay(shape,point(origin),point(dir),Number(max));
      return hit.found?{...sample(pair(hit.uv)),distance:hit.distance}:null;
    }
    const surface=Object.freeze({id:d.id,kind:'cylinder',periodicU:shape.closed,data:freeze(d),
      bounds:freeze(bounds(I.cylinderBounds(shape))),sample,samplePointNormal,project,closest,raycast});
    cylinders.set(surface,shape);
    return surface;
  }

  function topology({u='open',v='open'}={}){
    check(['open','periodic','flip-v'].includes(u)&&['open','periodic'].includes(v),'invalid unit chart joins');
    const j=I.topology(u,v);
    const contains=at=>valid(at,2,1e7)&&I.contains(j,uv(at));
    const orientationAt=lap=>I.orientation(j,Number(lap));
    function canonical(at){
      check(contains(at),'coordinates must be finite and within the open chart axes');
      const c=I.canonical(j,uv(at));
      return {uv:pair(c.uv),orientation:c.orientation};
    }
    function liftNear(at,reference,size=[1,1]){
      check(contains(reference)&&valid(size,2,5e5)&&size.every(n=>n>0),'invalid lift reference or chart size');
      check(contains(at),'coordinates must be finite and within the open chart axes');
      return pair(I.liftNear(j,uv(at),uv(reference),uv(size)));
    }
    const out=Object.freeze({u,v,...j,canonical,contains,liftNear,orientationAt});
    joinData.set(out,j);
    return out;
  }
  const strip=topology({u:'flip-v'}),tube=topology({u:'flip-v',v:'periodic'});
  const patch=topology(),loop=topology({u:'periodic'});
  function chart(kind,options,joins,span,turns=0){
    const {origin=[0,0,0],id=kind,radius}=options;
    const why='invalid id, origin, or spatial extent';
    check(name(id)&&valid(origin,3,1e6),why);
    const shape={kind,origin:point(origin),radius,span,turns};
    const extent=I.chartExtent(shape);
    check(xyz(extent).every((x,i)=>within(x,0,1e6-Math.abs(origin[i]))),why);
    const read=at=>{
      check(joins.contains(at),'coordinates must be finite and within the open chart axes');
      return I.chartFrame(shape,joinData.get(joins),uv(at));
    };
    const sample=at=>lifted(read(at)),samplePointNormal=at=>position(read(at).frame);
    return Object.freeze({id,kind,topology:joins,periodicU:joins.periodicU,periodicV:joins.periodicV,
      data:freeze({...options,id,origin:origin.slice()}),bounds:freeze(bounds(I.chartBounds(shape.origin,extent))),
      sample,samplePointNormal,mesh:mesh(sample)});
  }
  function mobius({origin,id,radius=1.5,halfWidth=.45,halfTwists=1}={}){
    check(within(radius,1e-4,1e5)&&within(halfWidth,1e-5,radius*.95)&&Number.isInteger(halfTwists)&&
      Math.abs(halfTwists)<=9&&Math.abs(halfTwists)%2===1,
    'Möbius needs positive radius, a smaller half-width, and an odd number of half-twists');
    return chart('mobius',{origin,id,radius,halfWidth,halfTwists},strip,halfWidth,halfTwists);
  }
  function kleinBottle({origin,id,radius=1.45,tube:thickness=.55}={}){
    check(within(radius,1e-4,1e5)&&within(thickness,1e-5,.67*radius),
      'Klein immersion needs a positive radius and a smaller tube scale');
    return chart('klein',{origin,id,radius,tube:thickness},tube,thickness);
  }
  function helicoid({origin,id,radius=1.65,pitch=1.5,turns=2}={}){
    check(within(radius,1e-5,1e5)&&Number.isFinite(pitch)&&within(Math.abs(pitch),1e-5,1e5)&&within(turns,.01,48),
      'helicoid needs a positive radius and turn count and a nonzero signed pitch');
    return chart('helicoid',{origin,id,radius,pitch,turns},patch,pitch,turns);
  }
  function catenoid({origin,id,radius=.9,height=2.7}={}){
    check(within(radius,1e-5,1e5)&&within(height,1e-5,2e5),'catenoid needs positive waist radius and height');
    return chart('catenoid',{origin,id,radius,height},loop,height);
  }

  function transform(surface,placement){
    const t=pose(placement),inverse=M.inv(placement.R),normal=M.tr(inverse);
    const direction=n=>V.norm(M.app(normal,n));
    const unpoint=p=>M.app(inverse,V.sub(p,placement.t));
    const planePoint=surface.planePoint&&(at=>world(placement,surface.planePoint(at)));
    const planeNormal=planePoint&&direction(surface.sample([0,0]).n);
    function sample(at){
      const s=surface.sample(at);
      if(surface.topology&&s.du&&s.dv){
        const data=I.chartTransform(t,{p:point(s.p),du:point(s.du),dv:point(s.dv)},uv(s.uv),s.orientation??1);
        return {...s,...position(data.frame),tangent:xyz(data.frame.tangent),bitangent:xyz(data.frame.bitangent),
          du:xyz(data.du),dv:xyz(data.dv)};
      }
      return frame(I.projectFrame(t,{p:point(s.p),n:point(s.n),tangent:point(s.tangent),bitangent:point(s.bitangent),uv:uv(s.uv)}));
    }
    function samplePointNormal(at){
      if(planePoint)return {p:planePoint(at),n:planeNormal.slice()};
      if(surface.topology){const {p,n}=sample(at);return {p,n};}
      const s=surface.samplePointNormal?surface.samplePointNormal(at):surface.sample(at);
      return {p:world(placement,s.p),n:direction(s.n)};
    }
    const project=p=>surface.project(unpoint(p));
    const d=surface.kind==='plane'?surface.data:surface.kind==='trimmed-plane'?surface.data.base:null;
    const flat=d?plane({id:surface.id,origin:world(placement,d.origin),u:M.app(placement.R,d.u),v:M.app(placement.R,d.v)}):null;
    function closest(p){
      if(flat){
        const candidate=flat.closest(p);
        if(!surface.contains||surface.contains(candidate.uv))return sample(candidate.uv);
        const {domain}=surface.data;
        let best=null,distance=Infinity;
        for(const [i,a] of domain.entries()){
          const b=domain[(i+1)%domain.length];
          const at=I.segment(uv(a),uv(b),point(sample(a).p),point(sample(b).p),point(p));
          const hit=sample(pair(at)),d=V.dist(p,hit.p);
          if(d<distance){distance=d;best=hit;}
        }
        return best;
      }
      if(surface.kind==='cylinder'){
        const c=cylinders.get(surface)??cylinderShape(surface.data);
        const result=sample(pair(I.cylinderClosest(c,point(p),t,true)));
        if(c.closed)result.uv[0]=I.periodic(result.uv[0],1);
        return result;
      }
      return sample(surface.closest(unpoint(p)).uv);
    }
    function raycast(origin,dir,max){
      const hit=surface.raycast(unpoint(origin),M.app(inverse,dir),max);
      return hit?{...sample(hit.uv),distance:hit.distance}:null;
    }
    return Object.freeze({id:surface.id,kind:'transformed',periodicU:surface.periodicU,
      ...(surface.periodicV!==undefined&&{periodicV:surface.periodicV}),...(surface.topology&&{topology:surface.topology}),
      ...(surface.topology&&typeof surface.mesh==='function'&&{mesh:mesh(sample)}),
      data:freeze({local:clone(surface.data||{}),transform:clone(placement)}),bounds:freeze(T.bounds(placement,surface.bounds)),
      sample,samplePointNormal,...(planePoint&&{planePoint}),...(surface.project&&{project}),
      ...(surface.closest&&{closest}),...(surface.raycast&&{raycast})});
  }
  return {api:{plane,cylinder,topology,mobius,kleinBottle,helicoid,catenoid,transform},joinData};
}

// Studio's unported mask readers still identify topology objects
// through a private WeakSet. Supply a branded descriptor only to those readers.
export function topologyBridge(joins,original){
  const refs=new WeakMap();
  function topology(value){
    if(!joins.has(value))return value;
    if(!refs.has(value))refs.set(value,original('KIT.procedural.surface.topology')({u:value.u,v:value.v}));
    return refs.get(value);
  }
  const options=o=>o&&joins.has(o.topology)?{...o,topology:topology(o.topology)}:o;
  return {
    'KIT.procedural.surfaceMasks.compile':(strokes,o)=>original('KIT.procedural.surfaceMasks.compile')(strokes,options(o)),
    'KIT.procedural.surfaceMasks.dirtyBounds':(a,b,o)=>original('KIT.procedural.surfaceMasks.dirtyBounds')(a,b,options(o))
  };
}
