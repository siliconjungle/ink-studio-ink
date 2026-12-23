import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/events.mjs';
import {eventServices} from '../web/portsocial-events.mjs';
const W=original.KIT.world,ref=W.storyEvents,port=eventServices(I,original.KIT),s=suite('story event batches');
const events=[
  {kind:'weather',system:'outdoors'},
  {kind:'story-started',evidence:{events:['1.0']}},
  {kind:'story-transition',to:'active'},
  {kind:'story-objective-resolved',objective:'heat',receipt:{event:{id:'1.0'}}},
  {kind:'story-decision-opened',stage:'shop'},
  {kind:'story-branch-chosen',branch:'east',decision:{by:'player'},visit:1},
  {kind:'story-beat-entered',beat:{kind:'alert'}},
  {kind:'story-transition',story:'waiting',to:'failed',outcome:'lost'},
  {kind:'story-transition',to:'completed',outcome:'won'},
  {kind:'story-progress-rejected',reason:'unknown\nobjective\tname'},
  {kind:'story-candidate-selected',selection:{reason:'rare'}},
  {kind:'story-candidate-dispatched',anchor:{reason:'today'}},
  {kind:'story-transition',to:'available'}
].map((data,i)=>({id:(i+1)+'.0',tick:i+1,system:'world',...(i?{document:'book',story:'forge'}:{}),...data}));
const recording={format:ref.format,version:1,id:'village',dt:.1,from:0,to:15,coverage:'complete',dropped:0,events};
function run(api,key,args){try{return {value:api[key](...args)};}catch(e){return {error:[e.name,e.message]};}}
function compare(key,...args){
  const a=run(ref,key,args),b=run(port,key,args);
  assert.deepStrictEqual(b,a,key);
  s.near(a,b,key,0);
  if(b.value)assert.ok(Object.isFrozen(b.value));
  return b.value;
}
const envelopes=compare('envelopes',recording);
assert.equal(envelopes.events.length,events.length);
const checkpoint={format:W.runtime.checkpointFormat,version:1,tick:15,world:{id:'village',dt:.1},history:events.slice(0,11),events:events.slice(10),dropped:1};
for(const source of [recording,envelopes,checkpoint,{format:W.runtime.runFormat,version:1,end:checkpoint},{...recording,events:[]}]){
  compare('read',source);
  for(const story of [undefined,'book/forge','book/waiting','book/absent','invalid']){
    for(const name of ['timeline','analyze','envelopes'])compare(name,source,{story});
  }
}
const report=compare('analyze',recording,{story:'book/forge'});
assert.equal(report.timeline[0].event.id,'1.0');
assert.equal(report.stories['book/forge'].transitions,3);
assert.equal(report.stories['book/forge'].outcome,undefined);
assert.equal(report.stories['book/forge'].windows,1);
assert.equal(compare('timeline',recording).markers.length,events.length);
assert.equal(compare('readEnvelopes',envelopes).events.length,events.length);
for(const [spec,method] of [[recording,'read'],[envelopes,'readEnvelopes']]){
  const [a,b]=spec.events;
  for(const rows of [[null],[a,a],[b,a],[a,{...b,tick:20}],[{...a,id:'bad/thing'}],
    [{...a,branch:null}],[{...a,tick:NaN}],[{...a,timing:{format:W.timedEvents.format,time:-1}}],
    [{...a,payload:{timing:{format:W.timedEvents.format,time:-1}}}]]){
    compare(method,{...spec,events:rows});
  }
  for(const patch of [{version:0},{dt:0},{dropped:1},{coverage:'retained'},{from:2},{extra:true}])compare(method,{...spec,...patch});
}
compare('read',{...checkpoint,events:[{...events[0],system:'other'}]});
compare('read',{...recording,events:[events[0],{...events[0],eventContext:{branch:'alt'}}]});
const sequence=['1.111','1.02','1.2','1.0001','1.01','2.0','1.9999','1.0'];
const ordered=compare('read',{...checkpoint,events:[],history:sequence.map(id=>({...events[0],id,tick:+id[0]}))});
assert.deepEqual(ordered.events.map(row=>row.id),['1.0','1.0001','1.01','1.02','1.2','1.111','1.9999','2.0']);
const many=Array.from({length:259},(_,i)=>({...events[i%events.length],tick:i+1,id:(i+1)+'.0'}));
const crowded={...checkpoint,tick:259,events:[],history:many.reverse()};
assert.equal(compare('timeline',crowded).markers.length,259);
assert.equal(compare('analyze',crowded).timeline.length,259);
s.report();
