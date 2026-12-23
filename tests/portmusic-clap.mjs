import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/clap.mjs';
import {installClap} from '../web/portmusic-clap.mjs';
const {near,report}=suite('CLAP scheduling');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const api={},ref=original.KIT.procedural.musicClap;
installClap(I,(path,fn,options)=>{
  const k=path.split('.').at(-1);
  assert.equal(options.partial,['events','render'].includes(k));api[k]=fn;
},read);
assert.equal(Object.keys(api).length,4);
const attempt=fn=>{try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}};
function compare(k,run){
  const a=attempt(()=>run(ref[k])),b=attempt(()=>run(api[k]));
  if(!a.error)assert.equal(b.error,undefined);
  near(a,b,k,0);assert.deepEqual(b,a,k);
  return b.value;
}
const raw={type:'external',plugin:'test'};
for(const x of [raw,{...raw,identity:'A',state:'encoded',parameters:{a:1}},{...raw,identity:'a'.repeat(257)},
  {...raw,plugin:'0'},{...raw,parameters:[]},{...raw,bad:0}])compare('patch',f=>f(x));
const note={time:.04,gate:.052,midi:69,frequency:440,velocity:.73};
const rich={...note,start:.034,fromFrequency:330,renderGain:.71,renderFade:{at:.035,duration:.015},
  play:{bend:15,glide:.02,vibrato:11,brightness:.2,curves:{pitchCents:[[0,5],[.43,95],[1,0]],gainDb:[[0,-1],[1,4]],
    amplitude:[[.03,.7],[.65,1]],pressure:[[0,.12],[.23,.76],[.98,.2]],breath:[[0,.1],[.2,.1],[.3,.8]]}}};
for(const row of [note,rich,{...note,frequency:470},{...note,play:{breath:0,brightness:0,pressure:1}},
  {...note,play:{curves:{amplitude:[[.01,0],[.8,1]]}}}])for(const step of [.0001,.005,.1]){
  const output=compare('expressionEvents',f=>{
    const calls=[];f(row,300,725,8000,step,(...a)=>calls.push(a));return calls;
  });
  assert.ok(output);
}
compare('expressionEvents',f=>f({...note,play:{curves:{amplitude:[]}}},320,721,8000,.005,()=>{}));
const options={sampleRate:8000,end:.2,gateEnd:.17,stop:1600,tail:320,dialect:'clap'};
const notes=[note,rich,{...rich,choke:.0801},{...note,time:.092},{...note,time:.2},{...note,velocity:0},
  {...note,gate:0},{...note,time:-.001,gate:.002}];
for(const dialect of ['clap','midi','other'])for(const rows of [notes,[note,note],[note,rich],[note,{...note,time:.092}],[]]){
  const output=compare('events',f=>f(rows,{...options,dialect,tails:[{startTime:.1,endTime:.14,seconds:.012,fadeSeconds:.003}]}));
  if(dialect!=='midi')assert.ok(output);
}
const tempoMap={tempo:600,swing:.58,origin:-.028,changes:[{beat:1,tempo:510},{beat:2,tempo:510}]};
const clock=original.KIT.procedural.musicTiming.compile(tempoMap);
for(const unit of ['seconds','samples','beats']){
  const output=compare('render',f=>{
    const calls=[];
    const adapter={describe(request){calls.push(request);return {latency:2,tail:110,sidechain:false,parameters:{gain:{min:0,max:2,automatable:true}},identity:'test',notes:'clap'};},
      render(request){calls.push(request);return new Float64Array(request.frames*2);}};
    const host={adapters:{clap:adapter}};
    const result=f({host,clock,arrangement:{score:{tempoMap}}},ref.patch({...raw,parameters:{
      gain:{unit,points:[{at:0,value:.1},{at:unit==='samples'?20:.00001,value:.3},{at:unit==='samples'?40:1,value:.6}]}}}),notes,options);
    return {calls,result};
  });
  assert.ok(output);
  assert.ok(output.calls[1].transport.changes.length>1);
}
compare('render',f=>f({clock,arrangement:{score:{}}},ref.patch(raw),notes,options));
report();
