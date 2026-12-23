import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/recall.mjs';
import {installRecall} from '../web/portmusic-recall.mjs';
const {near,report}=suite('live motif memory and realization');
const ref=original.KIT.procedural.musicMotifRecall,api={};
installRecall(I,(path,fn,options)=>{
  const k=path.split('.').at(-1);
  assert.equal(options.partial,['history','realize'].includes(k));api[k]=fn;
},path=>path.split('.').reduce((v,k)=>v[k],original));
assert.equal(Object.keys(api).length,4);
const attempt=fn=>{try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}};
function compare(k,run){
  const a=attempt(()=>run(ref[k])),b=attempt(()=>run(api[k]));
  near(a,b,k,0);assert.deepEqual(b,a);return b.value;
}
const base={theme:'bird',part:'keys'},compile=(fn,row)=>[...fn({intro:row},{bird:true},s=>s==='intro')];
for(const patch of [{},{preserve:'bad'},{minNotes:1},{minNotes:3.5},{anchor:'D4'},{offset:-1},{spacing:null},
  {level:0},{length:16.1},{anchor:'bad'},{minNotes:64,offset:64,length:.125,level:.05,spacing:4},{other:0}])
  compare('compile',f=>compile(f,{...base,...patch}));
for(const raw of [null,[],{}, {bad:base}])compare('compile',f=>[...f(raw,{},()=>false)]);
const clock={sample:t=>({beat:t*7/3}),timeAt:({beat})=>beat*3/7};
const parts={keys:{role:'lead'},drum:{role:'percussion'}};
const score={clock,arrangement:{parts,score:{key:{root:'C4'}}},events:{keys:[],drum:[]},
  program:{events:[{time:0,root:'A4'},{time:1.5,root:'D5'}],chordPitch:(m,t)=>440*2**((m-69)/12)+t}};
const hits=Array.from({length:27},(_,i)=>{
  const onset=Math.floor(i/2)/7;
  return {part:i%2?'keys':'drum',theme:i===26?'unknown':'bird',time:onset,onset,off:onset+.3,midi:50+i,
    note:'n'+i,count:13,velocity:.6+i*.01,appearance:'verse'};
}).reverse();
const records=[ref,api].map(x=>x.history(new Map([['a',hits]]),{a:score},new Set(['bird','absent'])));
const call=(k,...args)=>{
  const [a,b]=records.map(h=>h[k](...args));near(a,b,k,0);assert.deepEqual(a,b);return b;
};
assert.equal(call('matches','a','keys',hits[1])[0],hits[1]);
call('matches','missing','keys',hits[1]);
call('inspect');
for(const at of [2,0,1,4,3]){
  call('schedule',{source:'a',segment:'intro',at,from:at/7+1e-9,to:1.7,gain:at===4?0:1,layers:{keys:at===2?0:1}},4.2);
}
for(let i=0;i<=100;i++){
  call('advance',i/20);call('inspect');
  call('select',{theme:'bird',minNotes:i%12,preserve:i%2?'both':'rhythm'});
}
const version=call('select',{theme:'bird',minNotes:2,preserve:'both'});
const visit={};
for(const hit of hits.slice(1,8)){
  call('record','a','manual',visit,[hit,hit],5,hit.onset,hit.onset-.1);
  call('inspect');
}
call('finish',visit);
assert.ok(version.notes.length>=2);
const statuses=new Set();
for(const preserve of ['rhythm','both','intervals'])for(const part of ['keys','drum'])for(const anchor of [undefined,60,127]){
  const config=compile(api.compile,{...base,part,preserve,anchor})[0][1];
  for(const entry of [0,.37,2])for(const room of [.01,.06,.5,2,8]){
    const result=compare('realize',f=>f(config,version,score,entry,entry+room));
    statuses.add(result.report.status);
    if(result.notes.length)assert.equal(result.report.version,version);
  }
}
const config=compile(api.compile,base)[0][1];
for(const stop of [0,1])compare('realize',f=>f(config,{notes:[]},score,0,stop));
for(const [v,layers] of [[null,{}],[version,{keys:0}],[version,{}]]){
  score.events.keys=[{time:.02,velocity:1,gate:.5}];
  statuses.add(compare('realize',f=>f(config,v,score,0,3,layers)).report.status);
}
score.events.keys[0].choke=0;
assert.equal(compare('realize',f=>f(config,version,score,0,3)).report.status,'scheduled');
score.cue={perTrack:{keys:{cuts:[{startTime:.01,endTime:1}]}}};
assert.equal(compare('realize',f=>f(config,version,score,0,3)).report.status,'occupied');
assert.deepEqual([...statuses].sort(),['muted','no-room','occupied','pitch-range','scheduled','unheard']);
const other={keys:[hits[0]],drum:[]};
for(const recallNotes of [undefined,[],hits.slice(1)])for(const existing of [undefined,other]){
  const out=compare('additions',f=>f({recall:base,recallNotes},existing));
  if(!recallNotes)assert.equal(out,existing);
  else if(recallNotes.length)assert.equal(out.keys.at(-1),hits.at(-1));
}
report();
