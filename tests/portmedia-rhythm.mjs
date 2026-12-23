import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/rhythm.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report}=suite('mediaGraph.rhythm');
const base='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set(),services=new Set();
const pathOf=key=>/^(audio|music)\./.test(key)?'operations.'+key.replace('.','%2E')+
  (['music.clock','music.score'].includes(key)?'.instantiate':'.run'):key;
const names=['padPattern.perform','padPattern.edit','padPattern.capture','padPattern.validate','sampleKit.route',
  'rhythmProjection.project','sliceComposition.compose','timbrePalettes.load','extractGroove','audio.extractGroove',
  ...['routeSampleKit','programPads','editPadPerformance','capturePadPerformance','projectRhythm','composeSlices',
    'timbrePalette','fitGroove','clock','score'].map(k=>'music.'+k)];
const expectedKeys=new Set(names.map(pathOf)),full=new Set(['sampleKit.route',pathOf('music.routeSampleKit')]);
const lookup=path=>path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original);
let active,compilations=0;
function access(path){
  assert.ok(!full.has(active));
  assert.ok(['musicTiming.compile','musicNoteClips.clip','musicProduction.instrumentPresets','musicScore.compile',
    'data.freeze'].some(k=>path==='KIT.procedural.'+k),path);
  services.add(active);
  if(path.endsWith('.compile'))compilations++;
  return lookup(path);
}
install({ink(name){
  assert.ok(['portmedia_core','portmedia_music','portmedia_rhythm'].includes(name),name);
  return I;
},load:access,original:access,provide(path,fn,{partial}){
  const key=path.slice(base.length);
  if(!expectedKeys.has(key))return;
  assert.equal(partial,!full.has(key));
  assert.ok(!ports.has(key));ports.set(key,fn);
}});
function compare(name,...args){
  const path=pathOf(name),before=lookup(base+path),after=ports.get(path);
  active=path;
  let expected;
  try{expected=before(...structuredClone(args));}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},path);
    return;
  }
  const actual=after(...args);
  near(expected,actual,name,0);
  assert.deepStrictEqual(actual,expected,name);
  tested.add(path);
  return actual;
}
const track={time:.15,gate:.08,midi:43,velocity:.6,play:{articulation:'snap'}};
const tracks={bass:[track,{...track,time:0}],snare:[{...track,midi:62}]},routes={snare:{pad:'snare'},bass:{articulation:'kick'}};
compare('sampleKit.route',tracks,routes);
compare('music.routeSampleKit',{tracks,routes});
const pattern={id:'loop',length:2,seed:-17,steps:[
  {id:'high',beat:1,pad:'hat',when:{every:2},gate:.2},
  {id:'kick',beat:0,pad:'drum',roll:{count:4,spacing:.5,velocity:[.2,2],tune:[-50,100]},play:{tune:45}},
  {id:'low',beat:.5,pad:'hat',gate:.25,offset:.007,velocity:.2,when:{chance:.58}},
  {id:'rim',beat:{numerator:1,denominator:3},pad:'rim',when:{fill:true}}
],fills:[{id:'answer',from:1,to:2,steps:[{id:'reply',pad:'drum',beat:1.25,gate:.1}]}]};
const options={cycles:5,fills:[{cycle:1,id:'answer'},{cycle:3,id:'answer'}],render:{sampleRate:12000,map:{tempo:94,swing:.53}}};
const play=compare('padPattern.perform',pattern,options);
assert.equal(play.value.events,play.events);
const programmed=compare('music.programPads',{source:pattern,options});
assert.equal(programmed.value.options,programmed.options);
compare('padPattern.validate',play.value);
const recording={events:[{time:1,kind:'pulse',channel:'key',value:.6},{time:.2,kind:'pulse',channel:'key'},
  {time:.1,kind:'pulse',channel:'key',value:false},{time:.3,channel:'key',value:2},
  {time:1/3,timecode:{numerator:1,denominator:3},kind:'pulse',channel:'key',value:{play:{pan:.1},note:'A4'}}]};
const mapping={key:{pad:'kit',velocity:.3,play:{tune:10}}};
const captured=compare('padPattern.capture',recording,mapping);
compare('music.capturePadPerformance',{source:recording,routes:mapping});
const edits=[{op:'delete',id:captured.events[0].id},{op:'set',id:captured.events[1].id,changes:{time:.01,play:{pan:null,tune:3}}},
  {op:'add',event:{id:'new',time:.01,note:52,play:{tune:5}}},{op:'set',id:'new',changes:{play:null}}];
