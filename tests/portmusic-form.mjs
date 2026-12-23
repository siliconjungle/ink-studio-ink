import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/form.mjs';
import {installForm} from '../web/portmusic-form.mjs';
const {near,report,random}=suite('whole-piece forms and addressed beats');
const api={},ref={};
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
installForm(I,(path,fn,options)=>{
  const key=path.split('procedural.music')[1];
  assert.equal(options.partial,!['WholeForm.arrange','WholeForm.draw'].includes(key));
  api[key]=fn;ref[key]=read(path);
},read);
assert.equal(Object.keys(api).length,8);
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
function compare(k,...args){
  const a=attempt(()=>ref[k](...args)),b=attempt(()=>api[k](...args));
  near(a,b,k,0);assert.deepEqual(b,a);return b.value;
}
for(const raw of [undefined,null,{tempo:79},{duration:121},{key:{mode:'blues'}},{seed:1.23},{forms:['exchange','exchange']},
  {title:' '},{palette:'invalid'},{unknown:true},{hook:{length:4,events:[]}}])compare('WholeForm.brief',raw);
for(const degrees of [[1,3,5],[-2,1,4],[1,10,25]]){
  const events=degrees.map((degree,i)=>({id:'note'+i,beat:i,duration:.5,degree,velocity:.65}));
  compare('WholeForm.brief',{hook:{length:4,events}});
}
for(let i=0;i<120;i++){
  const seed=i-60;
  compare('WholeForm.draw',seed,'part',i,null);
  const plan=compare('WholeForm.brief',{seed,key:{root:i%2?'F#':'Bb',mode:['major','minor','dorian','mixolydian'][i%4]},
    palette:i%2?'chamber':'electric',duration:90+i%31,tempo:80+i%57});
  assert.equal(plan.hook.events.length,7);
  for(const name of plan.forms){
    const out=compare('WholeForm.arrange',name,plan);
    assert.equal(out.sections.at(-1).to,out.bars*4);
  }
}
for(const x of [0,-0,NaN,Infinity,-Infinity,1.005,2.675,-1.125,1e-20,1e25,.0000000005,65535.9999999995,
  ...Array.from({length:300},()=>random()*131072-65536)]){
  for(const digits of [undefined,-1,0,2,6,8,9,12,17,101])compare('WholeForm.round',x,digits);
  compare('CompositionMoves.round',x);compare('ArrangementLocks.round',x);
  for(const row of [{beat:x,midi:63},{beat:x,clip:'lick',voice:'a',note:'accent'}]){
    compare('TimingEdits.address',row);compare('TimingEdits.key',row);
  }
}
report();
