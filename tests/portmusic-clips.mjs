import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/clips.mjs';
import {installClips} from '../web/portmusic-clips.mjs';
const {near,report,random}=suite('note clips');
const lookup=p=>p.split('.').reduce((v,k)=>v[k],original),api={};
installClips(I,(path,fn,opts)=>{
  const name=path.split('.').at(-1);
  assert.equal(opts.partial,name!=='overlay');
  api[name]=fn;
},lookup,lookup);
const ref=original.KIT.procedural.musicNoteClips;
const clock=original.KIT.procedural.musicTiming.compile({tempo:100,swing:.6,changes:[{beat:2,tempo:80}]});
const program={chordPitch:(midi,t)=>midi+100*t};
const notes=[{id:'a',beat:0,duration:.5,midi:'C4',play:{gate:1}},{id:'b',beat:.5,duration:.5,midi:60,tie:true}];
const clip={id:'verse',beat:1,length:2.75,loopBeats:1,timing:'played',voices:[{id:'line',notes}]};
function call(f,args){
  try{return {value:f(...args)};}catch(e){return {error:e.name,message:e.message};}
}
function compare(key,...args){
  const a=call(ref[key],args),b=call(api[key],args);
  near(a,b,key,0);
  assert.deepEqual(b,a,key);
  return b.value;
}
for(const row of [clip,{...clip,mode:'attacks'},{...clip,length:0},{...clip,voices:[]},null,
  {...clip,voices:[{id:'line',notes:[{...notes[0],tie:true}]}]}])compare('clip',row);
assert.ok(original.KIT.procedural.data.isImmutable(api.clip(clip)));
const addr={clip:'verse',voice:'line',note:'a'};
for(const a of [addr,null,{...addr,note:'wrong'},{...addr,note:'b'}])compare('edit',[clip],a,{duration:.1});
assert.equal(notes[0].duration,.5);
const all=[clip,{...clip,id:'drums',mode:'layer'},{...clip,id:'pickups',mode:'attacks'}];
const compiled=compare('rows',all,clock,program,10);
assert.equal(compiled.notes.length,3);
assert.equal(compiled.notes[2].ties.length,1);
assert.equal(compiled.notes[2].clipEnd,clock.timeAt({beat:3.75}));
for(const list of [[],null,[clip,clip],[clip,{...clip,id:'second'}],[{...clip,voices:[{id:'x',notes:notes.slice(1)}]}],
  [{...clip,voices:[{id:'x',notes:[{...notes[0],play:{gate:.8}},notes[1]]}]}]])compare('rows',list,clock,program,10);
const base=[{time:0,end:4},{time:5,end:6}];
assert.equal(api.overlay(base,null,clock),base);
compare('overlay',base,compiled,clock);
assert.equal(api.overlay(base,compiled,clock).at(-1),base[1]);
for(let i=0;i<20;i++){
  const input=Array.from({length:20},(_,j)=>({id:j,time:random()*5-1,end:5+random()}));
  const overlay={windows:[{from:.5,to:.8},{from:1,to:2}],attacks:[{from:.75,to:.95}],
    notes:[{id:'new',time:2}],extra:[{time:.8},{time:2},{time:-.1}]};
  compare('overlay',input,overlay,clock);
}
report();
