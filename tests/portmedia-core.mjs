import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/core.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report,vec}=suite('mediaGraph');
const lookup=path=>path.split('.').reduce((obj,key)=>obj[key.replaceAll('%2E','.')],original);
const base='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
install({ink:name=>{assert.equal(name,'portmedia_core');return I;},original:lookup,provide(path,fn,flags){
  assert.ok(path.startsWith(base)&&!ports.has(path));
  assert.equal(typeof lookup(path),'function');
  assert.equal(flags.partial,![base+'pcmReader',base+'yinPitchLag'].includes(path));
  ports.set(path,fn);
}});
function compare(name,args,invoke=fn=>fn(...args)){
  const path=base+name;
  tested.add(path);
  let expected;
  try{expected=invoke(lookup(path));}
  catch(e){
    assert.throws(()=>invoke(ports.get(path)),{name:e.name,message:e.message},name);
    return;
  }
  const actual=invoke(ports.get(path));
  near(expected,actual,name,0);
  assert.deepStrictEqual(actual,expected,name);
  return actual;
}
const op=(name,...args)=>compare('operations.'+name.replace('.','%2E')+'.run',args);
const fps={numerator:30000,denominator:1001};
const take=original.KIT.procedural.takeTime.create({fps}).at(1);
const source={sampleRate:960,channels:2,samples:Float64Array.from(vec(256)),extra:true};
const mono={sampleRate:96,channels:1,samples:[-.5,.25,0,1,-1]};
const bands={bass:[0,80],mid:[80,240],high:[240,480],above:[500,900]};
for(const args of [[0],[-.1,{fps}],[.3-.2,{fps:10}],[0,{frame:-0}],[1,{origin:2,fps:29.97}],
    [NaN,{take}],[0,{take:{}}],[0,{fps:null}],[0,{frame:1.1}],[Infinity],[1e9,{fps:1000}]]){
  compare('clock',args);
}
assert.equal(compare('audio',[source]).samples,source.samples);
for(const input of [mono,{},null,{...mono,samples:[2]}, {...mono,sampleRate:900000}, {...mono,channels:65}]){
  compare('audio',[input]);
  op('audio.buffer',input);
}
op('audio.buffer',source);
for(const options of [undefined,{fps,frame:-1},{offset:.015,channel:'mix'},{channel:1,padding:'trim',frame:3},
    {take,offset:{numerator:1,denominator:77}},{origin:.1,time:.012},{channel:'bad'},{offset:NaN},
    {fps:{numerator:1000000000,denominator:100000000},frame:-999999999},{fps:1000,frame:1}]){
  compare('audioWindow',[source,options]);
  compare('analyze',[source,options]);
}
const long={sampleRate:24000,channels:3,samples:new Float32Array(66000).fill(.1)};
long.samples[65535]=-.75;
for(const channel of ['mix','all',0])assert.ok(compare('analyze',[long,{fps:1,channel}]));
assert.ok(compare('fft',[source,{size:512,window:'blackman',channel:'mix',bands}]));
compare('audioWindow',[mono,{padding:'none'}]);
compare('audioWindow',[source,{fps:.001,channel:'all',padding:'trim'}]);
for(const window of ['rect','hann','hamming','blackman']){
  for(const size of [16,64,undefined]){
    assert.ok(compare('fft',[source,{window,size,bands,frame:1}]));
  }
}
for(const options of [{size:24},{bands:{bad:[1,0]}},{window:'none'},{channel:'mix',frame:-2},{size:16,channel:0}]){
  compare('fft',[source,options]);
}
for(const options of [{offset:NaN},{offset:'x'},{first:null},{offset:{numerator:1,denominator:2},take},undefined,{first:-1,count:5,fft:{bands},channel:'mix'},{count:0},{count:14401},{fft:null}]){
  compare('series',[source,options]);
  op('audio.series',{source,options});
}
for(const name of ['window','analyze','fft']){
  for(const options of [{},{time:0},{fps:60},{origin:.5},{frame:2},undefined]){
    op('audio.'+name,{source,options},{time:.08,take});
  }
}
for(const input of [source,mono])for(const step of [1,.5,2,20,undefined]){
  compare('pcmReader',[input,1,5,step],fn=>{
    const reader=fn(input,1,5,step);
    return {keys:Object.keys(reader),cost:reader.cost,reads:[0,1,1.5,3.7,5,100.1].map(pos=>{
      const out=[0,0,42];
      assert.equal(reader.read(pos,out),undefined);
      return out;
    })};
  });
}
const pitch=Array.from({length:160},(_,i)=>Math.sin(i*Math.PI/6));
for(const samples of [pitch,vec(160),new Float64Array(160),pitch.slice(0,60)]){
  for(const ArrayType of [Array,Float32Array,Float64Array]){
    const result=compare('yinPitchLag',[],fn=>{
      const diff=new ArrayType(42);
      return {result:fn(samples,3,70,4,40,.25,diff),diff};
    });
    if(samples===pitch)assert.ok(result.result.confidence>.9);
  }
}
for(const [min,max,width] of [[0,10,8],[5,3,10],[2,5,0]]){
  compare('yinPitchLag',[],fn=>{
    const diff=[];
    return [fn(pitch,0,width,min,max,.3,diff),diff];
  });
}
const strikes={sampleRate:1000,channels:2,samples:new Float32Array(512)};
for(const i of [32,70,200])strikes.samples[2*i+(i===70?1:0)]=1;
for(const options of [{},{size:32,channel:'mix',minGap:0},{hop:8,name:'Tap',channel:1},{size:3},{minGap:12},{name:''}]){
  const result=compare('detectTransients',[strikes,options]);
  if(!Object.keys(options).length)assert.ok(result.events.length);
  op('audio.detectTransients',{source:strikes,options});
}
const timecode={numerator:1,denominator:30};
const pulse={time:.05,channel:'tap',kind:'pulse'};
const tape={initial:{x:0},events:[pulse,{time:.03,channel:'x',value:1},
  {time:.03,channel:'x',value:2},{time:1/30,timecode,channel:'tap',kind:'pulse',value:{y:[1,null]}}]};
