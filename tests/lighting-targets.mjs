import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/lighting/targets.mjs';
import {selectors,rigs} from '../web/lighting-targets.mjs';
const A=original.TargetSelectors,B=selectors(I),R=original.KIT.splatRelighting,S=rigs(I,B,original.CelestialTracks);
const {near,calls,report}=suite('Selector metadata, identity groups and relighting rigs');
const check=calls(A,B);
function compare(a,b,key,...args){
  const run=api=>{try{return api[key](...args);}catch(e){return [e.name,e.message];}};
  near(run(a),run(b),key);
}
for(const key of ['entity','object','part','material','surface','prefab','prefabs','tags','tag','medium','mediumKind','mark','markLayer','castsShadow','other'])
  for(const value of [null,true,12,'', ' \n','🌊'.repeat(128),'x'.repeat(257),['blue'],[''],['a',null]]){
    check('name',value);
    compare(A,B,'prepare',{[key]:value});
    compare(A,B,'describe',{[key]:value});
  }
assert.ok(Object.isFrozen(B.prepare({entity:1})));
const world={count:8,data:new Float32Array(128),surfaceData:new Float32Array(64),surfaces:[{settings:{id:'brass'}}],
  renderMetadata:{objects:[null,'hull'],materials:[null,'steel'],targets:[null,{entity:2,tags:['a'],prefabs:['b'],part:'top'}],
    objectIds:[1,1,1,1,1,0,0,0],materialIds:[0,0,1,1,1,1,0,0],targetIds:[1,1,1,0,0,0,0,0]}};
world.data[43]=255.5;
world.surfaceData[16]=1;
for(const w of [world,{...world,surfaces:{length:Number.MAX_SAFE_INTEGER}},{count:4}]){
  const a=A.index(w),b=B.index(w);
  assert.strictEqual(b.row(0),b.row(1));
  for(let i=0;i<w.count;i++){
    check('isGlass',w,i);
    near(a.row(i),b.row(i));
    for(const object of ['hull',2,null])check('objectScope',{object},b.row(i));
    for(const selector of [{tag:'a'},{prefab:'b'},{entity:2,part:'top'},{mediumKind:'glass'}]){
      check('matches',selector,b.row(i));
      near(a.groups(selector),b.groups(selector));
    }
  }
  for(const includeUnnamed of [true,false])near(a.groups(null,{includeUnnamed}),b.groups(null,{includeUnnamed}));
}
check('media',{atmosphere:[{id:'fog',type:'haze',tags:['sky']}],atmosphereDepthBands:[{}],water:{media:[{kind:'pool'}]},reflections:[{id:'wet'}]});
const base={sun:{direction:[2,1,3],color:'#aaff11'},ambient:.31,lights:{key:{at:[0,1,0],select:{part:'top'}},rim:{at:[1,0,1]}}};
for(const patch of [undefined,true,false,{sun:false},{sun:'environment'},{strength:0},{select:{entity:2},lights:{key:null,rim:{range:7}}},{ambient:0},{sun:{direction:[0,0,0]}},{lights:{bad:{}}}]){
  compare(R,S,'settings',base,patch);
  compare(R,S,'frame',{relighting:base},{relighting:patch},{clock:{frame:()=>({sky:{sun:[0,1,0],sunColor:[1,1,1],sunStrength:2},parameters:{daylight:.3}})}});
}
report();
