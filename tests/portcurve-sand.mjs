import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/sand.mjs';
import {sandpile} from '../web/portcurve-sand.mjs';
const {near,report}=suite('sandpile waves');
const create=original.KIT.cellular.sandpile.create,next=sandpile(I).create;
const exact=(a,b,label)=>near(a,b,label,0);
for(const lattice of ['square','hex','voxel'])for(const boundary of ['open','wrap']){
  const settings={width:4,height:5,depth:lattice==='voxel'?3:1,lattice,boundary,
    mask:({x,y})=>x!==0||y!==0,initial:({x,y,z})=>(x+y+z)%3};
  const a=create(settings),b=next(settings);
  function check(){
    exact(a.checkpoint(),b.checkpoint(),'checkpoint');
    exact(a.revision,b.revision,'revision');
    const u=a.frame(),v=b.frame();
    assert.equal(v,b.frame());
    for(const key of ['mass','stable','unstable','totalTopplings','threshold'])exact(u[key],v[key],key);
    for(const name of [undefined,'lastToppled','topplings','invalid'])exact(u.data(name),v.data(name),'data');
    for(const p of [[0,0],[2,2],[1,1,settings.depth-1]]){
      exact(u.get(...p),v.get(...p),'get');
      exact(u.active(...p),v.active(...p),'active');
      exact(a.position(...p),b.position(...p),'position');
    }
  }
  check();
  const drops=[{x:1,y:2,grains:24},{x:1,y:2,grains:16},{x:0,y:0,grains:10}];
  const old=b.frame(),originalData=old.data();
  exact(a.add(drops),b.add(drops),'add');
  check();
  for(const steps of [1,2,4]){
    exact(a.step(steps),b.step(steps),'step');
    check();
  }
  const saved=a.checkpoint();
  exact(a.stabilize({maxWaves:30}),b.stabilize({maxWaves:30}),'stabilize');
  check();
  exact(old.data(),originalData,'snapshot');
  exact(a.restore(saved),b.restore(saved),'restore');
  check();
  assert.throws(()=>b.add([{x:1,y:2,grains:0xffffffff}]),RangeError);
  assert.throws(()=>b.restore({...saved,lost:saved.lost+1}),RangeError);
  check();
  a.reset();b.reset();check();
}
for(const maxWork of [1,10,100]){
  const options={width:1,height:1,boundary:'wrap',initial:16,maxWork};
  const a=create(options),b=next(options);
  exact(a.step(9),b.step(9),'budget');
  exact(a.checkpoint(),b.checkpoint(),'wrapped self links');
}
for(const args of [{},{width:2,height:2,initial:-1},{width:3,height:2,lattice:'bad'}]){
  assert.throws(()=>next(args),e=>{assert.throws(()=>create(args),{name:e.name,message:e.message});return true;});
}
report();
