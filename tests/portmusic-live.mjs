import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/live.mjs';
import {installLive} from '../web/portmusic-live.mjs';
const {near,report}=suite('music live control');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const map=new Map();
installLive(I,(path,fn,options)=>{
  assert.equal(!!options?.partial,/\.open$|\.live\./.test(path));
  map.set(path,fn);
},read);
assert.equal(map.size,14);
const equal=(a,b,name)=>{near(a,b,name,0);assert.deepEqual(a,b,name);};
const outcome=f=>{try{return {result:f()};}catch(e){return {error:e.name,message:e.message};}};
const check=(path,...args)=>equal(outcome(()=>read(path)(...args)),outcome(()=>map.get(path)(...args)),path);
const ambience='KIT.procedural.musicAmbience.';
const bands=[.1,.4,.7],zones={bed:{bands,ramp:.1}};
const intent={kind:'music-ambience',time:.2,zones};
for(const value of [null,false,0,undefined,{},[0,0,1],bands,[0,2,.5],[0,,1],{bed:bands},{constructor:bands},
  intent,{...intent,zones:{}},{...intent,zones:{bed:{bands,ramp:31}}}]){
  for(const k of ['validBands','validGains','validIntent'])check(ambience+k,value);
}
const layer={kind:'music-layer',time:0,part:'lead',gain:.3,ramp:.002};
for(const value of [null,{},layer,{...layer,part:'1.a',factor:'abc_1'},{...layer,gain:2},{...layer,ramp:null}])
  check('KIT.music.layerIntent',value);
const groups=[{parts:[{part:'bed'},{part:'rain'}]}];
check(ambience+'open',48000,{wrong:bands},groups,()=>{});
function ambienceRun(open){
  const log=[],out=[];
  const player=open(8000,{bed:[1,1,1],rain:[0,0,0]},groups,(...x)=>log.push(x));
  out.push(player.knows(intent),player.knows({zones:{other:{}}}),player.process('unknown',0,[]));
  for(let i=0;i<70;i++){
    if(i===1)player.update(intent,i);
    if(i===12)player.update({...intent,time:.1},i);
    if(i===20)player.update({...intent,time:.3,serial:2,zones:{bed:{bands:[.8,.2,.4],ramp:.003},rain:{bands,ramp:0}}},i);
    if(i===21)player.update({...intent,time:.3,serial:1},i);
    if(i===31)player.update({...intent,time:.4,zones:{bed:{bands}}},i);
    const pair=[Math.sin(i*.5),Math.cos(i*.3)];
    out.push(player.process('bed',i,pair),pair,player.inspect(i));
  }
  return {out,log};
}
equal(ambienceRun(read(ambience+'open')),ambienceRun(map.get(ambience+'open')),'ambience');
const scoring='KIT.procedural.musicLiveScoring.open';
const rules={openings:{verse:{slot:[.5,{beat:.25},1]}},cues:{
  hold:{space:{gain:.25,attack:.01,hold:.03,release:.01}},
  hit:{space:{gain:.1},accent:{resource:'bell',opening:'slot',cooldown:.8}},
  short:{accent:{resource:'bell',opening:'slot',expiresAfter:.01}},now:{accent:{resource:'click'}}}};
function scoreRun(f){
  const log=[],out=[];
  const s=f(rules,{segments:{verse:{source:'a',start:0,end:2}},compiled:{a:{clock:{timeAt:p=>p.beat}}},
    stingers:{bell:{}},streams:new Set(['click']),rate:1000,maxEvents:3,frameAt:(phase,t)=>phase+t*1000,
    inputFrame:t=>Math.round(t*1000),log:(...a)=>log.push(a),play:r=>r==='click'?'missing':'scheduled'});
  const clip={id:'v',section:'verse',position:0,phase:0,stop:2000};
  function offer(cue,frame,time=frame/1000){const event={cue,time};s.offer(s.ruleFor(event),event,frame);}
  out.push(s.hasSpace,s.ruleFor({resource:'hit'}));
  offer('hold',0);offer('hold',5);offer('hit',6);offer('short',7);offer('now',8);offer('hit',9);
  for(const i of [9,10,15,18,20,36,42,55,249,250,251,500,1000,1020,2100,3000]){
    if(i===251)offer('hit',i);
    if(i===500)offer('short',i,0);
    if(i===1020)offer('hit',i);
    s.step(i,{...clip,position:i/1000,finished:i>1000});
    out.push(s.level(i),structuredClone(s.inspect(i)),[...s.resources()]);
  }
  return {log,out};
}
equal(scoreRun(read(scoring)),scoreRun(map.get(scoring)),'scoring');
check(scoring,{cues:{}},{});
const trace={format:'ink-studio/adaptive-score-trace',version:1,id:'score',entry:'verse',end:2,
  layerGains:{lead:.8},layerFactors:{lead:{'mix.1':.3}},ambienceGains:{bed:bands},
  intents:[{...layer,time:.4,serial:4294967297},intent,{...layer,time:.4,serial:1},layer,
    {...layer,time:.4,serial:4294967296},{...layer,time:.4,serial:1,gain:.2}],
  worldEvents:[{cue:'hit',time:.5,beatId:'ink:beat:a/b/c'},{cue:'miss',time:.1}],
  requests:[{id:'a',from:'verse',to:'chorus',rule:'rule',time:.1,due:2,outcome:'pending'}]};
const production={arrangement:{score:{harmonies:{C:{root:'C4',quality:'unison'}}},motifs:{},
  parts:{lead:{role:'lead',material:{sustain:true}}},sections:[{id:'verse',bars:1,harmony:'C'}]},
  patches:{tone:{type:'fm'}},tracks:{lead:{patch:'tone'}}};
const sources={song:production},spec={entry:'verse',segments:{verse:{source:'song'}}};
const route={end:.015,blockFrames:23,events:[{observedAt:.01,intent:{...layer,time:.01}},
  {observedAt:.002,intent:layer},{observedAt:.002,intent:{...layer,gain:.7}}]};
const options={sampleRate:8000};
for(const base of ['KIT.music.production','KIT.procedural.musicProduction']){
  for(const raw of [trace,null,{...trace,requests:[{}]},{...trace,intents:[{...layer,time:2}]},
    {...trace,worldEvents:[{time:0,cue:'x',beatId:'bad'}]}]){
    check(base+'.rehearsal.validateTrace',raw);
    check(base+'.live.fromTrace',raw,{arrivalOffset:.25,worldCues:{hit:'bell'}});
  }
  check(base+'.live.fromTrace',trace);
  check(base+'.live.openReplay',sources,spec,{...route,blockFrames:0},options);
  async function pull(f){
    const run=f(sources,spec,route,options),out=[];
    for(const t of [0,10,16,32,64,96,128,128,128,128,128])out.push(await run.pull(t));
    return {out,report:run.inspect(),frames:run.frames,rate:run.sampleRate};
  }
  const open=base+'.live.openReplay',replay=base+'.live.replay';
  equal(await pull(read(open)),await pull(map.get(open)),open);
  const args=[sources,spec,route,options];
  const expected=await read(replay)(...args);
  assert.ok(expected.value.samples.some(x=>x!==0));
  equal(expected,await map.get(replay)(...args),replay);
}
report();
