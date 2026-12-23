import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/fields.mjs';
import {splatFields} from '../web/splats-fields.mjs';

const {near,report}=suite('Seekable splat fields and packed covariance');
const A=original.KIT.splatFields,B=splatFields(original.KIT,I);
for(const seed of [undefined,-1,0,42,2**40+6]){
  const clock={rate:7.5,start:-1,end:2,lifetime:[.25,1.5],seed};
  const collect=births=>Array.from(births(clock,1.25),({random,...row})=>({
    ...row,stream:Array.from({length:12},()=>random())
  }));
  near(collect(original.KIT.splatEffects.births),collect(B.births),'births',0);
}
const sources=[
  {fields:[]},
  {fields:[{id:'🖌️通り',shape:{type:'path',points:[[0,0,0],[1,2,1],[0,1,2]],duration:.45,loop:true},
    motion:{wave:[.2,.6,-1],frequency:2.5,gravity:[1,-3,0],spread:[2,3,1]}}]},
  {fields:A.presets.map((preset,i)=>({id:preset,preset,seed:i-2,life:{rate:5}}))},
  {fields:[{id:'still',life:{fadeIn:0,fadeOut:0,lifetime:[1,1],rate:4,end:1}},
    {id:'trail',shape:{type:'path',points:[[0,0,0],[1,2,3]],duration:1},
      motion:{gravity:[1,-3,0],wave:[0,1,0],wind:.3},style:{stretch:4,color:0xff0088,endColor:0x0099ff}}]}
];
for(const source of sources){
  const a=A.compile(source),b=B.compile(source);
  near(a.count,b.count);
  assert.ok(Object.isFrozen(b));
  assert.equal(B.compile(b),b);
  assert.equal(B.settings(b,true),b);
  assert.equal(B.settings(b,false),null);
  for(const time of [0,.25,1,3.25,-1,.625,8,.625]){
    const run=api=>{
      const out=new Float32Array((api.count+3)*16).fill(-7);
      const birthIds=new Float64Array(api.count+3).fill(-9);
      const travel=([x,,z],birth,t)=>[x*(t-birth),z-birth];
      assert.equal(api.write(out,2,time,{birthIds,travel}),out);
      return {out,birthIds};
    };
    near(run(a),run(b),'offset '+time);
    near(a.frame(time),b.frame(time),'frame '+time);
  }
  assert.throws(()=>b.frame(Infinity),RangeError);
  assert.throws(()=>b.write(new Float32Array(),1,0),RangeError);
}
for(const fields of [[{id:'x'},{id:'x'}],[{id:'x',style:{axis:[0,0,0]}}],[{id:'x',life:{rate:4096}}]]){
  assert.throws(()=>B.compile({fields}),error=>{
    assert.throws(()=>A.compile({fields}),{name:error.name,message:error.message});
    return true;
  });
}
report();
