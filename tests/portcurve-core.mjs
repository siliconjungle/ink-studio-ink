import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/core.mjs';
import {installCore as install} from '../web/portcurve.mjs';

const {near:compare,vec,report}=suite('portcurve');
const near=(expected,actual,label)=>compare(expected,actual,label,0);
const api=new Map(),seen=new Set();
install({ink:name=>{assert.equal(name,'portcurve_core');return I;},
  load:name=>{assert.equal(name,'KIT.grow.dice');return original.KIT.grow.dice;},
  original:key=>key.split('.').reduce((o,k)=>o[k],original),
  provide:(key,fn,options)=>{assert(!api.has(key));api.set(key,fn);
    assert.equal(!!options?.partial,/^KIT\.cellular\.(continuous|rules)/.test(key));}});
function pair(key){
  seen.add(key);
  return [key.split('.').reduce((o,k)=>o[k],original),api.get(key)];
}
function check(key,...args){
  const [before,after]=pair(key);
  let expected;
  try{expected=before(...args);}
  catch(e){assert.throws(()=>after(...args),{name:e.name,message:e.message},key);return;}
  const actual=after(...args);
  near(expected,actual,key);
  return actual;
}
const curve=(name,...args)=>check('KIT.curve.'+name,...args);
const p=[1,2,3],q=[0,0,0],v=new Float64Array([-2,1,4]);
for(const n of [undefined,0,-1,2.5,7]){
  curve('line',p,v,n);
  curve('arc',p,-3,-2,7,n);
  curve('circle',q,2,n,v);
  curve('helix',v,-1,2,1.25,n);
  curve('spiral',p,-1,2,.25,n);
  curve('star',q,-1,2,n);
  curve('bezier',p,q,v,vec(),n);
}
curve('arc',q,1,0,5,3,q);
curve('circle',p,0);
curve('helix',q,1,2,0);
curve('spiral',p,1,2,0);
for(const pts of [[],[v],[p,q],[p,p,p],[p,p,q,p],[q,p,q,v,p,q],
    ...Array.from({length:5},()=>Array.from({length:6},()=>vec(3,7)))]){
  curve('length',pts);
  for(const t of [-1,0,.3,1,2,NaN])curve('at',pts,t);
  for(const n of [undefined,-2,0,2.5,5]){
    curve('spline',pts,n);
    curve('resample',pts,n);
  }
  curve('trim',pts,.9,-.2);
  curve('trim',pts,.4,.4);
  const fr=curve('frames',pts);
  if(fr)assert.equal(fr[0].p,pts[0]);
  curve('frames',pts,[0,0,0],false);
  curve('frames',pts,[1,2,3],true);
  curve('noise',pts,.2);
  curve('noise',pts,3,-1,-4);
  curve('place',pts,{n:1});
  curve('place',pts,{n:5,from:.8,to:.1,roll:1.5,tilt:[-1,2],seed:-3});
}
curve('place',[p,q]);
for(const exponent of [1,2,2.4,0,-1]){
  check('KIT.form.pipeRadii',[],1,exponent);
  check('KIT.form.pipeRadii',[{parent:-1,kids:2},{parent:0,kids:1},{parent:0},{parent:1}],.017,exponent);
}
const diffusion='KIT.cellular.domain.rules.diffusion';
for(const bad of [{channel:'constructor'},{channel:'1x'},{rate:0},{rate:Infinity}])check(diffusion,bad);
for(const options of [undefined,{channel:'salt',rate:2}]){
  const [a,b]=pair(diffusion).map(fn=>fn(options));
  const key=options?.channel??'value',state={[key]:4,other:3};
  assert.equal(b({state,inputs:[]}),state);
  assert.throws(()=>b({state:{},inputs:[]}),RangeError);
  for(const dt of [0,.2,1,3]){
    const inputs=[1,2,4].map(weight=>({edge:{weight},state:{[key]:1/weight}}));
    const context={state,inputs,dt};
    near(a(context),b(context),diffusion);
  }
}
const grow=(name,...args)=>check('KIT.grow.'+name,...args);
for(const kind of ['spiral','whorl','rosette']){
  for(const options of [undefined,{rings:1,per:2,dome:.4,tilt:.3,r:0},{taper:.2,open:1,close:.2,twist:0,r:-2}]){
    const buds=grow('arrange',kind,8,options);
    grow('put',buds[0],p);
    assert.equal(grow('put',buds.at(-1),q,-2,-3).up,buds.at(-1).up);
  }
}
grow('arrange','unknown',1);
grow('branch');
grow('branch',{dir:q,depth:0,wobble:0,lean:0});
grow('branch',{depth:2,seed:36,segs:2,forks:3,light:v,sdf:(x,y,z)=>x-y+z});
for(const dir of [q,[0,-2,0],p])grow('ray',{sdf:(x,y)=>y},p,dir);
grow('ray',{sdf:()=>0},q,p,0);
grow('ray',{sdf:()=>1},q,p,.5);
const box=[-1,1,-1,1,-1,1];
grow('scatterIn',null,(x,y,z)=>x*x+y*y+z*z-1,{box,n:12,gap:.5,seed:-1,margin:.1});
grow('scatterIn',null,()=>1,{box,n:1});
for(const options of [{n:5},{n:8,box,gap:.3,where:x=>x>0?1:0,size:[.2,.6]},{n:2,height:[1,2]}]){
  const results=pair('KIT.grow.scatter').map(fn=>{
    const trace=[],scene={sun:[.2,1,0],ready(){trace.push('ready');},
      heightAt(...args){trace.push(args);return 0;},sdf(...args){trace.push(args);return args[1];}};
    return {out:fn(scene,options),trace};
  });
  near(...results,'scatter calls');
}
for(const turns of [undefined,1,2,3,0,4,1.5])check('KIT.cellular.rules.blockRotate',turns);
const gas=check('KIT.cellular.rules.blockGas');
assert(Object.isFrozen(gas)&&Object.isFrozen(gas.table));
const continuous='KIT.cellular.continuous.';
for(const opts of [{},{radius:2,weight:()=>NaN},{normalize:'bad'},{taps:[[1,2,1],[0,0,-1]],normalize:'l1'},
    {radius:1.7,samples:3,normalize:'none',weight:(x,y,d)=>x+y-d}]){
  check(continuous+'kernel',opts);
}
for(const kind of ['smoothLife','lenia']){
  const key=continuous+'presets.'+kind;
  check(key,{radius:-1});
  check(key,{channel:'bad name'});
  for(const options of [undefined,{radius:4,channel:'A',field:'B',inner:'C',outer:'D',mode:'rate',peaks:[1,.5]}]){
    const results=pair(key).map(fn=>{
      const preset=fn(options),{rule,...data}=preset;
      assert(Object.isFrozen(preset)&&Object.isFrozen(data.neighborhoods));
      const channel=data.channels[0];
      const updates=[0,.15,.3,.5,1].map(x=>rule({state:{[channel]:.4},dt:.02,
        fields:Object.fromEntries(Object.keys(data.neighborhoods).map(k=>[k,x]))}));
      const sim=original.KIT.cellular.continuous.create({...preset,width:4,height:4,initial:{[channel]:.31}});
      sim.step(2);
      return {data,updates,saved:sim.checkpoint()};
    });
    near(...results,key);
  }
}
assert.equal(api.size,28);
assert.deepEqual(seen,new Set(api.keys()));
report();
