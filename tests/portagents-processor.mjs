import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/processor.mjs';
import {installProcessor} from '../web/portagents.mjs';

const {near,report}=suite('prepared world kernels'),W=original.KIT.world;
const installed={};
installProcessor({ink(name){assert.equal(name,'portagents_processor');return I;},provide(path,fn,{partial}){
  const [, ,group,key]=path.split('.');
  assert.equal(partial,key==='create');
  assert.equal(typeof W[group][key],'function');
  assert(!installed[key]);
  installed[key]=fn;
}});
function attempt(call){
  try{return {value:call()};}catch(e){return {error:[e.name,e.message]};}
}
function compare(key,call){
  const expected=attempt(()=>call((W.kernelProcessing[key]??W.kernels[key])));
  const actual=attempt(()=>call(installed[key]));
  assert.deepEqual(actual,expected,key);
  near(expected,actual,key,0);
  return actual.value;
}
const capacity={maxSamples:10,maxWork:14,maxBytes:128,deadlineMs:2};
for(const patch of [{},{maxSamples:0},{maxSamples:11},{maxWork:1.25},{maxBytes:67108865},{maxBytes:0},
  {deadlineMs:undefined},{deadlineMs:null},{deadlineMs:60000},{deadlineMs:Infinity},{deadlineMs:0},{extra:1}])
  compare('limits',fn=>fn({...capacity,...patch},10));
assert(Object.isFrozen(installed.limits(capacity,10)));
const saved=buffers=>({format:'ink-studio/kernel-state',version:1,buffers});
for(const Type of [Float32Array,Float64Array,Uint8ClampedArray,Int16Array,Uint32Array,Int8Array]){
  const values=new Type([1,-2,3,4]);
  const row={type:Type.name,length:4,base64:Buffer.from(values.buffer).toString('base64')};
  for(const buffers of [{},{data:row,copy:row},{prototype:row},{'bad/id':row},{_9:row},{a:{...row,base64:'aa=='}},
    {data:{...row,length:9000000}},{a:{...row,length:-1}}]){
    compare('stateBytes',fn=>fn(saved(buffers)));
    compare('inspectBuffers',fn=>fn(saved(buffers)));
  }
}
compare('inspectBuffers',fn=>fn(saved({data:{type:'Float32Array',length:1,base64:'AADAfw=='}})));
compare('inspectBuffers',fn=>fn(null));

function scenario(create,seed,mode){
  const events=[],log=[];
  let now=0,action='normal',late,ctx;
  const spec={inputs:{x:{type:'number',default:1}},outputs:{y:{type:'number',default:0}},processing:capacity,
    prepare(config,{allocate}){
      late=allocate;
      const x=allocate('x','Float64Array',2,'state'),out=allocate('y','Uint8Array',2,'output');
      allocate('scratch','Uint8Array',mode==='large'?1000:2);
      if(mode==='duplicate')allocate('x','Float64Array',1);
      return {workPerBlock:2,workPerSample:mode==='expensive'?13:2,
        reset(staged){staged.y=3;},
        process(context){
          ctx=context;
          x[0]+=context.input.x;
          out[1]++;
          events.push([context.start,context.end,context.dt,context.randomAt(context.start),
            context.randomAt(2**38+123,3),context.randomAt(-12,-7)]);
          if(action==='fault')throw Error('hook failure');
          if(action==='bad-return')return 1;
          if(action==='refuse')events.push([context.charge(14),context.charge(0)]);
          else if(action==='charge')events.push(context.charge(1));
          context.output.y=action==='invalid'?NaN:x[0];
          now+=action==='slow'?4:1;
        }};
    }};
  const session=create(spec,{id:'κ😀',seed,dt:.25},{arrays:{Uint8Array,Float64Array},maxStateBytes:mode==='tiny'?0:32,
    clock:()=>{if(action==='clock')throw Error();return now;}});
  function run(call){
    log.push([attempt(call),session.report(),session.position(),session.output.y,[...session.state.x],[...session.buffers.y]]);
  }
  run(()=>late('z','Uint8Array',2));
  for(const count of [-1,0,11,7,1.1,'2',1])run(()=>session.process(count));
  run(()=>session.reset());
  run(()=>session.install({x:[3,2]},{y:5},50));
  run(()=>session.process(2,true));
  run(()=>session.rollbackLast());
  run(()=>session.rollbackLast());
  run(()=>ctx.charge(1));
  for(action of ['charge','refuse','fault','invalid','bad-return','slow','clock'])run(()=>session.process(3));
  session.input.x=NaN;
  run(()=>session.process(1));
  return {events,log};
}
for(const mode of ['normal','large','duplicate','tiny','expensive']){
  for(const seed of [undefined,0,123,-12]){
    const result=compare('create',fn=>scenario(fn,seed,mode));
    if(mode==='normal')assert(result.events.length>=8);
  }
}
// Hooks can observe a pending request and attempt a forbidden reentrant call.
// Invalid timings should leave existing averages unchanged.
for(const duration of [0,2,3,-1,NaN,Infinity]){
  const result=compare('create',fn=>{
    const calls=[];
    let clock=0,session;
    const spec={processing:capacity,inputs:{},outputs:{flag:{type:'bool',default:false}},
      prepare(){return {workPerSample:0,process(ctx){
        calls.push(session.report(),attempt(()=>session.process(1)),attempt(()=>session.reset()),
          attempt(()=>ctx.charge(-1)),attempt(()=>session.rollbackLast()));
        ctx.output.flag=true;
        clock+=duration;
      }};}};
    session=fn(spec,{id:'s',dt:1,seed:2},{arrays:{},maxStateBytes:8,clock:()=>clock});
    calls.push(session.report(),session.process(4,true),session.report());
    session.rollbackLast();
    calls.push(session.output.flag,session.report(),session.process(Number.MAX_SAFE_INTEGER),session.report());
    return calls;
  });
  assert(result);
}
report();
