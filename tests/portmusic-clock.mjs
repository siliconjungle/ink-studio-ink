import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/clock.mjs';
import {mediaTimecode} from '../web/portmedia-time.mjs';
import {installClock} from '../web/portmusic-clock.mjs';
const {near,report}=suite('exact musical clock');
const read=p=>p.split('.').reduce((a,k)=>a[k],original);
const api={};
installClock(I,(path,f,opts)=>{
  const key=path.includes('Edits')?'edits':path.split('.').at(-1);
  assert.equal(!!opts?.partial,key!=='isPosition');
  api[key]=f;
},path=>{
  if(path==='KIT.procedural.musicTimingEdits.key')return read(path);
  assert.equal(path,'KIT.procedural.takeTime');
  return mediaTimecode(I,key=>{
    assert.equal(key,'KIT.procedural.takeTime.requireFrame');
    return read(key);
  });
});
const {musicTiming:ref,musicTimingEdits,takeTime}=original.KIT.procedural;
function outcome(fn){try{return {result:fn()};}catch(e){return {error:e.name,message:e.message};}}
function compare(a,b,args=[]){
  const expected=outcome(()=>a(...args)),actual=outcome(()=>b(...args));
  near(expected,actual,'clock',0);
  assert.deepEqual(actual,expected);
}
const third={numerator:1,denominator:3};
const positions=[null,{},[],true,'beat',{beat:0},{bar:2},{phrase:1},{bar:0,beat:third},{beat:1.75,offset:-.02},
  {bar:1,phrase:2,beat:1.5},{bar:4,phrase:1},{beat:1000000001},{beat:1,extra:true},{phrase:1e9},{beat:-1}];
for(const row of positions)compare(ref.isPosition,api.isPosition,[row]);
const take=takeTime.create({fps:{numerator:30000,denominator:1001}});
for(const map of [undefined,{}, {tempo:137,beatsPerBar:3,barsPerPhrase:5,swing:.65,origin:-.12,
  changes:[{beat:0,tempo:119},{beat:2,swing:third},{beat:3,tempo:42},{beat:16,tempo:200,swing:.95}]},
  {tempo:{numerator:'100000000000000000000000000004',denominator:'1000000000000000000000000000'},origin:third}]){
  const a=ref.compile(map),b=api.compile(map);
  assert.ok(Object.isFrozen(b));
  for(const pos of positions)for(const method of ['timeAt','timecodeAt','resolve','forPosition'])compare(a[method],b[method],[pos]);
  for(const t of [-1,0,third,.25,.5,1.25,100,1e9,-1e9,1e10,null])compare(a.sample,b.sample,[t]);
  for(let beat=0;beat<=24;beat+=.5){
    const t=a.timeAt({beat});
    for(const value of [t,t-1e-12,t+1e-12])compare(a.sample,b.sample,[value]);
    compare(a.offsetBeats,b.offsetBeats,[a.resolve({beat}),third]);
  }
  for(const f of [take.at(0),take.at(13),{}])compare(a.forTake,b.forTake,[f]);
  const row={time:3,kind:'keep'};
  for(const items of [[row,{time:{beat:third},name:'start'}],[],null,[null],[{time:{beat:0,offset:-3}}]])
    compare(x=>ref.resolveItems(a,x),x=>api.resolveItems(b,x),[items]);
  assert.equal(api.resolveItems(b,[row])[0],row);
}
for(const map of [null,{unexpected:1},{tempo:0},{swing:.01},{beatsPerBar:0},{changes:[{beat:1}]},
  {changes:[{beat:2,tempo:23},{beat:2,swing:.7}]}])compare(ref.compile,api.compile,[map]);
const note={at:{beat:1.125,midi:64},delay:.02},clip={at:{beat:2,clip:'a',voice:'v',note:'n'},offset:1};
for(const rows of [undefined,[],[note,clip],[note,note],[clip,clip],[{}],[{at:note.at,delay:-.3}],null]){
  const run=f=>f(rows) instanceof Map?[...f(rows).entries()]:null;
  compare(()=>run(musicTimingEdits.compile),()=>run(api.edits));
}
assert.equal([...api.edits([note]).values()][0],note);
report();
