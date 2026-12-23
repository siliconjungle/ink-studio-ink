import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/editorial.mjs';
import {install} from '../web/portmedia.mjs';
import {editorialPaths} from '../web/portmedia-editorial.mjs';

const {near,report}=suite('mediaGraph.editorial');
const prefix='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
const graph=original.KIT.procedural.mediaGraph;
install({ink(name){assert.ok(['portmedia_core','portmedia_editorial'].includes(name));return I;},
  load(path){
    assert.ok(['audioEditorial.inspect','audioEditorial.prepare'].includes(path.slice(prefix.length)));
    return path.split('.').reduce((o,k)=>o[k],original);
  },
  original:path=>assert.fail(path),
  provide(path,fn,{partial}){
    const key=path.slice(prefix.length);
    if(!editorialPaths.includes(key))return;
    assert.equal(partial,true);
    ports.set(key,fn);
  }});
function compare(name,...args){
  const key=name.startsWith('audio.')?'operations.'+name.replace('.','%2E')+'.run':'audioEditorial.'+name;
  const before=key.split('.').reduce((o,k)=>o[k.replace('%2E','.')],graph),after=ports.get(key);
  const copy=structuredClone(args);
  let expected;
  try{expected=before(...copy);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},name);
    return;
  }
  const value=after(...args);
  near(expected,value,key,0);
  assert.deepEqual(value,expected);
  assert.deepEqual(args,copy);
  tested.add(key);
  return value;
}
const pcm=(rate,n)=>({sampleRate:rate,channels:1,samples:Float64Array.from({length:n},(_,i)=>Math.cos(i*.11)*.76)});
const assets={a:pcm(8000,800),b:pcm(12000,1100)};
const clip={id:'line',spot:{shot:'second',sourceFrame:0},take:'a',gain:2,takes:{
  a:{asset:'a',sync:{sample:80}},b:{asset:'b',sync:{sample:100}}},
  comp:[{take:'b',fromOffset:0,toOffset:220,fadeSamples:20,curve:'equal-power'}]};
const source={format:'ink-studio/audio-editorial',version:1,id:'cut',sampleRate:8000,
  picture:{fps:24,shots:[{id:'first',frames:6},{id:'second',frames:4}]},
  clips:[clip,{...clip,id:'next',spot:{frame:1}},{...clip,track:'other',id:'bed',spot:{frame:2}}]};
const options={stems:true};
const rendered=compare('render',source,assets,options);
assert.ok(rendered.report.headroom<1);
compare('audio.renderEditorial',{source,assets,options});
const edits=[{op:'nudge',clip:'line',offsetSamples:21},{op:'take',clip:'line',take:'b'},{op:'comp',clip:'line',ranges:[]},
  {op:'trim',clip:'line',fromSample:2,toSample:880},{op:'handles',clip:'line',handles:{fromSample:1,toSample:980}},
  {op:'slip-head',clip:'line',slip:null},{op:'stretch-tail',clip:'line',tail:null},{op:'transpose',clip:'line',semitones:0},
  {op:'fades',clip:'line',fades:{inSamples:8}},{op:'put-take',clip:'line',take:'c',source:clip.takes.a},
  {op:'remove-clip',clip:'bed'},{op:'add-clip',clip:{...clip,id:'new'}},{op:'spot',clip:'new',spot:{samples:15}}];
assert.ok(compare('revise',source,assets,edits));
compare('audio.reviseEditorial',{source,assets,edits});
for(const shots of [[{id:'second',frames:2}],[{id:'first',frames:4}],[{id:'first',frames:1},{id:'second',frames:10}]]){
  const revision={picture:{fps:24,shots}};
  const updated=compare('reconform',source,assets,revision);
  assert.ok(updated);
  compare('audio.reconformEditorial',{source,assets,revision});
  compare('render',updated.session,assets,{allowUnresolved:true,stems:true});
  compare('render',updated.session,assets);
}
for(const edit of [null,{op:'new'},{op:'trim'},{op:'handles',take:'z'},{op:'transpose',semitones:80},{op:'remove-clip',other:true}])
  compare('revise',source,assets,[{clip:'line',...edit}]);
compare('render',source,assets,{unknown:1});
compare('reconform',source,assets,{});
assert.deepEqual(tested,new Set(editorialPaths));
report();
