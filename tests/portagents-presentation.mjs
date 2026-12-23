import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/presentation.mjs';
import {installPresentation} from '../web/portagents.mjs';
const W=original.KIT.world,A=W.presentationCues,B={}, {near,report}=suite('committed presentation cues');
let installed=false;
installPresentation({ink(name){assert.equal(name,'portagents_presentation');return I;},
  load(name){assert(installed);return name.split('.').reduce((a,b)=>a[b],original);},
  provide(path,fn,{partial}){
    const key=path.split('.').pop();assert.equal(path,'KIT.world.presentationCues.'+key);assert(partial&&!B[key]);B[key]=fn;
  }});
installed=true;
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const events=[1,1,2,3,5].map((tick,i)=>({version:1,id:'event'+i,tick,kind:'hit',system:'solver',world:'test',branch:'main',
  payload:i===0?W.timedEvents.at(.01,{level:i}):{level:i},subjects:[],causes:[],story:i%2?'scene/left':null,stage:i===3?'first':null}));
const recording={format:W.storyEvents.envelopeFormat,version:1,world:'test',dt:1/30,from:0,to:5,coverage:'complete',dropped:0,events};
const cue={kind:'spark',detail:{alpha:0},bindings:{'/alpha':'/payload/level'}},on={kind:'hit'};
const plan={format:A.planFormat,version:1,id:'animation',rules:{z:{on,cue},a:{on,cue:{...cue,delay:.05}},
  y:{on:{...on,story:'scene/left'},cue},x:{on:{...on,stage:'first'},cue},other:{on:{...on,system:'other'},cue}}};
for(const patch of [{},{coverage:'retained',dropped:2},{events:[]}]){
  const a=A.project({...recording,...patch},plan),b=B.project({...recording,...patch},plan);
  assert.deepEqual(b,a);near(a,b,'project',0);
  assert(Object.isFrozen(b)&&Object.isFrozen(b.cues));assert.equal(B.read(b),b);assert.equal(A.read(a),a);
}
const sheet=A.project(recording,plan);
for(const fn of [m=>m.read({}),m=>m.read({...sheet,cues:[sheet.cues[0],sheet.cues[0]]}),
  m=>m.read({...sheet,cues:[{...sheet.cues[0],beatId:'wrong'}]}),m=>m.project({...recording,dropped:2},plan),
  m=>m.project({...recording,events:[events[2],events[1]]},plan),m=>m.project(recording,{...plan,rules:{bad:{on,
    cue:{kind:'hit',detail:{a:{b:1}},bindings:{'/a':'/payload','/a/b':'/tick'}}}}}),
  m=>m.project(recording,{...plan,rules:{bad:{on,cue:{...cue,bindings:{'/alpha':'/no'}}}}})])
  near(fail(()=>fn(A)),fail(()=>fn(B)),'invalid',0);
report();
