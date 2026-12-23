import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/samples.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report,vec}=suite('mediaGraph.samples');
const prefix='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set(),dependent=new Set();
const pathOf=key=>key.startsWith('audio.')?'operations.'+key.replace('.','%2E')+'.run':key;
const independent=new Set(['sampleEdit.render','sampleEdit.audition','audio.renderSampleEdit','audio.auditionSampleEdit'].map(pathOf));
const {mediaGraph:ref,data}=original.KIT.procedural;
let active;
install({ink(name){
  assert.ok(['portmedia_samples','portmedia_core','portmedia_music','portmedia_recipe'].includes(name),name);
  return I;
},original(path){
  assert.ok(active&&!independent.has(active),'Unexpected dependency '+active);
  assert.equal(path,'KIT.procedural.data.freeze');
  dependent.add(active);
  return data.freeze;
},provide(path,fn,{partial}){
  if(!/sampleEdit\.|sampleCatalog\.|audioPrint\.|%2E(print|captureSample|searchSamples|proposeSampleSlices|editSample|renderSampleEdit|auditionSampleEdit)\./.test(path))return;
  const key=path.slice(prefix.length);
  assert.ok(path.startsWith(prefix)&&!ports.has(key));
  assert.equal(partial,!independent.has(key),key);
  ports.set(key,fn);
}});
function compare(name,...args){
  const key=pathOf(name);
  const before=key.split('.').reduce((obj,k)=>obj[k.replace('%2E','.')],ref);
  const after=ports.get(key);
  active=key;
  const copy=structuredClone(args);
  let expected;
  try{expected=before(...copy);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},key);
    return;
  }
  const actual=after(...args);
  if(name==='sampleCatalog.create')return [expected,actual];
  near(expected,actual,key,0);
  assert.deepStrictEqual(actual,expected,key);
  assert.equal(data.isImmutable(actual),data.isImmutable(expected));
  tested.add(key);
  return actual;
}
const mono={sampleRate:8000,channels:1,samples:Float32Array.from({length:1024},(_,i)=>i%275===156?1:0)};
const stereo={sampleRate:16000,channels:2,samples:Float64Array.from(vec(1024))};
const detect={size:64,hop:8,minStrength:.0001,minGap:.01,sensitivity:.1};
const transient=compare('sampleEdit.create',mono,{detect});
assert.ok(transient.markers.length>1);
compare('audio.proposeSampleSlices',{source:mono,options:{source:{id:'mic'},detect}});
const initial=compare('sampleEdit.create',stereo,{source:{id:'original',asset:'a'.repeat(64)}});
const edits=[
  {op:'add',id:'snare',at:35,label:'accent'},{op:'add',id:'kick',at:270},{op:'move',id:'snare',at:30},
  {op:'splitHit',id:'snare'},{op:'add',id:'cut',at:492},{op:'delete',id:'cut'},
  {op:'assemble',clips:[{id:'a',slice:'leading'},{id:'b',slice:'snare-body',reverse:true},
    {id:'c',slice:'kick'},{id:'d',from:12,to:480}]},
  {op:'trim',id:'b',head:2,tail:7},{op:'slip',id:'c',frames:-10},{op:'reverse',id:'d'},
  {op:'crossfade',left:'c',right:'d',frames:40,curve:'linear'},
  {op:'crossfade',left:'a',right:'b',frames:20,curve:'equal-power'},
  {op:'crossfade',left:'b',right:'c',frames:10},
  {op:'crossfade',left:'b',right:'c',frames:0}
];
const project=compare('sampleEdit.edit',initial,edits);
assert.ok(data.isImmutable(project.clips[0]));
assert.deepEqual(compare('audio.editSample',{source:initial,edits}).value,project);
compare('sampleEdit.validate',{...project,markers:[...project.markers].reverse()});
for(const options of [{},{slice:'leading'},{slice:'snare-body'},{firstSample:14,endSample:78},{slice:'kick',endSample:11}]){
  compare('sampleEdit.render',stereo,project,options);
  compare('audio.renderSampleEdit',{source:stereo,edit:project,options});
}
for(const options of [{marker:'snare'},{marker:'kick',before:10,after:17},{left:'a',right:'b'},
  {left:'b',right:'c',before:12,after:23},{left:'c',right:'d',before:0,after:4}]){
  compare('sampleEdit.audition',stereo,project,options);
  compare('audio.auditionSampleEdit',{source:stereo,edit:project,options});
}
// Vary clip direction, overlap length, source rate and interleaving.
for(const channels of [1,2,3,8]){
  const source={sampleRate:44100,channels,samples:vec(120*channels)};
  for(const reverse of [false,true]){
    const edit={...initial,source:{id:'layer',sampleRate:44100,channels,frames:120},
      clips:[{id:'a',from:0,to:80,reverse},{id:'b',from:10,to:120,reverse:!reverse},{id:'c',from:20,to:60,reverse}],
      joins:[{left:'a',right:'b',frames:70,curve:'equal-power'},{left:'b',right:'c',frames:40}]};
    compare('sampleEdit.render',source,edit,{firstSample:8,endSample:112});
    compare('sampleEdit.audition',source,edit,{left:'b',right:'c',before:8,after:11});
  }
}
const saturated={...stereo,samples:new Array(1024).fill(1)};
assert.ok(compare('sampleEdit.render',saturated,project).report.gain<1);
compare('sampleEdit.audition',saturated,project,{left:'a',right:'b'});
const sample={id:'kick',label:'Kíck',material:'Metal',articulation:'Loud',tags:['Bass','Punch','Bass'],
  pitch:'C4',license:{id:'CC0',credit:'Musician'}};
