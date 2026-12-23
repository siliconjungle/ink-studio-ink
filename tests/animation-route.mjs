import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {routes} from '../web/animation-route.mjs';
import {functions as I} from '../build/animation/route.mjs';
import {functions as E} from '../build/animation/events.mjs';

const {near,random,report}=suite('Route timetable inversion, transport, vehicle wheelbase and stop events');
const A=original.KIT.anim.route,B=routes(I,E);
const line={length:5,at:d=>({p:new Float64Array([0,d,0]),tan:[0,1,0]})};
const loop={length:Math.PI*2,closed:true,at:d=>({p:[Math.sin(d),Math.cos(d),.18*Math.cos(3*d)]})};
const track={length:3,at:d=>({p:[Math.sin(d),Math.cos(d),.1*d],tan:[Math.cos(d),-Math.sin(d),.1]})};
const flat={length:.2,at:d=>({p:[1,2,3],tan:[1,2,3]})};
const stops=[{at:0,duration:.2},{at:.1,duration:.45},{at:.11,duration:0},{at:2,duration:.15}];
const sections=[{from:.03,to:1,speed:.7},{from:.85,to:1.3,speed:.6}];
const bank=(d,f)=>{f.near=d<1;return .08*f.tan[2];},speed=(d,f)=>1+.1*Math.sin(d)+.12*f.p[1];
for(const [path,opts] of [
  [line,{}],[line,{mode:'pingpong',acceleration:.95,step:.017,sections,stops:[...stops,{at:5,duration:.7}]}],
  [flat,{step:1,bank:.1,mode:'pingpong'}],[track,{mode:'pingpong',bank,speed,orientation:'upright',stops,sections}],
  [track,{bank:{},up:[1,.2,.5],speed:.8}],
  [loop,{speed,stops,sections,bank:{gain:2,limit:.16,lookAhead:.3},acceleration:2,step:.022}],
  [loop,{orientation:'upright',mode:'once',stops:[{at:loop.length,duration:.6}],up:[1,0,0]}]
]){
  const a=A(path,opts),b=B(path,opts);
  assert.equal(b.path,path);
  for(const key of ['length','closed','mode','duration','period'])near(a[key],b[key],key);
  const at=(name,...args)=>near(a[name](...args),b[name](...args),name+' '+a.mode+' '+args[0]);
  const ends=[0,.1,.11,path.length,...Array.from({length:12},()=>path.length*random())];
  const times=[0,-.05,a.duration,a.period,-a.period,a.period+.02,a.duration-.02];
  for(const d of ends){
    at('frame',d);
    for(const departure of [false,true]){
      at('timeAtDistance',d,{departure});
      times.push(a.timeAtDistance(d,{departure}));
    }
  }
  for(const d of [-.7,path.length+.1])at('frame',d);
  for(const t of times){
    at('state',t);
    at('speedAt',t);
    at('distanceAt',t);
    at('vehicle',t,{offset:.1,wheelbase:.33});
  }
  const events=[{at:0,id:'first'},{at:.1,group:1},{at:.1,group:2},{at:path.length,id:'last'}];
  for(const t of [-1,0,a.period,a.period*2.2]){
    at('vehicles',t,{count:3,spacing:.5,offset:-.25});
    for(const offset of [-.1,0,.07]){
      at('nextEvent',t,events,{offset,lead:.2});
      at('eventsBetween',t,t+2.1*a.period,events,{offset,lead:.1});
      at('eventsBetween',t,t-1,events,{offset});
    }
  }
}
function sameFailure(invoke){
  let expected;
  try{invoke(A);}catch(error){expected=error;}
  assert.ok(expected);
  assert.throws(()=>invoke(B),{name:expected.name,message:expected.message});
}
for(const opts of [
  {mode:'loop'},{up:[0,0,0]},{step:0},{maxSamples:5},{orientation:'unknown'},
  {bank:'normal'},{bank:{lookAhead:-1}},{stops:[stops[0],stops[0]]},
  {speed:()=>NaN},{acceleration:0},{sections:[{from:1,to:1,speed:2}]},
  {maxSamples:51,stops:[{at:.123,duration:0}]}
])sameFailure(make=>make(line,opts));
for(const invoke of [
  r=>r.frame(Infinity),r=>r.state(NaN),r=>r.timeAtDistance(-.1),r=>r.vehicle(0,{wheelbase:-1}),
  r=>r.vehicles(0,{spacing:0}),r=>r.nextEvent(0,[{at:0,id:2},{at:.1,id:2}]),
  r=>r.eventsBetween(0,50,[{at:.1}],{maxEvents:2}),r=>r.nextEvent(-2,[],{lead:-1})
])sameFailure(make=>invoke(make(loop)));
sameFailure(make=>make(null));
sameFailure(make=>make({length:.1,at:()=>({p:[0,0,0]})}));
sameFailure(make=>make({length:.1,at:()=>({p:[NaN,0,0]})}));
sameFailure(make=>make(loop,{bank:()=>NaN}).frame(2));
report();
