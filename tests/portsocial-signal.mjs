import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/signal.mjs';
import {measurements} from '../web/portsocial-signal.mjs';

const s=suite('world trace measurements'),W=original.KIT.world;
const port=measurements(I), ref=W.traceMeasurements;
function result(fn,args){
  try{return {value:fn(...args)};}catch(e){return {error:[e.name,e.message]};}
}
function check(name,...args){
  const expected=result(ref[name],args),actual=result(port[name],args);
  assert.deepStrictEqual(actual,expected,name+' '+JSON.stringify(args).slice(0,180));
  s.near(expected,actual,name,0);
  return actual.value;
}
const trace=samples=>({startSample:10,sampleRate:1024,frames:samples.length,channels:{a:{samples,unit:'Pa'}}});
const tone=n=>Float64Array.from({length:n},(_,i)=>Math.sin(i*2*Math.PI*120/1024)*Math.exp(-.01*i));
const a=trace(tone(128)),multi={...a,channels:{...a.channels,b:a.channels.a}};
for(const value of [1,-0,NaN,Infinity,undefined,null,'1'])check('measured',value,'ms',{source:1});
for(const options of [undefined,{},null,{from:10,to:10},{from:11,to:123},{to:139},{from:10.5},{from:'10'},{extra:1}]){
  check('window',a,options);
  const out=check('withChannel',a,{window:options});
  if(out)assert.equal(out.samples,a.channels.a.samples);
}
check('window',{...a,frames:262145});
check('withChannel',multi,{});
check('withChannel',multi,{channel:'b'});
for(const samples of [[],[0,0],[1,1,1],[1,NaN,1],[Infinity,0,0],[1,0,-2,-3,4,4,0,0],tone(15),tone(16),tone(45),tone(128),
  new Float32Array(tone(63)),new Float64Array(64).fill(1),Array.from({length:48},(_,i)=>i),
  [Number.MAX_VALUE,-Number.MAX_VALUE,0,0,0,0]]){
  const src=trace(samples);
  check('centered',{samples,start:0,end:samples.length,count:samples.length});
  for(const direction of ['rising','falling','absolute','invalid']){
    check('arrival',src,{threshold:.25,direction,holdSamples:2,referenceSample:30});
  }
  for(const spec of [{},{minRms:2},{band:[15,16]},{band:[0,0]},{band:[10,400]},{window:{from:12,to:35}}])check('frequency',src,spec);
  for(const spec of [{},{blockSamples:2},{blockSamples:4,minFit:.99},{blockSamples:8,output:'t60'},{blockSamples:3,minRms:1,baseline:1}])check('decay',src,spec);
}
for(const spec of [{},{threshold:-1},{threshold:1,baseline:Infinity},{threshold:1,holdSamples:0},{threshold:.5,window:{from:14,to:35}}])check('arrival',a,spec);
for(const row of [[1,1,1],[1,2,3],[0,1,0],[NaN,1,3],[1,4,2],[-1,0,1]])check('peakOffset',...row);
for(let i=0;i<64;i++)check('peakOffset',s.random(),1,s.random());
assert.equal(check('frequency',a,{}).status,'ok');
assert.equal(check('decay',a,{blockSamples:8}).status,'ok');
for(const n of [1,2,4,8,32,64,256,1024])for(const taper of [true,false]){
  check('spectrum',tone(n),n,taper);
  check('spectrum',s.vec(n+3),n,taper);
  check('spectrum',tone(Math.floor(n*.75)),n,taper);
}
for(const n of [0,3,-1,1.5,undefined])check('spectrum',[1,2],n,true);
check('spectrum',[NaN,0,Infinity],8,false);
for(const n of [16,31,32,33,127,255,256,257]){
  const sample=trace(s.vec(n,3));
  check('frequency',sample,{window:{from:11,to:n+9},band:[5,509]});
  check('decay',sample,{window:{from:11,to:n+9},blockSamples:4,output:'t60'});
}
check('decay',trace([1,2,3,4,Infinity,6]),{blockSamples:2});
check('arrival',trace([0,Number.MAX_VALUE]),{threshold:1,baseline:-Number.MAX_VALUE,holdSamples:2});
s.report();