const source={kind:'mic',name:'Session',reference:'Set A',firstSample:67};
const settings={sample,source,firstSample:12,endSample:47};
const captured=compare('sampleCatalog.capture',stereo,settings);
assert.ok(data.isImmutable(captured.entry.source));
compare('audio.captureSample',{source:stereo,settings});
compare('sampleCatalog.describe',captured.value,sample,captured.entry.source);
compare('sampleCatalog.entry',captured.entry);
const sources={wet:{...stereo,channels:1},dry:stereo};
const print={sample,markers:[{id:'hit',at:105},{id:'start',at:17}],range:{firstSample:12,endSample:510},
  traces:{dry:{target:{output:'bus'},chain:[{node:'level',gain:1}]},wet:{target:{node:'mic'}}},projectHash:'c'.repeat(64)};
const result=compare('audioPrint.prepare',sources,print);
compare('audio.print',{sources,settings:print},{time:1.5,seed:-27});
const dry=result.entries.dry;
compare('audioPrint.metadata',dry.print,dry);
compare('audioPrint.edit',dry);
compare('sampleCatalog.entry',dry);
const entries=[captured.entry,...['kick drum','Kick','Bell Kick','Hi Hat','Bass','Hi Hat','Snare'].map((label,i)=>({
  ...captured.entry,id:'s'+i,label,pitch:59+i/2,material:i%2?'Brass':'ＭＥＴＡＬ'}))];
