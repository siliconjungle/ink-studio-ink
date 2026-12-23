import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/moves.mjs';
import {installMoves} from '../web/portmusic-moves.mjs';
const {near,report}=suite('composition search moves');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const entries=new Map();
installMoves(I,(path,fn,options)=>{entries.set(path,fn);assert.equal(options.partial,!['exposed','late-pulse'].includes(path.split('.').at(-1)));},path=>{
  assert.ok(!path.includes('CompositionMoves'));return read(path);
});
assert.equal(entries.size,10);
const tracks={lead:'lead',bass:'bass',inner:'inner',percussion:'drums',pulse:'drums'};
const names=Object.values({...tracks,pulse:undefined}).filter(Boolean);
const table=f=>Object.fromEntries(names.map(k=>[k,f(k)]));
const source={arrangement:{score:{harmonies:{C:{root:'C4',quality:'major'},F:{root:'F4',quality:'major'}}},
  motifs:{},parts:table(k=>({role:k==='inner'?'pad':k==='drums'?'percussion':k,material:{sustain:true}})),
  sections:[{id:'verse',bars:1,harmony:'C'},{id:'chorus',bars:1,harmony:'F'}]},
  tracks:table(()=>({patch:'piano'})),patches:{piano:{type:'fm',articulations:{soft:{drive:.7}}}}};
const melody=[72,76,74,77,79,81].map((midi,i)=>({beat:i,time:i/2,gate:.09,velocity:.8,midi}));
const events={lead:melody,bass:[{beat:0,midi:48,time:0,gate:4}],inner:[{beat:1,time:.5,gate:1,midi:64}],drums:[]};
const arrangement={materials:table(()=>[{section:'verse'}]),cues:melody.map((e,i)=>({...e,part:'lead',section:'verse',
  duration:.3,id:'n'+i,degree:i+1}))};
const score={events,tracks:source.tracks,arrangement,clock:original.KIT.procedural.musicTiming.compile()};
const ctx={from:0,to:8,meter:4,section:{id:'verse',beat:0,end:8},tracks,source,score,pins:{},ranges:{},preferences:{
  suspensionBeats:.5,dissonance:.24,gesture:'breath'},harmonies:[{beat:0,root:'C4',tones:[0,4,7]},{beat:4,root:'F4',tones:[5,9,0]}]};
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
for(const [path,fn] of entries){
  const name=path.split('.').at(-1);
  function compare(input){
    const a=attempt(()=>read(path)(input)),b=attempt(()=>fn(input));
    assert.deepEqual(b.error,a.error,path);
    near(a,b,path,0);assert.deepEqual(b,a,path);
    return b.value;
  }
  const result=compare(ctx);
  assert.ok(result?.length,name);
  if(name!=='suspension')assert.ok(result.some(row=>row.revision),name);
  compare({...ctx,pins:table(()=>'all')});
  compare({...ctx,from:1.5,to:5.25,scale:new Set([0,4,7]),ranges:{bass:[43,55],inner:[57,70]}});
  compare({...ctx,score:{...score,events:table(()=>[])}});
  if(['exposed','late-pulse','empty-beat','handoff'].includes(name)){
    compare({...ctx,source:{...source,cueMap:{silence:[{from:3,to:5},{from:.5,to:1},{from:1,to:2,parts:['drums']}],
      landmarks:[{id:'kept'}]}}});
    compare({...ctx,source:{...source,cueMap:{silence:[{from:0,to:10}]}}});
  }
  if(['bass-move','pedal','contrary'].includes(name)){
    compare({...ctx,scale:new Set([4])});
    compare({...ctx,source:{...source,tracks:table(()=>({clips:[{beat:.5,length:3}]}))}});
  }
  if(name==='note-gesture'){
    const notes=melody.map((e,i)=>({...e,tie:i===2,play:{delay:.12,gate:1.94}}));
    const lead={patch:'piano',clips:[{beat:0,length:8,voices:[{notes},{notes}]}]};
    compare({...ctx,source:{...source,tracks:{lead}}});
    compare({...ctx,preferences:{articulation:'missing'}});
  }
}
report();
