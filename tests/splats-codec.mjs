import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/codec.mjs';
import {installCodec} from '../web/splats-codec.mjs';

const {near,report}=suite('KIT.procedural.splatCodec');
const reference=original.KIT.procedural.splatCodec,actual={};
installCodec({provide(path,fn){
  assert.ok(path.startsWith('KIT.procedural.splatCodec.'));
  actual[path.split('.').at(-1)]=fn;
}},I);
for(const n of [0,1,2047,2048,2049,4_000_000])near(reference.maxEncodedBytes(n),actual.maxEncodedBytes(n));

function check(data,count,options){
  const bytes=reference.encode(data,count,options);
  assert.deepEqual(actual.encode(data,count,options),bytes);
  const padded=new Uint8Array(bytes.length+5);
  padded.set(bytes,3);
  const result=actual.decode(padded.subarray(3,3+bytes.length),{expectedCount:count});
  const expected=reference.decode(bytes);
  near(expected.count,result.count);
  assert.ok(result.data instanceof Float32Array);
  assert.deepEqual(new Uint32Array(result.data.buffer),new Uint32Array(expected.data.buffer));
  return bytes;
}
for(const n of [0,1,4,5,17,2049]){
  const rows=new Float32Array(16*n+3).subarray(3);
  const words=new Uint32Array(rows.buffer,rows.byteOffset,rows.length);
  for(let i=0;i<n;i++){
    rows[16*i]=i%2?1:i/n;
    rows[16*i+1]=i===1?-0:i;
    rows[16*i+2]=i*131071;
    words[16*i+7]=i%2?0x7fc00042:0x80000000;
  }
  check(rows,undefined,{maxCovarianceError:0});
  if(n===17)check(rows,11,{maxPositionError:0});
}

// Diagonal and rotated axial ellipsoids plus one indefinite tensor.
const rows=new Float32Array(16*17);
for(let i=0;i<17;i++){
  const p=i+1,t=i%2?p:-p/2;
  const [x,y,z]=i%3?[0.6,0,0.8]:[0,1,0];
  rows.set([p+t*x*x,t*x*y,t*x*z,0,p+t*y*y,t*y*z,p+t*z*z],16*i+4);
}
rows[4]=-9;
const packed=check(rows);
const tag=8+4*5;
assert.equal(packed[tag],3);
check(rows,17,{maxCovarianceError:0});
function invalid(key,...args){
  let error;
  try{reference[key](...args);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>actual[key](...args),{name:error.name,message:error.message});
}
for(const n of [0,7,8,9,tag+1,tag+4,packed.length-1])invalid('decode',packed.slice(0,n));
for(const [offset,value] of [[0,0],[8,4],[tag+3,128],[tag+4+2*16,64]]){
  const bad=packed.slice();
  bad[offset]=value;
  invalid('decode',bad);
}
invalid('decode',new Uint8Array([...packed,0]));
invalid('decode',packed,{maxRows:16});
invalid('decode',packed,{expectedCount:18});
invalid('encode',rows,18);
invalid('encode',rows,17,{maxCovarianceError:0.1});
invalid('encode',rows,17,{maxPositionError:NaN});
rows[0]=Infinity;
invalid('encode',rows);
invalid('maxEncodedBytes',4_000_001);
report();
