import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/streams.mjs';
import {installStreams} from '../web/portmusic-streams.mjs';
const {near,report}=suite('live PCM and offline comparison');
const api={},ref={},read=p=>p.split('.').reduce((o,k)=>o[k],original);
installStreams(I,(path,f,{partial})=>{
  assert.ok(partial);const k=path.split('.').at(-1);api[k]=f;ref[k]=read(path);
},read);
assert.equal(Object.keys(api).length,2);
const rate=8000;
const streams={pad:{sampleRate:rate,frames:820,channels:2,gain:-3,pan:.21,send:.4},
  bell:{sampleRate:rate,frames:580,channels:1,gain:2,pan:-.7,send:.12,foreground:true}};
const stems={bed:{frames:331,phaseFrames:301,parts:{keys:{stream:'pad',startFrame:72},lead:{stream:'bell',startFrame:4}}}};
const page=(name,start,size)=>Float32Array.from({length:size*streams[name].channels},(_,i)=>Math.sin((i+start)*.17));
async function compare(k,run){
  async function attempt(f){try{return {value:await run(f)};}catch(e){return {error:[e.name,e.message]};}}
  const a=await attempt(ref[k]),b=await attempt(api[k]);
  near(a,b,k,0);assert.deepEqual(b,a);return b.value;
}
for(const raw of [null,[],{bad:{}},{pad:{...streams.pad,channels:3}}])
  await compare('open',f=>f(rate,raw,page).profile());
const session=await compare('open',async open=>{
  let fail=true;
  const calls=[],states=[],out=[];
  const pcm=open(rate,streams,(name,start,size)=>{
    calls.push([name,start,size]);
    if(fail){fail=false;return null;}
    return page(name,start,size);
  },256,3);
  const source=pcm.streams.get('pad'),voice=pcm.voice(source,17),groups=pcm.stemGroups(stems);
  const read=(fn,i)=>{const pair=[];out.push([fn(i,pair),pair]);};
  read(voice.read,17);read(voice.read,18);
  for(const frame of [0,0,243,511,768,103]){
    const rows=[{source,first:frame,frames:364,active:true}];
    pcm.prefetchStems(groups,frame,341,rows);
    const pending=pcm.prefetch(rows);
    states.push(pcm.profile(),await pcm.prefetch(rows),await pending);
    for(let i=frame;i<Math.min(frame+90,source.frames);i++){
      read(voice.read,i+17);
      for(const p of groups[0].parts)read(p.read,groups[0].position(i));
    }
  }
  return {calls,states,out,first:voice.first,last:voice.last,sources:[...pcm.streams]};
});
assert.ok(session.states.at(-1).evicted>0&&session.states.at(-1).failures===1);
for(const group of [null,{bed:{...stems.bed,phaseFrames:400}},{bed:{frames:1,parts:{x:{stream:'no'}}}}])
  await compare('open',f=>f(rate,streams,page).stemGroups(group));
for(const bad of [false,true]){
  const result=await compare('mix',async mix=>{
    const samples=Float32Array.from({length:5010},(_,i)=>.01*Math.cos(i)),calls=[];
    const value={samples,sampleRate:rate},options={streams,stemGroups:stems,readPage(...args){
      calls.push(args);return bad?new Float32Array(0):page(...args);
    }};
    const cueDecisions=[0,.036,.08,1,.02,-.003].map((time,eventIndex)=>({time,eventIndex,status:'played',resource:eventIndex%2?'pad':'bell'}));
    const events=cueDecisions.map((_,i)=>({intent:{data:{strength:[.76,1,0,.3,undefined][i]}}}));
    const scheduled={cueDecisions,performerSpec:{room:{size:.35,gain:-3}}};
    const evidence=await mix(value,scheduled,options,{}, {read:k=>k==='keys'?i=>.5+.2*Math.sin(i):null},events);
    return {samples,calls,evidence:[...evidence]};
  });
  if(!bad)assert.equal(result.evidence.length,6);
}
report();
