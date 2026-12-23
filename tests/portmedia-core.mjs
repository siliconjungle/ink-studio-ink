import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/core.mjs';
import {builderPaths} from '../web/portmedia-builder.mjs';
import {workshopPaths} from '../web/portmedia-workshop.mjs';
import {productionPaths} from '../web/portmedia-production.mjs';
import {ballotPaths} from '../web/portmedia-ballot.mjs';
import {postPaths} from '../web/portmedia-post.mjs';
import {auditionPaths} from '../web/portmedia-audition.mjs';
import {editorialPaths} from '../web/portmedia-editorial.mjs';
import {mixPaths} from '../web/portmedia-mix.mjs';
import {jamPaths} from '../web/portmedia-jam.mjs';
import {evaluationPaths} from '../web/portmedia-evaluation.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report,vec}=suite('mediaGraph');
const lookup=path=>path.split('.').reduce((obj,key)=>obj[key.replaceAll('%2E','.')],original);
const base='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
const partial=new Set(['instrumentFit.fit','operations.audio%2EfitInstrument.run','timbreEvolution.plan','operations.music%2EplanTimbreEvolution.run','timbreComposition.project','timbreComposition.plan','timbreComposition.audition','clock','audioWindow','analyze','fft','series','inputReplay','stemControls','editMusicalEvents',
  'operations.audio%2EstemControls.instantiate','operations.input%2Ereplay.instantiate',
  ...['window','analyze','fft','series','editEvents'].map(key=>'operations.audio%2E'+key+'.run')]);
const samplePaths=/sampleEdit\.|sampleCatalog\.|audioPrint\.|%2E(print|captureSample|searchSamples|proposeSampleSlices|editSample|renderSampleEdit|auditionSampleEdit)\./;
for(const name of ['sampleEdit.validate','sampleEdit.create','sampleEdit.edit','sampleCatalog.entry','sampleCatalog.describe',
  'sampleCatalog.capture','sampleCatalog.create','audioPrint.metadata','audioPrint.edit','audioPrint.prepare',
  ...['captureSample','searchSamples','print','proposeSampleSlices','editSample'].map(key=>'operations.audio%2E'+key+'.run')])
  partial.add(name);
const rhythmPaths=new Set(['padPattern.perform','padPattern.capture','padPattern.edit','padPattern.validate','rhythmProjection.project',
  'sliceComposition.compose','timbrePalettes.load','extractGroove','operations.audio%2EextractGroove.run',
  'operations.music%2Eclock.instantiate','operations.music%2Escore.instantiate',
  ...['programPads','capturePadPerformance','editPadPerformance','projectRhythm','composeSlices','timbrePalette','fitGroove']
    .map(k=>'operations.music%2E'+k+'.run')]);
for(const path of [...builderPaths,...workshopPaths,...productionPaths,...editorialPaths,...auditionPaths,...postPaths.slice(2)])partial.add(path);
for(const path of mixPaths)if(path!=='atmosphere.reference')partial.add(path);
for(const path of jamPaths)if(path!=='audioRack.state')partial.add(path);
for(const path of rhythmPaths)partial.add(path);
rhythmPaths.add('sampleKit.route');
rhythmPaths.add('operations.music%2ErouteSampleKit.run');
for(const path of evaluationPaths)if(!/recordListeningRound|recordPerformanceBallot|atmosphereReference|extractTimbreGesture|measureTimbreEvolution|matchTimbreGesture/.test(path))partial.add(path);
const externalSuites=new Set(['instrumentFit.fit','operations.audio%2EfitInstrument.run',...workshopPaths,...ballotPaths,...postPaths,...auditionPaths,...editorialPaths,...mixPaths,
  ...jamPaths,...evaluationPaths,...rhythmPaths,'timbreEvolution.analyze','timbreEvolution.plan']);
