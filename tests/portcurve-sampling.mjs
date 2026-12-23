import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/sampling.mjs';
import {installSampling} from '../web/portcurve.mjs';

const {near,report,vec}=suite('portcurve sampling');
const before=original.KIT.curve,after={},seen=new Set();
installSampling({
  ink:name=>{assert.equal(name,'portcurve_sampling');return I;},
  load:path=>path.split('.').reduce((o,k)=>o[k],original),
  provide(path,fn,{partial}){
    const name=path.slice('KIT.curve.'.length);
    assert(partial&&!after[name]);
    assert.equal(fn.length,before[name].length,name);
    after[name]=fn;
  }
});
function call(name,...args){
  seen.add(name);
  let ref;
  try{ref=before[name](...args);}
  catch(e){assert.throws(()=>after[name](...args),{name:e.name,message:e.message},name);return;}
  return [ref,after[name](...args)];
}
function same(name,...args){
  const pair=call(name,...args);
  if(pair)near(...pair,name,0);
}
function rail(pair,label){
  assert(pair,label);
  const [a,b]=pair;
  assert(Object.isFrozen(b)&&original.KIT.procedural.data.isImmutable(b.points));
  assert.deepEqual(Object.keys(a),Object.keys(b));
  for(const key of Object.keys(a))if(typeof a[key]!=='function')near(a[key],b[key],label+'.'+key,0);
  near(a.snapshot(),b.snapshot(),label+'.snapshot',0);
  for(const t of [-.25,0,.313,1,1.5]){
    const d=a.length*t;
    for(const key of ['sample','evaluate','frame','at','curvature']){
      if(!a[key])continue;
      const arg=key==='sample'||key==='evaluate'?t:d;
      near(a[key](arg),b[key](arg),label+'.'+key,0);
    }
  }
  const q=vec();
  near(a.closest(q),b.closest(q),label+'.closest',0);
  assert.equal(after.path(b),b);
  assert.equal(after.create(b),b);
  assert.throws(()=>b.at(NaN),TypeError);
}
const world={origin:[.5,-1,2],axis:new Float32Array([1,3,2]),right:[1,0,.2],scale:1.3};
const options={
  clothoid:{heading:.5,startCurvature:-.3,sections:[{length:2,curvature:.2},{length:.5,curvature:-2}]},
  torusKnot:{p:-3,q:2,minorRadius:.25,phase:1},
  lissajous:{amplitude:[1,0,2],phase:[.1,.2,.3],frequency:[4,3,6]},
  logSpiral:{turns:-1.25,height:2,endRadius:.5},
  superellipse:{exponent:1.75,radii:[.6,.7],phase:.3},
  flower:{petals:5,height:-.1,depth:.6,phase:.01},
  archimedeanSpiral:{turns:-.5,startRadius:2,endRadius:0,height:2},
  fermatSpiral:{startRadius:.23,phase:.2,turns:1.2},
  cycloid:{turns:-2.7,phase:.1},
  epitrochoid:{fixedTeeth:6,rollingTeeth:4,pen:1,penPhase:.3},
  hypotrochoid:{fixedTeeth:6,rollingTeeth:3,pen:0},
  koch:{generation:2},dragon:{generation:4},hilbert:{generation:3},peano:{generation:2}
};
for(const [type,opts] of Object.entries(options)){
  same(type);
  same(type,{unknown:0});
  same(type,null);
  const settings={...world,...opts};
  same(type,settings);
  rail(call('create',{type,...settings}),type);
  if('generation' in opts){
    const [a,b]=call('recursive',{type,...settings});
    for(const g of [0,1,2]){
      const path=b.level(g);
      assert.equal(path,b.level(g));
      rail([a.level(g),path],type+g);
      for(const u of [0,.7,1])near(a.morph(g,u),b.morph(g,u),type+'.morph',0);
    }
    assert.throws(()=>b.level(-1),RangeError);
    assert.throws(()=>b.morph(0,2),RangeError);
  }else{
    rail(call('create',{type,...settings,adaptive:{maxSegments:100,tolerance:.01}}),type+'.adaptive');
    same(type,{segments:1});
  }
}
const points=[[0,0,0],[0,0,0],[1,0,0],[1,2,0],[0,2,1]];
for(const closed of [false,true]){
  rail(call('path',points,{closed}), 'path');
  rail(call('interpolate',points,{closed,tension:.25,alpha:.8}), 'interpolate');
  rail(call('interpolate',points,{closed,adaptive:{maxDepth:3}}), 'interpolate.adaptive');
  same('closest',points,new Float64Array([.5,0,0]));
  same('curvature',points,.4,{step:.002});
}
rail(call('adaptive',u=>[u,u*u,Math.sin(3*u)],{minSegments:2,maxDepth:2,breaks:[.2,.6]}),'adaptive');
rail(call('adaptive',{factor:2,evaluate(u){return [u,this.factor*u,0];}},{maxSegments:8}),'method');
for(const opts of [{},{fit:true,align:'end',maxStep:.5,lift:.2}]){
  same('drawOnPath',points,{strokes:[[[0,0],[.5,1],[1,.2]],[]]},opts);
  same('text',points,'Ink',{size:.4,...opts});
}
same('drawOnPath',points,{strokes:[]});
same('drawOnPath',points,{strokes:[[[0,0],[20,1]]]});
same('path',[[0,0,0],[0,0,0]]);
same('path',points,{up:[0,0,0]});
same('interpolate',points,{alpha:-1});
same('adaptive',()=>[NaN,0,0]);
same('create',{type:'torusKnot',p:4,q:2});
same('create',{type:'cycloid',axis:[0,0,0]});
same('create',{type:'flower',phase:NaN});
same('recursive',{type:'other'});
same('closest',points,[1]);
same('curvature',points,0,{step:0});
same('text',points,null);
assert.equal(seen.size,24);
assert.deepEqual(seen,new Set(Object.keys(after)));
report();
