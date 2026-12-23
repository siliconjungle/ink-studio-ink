import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';

const {near,random,number,report}=suite('Take time exact arithmetic, variable rates, sample boundaries and frame provenance');
const A=original.KIT.procedural.takeTime;
let legacy=0;
const B=timecode(I,path=>{legacy++;return path.split('.').reduce((o,k)=>o[k],original);});
assert.deepEqual(Object.keys(B).sort(),Object.keys(A).sort());
function compare(name,...args){
  const run=api=>{try{return api[name](...args);}catch(e){return [e.name,e.message];}};
  near(run(A),run(B),name,0);
}
const nt={numerator:30000,denominator:1001},film={numerator:24000,denominator:1001};
const huge={numerator:'-'+'9876543210'.repeat(12)+'00257194',denominator:'1234567890'.repeat(12)+'00893639'};
const dates=[0,-0,1,.1,1/3,1/60,-2.5,1.251e-6,3.75e-15,-1.23e70,Number.MAX_SAFE_INTEGER,Number.MAX_VALUE,
  Number.MIN_VALUE,-Number.MIN_VALUE,nt,film,huge,{numerator:'-0',denominator:'10000001'}];
for(const t of dates){
  const expected=A.read(t),actual=B.read(t);
  near(expected,actual,'decimal or authored fraction',0);
  assert.deepEqual(actual,expected);
  compare('pack',expected);
  compare('seconds',expected);
  compare('roundDown',expected);
}
for(const bad of [undefined,null,NaN,Infinity,'0',{},[],{numerator:1,denominator:0},
  {...nt,unit:'ticks'},{numerator:1,denominator:'12'},{numerator:'00',denominator:'12'},
  {numerator:'-1',denominator:'0'},{numerator:'1'.repeat(129),denominator:'2'}])compare('read',bad);
for(const n of [1/24,1/30,1/60,.0032,.04,-1.5,0,Infinity,nt])compare('period',n);
for(const [n,rate] of [[.1,10],[1/60,60],[1001/30000,nt],[.1,5],[0,0]])compare('period',n,rate);
for(const n of [0,-1,1n,1.2,9007199254740991n,9007199254740992n,Infinity,1e24])compare('index',n);
for(const p of [[1,2],[0,1],[1.25,3],[1e300,1e300],[Number.MIN_VALUE,-1],[NaN,0],[Infinity,2]])
  for(const q of [[1,2],[0,1],[-2,1],[-1e300,1e300]])
    for(const key of ['compare','mul','add','sub','div'])compare(key,p,q);
compare('affine',[1,3],[2,7],[6,2],[0,1],[-15,4]);
compare('roundDown',[1,2]);
compare('roundDown',[5n,0n]);
for(const key of ['compare','mul','add','sub','div'])compare(key,[1,3],[2n,7n]);
const big=10n**86n;
for(const [p,q] of [[[big+1n,big],[big,big-1n]],[[big*big+1n,3n],[big*big,3n]],
  [[-big,3n],[3n,-big]],[[0n,1n],[0n,1n]],[A.read(huge),A.read(nt)],
  [A.read(Number.MIN_VALUE),A.read(Number.MAX_VALUE)]]){
  for(const name of ['add','sub','mul','div','compare'])compare(name,p,q);
}
for(let i=0;i<75;i++){
  const integer=()=>BigInt(Math.trunc(number(1e8))),positive=()=>BigInt(1+Math.floor(random()*1e8));
  const scale=10n**BigInt(i%17);
  const p=[integer()*scale+integer(),positive()*scale+1n],q=[integer()*scale+integer(),positive()*scale+1n];
  for(const name of ['add','sub','mul','div','compare'])compare(name,p,q);
  compare('roundDown',p);
  if(i%6===0)compare('affine',p,q,[1n,3n],[41n,9n],[-12n,101n]);
}
compare('affine',[1n,3n],[0n,1n],[0n,1n],[2n,1n],[4n,1n]);
for(const invalid of [null,[],{unknown:1},{fps:0},{fps:1001},{simulationRate:.00001},{sampleRate:1.5},
  {cuts:[{frame:0,id:'a',extra:false}]},{cuts:[{frame:2,id:'one'},{frame:2,id:'two'}]}])compare('create',invalid);
for(const options of [{},{fps:film,simulationRate:nt,sampleRate:44100},{fps:nt,simulationRate:600,sampleRate:96000},
  {fps:.001,simulationRate:1/60,sampleRate:1}]){
  const cuts=[{frame:125,id:'right'},{frame:4,id:'left'},{frame:35,id:'center'}];
  const a=A.create({...options,cuts}),b=B.create({...options,cuts});
  assert.ok(Object.isFrozen(b));
  near(a.dt,b.dt,'simulation step',0);
  for(const value of [0,1,.11,-2.04,film,{frame:1},{tick:21},{sample:1471},{frame:143155}]){
    const x=A.position(a,value),y=B.position(b,value);
    near(x,y,'raw address',0);
    near(A.locate(a,x),B.locate(b,y),'exact locate',0);
    near(A.describe(a,x),B.describe(b,y),'exact describe',0);
    near(a.address(value),b.address(value),'address',0);
    near(a.locate(value),b.locate(value),'locate',0);
  }
  for(const frame of [0,1,3,4,5,34,35,124,125,199,9981,1]){
    const expected=a.at(frame),actual=b.at(frame);
    assert.ok(Object.isFrozen(actual));
    assert.equal(actual,b.at(frame));
    near(expected,actual,'snapshot',0);
    const t=A.requireFrame(expected),u=B.requireFrame(actual);
    near([t.start,t.end,t.dt,t.frameDt],[u.start,u.end,u.dt,u.frameDt],'private frame coordinates',0);
    near(t.locate(t.start),u.locate(u.start),'metadata mapping',0);
    near(t.locate(t.end),u.locate(u.end),'right endpoint',0);
  }
  for(const invalid of [-1,1.1,1e9+1])assert.throws(()=>b.at(invalid),RangeError);
  for(const bad of [{tick:-1},{sample:3.1},{frame:1e30}])assert.throws(()=>b.address(bad),RangeError);
}
assert.throws(()=>B.create({fps:.001}).at(1e9),/time budget/);
assert.equal(legacy,0);
const old=A.create({fps:nt}),oldFrame=old.at(11),at=[1n,15n];
assert.equal(B.requireFrame(oldFrame),A.requireFrame(oldFrame));
near(A.describe(old,at),B.describe(old,at),'pre-existing take',0);
assert.throws(()=>B.requireFrame({...oldFrame}),/Expected a frame/);
assert.throws(()=>B.locate({},at),/Expected a take clock/);
report();
