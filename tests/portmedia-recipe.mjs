import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/recipe.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report}=suite('mediaGraph.soundRecipe');
const prefix='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
install({ink:name=>{
  if(name==='portmedia_core')return {};
  assert.equal(name,'portmedia_recipe');
  return I;
},original:path=>assert.fail('Unexpected service '+path),provide(path,fn,{partial}){
  if(!/[sS]oundRecipe/.test(path))return;
  const key=path.slice(prefix.length);
  assert.ok(!partial&&!ports.has(key));
  ports.set(key,fn);
}});
function compare(key,...args){
  const name=key.startsWith('audio.')?'operations.'+key.replace('.','%2E')+'.run':'soundRecipe.'+key;
  const before=name.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original.KIT.procedural.mediaGraph);
  const after=ports.get(name);
  assert.equal(typeof after,'function');
  tested.add(name);
  let expected;
  try{expected=before(...args);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},key);
    return;
  }
  const actual=after(...args);
  near(expected,actual,key+' '+JSON.stringify(args[0]).slice(0,155),0);
  assert.deepStrictEqual(actual,expected,key);
  return actual;
}
const source={format:'ink-studio/sound-recipe',version:1,seed:-2,family:'confirm',render:{sampleRate:8000,duration:.12}};
for(const family of ['confirm','warning','pickup','impact','jump','charge']){
  const recipe={...source,family};
  assert.ok(compare('normalize',{...recipe,render:undefined}));
  assert.ok(compare('render',recipe));
  assert.ok(compare('audio.renderSoundRecipe',{recipe}));
  assert.ok(compare('mutate',recipe,{count:3}));
  assert.ok(compare('audio.mutateSoundRecipe',{recipe,options:{count:2,locks:['pitchContour','attack']}}));
}
const shape={pitchSemitones:2,attack:.8,decay:1.1,noise:.7,sweep:1.1,brightness:1.2};
for(const color of ['white','pink','brown']){
  const synth={pitchSweep:{fromSemitones:-2,toSemitones:5,curve:.5},pitchSteps:[{at:0,semitones:-1},{at:.55,semitones:2}],
    retrigger:{positions:[0,.49],gate:.92},noise:{color},punch:{},filter:{type:color==='white'?'highpass':'lowpass',fromHz:3500,toHz:300}};
  const recipe={...source,family:'warning',shape,synth};
  assert.ok(compare('normalize',recipe));
  const out=compare('render',recipe);
  assert.equal(out.report.attackFrames,out.report.hits[0].attackFrames);
  compare('mutate',recipe,{count:4,seed:47,bounds:{pitchSemitones:[-3,1],duration:[.145,.19]}});
}
for(const interpolation of ['hold','linear','cubic']){
  for(const rateHz of [8000,2300]){
    const recipe={...source,family:'jump',synth:{pulseWidth:.31},retro:{rateHz,bits:5,interpolation,wet:.7}};
    assert.ok(compare('audio.renderSoundRecipe',{recipe}));
  }
}
assert.ok(compare('render',{...source,retro:{bits:2,rateHz:1900,interpolation:'cubic'}}));
for(const patch of [{seed:1.5},{family:'bad'},{shape:{attack:-1}},{version:0},{id:'constructor'},{render:{sampleRate:96001}},
    {synth:{pitchSteps:[]}},{synth:{pitchSteps:[{at:.1,semitones:1}]}},{synth:{retrigger:{positions:[0,.99]}}},
    {synth:{filter:{fromHz:4100,toHz:300}}},{synth:{noise:{color:'red'}}},{synth:{pulseWidth:.99}},
    {synth:{punch:{amount:5}}},{synth:{pitchSweep:{curve:9}}},{retro:{bits:1}},{retro:{wet:2}}]){
  const recipe={...source,...patch};
  compare('normalize',recipe);
  compare('render',recipe);
  compare('audio.renderSoundRecipe',{recipe});
}
for(const options of [{count:0},{locks:['duration','duration']},{locks:['duration'],bounds:{duration:[.4,.7]}},
    {bounds:{attack:[2,1]}},{bounds:{bad:[0,1]}},{format:'bad'},{locks:['attack','duration','pitchContour'],count:2}]){
  compare('mutate',source,options);
  compare('audio.mutateSoundRecipe',{recipe:source,options});
}
assert.ok(compare('mutate',{...source,id:'a'.repeat(48),seed:Number.MAX_SAFE_INTEGER},{count:32}));
for(const family of ['impact','jump','charge']){
  const recipe={...source,family,seed:781,render:{duration:.04,sampleRate:44100},shape:{attack:.4},synth:{noise:{color:'brown'}}};
  assert.ok(compare('render',recipe));
}
assert.equal(ports.size,5);
assert.deepEqual(tested,new Set(ports.keys()));
report();
