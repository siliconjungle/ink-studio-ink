import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/waves.mjs';
import {waveTopology} from '../web/portsocial-waves.mjs';
const K=original.KIT,ref=K.world.waveTopology,port=waveTopology(I,K),s=suite('wave network topology');
function run(fn){try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}}
function check(key,...args){
  const a=run(()=>ref[key](...args)),b=run(()=>port[key](...args));
  assert.deepStrictEqual(b,a,key);s.near(a,b,key,0);return b.value;
}
for(const value of [null,undefined,true,1,NaN,Infinity,'2',{},[1],new Float32Array(2),new DataView(new ArrayBuffer(8))]){
  check('finite',value);check('array',value);
}
const base={format:ref.format,id:'duct',version:1,nodes:{a:{},b:{}},ports:{inlet:'a'},tubes:{x:{from:'a',to:'b',
  sections:[{length:1,area:.1},{length:1,area:.1},{length:2,area:.2}]}}};
for(const edge of [{kind:'sealed'},{kind:'open'},{kind:'matched'},...[-1,-.5,0,1,1.2].map(coefficient=>({kind:'reflect',coefficient})),
  ...[0,5,-1,Number.MIN_VALUE].map(impedance=>({kind:'impedance',impedance}))]){
  for(const kind of ['pressure','flow'])for(const t of [0,.5,.999,1,1.01]){
    check('compile',base,{terminations:{inlet:edge},sources:{drive:{kind,node:'a'}},probes:{out:{tube:'x',t}}});
  }
}
for(let n=1;n<=18;n++){
  const sections=Array.from({length:n},(_,i)=>({area:i%4?.1:.2,length:s.random()+.01,loss:i%7?.1:.5}));
  const network={...base,tubes:{x:{...base.tubes.x,sections}}};
  const result=check('compile',network,{metersPerUnit:.01,probes:{first:{tube:'x',distance:0},last:{tube:'x',t:1}}});
  assert.ok(result);
}
for(const patch of [{},null,{version:2},{nodes:{}},{tubes:{}},{tubes:{x:{...base.tubes.x,sections:[{}]}}}])
  check('compile',patch?{...base,...patch}:null,{});
assert.equal(check('compile',base,{}).segments.length,2);
const native={...base,format:K.world.domains.compiledFormat,complete:true,ports:{inlet:{node:'a'}},
  tubes:{x:{from:{node:'a'},to:{node:'b'},sections:[{sectionLength:1,area:.1}]}},observations:{end:{kind:'socket',node:'b'}}};
assert.ok(check('compile',native,{}));
const branched={...base,nodes:{a:{},b:{},c:{}},tubes:{...base.tubes,y:{...base.tubes.x,from:'b',to:'c'}}};
assert.ok(check('compile',branched,{method:'delay',terminations:{c:{kind:'matched'}},sources:{input:{port:'inlet',kind:'flow'}}}));
s.report();
