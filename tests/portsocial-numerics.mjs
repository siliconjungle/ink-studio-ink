import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/numerics.mjs';
import {crossings} from '../web/portsocial-crossings.mjs';
import {rootSolver} from '../web/portsocial-solvers.mjs';
const W=original.KIT.world,s=suite('world root and rate crossings');
const ref=W.signalCrossings,port=crossings(I,original.KIT);
function run(f){try{return f();}catch(e){return {error:[e.name,e.message]};}}
function same(a,b,label){
  assert.deepStrictEqual(b,a,label);
  s.near(a,b,label,0);
}
function solve(fn,bracket,options){
  const execute=root=>{
    const calls=[];
    const result=run(()=>root(fn&&((x)=>{calls.push(x);return fn(x);}),bracket,options));
    return {result,calls};
  };
  same(execute(W.solvers.root),execute(rootSolver(I)),'root');
}
for(const fn of [x=>x-1,x=>x*x-2,x=>Math.sin(x),x=>Math.exp(x)-3,x=>x?NaN:-1,x=>x===0||x===2?x-1:NaN,
  x=>-0,x=>NaN,x=>x===2?-0:-1,x=>x===0?-1:1,()=>{throw Error('user');},null]){
  for(const options of [{},{history:true,maxEvaluations:2},{fTolerance:2},{xTolerance:3},{history:true,maxEvaluations:32}]){
    solve(fn,new Float64Array([0,2]),options);
  }
}
solve(x=>x===1?-1:1,[1,1+Number.EPSILON],{xTolerance:0,relativeXTolerance:0});
solve(x=>x,[-Infinity,1]);solve(x=>x,[2,1]);solve(x=>x,[0,1],{history:'yes'});
for(let i=0;i<16;i++){
  const target=s.random()*5;
  solve(x=>x*x-target,[-1,5],{history:true});
}
const rb=ref.filterBank(),pb=port.filterBank();
for(const args of [[2,33,.8],[1.5,25,.7],[4,65,.4],[3,13,1],[2,1,.75],[1,9,0],[1,300000,.8]]){
  const a=run(()=>rb.get(...args)),b=run(()=>pb.get(...args));
  same(a,b,'filter '+args);
  if(!b.error){assert.equal(pb.get(...args),b);assert.ok(Object.isFrozen(b));}
}
const schedule={subdivision:4,rates:{a:{every:1,substeps:2},b:{every:1,substeps:1}}};
function compile(api,edge,combo=true,plan=schedule){
  return api.compile({from:'src',to:'dst',...edge},plan,'a','b',combo,api.filterBank());
}
for(const sample of ['decimate','fractional-delay','interpolate']){
  for(const delay of [0,.125,.25,.75,1,3,-1,NaN,3601,undefined]){
    for(const combo of [true,false]){
      const edge={sample,delay};
      const a=run(()=>compile(ref,edge,combo)),b=run(()=>compile(port,edge,combo));
      same(a,b,'compile '+sample+' '+delay);
      if(!a.error){
        assert.ok(Object.isFrozen(b));
        same(ref.describe({crossing:a}),port.describe({crossing:b}),'describe');
      }
    }
  }
}
for(const filter of [{taps:4},{taps:9,cutoff:.5},{cutoff:1},{unknown:true},null]){
  const edge={sample:'decimate',filter};
  same(run(()=>compile(ref,edge)),run(()=>compile(port,edge)),'options');
}
function history(api,type,trace){
  const value=x=>type==='number'?x:[x,x*.5,-x];
  const edges=[{sample:'decimate',filter:{taps:9}},{sample:'fractional-delay',delay:.25},{sample:'interpolate'}]
    .map(spec=>({from:'src',crossing:compile(api,spec)}));
  const bound=api.bind(edges,{outputs:{src:{type}}},4),saved=bound.seed({src:value(-1)},trace?{src:'initial'}:null);
  assert.ok(Object.isFrozen(saved));
  const parsed=[],parse=(...args)=>parsed.push(args);
  if(!trace)bound.validate(saved,parse,0,false);
  const invalid=run(()=>bound.validate({},parse,0,trace));
  let at=0;
  const state=bound.begin(saved,1,trace?{publication:()=>++at}:null);
  state.publish('ignored',0);
  const samples=[];
  for(let i=1;i<=16;i++){
    state.publish('src',value(i));
    for(const edge of edges)samples.push(state.sample(edge,2*i,trace));
  }
  const checkpoint=state.finish();
  if(!trace)bound.validate(checkpoint,parse,8,false);
  const resumed=bound.begin(checkpoint,9,trace?{publication:()=>++at}:null);
  resumed.publish('src',value(17));
  return {capacity:bound.capacity,saved,invalid,parsed,samples,checkpoint,
    next:edges.map(edge=>resumed.sample(edge,34,trace)),after:resumed.finish(),
    error:run(()=>resumed.sample(edges[0],900,trace))};
}
for(const type of ['number','vec3'])for(const trace of [false,true])same(history(ref,type,trace),history(port,type,trace),'history');
for(const crossing of [{},{slots:3,latencyTicks:0},{sourceStride:1,targetStride:2,slots:2,latencyTicks:.25}]){
  same(ref.describe({crossing}),port.describe({crossing}),'partial descriptions');
}
function causal(api){
  const crossing=compile(api,{sample:'interpolate'});
  const binding=api.bind([{crossing,from:'src'}],{outputs:{src:{type:'number'}}},4);
  const parsed=[];
  const saved={src:{initial:0,initialCause:'c.0.0',values:[1,2],causes:['c.1.0','c.1.1']}};
  const validate=()=>binding.validate(saved,(...args)=>parsed.push(args),1,true);
  const result=run(validate);
  saved.src.causes[0]='invalid';
  return {result,parsed,invalid:run(validate)};
}
same(causal(ref),causal(port),'causal validation');
same(ref.bind([],{},1),port.bind([],{},1),'empty');
s.report();
