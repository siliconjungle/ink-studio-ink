import {point,xyz,bounds} from './geometry-values.mjs';
import {bindMetadata} from './geometry-metadata.mjs';

const at=(x,y,z)=>({x,y,z});
const frame=o=>o?.ax?{Some:{x:point(o.ax[0]),y:point(o.ax[1]),z:point(o.ax[2])}}:{None:null};
const sphere=p=>({center:point(p.bc),radius:p.br,blend:p.k??0});
function emit(points,visit){for(const {x,y,z} of points)visit(x,y,z);}
function radius(profile,math){
  if(typeof profile==='function')return profile;
  if(profile.length)return t=>math.mix(profile[0],profile[1],t);
  return ()=>profile;
}
function maxRadius(sample){
  let maximum=0;
  for(let i=0;i<=16;i++)maximum=Math.max(maximum,sample(i/16));
  return maximum;
}

// Materials, draw submission and arbitrary user callbacks remain with the
// renderer. The same native model drives sampling and distance evaluation.
export function makeSculpt(I,metadata,math,create){
  return function build(B,options){
    const positive=options?.positive||[],negative=options?.negative||[];
    const S=create(B,{...options,positive,negative});
    const measure=options?.measureBounds===true;
    const ghosts=bindMetadata(metadata,S,positive,negative,measure);
    function solid(model,mat,o,half,ellipsoid=false){
      const item={
        bc:xyz(model.center),br:model.bound,
        sourceLocal:p=>xyz(I.local(model,point(p))),
        sd:(x,y,z)=>I.distance(model,at(x,y,z)),
        sample(fn){emit(I.samples(model,this.res),fn);}
      };
      const result=S.add(item,mat,o);
      if(measure&&half)result.geometryBounds=bounds(I.geometryBounds(model,point(half),ellipsoid));
      return result;
    }
    S.ball=(center,r,mat,o)=>{
      const radii=r.length?[r[0],r[1],r[2]]:[r,r,r];
      const item=solid(I.ball(point(center),frame(o),point(radii)),mat,o,radii,true);
      item.analytic={kind:'ellipsoid',center,radii,frame:o?.ax};
      return item;
    };
    S.box=(center,half,mat,o)=>solid(I.box(point(center),frame(o),point(half),o?.rd||0),mat,o,half);
    S.torus=(center,major,minor,mat,o)=>{
      const item=solid(I.torus(point(center),frame(o),major,minor),mat,o);
      item.analytic={kind:'torus',center,major,minor,frame:o?.ax};
      return item;
    };
    S.lathe=(base,height,profile,mat,o)=>{
      const evaluate=radius(profile,math),callback=typeof profile==='function';
      let maximum=maxRadius(evaluate);
      if(o?.maxRadius!==undefined){
        if(!Number.isFinite(o.maxRadius)||o.maxRadius<0)throw Error('Lathe radius bound must be finite and nonnegative');
        maximum=Math.max(maximum,o.maxRadius);
      }
      const model=I.lathe(point(base),frame(o),height,callback?0:evaluate(0),callback?0:evaluate(1),maximum);
      const half=!callback||o?.maxRadius!==undefined?[maximum,height/2,maximum]:null;
      const item=solid(model,mat,o,half);
      if(callback){
        item.sd=(x,y,z)=>{
          const p=I.local(model,at(x,y,z));
          return I.profileDistance(p,height,evaluate(I.profilePosition(p,height)));
        };
        item.sample=function(fn){
          const side=Array.from(I.profileTimes(height,this.res),t=>evaluate(t));
          emit(I.profile(model,height,side,evaluate(0),evaluate(1),this.res),fn);
        };
      }
      return item;
    };
    S.tube=(points,r0,r1,mat,o)=>{
      const evaluate=typeof r0==='function'?r0:radius([r0,r1],math);
      const path=I.path(points.map(point));
      const maximum=maxRadius(evaluate);
      const radii=[];
      for(const {base,tip} of path.segments)radii.push(evaluate(base),evaluate(tip));
      const model=I.tube(path,radii,maximum);
      const item={
        bc:xyz(path.center),br:model.bound,
        along:(x,y,z)=>I.along(path,at(x,y,z)),
        sd:(x,y,z)=>I.distance(model,at(x,y,z)),
        sample(fn){
          const a={center:point(points[0]),radius:evaluate(0)};
          const b={center:point(points.at(-1)),radius:evaluate(1)};
          emit(I.tubeSamples(model,a,b,this.res),fn);
        }
      };
      if(measure&&path.segments.length)item.geometryBounds=bounds(I.tubeBounds(model));
      return S.add(item,mat,o);
    };
    bindField(I,S,B,positive,negative,ghosts);
    return S;
  };
}

