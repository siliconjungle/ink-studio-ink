import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as S} from '../build/animation/presentation.mjs';
import {presentation} from '../web/animation-presentation.mjs';

const {near,vec,number,random,report}=suite('Presentation clocks, overlapping time cues, grading and camera replay');
const A=original.KIT.anim,B=presentation(S,path=>path.split('.').reduce((x,key)=>x[key],original));
for(const name of ['heavy-impact','contact-impact','lightning','discovery','slowdown']){
  near(A.preset(name),B.preset(name),'preset '+name);
}
for(const type of Object.keys(A.CUES))near(A.cue('a',type),B.cue('a',type),'cue '+type);
assert.throws(()=>B.cue('a','invalid'),/unknown presentation cue/);
for(let i=0;i<18;i++){
  const cues=Object.keys(A.CUES).map((type,k)=>A.cue('c'+k,type,k*.032,
    {duration:.3+random(),amount:random()*1.25,seed:i,frequency:12*k,rotation:4,hold:i%2===1,x:number(),y:number()}));
  cues.push([0,'start'],{id:'named',time:.45},...A.preset('lightning',.11),
    A.cue('slower','slow',.04,{duration:.68,amount:.58}),A.cue('disabled','freeze',0,{enabled:false}));
  const def={id:'story',cues,duration:2};
  const colors=Uint32Array.from({length:48},()=>Math.floor(random()*2**24));
  const l={},r={},o={hold:i%2?[0,3,9]:[],right:vec(),unit:.04};
  for(const t of [-1,0,.045,.1,.19,.2,.29,.35,.41,.5,.62,.68,.8,.96,1,1.35,1.75,2,5,8.5]){
    near(A.animTime(def,t),B.animTime(def,t),'animation time',0);
    near(A.wallTime(def,t),B.wallTime(def,t),'wall time',0);
    const x=A.present(def,t),y=B.present(def,t);
    near(x,y,'presentation');
    const prev=r._grade;
    assert.equal(A.show(l,x,colors,o),l);
    assert.equal(B.show(r,y,colors,o),r);
    near(l,r,'palette');
    if(prev)assert.equal(r._grade,prev);
    if(r.grade)assert.equal(r._grade,r.grade);
    near(A.show({},x),B.show({},y),'no palette');
  }
}
for(const clip of [undefined,{cues:[]},{cues:[{type:'pan',amount:2,time:.5,duration:2}]}])
  for(const t of [-1,0,1,3])near(A.present(clip,t),B.present(clip,t),'empty defaults');
for(let i=0;i<24;i++){
  const o=i%2?{rate:30,decay:5,channels:Array.from({length:4},()=>({frequency:number(120),phase:number(3)}))}:{};
  const a=A.camera(o),b=B.camera(o);
  const entries=[];
  for(let j=0;j<32;j++){
    const mode=['set','add','max'][j%3],dt=random()*.08,amount=number(4);
    entries.push([a.time,amount,mode]);
    assert.equal(a.impulse(amount,mode),a);
    assert.equal(b.impulse(amount,mode),b);
    near(a.advance(dt),b.advance(dt),'impulse');
    near(a.time,b.time,'clock');
    near(a.amplitude,b.amplitude,'amplitude');
  }
  for(const t of [0,.191,.23,.89,2,6]){
    near(a.seek(entries.slice().reverse(),t),b.seek(entries.slice().reverse(),t),'seek');
    near(a.sample(),b.sample(),'effects sample');
  }
}
report();
