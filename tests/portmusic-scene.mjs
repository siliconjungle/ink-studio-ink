import assert from 'node:assert/strict';
import studio from 'ink-studio';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/scene.mjs';
import {installScene} from '../web/portmusic-scene.mjs';
const {near,report}=suite('scene tracks, timeline and captures');
let create,delegated=0;
installScene(I,(path,fn,options)=>{
  assert.ok(options.partial);assert.equal(path,'studio.createSceneAudio');create=fn;
},path=>path==='studio.load'?()=>original:studio.encodeWav,path=>{
  assert.equal(path,'studio.createSceneAudio');delegated++;return studio.createSceneAudio;
});
const {takeTime:T}=original.KIT.procedural;
const definition={format:'ink-studio/scene-audio',version:1,sampleRate:8000,gain:2,
  tracks:[{asset:'lead',time:.002,offset:.001,loop:true,rate:.73,gain:.9},
    {asset:'pad',duration:.11,rate:1.2},{asset:'pad',time:.02},{asset:'unused',time:1}]};
const audio=(channels,sampleRate,n)=>({channels,sampleRate,samples:Float32Array.from({length:n*channels},(_,i)=>Math.sin(i*.17)*.7)});
const assets={lead:audio(1,11025,111),pad:audio(2,8000,320),hit:audio(2,12000,49)};
const timeline={audioSchedule(clock){
  assert.ok(clock);
  return [{cue:'hit',firstSample:26,endSample:100,rate:1.1},{cue:'hit',firstSample:720},{cue:'missing',firstSample:2400}];
}};
const sequence={startPoint:T.read(.001),endPoint:T.read(.132)};
function compare(spec,run){
  function attempt(f){
    const calls=[];
    try{
      const stage=f(spec,{kit:original,resolveAsset:k=>{calls.push(k);return assets[k];},worldSoundPacks:['test']});
      assert.ok(Object.isFrozen(stage));
      return {calls,value:run(stage)};
    }catch(e){return {calls,error:[e.name,e.message]};}
  }
  const a=attempt(studio.createSceneAudio),b=attempt(create);
  near(a,b,'scene',0);assert.deepEqual(b,a);return b.value;
}
for(const patch of [{sampleRate:2},{gain:20},{tracks:[{asset:''}]},{tracks:[{asset:'a',duration:0}]},
  {tracks:[{asset:'missing'}]}])compare({...definition,...patch},s=>s.render(sequence));
compare(definition,s=>s.asset('lead'));
compare(definition,s=>s.asset('none'));
compare(definition,s=>s.prepareDelivery(sequence));
compare(definition,s=>s.capture(sequence,{source:{kind:'stem',name:'bad'}}));
for(const name of ['mix','music','tracks','timeline','spatial']){
  const result=compare(definition,s=>s.capture(sequence,{timeline,source:{kind:'stem',name}}));
  assert.ok(result.value.samples.length>2048);
}
for(const tracks of [[],definition.tracks,[{asset:'lead',loop:true,duration:.003}]]){
  const result=compare({...definition,tracks},s=>s.render(sequence,{timeline}));
  assert.ok(result.waves.mix.length>2048);
}
assert.equal(delegated,0);
compare({...definition,spatial:{}},s=>s.sampleRate);
assert.equal(delegated,1);
report();