compare('padPattern.edit',captured,edits);
compare('music.editPadPerformance',{source:captured,edits});
const bindings={pads:{drum:{pad:'bass'},hat:{note:66,play:{pan:.2}}},
  foley:{drum:{track:'moves',take:'x',takes:{x:{asset:'clip'}},gain:.85}},
  notes:{line:{from:'drum',pitches:[{degree:-2},'D4',65]}}};
const projection={cycles:2,fills:[{cycle:1,id:'answer'}],map:{tempo:133},timing:1.33};
compare('rhythmProjection.project',pattern,bindings,projection);
compare('music.projectRhythm',{source:pattern,routes:bindings,options:projection});
const slices={a:{pad:'one',play:{sample:'s1',sends:{bus:.1}}},b:{pad:'two',note:61,play:{sample:'s2'}}};
const patterns={
  main:{op:'phrase',length:1,hits:[{id:'x',slice:'a',beat:0,velocity:.6},{id:'y',slice:'b',beat:.5,gate:.2}]},
  loop:{op:'loop',source:'main',period:.875,phase:-.2,length:2},
  add:{op:'additive',source:'main',counts:[1,0,2]},
  cuts:{op:'cut',source:'main',length:1,slots:[{id:'swap',pick:'y',beat:0},{id:'swap2',pick:0,beat:.5}]},
  line:{op:'voice',source:'cuts',notes:[56,47],slices:{a:'b'},gain:1.6,play:{pan:.2}},
  seq:{op:'sequence',sources:['loop','add','line'],gap:.125},
  mix:{op:'stack',layers:{a:{source:'seq'},b:{source:'line',at:.75}}}
};
const arrangement={id:'song',slices,patterns,output:'mix',tail:.2};
compare('sliceComposition.compose',arrangement);
compare('music.composeSlices',{source:arrangement});
for(const final of [
  {op:'cut',source:'doubled',length:2,slots:[{id:'s',pick:'x',beat:0}]},
  {op:'cut',source:'doubled',length:2,slots:[{id:'s',pick:2,beat:0}]},
  {op:'stack',layers:{z:{source:'main',at:.5},a:{source:'main'},c:{source:'main',at:0}}},
  ...[-.5,-.125,0,.25].map(phase=>({op:'loop',source:'main',period:.75,length:2.25,phase}))
]){
  const source={...arrangement,output:'final',patterns:{...patterns,doubled:{op:'sequence',sources:['main','main']},final}};
  compare('sliceComposition.compose',source);
  compare('music.composeSlices',{source});
}
const points=[{lane:'a',beat:.02,velocity:.4,durationBeats:.23},{lane:'b',beat:1,articulation:'tap',midi:60},
  {lane:'a',time:1.01,duration:.16,velocity:.7},{lane:'a',beat:2.01,velocity:1},{lane:'a',beat:3.9},
  {lane:'b',beat:.124},{lane:'a',beat:-1}];
