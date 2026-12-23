import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {makeSculpt} from '../web/geometry-sdf.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as I} from '../build/geometry/sdf.mjs';
import {functions as M} from '../build/geometry/metadata.mjs';

const {near,vec,report}=suite('Measured solids, recipe envelopes, local coordinates and transform callbacks');
const factories=[original.makeSculpt,makeSculpt(I,M,math(m),original.makeSculpt)];
function compare(fn,name,tolerance=0){
  const [a,b]=factories.map(create=>fn(create(original.makeBuilder(487),{measureBounds:true})));
  near(a,b,name,tolerance);
}
function outcome(fn){
  try{return fn();}catch(error){return {type:error.name,message:error.message};}
}
for(const create of factories){
  const S=create(original.makeBuilder(9));
  assert.equal(S.geometryBounds,undefined);
  assert.equal(S.geometryBound,undefined);
}
compare(S=>{
  const trace=[S.geometryBounds(),outcome(()=>S.modelBounds(.1)),S.geometryBound({br:1e8}),
    S.geometryBound({br:1.5,geometryBounds:{min:[.1,0,0],max:[1,.5,2]}})];
  S.ball([0,0,0],1,{}, {neg:true});
  trace.push(S.geometryBounds(),outcome(()=>S.modelBounds(.1)));
  const shape=S.ball([1,2,3],1,{}, {bump:[.1,4],k:-.2});
  for(const radius of [-.1,1,1e8,1.1e8,Infinity,NaN]){
    shape.br=radius;
    trace.push(S.geometryBound(shape),outcome(()=>S.geometryBounds()),outcome(()=>S.modelBounds(.3)));
  }
  return trace;
},'finite and unbounded geometry');
compare(S=>{
  const ramp=['low','medium','high'];
  return [-Infinity,-.5,-0,0,.3333333333333333,.67,1,1e8,Infinity,NaN].map(t=>S.pick(ramp,t));
},'palette sampling');
const sites=Array.from({length:32},()=>vec(3,2));
for(const oriented of [false,true]){
  compare(S=>{
    const center=[.2,.1,-.35],log=[];
    const ax=oriented?[[.8,.6,0],[-.6,.8,0],[0,0,1]]:undefined;
    const shape=S.solid(center,2,(x,y,z)=>x*x+y-z,(resolution,visit)=>{
      log.push(['spacing',resolution]);
      for(const p of sites)visit(...p);
    },[1,2],{ax,res:.14});
    for(const p of sites)log.push(shape.sourceLocal(p),shape.sd(...p));
    shape.sample((...p)=>log.push(p));
    center[0]=3;
    log.push(shape.sourceLocal(sites[0]),shape.sd(...sites[0]));
    const custom=S.add({bc:[.6,.8,.1],br:2,sd:()=>0,sample(){}},{},{hold:true});
    custom.bc[0]=20;
    log.push(custom.sourceLocal(sites[1]));
    return log;
  },'custom local frame '+oriented);
}
function space(affine){
  const scale=1.25,sx=affine?2:scale;
  const direction=([x,y,z])=>[-y,z,x],inverseDirection=([x,y,z])=>[z,-x,y];
  return {affine,scale,boundScale:sx,direction,inverseDirection,
    point:([x,y,z])=>[.2-y*sx,1+z*scale,-.4+x*scale],
    inverse:([x,y,z])=>[(z+.4)/scale,(.2-x)/sx,(y-1)/scale]};
}
for(const affine of [false,true]){
  compare(S=>{
    const transform=space(affine),log=[],shapes=[];
    const material={r:[1,2],rf:(x,y,z)=>x+y*z,opacityAt:(x,y,z)=>x*y-z,
      surfaceState:{locate:(p,n)=>({p,n,paintedNormal:[.1,.2,.3]})},sdfSpray:{locate:(...args)=>args}};
    const result=S.transformSolids(transform,()=>{
      const p=S.ball([.4,0,.2],[.6,.7,.8],material,
        {bump:[.02,1.4],reach:.1,res:.5,k:.1,lowerBound:(x,y,z,limit)=>limit-x+y*z});
      p.markWarp={base:34,forward:p=>p.map(v=>v+.5),inverse:p=>p.map(v=>v-.5)};
      p.markCharts=id=>id===4?{u:[1,0,0],v:[0,1,0],axis:[0,0,1],read:(p,n)=>[p,n]}:undefined;
      shapes.push(p,S.torus([1,1,1],.8,.13,{}, {neg:true,res:.7,ax:S.AX}),
        S.box([0,-2,0],[.7,.9,.5],{}, {ghost:true,res:.42,ax:S.AZ}),
        S.tube([[-1,0,0],[1,1,1]],.13,.21,{}, {paintOverlay:true,res:.5}),
        S.solid([.6,-1,0],.45,(x,y,z)=>x*y-z,(r,emit)=>emit(r,0,0),{}, {lowerBound:(x,y,z,t)=>t-x*y+z}));
      return {sockets:{entry:{label:'entry',p:[0,1,0],dir:[1,0,0]}}};
    },true);
    const held=S.transformSolids(transform,()=>S.box([2,0,0],[.3,.4,.25],{}, {hold:true,res:.4}));
    shapes.push(held);
    log.push(result,S.geometryBounds(),S.modelBounds(.05));
    for(const p of shapes){
      log.push([p.analytic,p.bc,p.br,p.bump,p.reach,p.geometryBounds,p.modifierSpace===transform]);
      p.sample((...q)=>log.push(q));
      for(const q of sites)log.push([p.sourceLocal(q),p.sd(...q),p.lowerBound?.(...q,.15),p.along?.(...q)]);
    }
    const [p]=shapes,chart=p.markCharts(4);
    log.push(p.markCharts(3),chart.u,chart.v,chart.axis,p.markWarp.base);
    for(const [i,q] of sites.entries()){
      const n=sites[(i+1)%sites.length];
      log.push(p.mat.rf(...q),p.mat.opacityAt(...q),p.mat.surfaceState.locate(q,n),
        p.mat.sdfSpray.locate(q,n,i),chart.read(q,n),p.markWarp.forward(q),p.markWarp.inverse(q));
    }
    const message=outcome(()=>p.sample(()=>{throw Error('abort sample');}));
    log.push(message,p.res);
    return log;
  },'transformed recipe '+affine,1e-12);
}
report();
