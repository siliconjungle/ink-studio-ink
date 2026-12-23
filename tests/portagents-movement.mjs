import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/movement.mjs';
import {installMovement} from '../web/portagents.mjs';

const {near,report}=suite('movement planning'),W=original.KIT.world,api={},ref={};
installMovement({ink(key){assert.equal(key,'portagents_movement');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');
    assert.equal(partial,group==='movement'||key==='compile');
    assert(!api[key]);api[key]=fn;ref[key]=W[group][key];
  }});
function check(key,run){
  const expected=run(ref[key]),actual=run(api[key]);
  assert.deepEqual(actual,expected,key);near(expected,actual,key,0);return actual;
}
function rejects(key,run){
  check(key,fn=>{try{run(fn);}catch(e){return [e.name,e.message];}assert.fail('expected rejection');});
}
const tuning={walkSpeed:1,groundAcceleration:3,airAcceleration:2,jumpSpeed:1,swimSpeed:2,
  swimVerticalSpeed:1,swimAcceleration:5,currentScale:1,buoyancy:2};
const definitions={car:{kind:'vehicle'},climber:{kind:'climb',speed:2},flying:{kind:'fly'},
  walking:{kind:'walk'},diving:{kind:'swim',buoyancy:-3}};
const profiles=check('compile',fn=>[...fn(definitions,tuning)]);
const driver=profiles[0][1];
assert(Object.isFrozen(driver));
for(const value of [null,{auto:{kind:'walk'}},{a:{kind:'x'}},{a:{kind:'fly',airAcceleration:1}},
  {a:{kind:'vehicle',turnRate:33}},{a:{kind:'swim',buoyancy:-129}},{a:{kind:'walk',speed:NaN}}])
  rejects('compile',fn=>fn(value,tuning));
const pin=[0,1,2];
for(const value of [null,undefined,false,true,{normal:[3,4,5]},{normal:[0,-1,0]}]){
  const site=check('climbSite',fn=>fn({climbAt(p){assert.equal(p,pin);return value;}},pin));
  for(const jump of [true,false])check('freeVelocity',fn=>fn(profiles[1][1],site,{move:[.3,.5,-.9],vertical:-.1,jump}));
}
for(const value of [{},{normal:[0,0,0]},{normal:[0,1e-9,0]},{normal:[Infinity,0,0]}])
  rejects('climbSite',fn=>fn({climbAt:()=>value},pin));
for(const forward of [[0,1,0],[3,1,-7],[-1,0,1]]){
  for(const velocity of [[0,0,0],[1,1,3],[2,0,-3]]){
    for(const input of [{move:[.1,.5,-.2]},{steer:-.9,throttle:-1},{steer:1,throttle:0},{steer:.25,throttle:1}])
      check('drive',fn=>fn({forward,velocity},input,driver,.8,.125));
  }
}
const bounds={min:[-1,-1,-1],max:[1,1,1]},from=[-.6,0,0],to=[.6,0,0];
const config={bounds,bed:'bed',clearance:'solid',water:'water',wear:'path',cell:.25};
function plan(key,mode,{start=from,end=to,settings={},body={radius:.2,entity:'agent',mode:'fly'}}={}){
  const logs=[];
  const result=check(key,fn=>{
    const calls=[];logs.push(calls);
    const ctx={query:{probe(name,p,args){
      calls.push([name,[...p],args]);
      const [x,y,z]=p;
      if(name==='bed')return {status:'ok',value:.05*x};
      if(name==='water')return {status:'ok',value:{surface:.5,depth:mode==='dry'?.01:mode==='water'?1:0}};
      if(name==='path')return {status:'ok',value:.5+x};
      if(name==='support')return {status:'ok',value:mode==='support'?[{y:.2}]:[]};
      if(name==='solid'){
        const block=mode==='wall'&&Math.abs(x)<.11||mode==='rock'&&Math.hypot(x,y,z)<.25||mode==='all';
        return {status:'ok',value:block?0:10,body:'obstacle'};
      }
      return {status:'missing'};
    }}};
    return fn(ctx,{...config,...settings},start,end,body);
  });
  assert.deepEqual(logs[1],logs[0],key+' '+mode+' query order');
  return result;
}
const spatial=(mode,opts)=>plan('spatialPlan',mode,opts);
assert.equal(spatial('open').points[0],from);
assert.equal(spatial('rock',{settings:{waypoints:[[0,.5,0]]}}).status,'ok');
assert.equal(spatial('wall').status,'unreachable');
assert.equal(spatial('all').status,'blocked-pin');
const swim={radius:.2,mode:'swim'};
spatial('water',{body:swim});spatial('dry',{body:swim});spatial('open',{start:[2,0,0]});
const ground=(mode,opts)=>plan('groundPlan',mode,opts);
ground('open',{end:from});ground('open',{start:[2,0,0]});
ground('open');ground('support',{settings:{support:'support'}});
ground('water');ground('all');ground('wall');
report();
