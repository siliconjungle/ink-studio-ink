import assert from 'node:assert/strict';
import {mock} from 'node:test';
import fs from 'node:fs';
import {createHash} from 'node:crypto';
import studio from 'ink-studio';
import {suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/wav.mjs';
import {installWav} from '../web/portmusic-wav.mjs';
const {near,report,number}=suite('RIFF PCM, floating point and Broadcast Wave');
const api={};
installWav(I,(path,fn,{partial})=>{
  assert.equal(partial,path!=='studio.encodeWav');
  api[path.slice(7)]=fn;
});
assert.equal(Object.keys(api).length,3);
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
function compare(k,...args){
  const a=attempt(()=>studio[k](...args)),b=attempt(()=>api[k](...args));
  near(a,b,k,0);assert.deepEqual(b,a);return b.value;
}
const encode=(...args)=>compare('encodeWav',...args),decode=(...args)=>compare('decodeWav',...args);
const mono={sampleRate:44100,channels:1,samples:[-1,-.5,-0,.5,1]};
const bwf={description:'Take 3',originatorReference:'AB',date:'2020-01-02',time:'23:59:00',timeReference:2n**64n-1n};
for(const encoding of ['pcm8','pcm16','pcm24','pcm32','float32','float64']){
  for(const channels of [1,2,3,6]){
    const source={...mono,channels,samples:Float64Array.from({length:channels*37},(_,i)=>
      mono.samples[i]??(i<10?(i-7.5)/128:number()))};
    const options={encoding,...(encoding.startsWith('pcm')&&channels!==2&&{bwf})};
    const bytes=encode(source,options);
    assert.ok(Buffer.isBuffer(bytes));
    assert.equal(decode(bytes,{metadata:true}).samples.length,source.samples.length);
    const padded=Buffer.concat([Buffer.alloc(2),bytes]);
    decode(new Uint8Array(padded.buffer,padded.byteOffset+2,bytes.length));
  }
  assert.equal(decode(encode({...mono,samples:[]},{encoding})).samples.length,0);
}
decode(encode({...mono,samples:Float32Array.from({length:4103},()=>number())}));
for(const samples of [[1.1],[-Infinity],[NaN],[undefined],[1n],new DataView(new ArrayBuffer(2))])encode({...mono,samples});
for(const source of [undefined,{}, {...mono,channels:2},{...mono,sampleRate:0}])encode(source);
for(const options of [{encoding:'bad'},{encoding:'float64',bwf},{bwf:null},{bwf:{time:'24:00:00'}},
  {bwf:{timeReference:-1n}},{bwf:{timeReference:'18446744073709551616'}},{bwf:{description:'é'}}])encode(mono,options);
const bytes=encode(mono);
for(const source of [undefined,[],new Uint8Array(12),bytes.subarray(0,15)])decode(source);
for(const [pos,value] of [[4,1],[4,5],[16,99],[16,8],[20,5],[28,0],[40,9]]){
  const bad=Buffer.from(bytes);bad.writeUInt32LE(value,pos);decode(bad);
}
const multi=Buffer.concat([bytes,bytes.subarray(36)]);
multi.writeUInt32LE(multi.length-8,4);
assert.equal(decode(multi).samples.length,10);
const ext=encode({...mono,channels:5});
ext[48]=1;decode(ext);
const floating=encode(mono,{encoding:'float64'});
for(const value of [2,-2,NaN,Infinity]){
  floating.writeDoubleLE(value,floating.length-8);
  decode(floating);decode(floating,{preserveFloatRange:true});
}
// In-memory file fixture exercises both read implementations with identical
// data and hash checks without leaving generated audio in the checkout.
const file=Symbol('fixture'),sha256=createHash('sha256').update(bytes).digest('hex');
const {statSync,readFileSync}=fs;
try{
  mock.method(fs,'statSync',(p,...rest)=>p===file?{size:bytes.length}:statSync(p,...rest));
  mock.method(fs,'readFileSync',(p,...rest)=>p===file?bytes:readFileSync(p,...rest));
  assert.equal(compare('readWav',file,{sha256}).samples.length,5);
  compare('readWav',file,{sha256:'bad'});
  compare('readWav',file);
}finally{mock.restoreAll();}
report();
