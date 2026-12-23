import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/jam.mjs';
import {install} from '../web/portmedia.mjs';
import {jamPaths} from '../web/portmedia-jam.mjs';

const {near,report}=suite('mediaGraph.jam');
const base='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
const lookup=path=>path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original);
let active;
install({ink(name){assert.ok(['portmedia_core','portmedia_jam'].includes(name));return I;},
  original(path){assert.fail('Unexpected service '+path);},
  load(path){
    assert.notEqual(active,'audioRack.state');
    assert.ok(['padPattern.validate','sampleKit.render','gestureBank.audition','mixer.render','mixerMonitor.compare'].includes(path.slice(base.length)),path);
    return lookup(path);
  },
  provide(path,fn,{partial}){
    const name=path.slice(base.length);
    if(!jamPaths.includes(name))return;
    assert.equal(partial,name!=='audioRack.state');
    ports.set(name,fn);
  }
});
function compare(name,...args){
  active=/^(audio|music)\./.test(name)?'operations.'+name.replace('.','%2E')+'.run':name;
  const before=lookup(base+active),after=ports.get(active);
  assert.equal(after.length,before.length,active);
  let expected;
  try{expected=before(...args);}
  catch(e){
    if(!tested.has(active))throw e;
    assert.throws(()=>after(...args),{name:e.name,message:e.message},active);
    return;
  }
  const actual=after(...args);
  near(expected,actual,name,0);
  assert.deepEqual(actual,expected);
  tested.add(active);
  return actual;
}
const main={sampleRate:8000,channels:1,samples:Float64Array.from({length:2400},(_,i)=>.24*Math.sin(i*.27))};
const rack={format:'ink-studio/audio-rack',version:1,id:'test',revision:1,title:'Rack 🎚',inputs:{main:'out'},
  output:'out',strips:{out:{fader:0,pan:0}},macros:{
    volume:{label:'Gain',default:.25,targets:[{path:['strips','out','fader'],range:[.1,1]}]},
    position:{label:'Stereo',default:.5,targets:[{path:['strips','out','pan'],range:[-1,1]}]}
  }};
const lane={unit:'seconds',points:[{at:0,value:.2},{at:{numerator:1,denominator:10},value:.8}]};
const saved=compare('audioRack.state',rack,{macros:{volume:lane}});
assert.ok(saved);
assert.notEqual(saved.macros.volume,lane);
compare('audioRack.state',rack,saved);
compare('audioRack.state',{...rack,assets:{hat:'a.wav'}});
for(const state of [{},saved,{bypass:true},{macros:{volume:0,position:.4}}]){
  assert.ok(compare('audioRack.render',rack,{main},state,{sampleRate:8000}));
  compare('audio.renderRack',{source:rack,sources:{main},state,options:{}});
}
assert.ok(compare('audioRack.audition',rack,{main}));
compare('audio.auditionRack',{source:rack,sources:{main}});
for(const state of [{...saved,revision:2},{macros:{oops:1}},{macros:{position:2}},{macros:{volume:{...lane,points:lane.points.toReversed()}}}])
  compare('audioRack.state',rack,state);
for(const invalid of [null,{}, {...rack,inputs:{}},{...rack,assets:{main:'b'}},{...rack,macros:{x:rack.macros.volume,y:rack.macros.volume}}])
  compare('audioRack.state',invalid);
const kit={id:'drums',pads:{kick:{articulations:{default:[{id:'first',takes:[{asset:'one'}]}]}}}};
const performance={events:[{id:'strike',time:0,pad:'kick',play:{tune:25}}],options:{sampleRate:8000,duration:.3}};
const source={format:'ink-studio/resampling-jam',version:1,id:'jam',kit,performance,racks:{tone:rack},
  branches:[{id:'wet',rack:'tone',speed:1.5,macros:{volume:.8}},{id:'off',from:'wet',bypass:true},
    {id:'clean',from:'off',rack:null,label:'Dry'}]};
const assets={one:main};
assert.ok(compare('resamplingJam.validate',source));
assert.ok(compare('resamplingJam.inspect',source));
const request={sweep:{from:'wet',prefix:'take',axes:[{control:'speed',values:[.5,1,2]},
  {control:'macros.position',values:[0,.4,1]},{control:'macros.volume',values:[0,1]}]}};
assert.equal(compare('resamplingJam.branch',source,request).added.length,18);
compare('music.branchResamplingJam',{source,request});
for(const branch of ['source','wet','clean','off']){
  const options={branch,range:{firstSample:4,endSample:640}};
  const take=compare('resamplingJam.render',source,assets,options);
  assert.ok(take);
  if(branch!=='wet')assert.equal(take.value.samples.buffer,take.dry.samples.buffer);
  compare('music.renderResamplingJam',{source,assets,options});
}
const options={branches:['source','wet','clean','off'],levels:{gapSeconds:.01}};
assert.ok(compare('resamplingJam.audition',source,assets,options));
compare('music.auditionResamplingJam',{source,assets,options});
for(const branches of [[{id:'wet'}],[{id:'a',from:'b'}],[{id:'a',macros:{}}],[{id:'a',speed:.1}],[]])
  compare('resamplingJam.branch',source,{branches});
for(const options of [{branch:'missing'},{range:{firstSample:-1}},{range:null}])compare('resamplingJam.render',source,assets,options);
for(const branches of [[],['none'],['wet','wet']])compare('resamplingJam.audition',source,assets,{branches});
assert.deepEqual(tested,new Set(jamPaths));
report();
