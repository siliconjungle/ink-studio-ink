import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {flow} from '../web/geometry-flow.mjs';
import {spatial} from '../web/geometry-spatial.mjs';
import {functions as I} from '../build/geometry/flow.mjs';
import {functions as S} from '../build/geometry/spatial.mjs';

const {near,vec,number,report}=suite('Adaptive field trajectories, blocked steps, two-way budgets and obstacle wakes');
const P=original.KIT.procedural,A=P.motion,B=flow(I,P.data,spatial(S));
const spin=(x,y,z,t)=>[-y,x,.03*Math.sin(t)];
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const obstacle=(x,y,z)=>Math.hypot(x,y,z)-.3;
function replay(field,start,options){
  function run(api){
    const log=[];
    const invoke=(name,fn)=>fn&&((...args)=>{log.push([name,...args]);return fn(...args);});
    const line=api.streamline(invoke('flow',field),start,{...options,
      mask:invoke('mask',options.mask),obstacle:invoke('obstacle',options.obstacle)});
    assert.ok(Object.isFrozen(line)&&Object.isFrozen(line.points));
    return {line,log};
  }
  const a=run(A),b=run(B);
  near(a,b,'trajectory',0);
  return b.line;
}
for(const direction of ['forward','backward','both']){
  replay(spin,[.7,.1,0],{direction,step:.2,maxSteps:14,time:-.2});
  replay(spin,[.5,-.2,.5],{direction,step:.43,maxSteps:8,tolerance:1e-6,normalize:false});
  replay(()=>[1,0,0],[-.75,.1,0],{direction,bounds,obstacle,clearance:.025,step:.3,minStep:.0125});
  replay(()=>[0,1,0],[0,.1,.1],{direction,maxChecks:18,mask:(x,y,z,t)=>t<.13});
}
assert.equal(replay(()=>[0,0,0],[0,0,0],{}).status,'stalled');
assert.equal(replay(()=>[1,2,3],[0,0,0],{maxLength:.11,normalize:false}).status,'length');
assert.equal(replay((x,y)=>[-y,x,0],[.4,0,0],{step:.04,tolerance:0,closeDistance:.05}).status,'closed');
assert.equal(replay(spin,[1,0,0],{maxChecks:6}).status,'budget');
assert.equal(replay(()=>[1,0,0],[1,0,0],{bounds}).status,'blocked');
for(const options of [{},{flow:[.6,.25,.8],up:[-.2,1,.1],origin:[.3,-.1,.2],period:.43,eddies:9,shelter:.35},
  {flow:[0,1,0],up:[0,0,1],width:.1,height:.2,eddies:30,period:5.4}]){
  const samples=[A,B].map(api=>{
    const log=[];
    const wake=api.obstacleWake((...p)=>{log.push(p);return obstacle(...p);},options);
    assert.ok(Object.isFrozen(wake));
    return {wake,log};
  });
  const [a,b]=samples;
  near(a.wake.period,b.wake.period,'wake period');
  for(const p of [[0,0,0],[.3,0,0],[.31,.1,0],[-.35,.02,0],[1,0,-.4],[.41,0,.2],
    ...Array.from({length:30},()=>vec(3,1.6))]){
    for(const t of [0,-.34,number(10)]){
      for(const method of ['velocity','vorticity']){
        near(a.wake[method](...p,t),b.wake[method](...p,t),method);
      }
    }
  }
  near(a.log,b.log,'probe order',0);
}
const probes=api=>{
  const points=[];
  api.obstacleWake((...p)=>{points.push(p);return .1;}).vorticity(-0,-0,-0);
  return points;
};
assert.deepEqual(probes(B),probes(A));
function reject(fn){
  let error;
  try{fn(A);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>fn(B),{name:error.name,message:error.message});
}
for(const opts of [{direction:'none'},{maxChecks:0},{maxSteps:1e5},{step:0},{mask:1},{obstacle:()=>Infinity},
  {mask:()=>false},{obstacle,clearance:2}])reject(api=>api.streamline(spin,[.6,0,0],opts));
reject(api=>api.streamline(()=>[NaN,0,0],[0,0,0]));
for(const opts of [{flow:[0,1,0]},{up:[0,0,0]},{period:0},{eddies:32},{shelter:NaN}])
  reject(api=>api.obstacleWake(obstacle,opts));
reject(api=>api.obstacleWake(()=>NaN).velocity(1,0,0));
reject(api=>api.obstacleWake(obstacle).vorticity(1,NaN,0));
report();
