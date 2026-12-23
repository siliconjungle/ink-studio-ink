import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/input.mjs';
import {installInput} from '../web/portagents.mjs';

const {near,report}=suite('world input scores');
const W=original.KIT.world,installed={},pending=new Set();
let speechLoads=0;
installInput({ink(name){assert.equal(name,'portagents_input');return I;},
  load(path){assert.equal(path,'KIT.world.inputPhonemes.compile');speechLoads++;return W.inputPhonemes.compile;},
  original(path){assert.equal(path,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');
    assert.equal(partial,!['numeric','header','decode','decodeMIDI','channelId','lane'].includes(key));
    assert(!pending.has(path));
    pending.add(path);
    (installed[group]??={})[key]=fn;
  }});
function attempt(run){try{return {value:run()};}catch(e){return {error:[e.name,e.message]};}}
function compare(group,name,call){
  const path='KIT.world.'+group+'.'+name;
  const before=attempt(()=>call(W[group][name])),after=attempt(()=>call(installed[group][name]));
  assert.deepEqual(after,before,path);
  near(before,after,path,0);
  if(!after.error)pending.delete(path);
  return after.value;
}
const score=(key,...args)=>compare('inputScoreData',key,fn=>fn(...args));
for(const name of ['a','a:t1.ch2','0','_x','-','foo:','a/b','😀','x'.repeat(96),'x'.repeat(97),'constructor',null])
  score('channelId',name);
for(const value of [true,false,4,-0,Infinity,NaN,[1,2],[0,1,-1],[],[1,2,3,4],[NaN,0],null])
  compare('inputSourceAdapters','numeric',fn=>fn('pad',value));
for(const lane of [{},{interpolation:'linear',initial:-1},{interpolation:'hold'},{initial:Infinity},null])
  score('lane',lane);
for(const raw of [0,.5,1/3,-1,1e10])score('point',raw,undefined,'sample');
for(const time of [[1n,3n],[0n,1n],[-1n,2n],[4n,1n]]){
  score('stamp',time);
  score('stamp',time,'end','endTimecode');
}
const controller={kind:'controller',recording:{initial:{x:0,button:false},events:[
  {time:.5,channel:'x',kind:'set',value:.5},{time:1,channel:'x',kind:'set',value:1}]}};
const cues={kind:'cues',items:[
  {id:'a',time:0,end:3,controls:{speed:1}},
  {id:'b',time:1,end:2,controls:{speed:2}},
  {id:'c',time:1.5,controls:{speed:4}},
  {id:'d',time:2,end:4,controls:{speed:3}},
  {id:'e',time:4,controls:{speed:6}}
]};
const track=[0,255,81,3,7,161,32,0,176,1,64,0,192,4,0,208,99,0,224,0,64,0,160,64,32,
  0,144,60,100,96,128,60,0,0,255,47,0];
const midi={kind:'midi',bytes:[77,84,104,100,0,0,0,6,0,0,0,1,0,96,77,84,114,107,0,0,0,track.length,...track]};
function file(...tracks){
  const chunks=tracks.flatMap(row=>[77,84,114,107,0,0,row.length>>8,row.length&255,...row]);
  return Uint8Array.from([0,77,84,104,100,0,0,0,6,0,Number(tracks.length>1),0,tracks.length,0,96,...chunks,0]).subarray(1,-1);
}
const running=[0,144,63,127,1,63,100,1,64,50,1,63,0,1,128,63,100,1,65,10,1,64,11,0,255,47,0];
const long=[128,128,128,1,144,60,100,255,255,255,127,128,60,0];
const sysex=[0,240,3,1,2,3,1,247,1,5,2,255,1,1,3,0,255,47,0,255];
const inputs=[null,[],new Uint8Array(14),Uint8Array.from(midi.bytes),file(track,running,long),file(sysex,[]),
  file([],running,track),file([0,144,60,1,0,60,0]),file([0,144,60,100]),
  file(Array.from({length:140},()=>[0,128,10,0]).flat()),
  ...[[0],[128,128,128,128],[0,1],[0,144,128],[0,144,45,128],[0,255,81,3,0,0,0],
    [0,255,81,1,4],[0,255,47,1,0],[0,255],[0,240,5,1],[0,244],[0,144,1,2,0,255,1,0,1,3,4]].map(row=>file(row))];
for(const index of [0,4,8,10,12,14,18]){
  const data=file(track);
  data[index]=255;inputs.push(data);
}
for(let n=14;n<midi.bytes.length;n++)inputs.push(Uint8Array.from(midi.bytes.slice(0,n)));
for(const bytes of inputs){
  for(const options of [undefined,{performance:true}])compare('midiFiles','decode',fn=>fn(bytes,options));
  compare('inputCompilers','decodeMIDI',fn=>fn(bytes));
}
const multi=installed.inputCompilers.decodeMIDI(file(track,running,long));
assert.equal(multi.tracks,3);
assert.equal(multi.warnings.length,1);
assert.deepEqual(multi.notes.filter(note=>note.pitch===63).map(note=>note.endTick),[3,4]);
for(const source of [controller,{...controller,channels:['x']},cues,midi,{...midi,channels:[2]}, {...midi,bytes:[1]}]){
  compare('inputSourceAdapters',source.kind,fn=>{
    const calls=[];
    const end=fn(source,{name:'test',atZero:true,channelId:W.inputScoreData.channelId,
      initial:(...a)=>calls.push(['initial',a]),add:e=>calls.push(['add',e]),warn:e=>calls.push(['warn',e])});
    return {end,calls};
  });
}
const plan={format:'ink-studio/input-compile-plan',version:1,id:'take',sources:{stage:cues,pad:controller,keys:midi},
  lanes:{'pad:x':{interpolation:'linear'},speed:{initial:-1}}};
const asset=score('compile',plan);
assert(asset&&Object.isFrozen(asset));
assert.deepEqual(asset.curves.speed.keys.map(k=>k.value),[1,2,2,3,3,6]);
score('compile',{...plan,sources:{}});
score('compile',{...plan,sources:{stage:{kind:'cues',items:Array.from({length:257},(_,i)=>({
  id:'x'+i,time:0,end:1,controls:{speed:i}}))}}});
for(const count of [1,8,256]){
  const items=Array.from({length:count},(_,i)=>({id:'p'+i,time:i/4,end:100+(i*17)%count,
    controls:{strength:i}}));
  const result=score('compile',{...plan,sources:{stage:{kind:'cues',items}}});
  assert(result.curves.strength.keys.length>0);
}
score('events',asset.events);
score('events',[asset.events[0],asset.events[0]]);
score('header',asset);score('header',{...asset,revision:0});
const patches=[{op:'move',id:'stage.a',time:.25},{op:'set',id:'stage.d',patch:{end:null}},
  {op:'delete',id:'stage.e'},{op:'add',id:'manual',event:{source:'pad',channel:'speed',kind:'set',time:3.25,value:2}}];
const edited=score('edit',asset,patches);
assert(edited);
score('edit',asset,[{op:'delete',id:'missing'}]);
for(const key of ['compile','edit']){
  assert.equal(installed.inputCompilers[key],installed.inputScoreData[key]);
  compare('inputCompilers',key,fn=>key==='compile'?fn(plan):fn(asset,patches));
}
for(const input of [asset,edited]){
  const run=compare('inputCompilers','prepare',fn=>{
    const session=fn(input);
    return {samples:[0,.125,.75,1,1.75,2,3,4].map(t=>session.sample(t,['speed','pad:x'])),
      edges:session.edgeCount,through:session.through(1),all:session.events(),range:session.events({after:1,through:2}),
      slice:session.slice(0,2),recording:session.recording(),has:session.has('speed'),
      gestures:attempt(()=>session.gestures({bindings:{speed:{curve:'speed'}}})),
      invalid:attempt(()=>session.events({after:3,through:2})),missing:attempt(()=>session.sample(1,['missing']))};
  });
  assert(run?.edges>0);
}
// Verify simultaneous end, held value and new span precedence after moving keys.
const mix=score('compile',{...plan,sources:{stage:{kind:'cues',items:[
  {id:'a',time:1,end:2,controls:{speed:2,turn:1}},
  {id:'b',time:2,end:3,controls:{speed:7,turn:8}},
  {id:'c',time:2,controls:{speed:4,turn:5}}
]}}});
assert.deepEqual(mix.curves.turn.keys.map(row=>row.value),[1,8,5]);
for(const patch of [
  {op:'move',id:'stage.c',time:0},{op:'set',id:'stage.a',patch:{end:null}},
  {op:'set',id:'stage.a',patch:{time:2}},{op:'add',id:'stage.a',event:{}},
  {op:'delete',id:'stage.b'},{op:'move',id:'stage.a',timecode:{numerator:1,denominator:3}}
])score('edit',mix,[patch]);
assert.equal(speechLoads,0);
const spoken=score('compile',{...plan,sources:{line:{kind:'ipa',text:'ˈʃuː'},read:{kind:'text',text:'more',fallback:'english'}}});
assert(spoken.events.length>1);assert.equal(speechLoads,2);
assert.deepEqual([...pending],[]);
report();
