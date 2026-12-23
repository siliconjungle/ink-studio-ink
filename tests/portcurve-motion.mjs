import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/motion.mjs';
import {installMotion} from '../web/portcurve-motion.mjs';

const {near,report,vec}=suite('upright transforms and sampled route follower');
const ref=original.KIT.procedural.routes,api={};
installMotion({ink:k=>{assert.equal(k,'portcurve_motion');return I;},
  provide(path,fn){
    const k=path.split('.').pop();
    assert.equal(path,'KIT.procedural.routes.'+k);
    assert(!api[k]);
    assert.equal(fn.length,ref[k].length);
    api[k]=fn;
  }});
const motion=(a,b,t)=>near(ref.uprightMotion(a,b,t),api.uprightMotion(a,b,t),'motion',0);
motion([[0,0,0]],[[2,3,4]]);
motion([[0,0,0],[0,1,0]],[[1,0,1],[1,1,1]]);
motion([[0,0,0],[1,1,0]],[[1,0,1],[1,1,1]]);
for(let i=0;i<50;i++){
  const a=Array.from({length:i+1},()=>vec(3,10));
  const c=Math.cos(i),s=Math.sin(i);
  const b=a.map(([x,y,z])=>[c*x+s*z+2,y-.5,-s*x+c*z]);
  motion(a,b);
  b[0][1]+=.005;
  motion(a,b);
  motion(a,b,.01);
}
for(const loop of [false,true]){
  for(const sample of [t=>({point:[Math.cos(2*Math.PI*t),0,Math.sin(2*Math.PI*t)]}),
    t=>({point:[0,Math.sin(2*Math.PI*t),0]}),()=>({point:[0,0,0],tangent:[0,1,0]})]){
    const run=lib=>{
      const calls=[];
      const follower=lib.follower({length:3,sample(t){calls.push(t);return sample(t);}},{loop,lookAhead:.7});
      assert(Object.isFrozen(follower));
      const poses=[];
      for(const direction of [-1,1])for(const d of [-6.25,-3,0,.03,1,2.99,3,15,1000])
        poses.push(follower.sample(d,direction));
      return [poses,calls];
    };
    near(run(ref),run(api),'follower',0);
  }
}
const straight=ref.polyline([[0,0,0],[0,2,0]]);
for(const call of [r=>r.uprightMotion([],[]),r=>r.follower(),r=>r.follower(straight,{loop:true}),
  r=>r.follower(straight).sample(0,0),r=>r.follower({length:1,sample:()=>({point:[0,0,0]})}).sample(.5)])
  assert.throws(()=>call(ref),e=>{assert.throws(()=>call(api),{message:e.message});return true;});
report();