const [old,catalog]=compare('sampleCatalog.create',entries);
assert.ok(Object.isFrozen(catalog));
assert.equal(catalog.get('missing'),null);
assert.deepEqual(old.get('kick'),catalog.get('kick'));
for(const options of [{},{query:'kick'},{query:'kick kick'},{query:'ki ba'},{query:'Hi  Hat',limit:1,offset:1},
  {material:'metal',license:'cc0',articulation:' LOUD ',sourceName:'session'},{pitch:'C4',cents:50},
  {sourceKind:'file'},{minDuration:1},{query:'set A',offset:Number.MAX_SAFE_INTEGER},{query:'kick',limit:1}]){
  const found=catalog.search(options);
  assert.deepEqual(found,old.search(options));
  assert.ok(data.isImmutable(found.items));
  for(const item of found.items)assert.equal(catalog.get(item.id),item);
  const graph=compare('audio.searchSamples',{entries,options});
  assert.equal(graph.items,graph.value.items);
}
tested.add('sampleCatalog.create');
const recipe={format:'ink-studio/sound-recipe',version:1,seed:-2,family:'confirm',render:{sampleRate:8000,duration:.12}};
compare('sampleCatalog.capture',mono,{sample,source:{...source,kind:'instrument',recipe}});
compare('sampleCatalog.capture',mono,{sample,source:{...source,recipe:{...recipe,shape:{attack:.1}}}});
compare('sampleCatalog.capture',mono,{sample,source:{...source,recipe:{}}});
compare('audioPrint.prepare',{dry:mono},{sample});
compare('audioPrint.prepare',{dry:mono},{sample,markers:[{id:'snap',at:0}]});
compare('audioPrint.metadata',{...dry.print,chain:[{constructor:3}]},dry);
compare('audioPrint.metadata',{...dry.print,chain:[{gain:Infinity}]},dry);
compare('audioPrint.metadata',{...dry.print,take:'hybrid'},dry);
compare('audioPrint.edit',{...dry,print:{markers:[null]}});
compare('sampleEdit.edit',project);
const replaced=compare('sampleEdit.edit',project,[{op:'crossfade',left:'a',right:'b',frames:6}]);
compare('sampleEdit.render',stereo,replaced);
const fromZero=compare('sampleEdit.edit',initial,[{op:'add',id:'cut',at:0},{op:'splitHit',id:'cut',body:5,tail:9}]);
compare('sampleEdit.render',stereo,fromZero,{slice:'cut'});
compare('sampleEdit.audition',stereo,fromZero,{marker:'cut',after:0,before:1});
for(const op of [null,{op:'unknown'},{op:'add',id:'leading',at:10},{op:'add',id:'kick',at:3},{op:'add',id:'kick',at:-3},
  {op:'add',id:'another',at:30},{op:'add',id:'m',at:-1},{op:'delete',id:'missing'},
  {op:'move',id:'snare',at:270},{op:'move',id:'missing',at:1},{op:'move',id:'kick',at:512},
  {op:'splitHit',id:'kick',body:274,tail:274},{op:'splitHit',id:'kick',bodyId:'snare'},
  {op:'splitHit',id:'kick',body:-1},{op:'splitHit',id:'kick',tailId:'leading'},
  {op:'assemble',clips:[]},{op:'assemble',clips:[{id:'a',slice:'missing'}]},
  {op:'assemble',clips:[{id:'a',slice:'kick'},{id:'a',slice:'leading'}]},
  {op:'assemble',clips:[{id:'a',from:24,to:24}]},{op:'assemble',clips:[null]},
  {op:'trim',id:'b',head:300},{op:'trim',id:'b',head:null},{op:'trim',id:'a',head:12},
  {op:'reverse',id:'miss'},{op:'reverse',id:'a',at:2},{op:'slip',id:'a',frames:-1},
  {op:'slip',id:'a'},{op:'crossfade',left:'a',right:'c',frames:1},
  {op:'crossfade',left:'a',right:'b',frames:35},{op:'crossfade',left:'b',right:'c',frames:4,curve:'bad'}]){
  compare('sampleEdit.edit',project,[op]);
  compare('audio.editSample',{source:project,edits:[op]});
}
for(const invalid of [null,{}, {...initial,source:{...initial.source,frames:0}},
  {...initial,markers:[{id:'hit',at:3,label:''}]},{...initial,clips:[]},
  {...project,joins:[project.joins[0],project.joins[0]]},{...project,joins:[{left:'c',right:'b',frames:3}]},
  {...project,source:{...project.source,frames:32000000,channels:1},clips:[{id:'a',from:0,to:32000000},{id:'b',from:0,to:1}],joins:[]}]){
  compare('sampleEdit.validate',invalid);
}
for(const options of [{detect:1},{detect:{channel:5}},{source:{id:'9'}},{source:{asset:'a'}}]){
  compare('sampleEdit.create',mono,options);
  compare('audio.proposeSampleSlices',{source:mono,options});
}
for(const options of [{slice:'nope'},{firstSample:1,endSample:1},{endSample:-1},{endSample:null},{firstSample:1.2},{extra:1}]){
  compare('sampleEdit.render',stereo,project,options);
  compare('audio.renderSampleEdit',{source:stereo,edit:project,options});
}
compare('sampleEdit.render',mono,project);
for(const options of [{},{marker:'miss'},{marker:'kick',before:0,after:0},{marker:'kick',before:-1},{left:'d',right:'a'}]){
  compare('sampleEdit.audition',stereo,project,options);
  compare('audio.auditionSampleEdit',{source:stereo,edit:project,options});
}
for(const opts of [{query:2},{cents:1201},{unknown:1},{pitch:'Z'},{limit:0},{offset:-1},{maxDuration:NaN}]){
  compare('audio.searchSamples',{entries,options:opts});
}
for(const opts of [null,{...settings,firstSample:48},{...settings,source:{...source,sampleRate:1}},
  {...settings,sample:{...sample,pitch:-1}},{...settings,sample:{...sample,license:{}}}]){
  compare('sampleCatalog.capture',stereo,opts);
  compare('audio.captureSample',{source:stereo,settings:opts});
}
compare('sampleCatalog.describe',mono,{extra:true},source);
compare('sampleCatalog.entry',{...captured.entry,duration:5});
compare('sampleCatalog.create',[entries[0],entries[0]]);
for(const opts of [{},{sample},{...print,range:{firstSample:-1,endSample:30}},
  {...print,markers:[{at:6,id:'early'}]},{...print,projectHash:'bad'},{...print,traces:{wet:{unrecognized:0}}}]){
  compare('audioPrint.prepare',sources,opts);
  compare('audio.print',{sources,settings:opts},{seed:0,time:0});
}
assert.equal(ports.size,19);
assert.deepEqual(tested,new Set(ports.keys()));
assert.deepEqual(dependent,new Set([...tested].filter(k=>!independent.has(k))));
report();
