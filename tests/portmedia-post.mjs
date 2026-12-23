import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/post.mjs';
import {install} from '../web/portmedia.mjs';
import {postPaths} from '../web/portmedia-post.mjs';

const {near,report,vec}=suite('mediaGraph.post');
const base='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
const lookup=path=>path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original);
let active;
install({ink(name){assert.ok(['portmedia_core','portmedia_post'].includes(name));return I;},
  original(path){assert.fail(path);},
  load(path){
    assert.ok(!postPaths.slice(0,2).includes(active));
    assert.ok(!postPaths.includes(path.slice(base.length)),path);
    return lookup(path);
  },
  provide(path,run,{partial}){
    const key=path.slice(base.length);
    if(!postPaths.includes(key))return;
    assert.equal(partial,!postPaths.slice(0,2).includes(key));
    ports.set(key,run);
  }});
function compare(name,...args){
  active=name.includes('.')?name:'postProduction.'+name;
  const before=lookup(base+active),after=ports.get(active);
  let expected;
  try{expected=before(...args);}
  catch(e){
    if(!tested.has(active))throw e;
    assert.throws(()=>after(...args),{name:e.name,message:e.message},name);
    return;
  }
  const actual=after(...args);
  near(expected,actual,name,0);
  assert.deepEqual(actual,expected);
  tested.add(active);
  return actual;
}
const mono={sampleRate:8000,channels:1,samples:vec(6400,.4)};
const stereo={sampleRate:16000,channels:2,samples:Float64Array.from(vec(39000,.2))};
compare('verify',stereo,{direct:stereo,extra:stereo});
compare('verify',mono,{direct:mono});
compare('verify',mono,{other:stereo});
compare('verify',mono,{});
for(const [donor,reference,size] of [[mono,stereo,400],[stereo,mono,18200]]){
  const options={donor:{fromSample:10,toSample:size},reference:{fromSample:7,toSample:317},frames:18720};
  compare('matchRoom',donor,reference,options);
  compare('matchRoom',donor,reference,{...options,seed:4294967295,crossfadeSamples:32,maxBandDb:2,maxLevelDb:1});
  compare('matchRoom',donor,reference,{...options,frames:0});
  compare('matchRoom',donor,reference,{...options,donor:{fromSample:0,toSample:1}});
}
const picture={fps:{numerator:24000,denominator:1001},startFrame:13,shots:[{id:'a',frames:4},{id:'b',frames:3}]};
const take={asset:'mono',sync:{sample:30},toSample:110};
const clip={id:'one',spot:{shot:'b',sourceFrame:0},take:'line',takes:{line:take}};
const session={format:'ink-studio/audio-editorial',version:1,id:'edit',sampleRate:8000,picture,clips:[clip]};
const assets={mono,stereo};
for(const shots of [[{id:'a',frames:4}],[{id:'c',frames:2},{id:'b',frames:3}],[{id:'b',frames:2}]]){
  compare('reviewPicture',session,assets,{picture:{...picture,shots}});
}
const recordings=[{id:'mic',asset:'stereo',scene:'A',take:'01',channels:[1],anchors:{pop:200},kind:'boom',timeReference:'4000'},
  {id:'micB',asset:'mono',scene:'A',take:'01',anchors:{pop:1},kind:'lav'}];
for(const settings of [{anchor:'pop',prefer:'mic'},{recorderSample:'2200',handles:14},{anchor:'none'}])
  compare('relink',session,assets,{recordings,links:[{clip:'one',scene:'A',take:'01',...settings}]});
compare('relink',session,assets,{recordings,links:[{}]});
const pair={close:take,distant:take};
const source={kit:{id:'kit',materials:{stone:{tap:{x:pair,y:pair,z:pair}}}},picture,sampleRate:8000,
  world:{events:[{id:'one',tick:1,kind:'hit',strength:.3},{id:'zero',tick:0,kind:'hit'},{id:'end',tick:40,kind:'hit'}],
    aliases:{alias:'one'},simulationRate:24},bindings:[{id:'step',on:{kind:'hit'},material:'stone',action:'tap',gain:.7}]};
for(const seed of [0,17,4294967295]){
  compare('foley.plan',{...source,seed},assets);
  compare('operations.audio%2EspotFoley.run',{source:{...source,seed,perspective:'distant'},assets});
}
compare('foley.plan',{...source,bindings:[]},assets);
compare('operations.audio%2EspotFoley.run',{source,assets:{}});
assert.deepEqual(tested,new Set(postPaths));
report();
