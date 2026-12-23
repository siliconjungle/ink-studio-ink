import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/evidence.mjs';
import {installEvidence} from '../web/portmusic-evidence.mjs';

const {near,report}=suite('listening evidence');
const read=p=>p.split('.').reduce((o,k)=>o[k],original);
const api={},ref={};
installEvidence(I,(path,fn,options)=>{
  const k=path.split('.').at(-1);
  assert.equal(options.partial,k!=='segment');
  api[k]=fn;ref[k]=read(path);
},read);
assert.equal(Object.keys(api).length,7);
function compare(k,...args){
  const a=ref[k](...args),b=api[k](...args);
  near(a,b,k,0);assert.deepEqual(b,a,k);
  return b;
}
const clock=original.KIT.procedural.musicTiming.compile({tempo:127,swing:.65,changes:[{beat:2,tempo:143}]});
for(const rate of [8000,44100,48000])for(const beat of [0,.125,1.1,2,2.25,1536])
  compare('address',{clock},rate,beat,beat+.875);
const stereo={channels:2,sampleRate:8000,samples:Float32Array.from({length:122},(_,i)=>1.24*Math.sin(.15*i))};
for(const [a,b] of [[0,2],[-3,100],[.75,4],[6,4]])compare('segment',stereo,a,b);
for(const samples of [[],[0,0,0,0],[.75,-.75,1,-1],[.5,0,.25,0],[1,1,1,1],stereo.samples,
  Float32Array.from({length:4100},(_,i)=>Math.sin(i*.75))]){
  for(const channels of [1,2])compare('stats',{samples,channels,sampleRate:44100});
}
const context={fromBeat:0,toBeat:4,firstSample:10,endSample:71,start:0,end:.4};
const focus={...context,fromBeat:1,toBeat:3,firstSample:20,endSample:61,start:.1,end:.3};
const hot={...focus,endSample:30,toBeat:2};
const reportBase={sampleRate:8000,context,focus,windows:[{range:hot,masking:[{track:'keys',overlap:.65}]}],
  repeats:[{first:hot,second:focus}]};
const stems={lead:stereo,keys:stereo,bass:stereo};
compare('snippets',{value:stereo,stems,report:reportBase},'lead','keys','bass');
compare('snippets',{value:stereo,stems,report:{...reportBase,windows:[],repeats:[],focus:context}});
for(const kind of ['external','early','silent','spike','late']){
  const track={external:kind==='external',play:{prepare(note,rate){
    const delay=(kind==='early'?0:.021)-(note.play.offset??0);
    return {duration:.06,signal(t,index){
      if(kind==='silent'||kind==='spike'&&index!==4)return 0;
      if(kind==='spike')return 1;
      return t>=delay ? .75 : 0;
    }};
  }}};
  const score={clock,end:2,tracks:{lead:track}};
  const note={beat:1,time:.48,start:.49,gate:.5,velocity:.7,clip:'melody',note:'a',voice:'solo',play:{}};
  const args=[score,'lead',note,8000,48];
  const measured=compare('describeAttack',...args);
  compare('trimAttack',...args,measured);
  compare('trimAttack',...args,measured,0);
  if(kind==='late')assert.ok(measured.hit);
}
const fast={clock:{timeAt:({beat})=>beat/250}};
const area=ref.address(fast,8000,0,8),inside=ref.address(fast,8000,1,6);
const melody={sampleRate:8000,channels:2,samples:Float32Array.from({length:512},(_,i)=>.8*Math.sin(i%64))};
const keys={...melody,samples:melody.samples.map(x=>x*.75)};
const quiet={...melody,samples:new Float32Array(512)};
const rendered={value:melody,stems:{melody,keys,quiet},report:{firstSample:0}};
const measured=compare('measure',fast,area,inside,'melody',['keys','quiet'],8000,rendered);
assert.equal(measured.report.repeats[0].beats,4);
assert.ok(measured.report.windows[0].masking[0].coverage>0);
compare('measure',fast,area,inside,'quiet',['melody'],8000,rendered);
compare('measure',fast,area,inside,null,[],8000,rendered);
const production={arrangement:{score:{harmonies:{C:{root:'C4',quality:'unison'}}},motifs:{},
  parts:{lead:{role:'lead',material:{sustain:true}}},sections:[{id:'verse',bars:1,harmony:'C'}]},
  patches:{tone:{type:'fm'}},tracks:{lead:{patch:'tone'}}};
const score=original.KIT.procedural.musicProduction.compile(production);
const range=ref.address(score,8000,0,.03125);
compare('measure',score,range,range,'lead',[],8000);
report();