compare('music.fitGroove',{events:points,options:{length:2,cycles:2}});
const strikes={sampleRate:8000,channels:1,samples:Array.from({length:2000},(_,i)=>i%1000>=21&&i%1000<201?.7*Math.sin(i*.23):0)};
const sources={drum:strikes,keys:{audio:strikes,articulation:'alt'}};
const detect={size:64,hop:8,minStrength:.0001,minGap:.05,sensitivity:.1};
compare('extractGroove',sources,{detect});
compare('audio.extractGroove',{sources,options:{detect}});
for(const name of ['coastal','broken-beat','metal-breath']){
  const options={sampleRate:8000,seed:-42};
  compare('timbrePalettes.load',name,options);
  const result=compare('music.timbrePalette',{name,options});
  assert.equal(result.value.patches,result.patches);
}
for(const name of ['music.clock','music.score']){
  active=pathOf(name);
  const before=lookup(base+active)(),after=ports.get(active)();
  const score={duration:3,voices:[{id:'one'}],harmonies:{c:{root:60,notes:[60]}},changes:[{time:0,harmony:'c'}]};
  const input=name==='music.clock'?{map:{tempo:138},options:{}}:{score,requests:[],options:{}};
  const initial=compilations;
  const take=original.KIT.procedural.takeTime.create({fps:24}).at(5);
  for(const context of [{time:.2},{time:1},{time:.7},{time:.4,take}]){
    const expected=before(input,context),actual=after(input,context);
    near(expected,actual,name,0);
    assert.deepEqual(actual,expected);
  }
  assert.equal(compilations,initial+1);
  if(name==='music.clock')input.map={tempo:105};
  else input.requests=[{time:.2,harmony:'c',quantize:'none'}];
  input.options={time:.55};
  near(before(input,{take}),after(input,{take}),name+' changed inputs',0);
  assert.equal(compilations,initial+2);
  tested.add(active);
}
for(const opts of [{cycles:0},{cycles:3,fills:[{id:'unknown',cycle:0}]},{cycles:2,startBeat:-1},
  {render:{sampleRate:15}},{render:{duration:0}}]){
  compare('padPattern.perform',pattern,opts);
  compare('music.programPads',{source:pattern,options:opts});
}
const single={id:'p',length:1,steps:[{id:'step',beat:0,pad:'tap'}]};
for(const step of [{id:'leading',beat:0,note:'A'},{beat:1},{gate:0},{when:{phase:2}},
  {play:{gate:true}},{play:{layer:'a'}},{roll:{spacing:0}},{roll:{count:4,spacing:.5}},
  {roll:{tune:[900,950]},play:{tune:4100}}]){
  compare('padPattern.perform',{...single,steps:[{...single.steps[0],...step}]});
}
const fresh=compare('padPattern.validate',{events:[{id:'z',note:67,time:0},{id:'b',pad:'two',time:0}]});
assert.ok(original.KIT.procedural.data.isImmutable(fresh.events));
compare('padPattern.edit',fresh,[{op:'delete',id:'z'},{op:'add',event:{id:'z',time:0,pad:'top'}}]);
for(const op of [{op:'add',event:fresh.events[0]},{op:'delete',id:'absent'},{op:'move',id:'b'},
  {op:'set',id:'b',changes:{play:false}},{op:'set',id:'b',changes:{pad:null}}]){
  compare('padPattern.edit',fresh,[op]);
  compare('music.editPadPerformance',{source:fresh,edits:[op]});
}
for(const source of [{events:[{id:'a',pad:'x',time:1,until:.2}]},{events:[fresh.events[0],fresh.events[0]]},
  {events:[{id:'z',pad:'x',time:3,play:{gate:true}}]},{events:[{id:'z',time:3,pad:'x',play:{pan:3}}]}]){
  compare('padPattern.validate',source);
}
for(const routes of [{key:{pad:'bad.id'}},{key:{pad:'a',play:{gate:false}}},null]){
  compare('padPattern.capture',recording,routes);
  compare('music.capturePadPerformance',{source:recording,routes});
}
for(const routes of [{},{missing:{}},{bass:{pad:'bad.id'}},{bass:{articulation:'constructor'}},null]){
  compare('sampleKit.route',tracks,routes);
  compare('music.routeSampleKit',{tracks,routes});
}
compare('sampleKit.route',{x:[{...track,play:{articulation:'bad.id'}}]},{x:{}});
compare('sampleKit.route',{x:[{...track,gate:0}]},{x:{}});
compare('sampleKit.route',{x:[]},{x:{}});
for(const routes of [{},{pads:{bad:{pad:'kit'}}},{foley:{tap:{}}},{notes:{top:{from:'tap',pitches:[]}}}]){
  compare('rhythmProjection.project',single,routes);
  compare('music.projectRhythm',{source:single,routes});
}
for(const node of [{op:'loop',source:'bad',length:1},{op:'unknown'},{op:'voice',source:'main',gain:3},
  {op:'cut',source:'main',length:1,slots:[{id:'s',beat:0,pick:'missing'}]},{op:'additive',source:'main',counts:[3]}]){
  const source={...arrangement,output:'bad',patterns:{...patterns,bad:node}};
  compare('sliceComposition.compose',source);
  compare('music.composeSlices',{source});
}
for(const events of [[],[{lane:'x',time:0,beat:0}],[{lane:'x',beat:2,durationBeats:0}],
  [{lane:'x',beat:0,durationBeats:-1}],[{lane:'x',beat:6}],
  [{lane:'x',beat:-.05,velocity:.8},{lane:'x',beat:0,velocity:.7},{lane:'x',beat:.01,velocity:.68}],
  Array.from({length:33},(_,i)=>({lane:'p'+i,beat:0}))])compare('music.fitGroove',{events});
for(const options of [{step:0},{length:.35},{tolerance:3}])compare('music.fitGroove',{events:points,options});
for(const options of [{gate:{hold:2}},{detect:{size:2}},{grid:{step:0}}]){
  compare('extractGroove',sources,options);
  compare('audio.extractGroove',{sources,options});
}
for(const name of ['none','constructor']){
  compare('timbrePalettes.load',name);
  compare('music.timbrePalette',{name});
}
assert.deepEqual(tested,expectedKeys);
assert.deepEqual(services,new Set([...expectedKeys].filter(k=>!full.has(k))));
report();