function bindField(I,S,B,positive,negative,ghosts){
  const {ready,bake,freeze,sdf,shadowSdf,proxySdf,surfaceAt,heightAt}=S;
  let grid,rows,always,byCell;
  S.ready=()=>{
    // The retained renderer and its material passes keep their own grid.
    ready();
    const spheres=positive.map(sphere);
    grid=I.grid(spheres);
    byCell=new Map();always=[];
    const groups=new Map();
    rows=positive.map((p,i)=>{
      if(!groups.has(p.g))groups.set(p.g,groups.size+1);
      const b=spheres[i],row={p,b,id:i+1,group:groups.get(p.g)};
      if(b.radius>1e8)always.push(row);
      for(const cell of I.buckets(grid,b)){
        if(!byCell.has(cell))byCell.set(cell,[]);
        byCell.get(cell).push(row);
      }
      return row;
    });
  };
  function consume(fn){
    // A bake may consume the entire live list and retain its cutouts.
    grid=rows=always=byCell=null;
    const result=fn();
    ghosts.length=0;
    return result;
  }
  S.bake=()=>consume(bake);
  S.freeze=()=>consume(freeze);
  S.psd=(solid,x,y,z)=>{
    const d=solid.sd(x,y,z);
    if(!solid.bump)return d;
    const [amplitude,frequency]=solid.bump;
    const q=I.rough(at(x,y,z),d,amplitude,frequency,solid.bumpPhase??solid.g);
    return I.bump(d,amplitude,q.skip?0:B.n3(q.point.x,q.point.y,q.point.z),q.skip);
  };
  function field(x,y,z,proxy=false,cast=false){
    const site=at(x,y,z);
    let state=I.begin();
    for(const {p,b,id,group} of byCell.get(I.locate(grid,site))??always){
      if(proxy&&p.mat.omitFromProxy||cast&&p.shadowCaster===false)continue;
      const probe=I.probe(state,b,group,p.bump?.[0]??0,site);
      state=probe.next;
      if(!probe.sample||p.lowerBound&&p.lowerBound(x,y,z,probe.limit)>probe.limit)continue;
      state=I.union(state,id,S.psd(p,x,y,z));
    }
    let hit=I.finish(state);
    for(const [i,p] of negative.entries())if(I.cuts(sphere(p),site))hit=I.remove(hit,i+1,S.psd(p,x,y,z));
    return hit;
  }
  S.sdf=(x,y,z)=>grid?field(x,y,z).distance:sdf(x,y,z);
  S.shadowSdf=(x,y,z)=>grid?field(x,y,z,false,true).distance:shadowSdf(x,y,z);
  S.sdf.forShadow=S.shadowSdf;
  S.proxySdf=()=>{
    const host=proxySdf();
    return host===S.sdf?host:(x,y,z)=>grid?field(x,y,z,true).distance:host(x,y,z);
  };
  S.surfaceAt=(x,y,z,provenance=false)=>{
    if(!grid)return surfaceAt(x,y,z,provenance);
    const hit=field(x,y,z),cut=negative[hit.cut-1],body=rows[hit.surface-1]?.p;
    const source=cut?.mat?.r?cut:body;
    const material=source&&source===cut&&body?.mat.sdfSpray?
      {...source.mat,sdfSpray:body.mat.sdfSpray}:source?.mat;
    return {distance:hit.distance,material,tag:cut?.tag||body?.tag||null,
      ...(provenance&&{owner:source?.renderOwner,target:source?.renderTarget})};
  };
  S.heightAt=(x,z,y0,depth)=>{
    if(!grid)return heightAt(x,z,y0,depth);
    let y=y0,d=S.sdf(x,y,z);
    if(d<.02)return 1e9;
    const floor=y0-(depth||6);
    for(let i=0;i<320&&y>floor;i++){
      y=I.step(y,d);
      d=S.sdf(x,y,z);
      if(d<.02)return y;
    }
    return -1e9;
  };
}
