import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/kernels.mjs';
import {installKernelSessions} from '../web/portagents.mjs';

const A=original.KIT.world.kernels,B={}, {near,report}=suite('creator kernel sessions');
let installed=false;
const read=name=>{assert(installed);return name.split('.').reduce((a,b)=>a[b],original);};
installKernelSessions({ink(name){assert.equal(name,'portagents_kernels');return I;},original:read,load:read,
  provide(path,fn,{partial}){
    const key=path.split('.').pop();assert.equal(path,'KIT.world.kernels.'+key);assert(partial&&!B[key]);B[key]=fn;
  }});
installed=true;
function compare(run){
  const a=run(A),b=run(B);
  assert.deepEqual(b,a);near(a,b,'kernel',0);
}
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const kind='portagents-kernel-acc';
function create({failAt=-1},{allocate}){
  const state=allocate('data','Float64Array',4,'state');
  return {workPerSample:2,workPerBlock:1,process({start,end,input,output}){
    state[0]+=input.gain*(end-start);
    state[1]+=state[0];state[2]=end;
    if(start===failAt)throw Error('fault');
    output.value=state[0];
  }};
}
const spec={inputs:{gain:{type:'number',default:2}},outputs:{value:'number'},prepare:create,
  processing:{maxSamples:8,maxWork:11,maxBytes:1024,deadlineMs:1}};
const name=B.register(kind,spec);
assert.equal(name,'kernel.'+kind+'.v1');
compare(k=>fail(()=>k.register(kind,spec)));
compare(k=>fail(()=>k.register('bad id',spec)));
compare(k=>fail(()=>k.prepare('missing',2)));
compare(k=>Object.keys(k.graphOperations()));
assert.equal(B.operation(name),B.graphOperations()[name]);assert.equal(B.operation('unknown'),undefined);
assert(Object.isFrozen(B.operation(name)));
function session(k,config={},duration=0){
  let t=0;
  return k.prepare(kind,1,config,{clock:()=>t+=duration,seed:-2,dt:.01});
}
compare(k=>{
  const a=session(k,{},2),b=session(k),out=[a.snapshot(),a.advance(),a.advanceBlock({end:4,input:{gain:4}})];
  const x=a.processor,y=b.processor,prior=a.snapshot();
  out.push(k.processPair(x,y,2),a.snapshot(),b.snapshot());
  const transfer=k.prepareStateTransfer(x,y,[{from:'data',to:'data',count:2,target:1},{from:'data',to:'data',source:2,count:1}]);
  out.push(transfer.elements);transfer.copy();out.push(b.snapshot(),k.processPair(x,y,1),a.snapshot(),b.snapshot());
  out.push(a.restore(prior),a.snapshot(),k.processPair(x,y,7),k.processPair(x,y,9),x.report(),y.report());
  out.push(fail(()=>a.advanceBlock({start:0,end:10})),fail(()=>a.advance({tick:4})),a.snapshot());
  const z=session(k,{failAt:0});
  out.push(fail(()=>k.processPair(x,z.processor,1)),a.snapshot(),z.snapshot(),a.reset());
  for(const mapping of [[],[{from:'data',to:'data',count:0}],[{from:'bad',to:'data',count:1}],
    [{from:'data',to:'data',count:2},{from:'data',to:'data',target:1,count:1}]])
    out.push(fail(()=>k.prepareStateTransfer(x,y,mapping)));
  out.push(fail(()=>k.processPair(x,x,1)),fail(()=>k.processPair(x,y,0)));
  return out;
});
const basic='portagents-block-session';
B.register(basic,{inputs:{x:'number'},outputs:{value:'number',pulse:'event'},block:true,prepare(){
  const a=new Float64Array(1);
  return {reset(){a[0]=0;return {value:0,pulse:[]};},snapshot(){return {buffers:{a},data:{ok:true}};},
    restore({buffers}){a.set(buffers.a);},
    advance({random,time,input}){a[0]+=random('x')+time+input.x;return {value:a[0],pulse:[]};},
    advanceBlock({start,end,randomAt,eventAt,input}){
      a[0]+=randomAt(start,'x');
      return {value:a[0],pulse:[eventAt(start,.1,{type:'a'}),eventAt(end-1,input.x,{type:'b'})]};
    }};
}});
compare(k=>{
  const run=k.prepare(basic,1),out=[run.advance(),run.advanceBlock({end:5,input:{x:.8}}),run.snapshot()];
  out.push(run.advanceBlock({end:5}),fail(()=>run.advanceBlock({end:7,input:{x:1.5}})),run.snapshot());
  out.push(run.reset(),run.restore(out[2]),run.advance(),fail(()=>run.restore({...out[2],steps:-1})));
  return out;
});
compare(k=>{
  const op=k.operation(name),run=op.instantiate();
  const args={config:{},clock:{dt:.01},commands:[],checkpoint:{}};
  return [run(args,{time:.02}),run(args,{time:.04}),run({...args,clock:{tick:1}},{time:0}),
    fail(()=>run({...args,clock:{bad:1}},{time:.02}))];
});
report();
