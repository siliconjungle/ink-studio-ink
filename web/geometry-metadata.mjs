import {point,xyz,box} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const coords=p=>xyz(p).map(numberValue);
const bounds=b=>({min:coords(b.min),max:coords(b.max)});
const frame=axes=>({x:point(axes[0]),y:point(axes[1]),z:point(axes[2])});
const basis=()=>[[1,0,0],[0,1,0],[0,0,1]];
const sphere=p=>({center:point(p.bc),radius:p.br,blend:p.k??0});

// The renderer still owns material handles. Keep references to its live
// lists so nested recipes can move geometry without cloning user callbacks.
export function bindMetadata(I,S,positive,negative,measure){
  const ghosts=[];
  const {add,vox,terrain,ground}=S;
  const keep=(item,o)=>{
    if(!S.collide&&!o?.hold&&(o?.ghost||o?.paintOverlay))ghosts.push(item);
    return item;
  };
  S.add=(item,mat,o)=>{
    if(!item.sourceLocal){
      const origin=point(item.bc);
      item.sourceLocal=p=>coords(I.offset(origin,point(p)));
    }
    return keep(add(item,mat,o),o);
  };
  // These renderer primitives register through its private add callback.
  S.vox=(spec,o)=>{
    const solids=vox(spec,o);
    if(o?.ghost)for(const item of solids)keep(item,o);
    return solids;
  };
  S.terrain=(mat,o)=>keep(terrain(mat,o),o);
  S.ground=(mat,o)=>keep(ground(mat,o),o);
  S.pick=(ramp,t)=>ramp[numberValue(I.rampIndex(ramp.length,t))];
  S.solid=(center,radius,distance,sample,mat,o)=>{
    const axes=o?.ax;
    const item={bc:center,br:radius,
      sourceLocal:p=>coords(axes?I.source(point(center),frame(axes),point(p)):I.offset(point(center),point(p))),
      sd:(x,y,z)=>distance(...coords(axes?I.local(point(center),frame(axes),{x,y,z}):I.offset(point(center),{x,y,z}))),
      sample(visit){
        sample(this.res,(x,y,z)=>visit(...coords(axes?
          I.samplePoint(point(center),frame(axes),{x,y,z}):I.translate(point(center),{x,y,z}))));
      }};
    return S.add(item,mat,o);
  };
  if(measure){
    S.geometryBound=p=>{
      if(!Number.isFinite(p.br))return null;
      const tight=p.geometryBounds?{Some:box(p.geometryBounds)}:{None:null};
      const geometry=p.bc?p:{...p,bc:p.geometryBounds?.min??[0,0,0]};
      const result=I.geometryBound(sphere(geometry),tight,p.bump?.[0]||0);
      return result.valid?bounds(result.bounds):null;
    };
    S.geometryBounds=()=>{
      if(!positive.length)return null;
      const list=positive.map(p=>{
        const b=S.geometryBound(p);
        if(!b)throw Error('Geometry measurement needs finite solids');
        return box(b);
      });
      return bounds(I.enclose(list));
    };
  }
  S.modelBounds=padding=>{
    if(!positive.length){
      if(!negative.length)throw Error('Model export needs an unbaked sculpt');
      throw Error('Model export needs at least one positive solid');
    }
    const result=I.modelBounds(positive.map(p=>({...sphere(p),blend:Number(p.k)})),Number(padding));
    if(!result.valid)throw Error('Model export needs finite solids; put the ground in a separate render pass');
    return bounds(result.bounds);
  };
  S.transformSolids=(space,build,trackModifierSpace=false)=>{
    const lists=[positive,negative,ghosts],start=lists.map(list=>list.length);
    const result=build();
    const solids=lists.flatMap((list,i)=>list.slice(start[i]));
    if(!solids.length&&result?.sd)solids.push(result);
    for(const item of solids)transform(I,S,item,space,trackModifierSpace);
    if(result?.sockets){
      result.sockets=Object.fromEntries(Object.entries(result.sockets).map(([key,socket])=>
        [key,{...socket,p:space.point(socket.p),dir:space.direction(socket.dir)}]));
    }
    if(result&&!result.sd&&solids.length)result.geometryBounds=bounds(I.recipeBounds(solids.map(sphere)));
    return result;
  };
  return ghosts;
}

function transform(I,S,solid,space,trackModifierSpace){
  const {point:move,inverse,direction,scale,boundScale=scale}=space;
  const {sd,sample,lowerBound,along,analytic,geometryBounds,mat,sourceLocal,markWarp,markCharts}=solid;
  if(trackModifierSpace)solid.modifierSpace=space;
  solid.bc=move(solid.bc);
  const noisy=space.affine&&solid.bump&&{...solid};
  const dimensions=I.rescale({radius:solid.br,reach:solid.reach,amplitude:solid.bump?.[0]??0},scale,boundScale);
  solid.br=numberValue(dimensions.radius);
  solid.reach=numberValue(dimensions.reach);
  if(noisy)solid.bump=null;
  else if(solid.bump)solid.bump=[numberValue(dimensions.amplitude),solid.bump[1]];
  const distance=noisy?(...p)=>S.psd(noisy,...p):sd;
  solid.sd=(x,y,z)=>numberValue(I.distance(distance(...inverse([x,y,z])),scale));
  solid.sourceLocal=p=>sourceLocal(inverse(p));
  if(markWarp)solid.markWarp={base:markWarp.base,forward:p=>move(markWarp.forward(p)),inverse:p=>markWarp.inverse(inverse(p))};
  if(markCharts)solid.markCharts=id=>{
    const chart=markCharts(id);
    if(chart)return {u:direction(chart.u),v:direction(chart.v),axis:direction(chart.axis),
      read:(p,n)=>chart.read(inverse(p),space.inverseDirection(n))};
  };
  solid.sample=function(visit){
    const res=this.res;
    this.res=numberValue(I.spacing(res,boundScale));
    try{sample.call(this,(x,y,z)=>visit(...move([x,y,z])));}
    finally{this.res=res;}
  };
  if(noisy)delete solid.lowerBound;
  else if(lowerBound)solid.lowerBound=(x,y,z,limit)=>
    numberValue(I.distance(lowerBound(...inverse([x,y,z]),numberValue(I.spacing(limit,scale))),scale));
  if(along)solid.along=(x,y,z)=>along(...inverse([x,y,z]));
  if(mat.rf)solid.mat={...mat,rf:(x,y,z)=>mat.rf(...inverse([x,y,z]))};
  if(mat.surfaceState||mat.sdfPaint||mat.sdfSpray||mat.sdfNewSurface||mat.cutSurface){
    const axes=frame(basis().map(direction));
    solid.mat=S.mapSurfaceState(solid.mat,inverse,
      space.affine?space.inverseDirection:n=>coords(I.pull(axes,point(n))),space.pushNormal??direction);
  }
  if(mat.opacityAt)solid.mat={...solid.mat,opacityAt:(x,y,z)=>mat.opacityAt(...inverse([x,y,z]))};
  if(space.affine)delete solid.analytic;
  else if(analytic){
    const sizes=analytic.radii?{radii:coords(I.scaled(point(analytic.radii),scale))}:
      {major:numberValue(I.distance(analytic.major,scale)),minor:numberValue(I.distance(analytic.minor,scale))};
    solid.analytic={...analytic,center:move(analytic.center),frame:(analytic.frame??basis()).map(direction),...sizes};
  }
  if(geometryBounds){
    const corners=I.corners(box(geometryBounds)).map(p=>point(move(coords(p))));
    solid.geometryBounds=bounds(I.worldBounds(corners));
  }
}
