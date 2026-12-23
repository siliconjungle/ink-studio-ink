import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/cache.mjs';
import {installCache} from '../web/portauthor-cache.mjs';

const {near,report}=suite('authoring bake cache and frame changes');
const before=original.KIT.authoring.bakeCache,after={},covered=new Set();
installCache(I,(path,fn)=>{
  const name=path.split('.').at(-1);
  assert.equal(fn.length,before[name].length);
  after[name]=fn;
});
function check(name,...args){
  let expected;
  try{expected=before[name](...args)}
  catch(error){assert.throws(()=>after[name](...args),{name:error.name,message:error.message});return;}
  const actual=after[name](...args);
  if(name==='create')return [expected,actual];
  assert.deepEqual(actual,expected,name);
  covered.add(name);
  return actual;
}
const cyclic={};cyclic.self=cyclic;
const shared={a:1,b:[false,null,undefined]},sparse=Array(5);sparse[2]=-0;
const spec={name:'Day',camera:{at:[1,1,1]},surfaceDecals:['x'],solids:[{id:'house',params:shared}],
  fx:{palette:['a','b']},blurb:'daylight',tiles:new Float32Array([1,-0,2.5])};
for(const value of [null,undefined,true,false,Infinity,-Infinity,NaN,0,-0,'a\"/😃\n\ud800',[],
  Object.create(null),spec,sparse,cyclic,new Date(),new DataView(new ArrayBuffer(8)),[shared,shared],
  [1,2,undefined],new BigInt64Array([1n,-2n]),()=>{},Symbol('x'),1n])check('signature',value);
const key=check('sceneKey',spec,{look:'flat'},undefined);
assert.equal(key,check('sceneKey',{...spec,camera:{at:[3,2,1]},blurb:'new'}, {look:'flat'},undefined));
const frame=count=>({count,data:new Float32Array(count*16),fine:new Float32Array(count*12),pix:new Float32Array(count*8),
  back:new Int32Array(count),moving:new Int32Array(count),ignored:true,renderMetadata:{id:'x'}});
const old=frame(1030),next=frame(1030);
assert.equal(check('pack',old).data,old.data);
for(const item of [null,{},old,frame(0),{...old,data:[]},{...old,count:.5},{...old,back:null}])check('isPacked',item);
for(const pair of [[null,next],[old,frame(0)],[old,{...next,anim:true}],[old,{...next,fine:null}],
  [old,{...next,paintCorrections:[]}],[old,{...next,data:new Float32Array(1)}],[old,next]])check('frameDiff',...pair);
next.data[8191]=-0;
next.data[8192]=1;
next.data[8193]=2;
next.data[next.data.length-1]=3;
new Uint32Array(next.fine.buffer)[6144]=0x7fc00001;
new Uint32Array(old.fine.buffer)[6144]=0x7fc00002;
next.pix[8192]=-3;
const changes=check('frameDiff',old,next);
assert.equal(changes.previousWorld,old);
assert.deepEqual(changes.changedRows,[0,1,2]);
assert.deepEqual(changes.changedFineRows,[1]);
assert.deepEqual(changes.changedPatternRows,[1]);
check('create',{maxBytes:-1});check('create',{maxBytes:NaN});
for(const maxBytes of [undefined,0,150,300]){
  const logs=[[],[]];
  const caches=[before,after].map((service,i)=>service.create({maxBytes,storage:{
    write(kind,key,value){logs[i].push(['write',kind,key,value]);return key==='external'},
    read(kind,key){logs[i].push(['read',kind,key]);return key==='saved'?{value:1}:undefined}
  }}));
  function call(method,...args){
    const expected=caches[0][method](...args),actual=caches[1][method](...args);
    assert.deepEqual(actual,expected);
    assert.deepEqual(logs[1],logs[0]);
    near(caches[0].stats(),caches[1].stats(),method,0);
    return actual;
  }
  call('read','ground',undefined);
  const data={pixels:new Float32Array([1,2]),flags:[true]};
  call('write','ground','a',data);
  data.pixels[0]=123;
  call('write','ground','b','cached');
  const copy=call('read','ground','a');
  if(copy)copy.pixels[0]=987;
  call('read','ground','a');
  call('write','ground','c',{vx:5});
  call('write','ground','a',shared);
  call('write','ground','d',cyclic);
  call('write','sky','external',new Uint8Array(400));
  call('read','ground','saved',()=>false);
  call('read','ground','saved',item=>item.value===1);
  call('clear');
}
const defaults=check('create');
assert.deepEqual(defaults[1].stats(),defaults[0].stats());
assert.equal(covered.size,5);
report();