const services=new Set();
let active='';
function guarded(path){
  assert.ok(partial.has(active),'unexpected Studio dependency '+active+' -> '+path);
  assert.equal(path,active.includes('editEvents')||active==='editMusicalEvents'?
    'KIT.procedural.data.freeze':'KIT.procedural.takeTime.requireFrame');
  services.add(path);
  return lookup(path);
}
install({ink:name=>{assert.equal(name,'portmedia_core');return I;},original:guarded,provide(path,fn,flags){
  assert.ok(path.startsWith(base)&&!ports.has(path));
  assert.equal(typeof lookup(path),'function');
  assert.equal(flags.partial,partial.has(path.slice(base.length)),path);
  if(!externalSuites.has(path.slice(base.length))&&!path.startsWith(base+'timbreComposition.')&&
    !/instrumentSession\.|InstrumentSession|prepareImpulseResponse/.test(path)&&!samplePaths.test(path)&&!path.startsWith(base+'operations.music%2E')&&!/[sS]oundRecipe|gestureBank\.|[Gg]esture|sampleInstrument\.analyze|analyzeInstrumentSamples|harmonicPercussive|separateHarmonic|separateEditorial|warp|shapeInstrumentSample|sampleInstrument\.audition|auditionInstrumentRange/.test(path))ports.set(path,fn);
}});
function compare(name,args,invoke=fn=>fn(...args)){
  active=name;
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
for(const samples of [[],[NaN],[Infinity],[-1.00001],['0'],new Array(1),new DataView(new ArrayBuffer(2)),
    new BigInt64Array(1),new Int16Array([-1,0,1]),new Float32Array([1,-1])]){
  const input={...mono,samples};
  compare('audio',[input]);
  op('audio.buffer',input);
}
compare('audio',[{...mono,channels:2}]);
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
const fractional=n=>({numerator:n,denominator:'100000000000000000000'});
const exactRows=['100000000000000000001','100000000000000000000'].map((n,i)=>({
  time:1,timecode:fractional(n),channel:'button',value:i}));
assert.equal(compare('recording',[{events:exactRows}]).events[0].value,1);
for(const point of [{numerator:0,denominator:0},{numerator:'03',denominator:'4'},Number.MIN_VALUE,1e-8]){
  compare('makeMusicalEvents',[[{id:'cue',name:'Exact',...(typeof point==='number'?{time:point}:{timecode:point})}]]);
}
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
for(const input of [{}, {game:{move:['bad']}}, {game:{move:['key:a','key:a']}},
    {game:{move:[{input:'pad:x',deadZone:1}]}},{game:{move:[{input:'pad:x',modifiers:['ctrl','ctrl']}]}},
    {game:{move:[{input:'pad:x',modifiers:['x','y']},{input:'pad:x',modifiers:['y','x']}]}},
    {other:{move:[]}}]){
  compare('actions',[{},input,'game']);
  op('input.actions',{state:{},contexts:input,context:'game'});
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
  if(batch===changes){
    assert.equal(result.events,result.value.events);
    assert.ok(original.KIT.procedural.data.isImmutable(result.timeline));
  }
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
assert.deepEqual(services,new Set(['KIT.procedural.takeTime.requireFrame','KIT.procedural.data.freeze']));
const mix={sampleRate:8000,channels:2,samples:Float32Array.from(vec(180))};
const solo={sampleRate:8000,channels:1,samples:vec(90)};
const silence={...solo,samples:new Float64Array(8)};
const opposite={...mix,samples:[.9,-.9,-1,1,1,-1,-1,1]};
const print=value=>({value});
for(const input of [mix,solo,silence,opposite,{...mix,samples:[]},mono]){
  compare('mixerMonitor.peaks',[input]);
  compare('mixerMonitor.meter',[input]);
  op('audio.meterMix',{source:input,options:{firstSample:1,endSample:3}});
  for(const mode of ['mono','stereo','small-speaker'])compare('mixerMonitor.preview',[input,{mode}]);
}
for(const samples of [[1.1,-1.2,2,1],[NaN],[Infinity],[-4e38],[null],['1'],new Int16Array([3,10,-20])]){
  compare('mixerMonitor.peaks',[{...solo,samples}]);
}
assert.ok(compare('mixerMonitor.peaks',[{...solo,channels:3,samples:vec(48,2)}]));
for(const options of [{mode:'small-speaker',lowHz:150,highHz:2200},{mode:'mono'},{mode:'stereo'}, {mode:'bad'}, {lowHz:300}]){
  compare('mixerMonitor.preview',[mix,options,solo]);
  op('audio.monitorMix',{source:mix,options,references:{focus:solo}});
}
op('audio.monitorMix',{source:mix,references:{bad:true}});
compare('mixerMonitor.preview',[mix,{},silence]);
for(const settings of [{firstSample:2,endSample:5},{firstSample:-1},{endSample:91},{other:1}]){
  compare('mixerMonitor.meter',[mix,settings]);
}
const quiet={...solo,samples:[.000001,.000002,-.000003]};
for(const pair of [[print(solo),print(silence)],[print(mix),{value:opposite,report:{headroom:.7}}],
    [print(quiet),print(quiet)],[print(silence),print(silence)],[print(mix),print(solo)]]){
  compare('mixerMonitor.match',[pair]);
  compare('mixerMonitor.compare',pair);
}
compare('mixerMonitor.match',[[]]);
compare('mixerMonitor.match',[[print(mix)],{targetLufs:2}]);
const gated={...solo,samples:Float64Array.from({length:4217},(_,i)=>i<950?0:Math.sin(i*.11)*.3)};
assert.ok(compare('mixerMonitor.meter',[gated]));
const boundary={...solo,samples:new Float32Array(16420)};
boundary.samples.set([1,-1,-1,1,1,-1],16381);
assert.ok(compare('mixerMonitor.meter',[boundary]));
assert.ok(compare('mixerMonitor.peaks',[boundary]));
compare('mixerMonitor.match',[[{value:solo,report:{headroom:0}}]]);
const capture=compare('modulationCapture',[],fn=>{
  const live=fn({origin:1,now:()=>2,initial:{gain:.1}});
  const writes=[live.write([{channel:'level',value:.3}],{numerator:4,denominator:3})];
  for(const bytes of [[144,60,90],[144,60,0],[131,63,99],[161,31,1],[177,4,127],[193],[210,23],
      [239,0,0],[224,127,127],[224,0,64],[255]])writes.push(live.midi(Uint8Array.from(bytes),{at:1.1}));
  for(const phase of ['start','move','end','cancel'])writes.push(live.gesture({phase,x:1,y:-2,pressure:.8}));
  const analyser={context:{sampleRate:8000},fftSize:32,frequencyBinCount:16,
    getFloatTimeDomainData(b){b.fill(.25);b[0]=-.5;},
    getFloatFrequencyData(b){b.fill(-Infinity);b[2]=-12;b[7]=-42;}};
  const sample=live.microphone(analyser,{bands:{low:[24,800],middle:[1000,2000],empty:[3000,5000]}});
  writes.push(sample(1.5));
  analyser.fftSize=64;
  analyser.frequencyBinCount=32;
  writes.push(sample(1.75));
  const handlers=new Map(),captured=new Set();
  const element={
    addEventListener(name,cb){handlers.set(name,cb);},
    removeEventListener(name,cb){assert.equal(handlers.get(name),cb);handlers.delete(name);},
    getBoundingClientRect:()=>({left:5,top:10,width:20,height:10}),
    setPointerCapture:k=>captured.add(k),hasPointerCapture:k=>captured.has(k),releasePointerCapture:k=>captured.delete(k)
  };
  const disconnect=live.attachMIDI(element);
  handlers.get('midimessage')({data:[144,64,12],timeStamp:1570});
  disconnect();
  const detach=live.attachPointer(element);
  const down={pointerId:1,button:0,clientX:15,clientY:5,timeStamp:1500};
  handlers.get('pointerdown')(down);
  handlers.get('pointermove')({...down,pointerId:2});
  handlers.get('pointermove')({...down,clientX:60,clientY:17,timeStamp:1510});
  handlers.get('lostpointercapture')(down);
  handlers.get('pointerdown')(down);
  detach();
  assert.equal(handlers.size+captured.size,0);
  return {writes,recording:live.snapshot(),frozen:Object.isFrozen(live)};
});
assert.ok(capture.recording.events.length>20);
for(const invoke of [f=>f({now:1}),f=>f({origin:1}).write([],0),f=>f({origin:0}).midi([144,12]),
    f=>f({origin:0}).midi([2]),f=>f({origin:0}).write([{bad:true}]),f=>f({origin:0}).gesture({phase:'bad'}),
    f=>f({origin:0}).microphone(null),f=>f({origin:0}).attachPointer({}),f=>f({origin:0}).attachMIDI(null)]){
  compare('modulationCapture',[],invoke);
}
// Time-based methods only consult the private frame registry when a take
// is actually supplied. Exercise every ordinary overload with lookup blocked.
const isolated=new Map();
install({ink:()=>I,original(path){assert.fail('Unexpected service '+path);},
  provide(path,fn){isolated.set(path.slice(base.length),fn);}});
assert.equal(isolated.size,266);
assert.equal(partial.size,179);
const offline=(name,...args)=>isolated.get(name)(...args);
for(const name of ['audioWindow','analyze','fft','series']){
  const options={fps,channel:'mix',offset:.001};
  assert.deepEqual(offline(name,source,options),lookup(base+name)(source,options));
  const key='operations.audio%2E'+(name==='audioWindow'?'window':name)+'.run';
  const args=[{source,options},{time:.04}];
  assert.deepEqual(offline(key,...args),lookup(base+key)(...args));
}
assert.deepEqual(offline('clock',.1,{fps}),lookup(base+'clock')(.1,{fps}));
assert.deepEqual(offline('inputReplay',recorded).sample({time:.05}),lookup(base+'inputReplay')(recorded).sample({time:.05}));
for(const [key,input] of [['input%2Ereplay',{source:recorded,options:{}}],
    ['audio%2EstemControls',{stems,settings,options:{rate:30}}]]){
  const name='operations.'+key+'.instantiate';
  assert.deepEqual(offline(name)(input,{time:.03}),lookup(base+name)()(input,{time:.03}));
}
assert.deepEqual(offline('stemControls',stems,settings).sample({time:.1}),
  lookup(base+'stemControls')(stems,settings).sample({time:.1}));
assert.equal(ports.size,39);
assert.deepEqual(tested,new Set(ports.keys()));
report();