const recorded=compare('recording',[tape]);
assert.ok(Object.isFrozen(recorded.events[0])&&Object.isFrozen(recorded.initial));
for(const input of [tape,{events:[{...pulse,channel:'constructor'}]},{events:[{...pulse,kind:'set'}]},{}]){
  compare('recording',[input]);
  op('input.recording',input);
}
compare('recorder',[],fn=>{
  const r=fn({x:1}),one=r.append(pulse);
  assert.throws(()=>r.appendBatch([pulse,{...pulse,time:-1}]),RangeError);
  const rows=r.appendBatch(tape.events);
  return [one,rows,r.snapshot(),Object.isFrozen(r)];
});
const edits=[{op:'move',index:0,timecode},{op:'set',index:1,value:3},{op:'delete',index:2},{op:'add',event:pulse}];
for(const batch of [edits,[],[{op:'delete',index:12}],[{op:'set',index:0,value:1,x:null}]]){
  compare('editRecording',[tape,batch]);
  op('input.editRecording',{source:tape,edits:batch});
}
const times=[{time:.03},{frame:1,fps:30},{take},{time:.07,from:.03},{offset:.03,frame:2}];
compare('inputReplay',[],fn=>{
  const replay=fn(tape);
  return [replay.source,...times.map(t=>replay.sample(t)),Object.isFrozen(replay)];
});
compare('inputReplay',[],fn=>fn(tape).sample({from:1}));
compare('operations.input%2Ereplay.instantiate',[],fn=>{
  const run=fn(),source=structuredClone(tape);
  const sample=options=>run({source,options},{time:0,take});
  const first=sample({});
  source.events.length=0;
  return [first,sample({frame:1,fps:30}),run({source:{events:[]},options:{}},{time:0})];
});
const contexts={game:{move:[{input:'pad:x',scale:-1,deadZone:.1},'pad:y'],jump:['key:a'],
  extra:[{input:'key:a',modifiers:['ctrl']}]}};
for(const state of [{'pad:x':.55,'pad:y':.4,'key:a':true},{'pad:x':2},{'key:a':'ignored'},{}]){
  compare('actions',[state,contexts,'game']);
  op('input.actions',{state,contexts,context:'game'});
}
const cue={id:'hit',name:'Kick',timecode},beat={id:'hat',time:0,name:'Hat'};
const track=compare('makeMusicalEvents',[[cue,beat]]);
assert.ok(Object.isFrozen(track.events));
compare('makeMusicalEvents',[[cue,cue]]);
compare('musicalEventTrack',[track]);
compare('musicalEventTrack',[{...track,events:[{...beat,detected:{}}]}]);
const changes=[{op:'rename',id:'hit',name:'Snare'},{op:'delete',id:'hat'},
  {op:'move',id:'hit',time:.3},{op:'add',id:'rim',timecode,name:'Rim'}];
for(const batch of [changes,[],[{op:'rename',id:'none'}]]){
  const result=compare('editMusicalEvents',[track,batch,{exact:true}]);
  if(batch===changes)assert.equal(result.events,result.value.events);
  op('audio.editEvents',{source:track,edits:batch,options:{}});
}
const stems={bass:source,drum:strikes};
const settings={bass:{offset:-.01,channel:'mix',bands:{low:{hz:[0,100],threshold:.02}},fft:{size:32}},
  drum:{envelope:{measure:'peak',attack:0,release:.01,threshold:.8,resetThreshold:.4}}};
const controls=compare('stemControls',[],fn=>{
  const c=fn(stems,settings,{rate:60});
  return [c.recording,...times.map(t=>c.sample(t)),c.sample({time:.35}),Object.isFrozen(c)];
});
assert.ok(controls[0].events.length);
for(const args of [[{}],[stems,{bass:{envelope:{threshold:-1}}}],[stems,{}, {rate:0}]]){
  compare('stemControls',args,fn=>fn(...args).recording);
}
compare('operations.audio%2EstemControls.instantiate',[],fn=>{
  const run=fn(),stems={bass:structuredClone(source)},settings={};
  const sample=options=>run({stems,settings,options},{time:.05,take});
  const first=sample({}),second=sample({frame:1});
  assert.equal(first.recording,second.recording);
  stems.bass.samples.fill(0);
  const cached=sample({});
  run.clear();
  const reset=sample({});
  assert.notEqual(first.recording,reset.recording);
  return [first,second,cached,reset,sample({rate:15})];
});
const tracks={notes:{source:track,offset:-.01},audio:{source:recorded,channels:['tap']}};
const cues=compare('cueTrackCompiler',[],fn=>{
  const compile=fn(3),rows=compile(tracks);
  assert.throws(()=>compile(tracks),RangeError);
  return rows;
});
assert.equal(cues.length,3);
compare('cueTrackCompiler',[],fn=>fn(10)({notes:{source:track,channels:['tap']}}));
compare('cueTrackCompiler',[],fn=>fn()({audio:{source:recorded}}));
assert.equal(ports.size,31);
assert.deepEqual(tested,new Set(ports.keys()));
report();
