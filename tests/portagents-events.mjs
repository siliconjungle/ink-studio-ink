import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/events.mjs';
import {installEventOutputs} from '../web/portagents.mjs';

const A=original.KIT.world,B={}, {near,report}=suite('simulation event clocks and output meshes');
let installed=false;
installEventOutputs({ink(name){assert.equal(name,'portagents_events');return I;},
  load(name){assert(installed);return name.split('.').reduce((a,b)=>a[b],original);},
  provide(path,fn,{partial}){
    const [,,group,key]=path.split('.');assert.equal(typeof A[group][key],'function');assert(!partial);(B[group]??={})[key]=fn;
  }});
installed=true;
function compare(group,key,...args){
  const a=A[group][key](...args),b=B[group][key](...args);near(a,b,key,0);assert.deepEqual(b,a);return b;
}
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
function invalid(group,fn){near(fail(()=>fn(A[group])),fail(()=>fn(B[group])),'error',0);}
const third={numerator:1,denominator:3},huge={numerator:'9876543210987654321098765432100',denominator:'9876543210987654321098765432101'};
const raw={dt:third,dropped:3,info:{sampleRate:8000},events:[
  {tick:3,id:'one'},{timecode:huge,id:'near'},{tick:1,id:'third'},{timecode:third,id:'also-third'},
  {at:0},{time:.5},{time:1e-17},{timecode:{numerator:1,denominator:Number.MAX_SAFE_INTEGER}},
  A.timedEvents.at(.8,{id:'impulse'},{sample:7,fraction:.125}),A.timedEvents.at(.25,{id:'beat'})]};
for(const group of ['outputTiming','outputAdapters']){
  const log=compare(group,'events',{nested:raw},{path:'/nested'});
  assert.notEqual(log.entries[0].event,raw.events[4]);
  assert.equal(log.entries.at(-2).event.id,'near');
  compare(group,'events',log);
  compare(group,'events',raw.events,{dt:.125});
  compare(group,'events',[]);
  const more=Array.from({length:157},(_,i)=>({id:i,timecode:{numerator:(17*i)%53,denominator:i+1}}));
  compare(group,'events',more);
  for(const [a,b] of [[0,1],[third,third],[huge,1],[1,5],[0,third]]){
    const view=compare(group,'eventWindow',log,a,b);
    assert(view.entries.every(row=>log.entries.includes(row)));
  }
  for(const fn of [g=>g.events([{tick:3}]),g=>g.events([{time:-1}]),g=>g.events(raw,{sampleRate:0}),g=>g.events([null]),
    g=>g.events(raw,{dt:0}),g=>g.eventWindow(log,1,0),g=>g.eventWindow(log,-1,2),
    g=>g.eventWindow({...log,dropped:-1},0,1),g=>g.events({...log,entries:[{at:0,event:{},exact:{numerator:'01',denominator:'4'}}]})])
    invalid(group,fn);
}
for(const row of [{at:third},{at:.25},{at:1,exact:huge},{exact:{numerator:'6',denominator:'9'}}])
  compare('outputTiming','eventTime',row);
for(const group of ['outputGeometry','outputAdapters']){
  const mesh={positions:[0,0,0,1,0,0,0,1,0],indices:[0,1,2]};
  compare(group,'mesh',mesh);compare(group,'mesh',{status:'ok',value:{'a/b':mesh}},{path:'/a~1b'});
  invalid(group,g=>g.mesh(mesh,{bad:true}));invalid(group,g=>g.mesh(mesh,{path:'/missing'}));
}
report();
