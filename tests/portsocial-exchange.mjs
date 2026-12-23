import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/exchange.mjs';
import {exchanges} from '../web/portsocial-exchange.mjs';
const W=original.KIT.world,port=exchanges(I,original.KIT),s=suite('world transfers and coupled settlement');
function attempt(fn){
  try{return {value:fn()};}catch(error){return {error:[error.name,error.message]};}
}
function compare(label,fn){
  const a=attempt(()=>fn(W)),b=attempt(()=>fn(port));
  assert.deepStrictEqual(b,a,label);s.near(a,b,label,0);return b.value;
}
for(const type of ['number','integer','vec2','vec3','bad']){
  for(const value of [null,undefined,0,-2,1.2,Infinity,2**53,'2',[],[1,2],[-2,null],[1,2,3],[0,1,NaN],new Float32Array(2)]){
    for(const bound of [false,true])compare('components',api=>api.transfers.components(value,type,bound));
    compare('shape',api=>api.transfers.shape(type,value));
    for(const limits of [{},{min:null},{max:0},{min:-5,max:1},{min:[-2,null],max:[1,2]}])
      compare('balance',api=>api.transfers.balanceOf({type,name:'x'},{balance:value,...limits}));
  }
}
const vector=[2,4];
assert.equal(port.transfers.shape('vec2',vector),vector);
assert.equal(port.transfers.components(vector,'vec2'),vector);
function setup(type='number',options={}){
  const {same,broken,restricted,min,max}=options,calls=[];
  const account=key=>({type,resource:'heat',units:'J',ownerOnly:!!restricted,
    read(state){calls.push('read '+key);return {balance:state[key],min,max};},
    observe(state,timing){return {delta:timing.dt};},
    write(state,value){
      calls.push(['write',key,value]);
      if(key==='b'&&broken==='throw')throw Error('write failed');
      if(key==='b'&&broken==='ignored')return state;
      return {...state,[key]:value};
    }});
  const systems={source:{accounts:{a:account('a')},requestTransfers(){},receiveTransfers(){}},
    dest:{accounts:{},requestTransfers(){}}};
  const destination=same?'source':'dest';
  systems[destination].accounts.b=account('b');
  const from='source/a',to=destination+'/b';
  const state=(a,b)=>same?{source:{a,b}}:{source:{a},dest:{b}};
  return {systems,from,to,state,calls};
}
function settle(api,type,a,b,amount,mode,options){
  const {systems,from,to,state,calls}=setup(type,options);
  const plan=api.transfers.bind(systems),states=state(a,b),before=structuredClone(states);
  assert.equal(plan,api.transfers.bind(systems));
  assert.ok(Object.isFrozen(plan));
  const request={from,to,amount,mode,id:'batch'};
  const preview=plan.preview(states,request,'pump');
  const result=attempt(()=>plan.settle(states,request,5,'pump',v=>Object.freeze(v)));
  if(result.error||result.value.status==='blocked')assert.deepStrictEqual(states,before);
  if(result.value)plan.validateReceipts([result.value],5);
  plan.validateBalances(states);
  const checks=[null,[],[{}],...['bad','full','partial','blocked'].map(status=>[{...result.value,status}])];
  const errors=checks.map(rows=>attempt(()=>plan.validateReceipts(rows,5)));
  return {calls,preview,result,states,errors,producers:plan.producers,description:plan.describe(),
    observed:plan.observe(states,to,{dt:.25}),absent:plan.inspect(states,'absent')};
}
for(const mode of ['partial','exact'])for(const options of [{},{same:true},{restricted:true},{broken:'throw'},{broken:'ignored'},
  {same:true,broken:'ignored'},{min:0,max:10}]){
  for(const type of ['number','integer'])for(const [a,b,amount] of [[5,2,1],[5,2,13],[9,8,4],[2,8,5],[0,1,1],
    [1e20,1,1],[Number.MAX_SAFE_INTEGER,1,1],[1,Number.MAX_SAFE_INTEGER,2],[.1,.2,.05],[5,1,0],[5,2,-1]]){
    const result=compare('scalar transaction',api=>settle(api,type,a,b,amount,mode,options));
    if(a===5&&amount===1)assert.ok(result);
  }
}
for(const [a,b,amount] of [[Number.MAX_VALUE,1,1e-300],[1,Number.MAX_VALUE,1],[Number.MIN_VALUE,0,Number.MIN_VALUE]]){
  const tx=compare('precision',api=>settle(api,'number',a,b,amount,'partial',{}));
  assert.ok(tx);
}
for(const type of ['vec2','vec3']){
  const count=type==='vec2'?2:3;
  const values=()=>Array.from({length:count},()=>Math.floor(s.random()*11)-5);
  for(let i=0;i<64;i++){
    const a=values(),b=values(),amount=values();
    amount[0]=i%2?-3:1;
    const options={min:Array(count).fill(-5),max:Array(count).fill(5),same:i%3===0};
    assert.ok(compare('vector transaction',api=>settle(api,type,a,b,amount,i%5?'partial':'exact',options)));
  }
}
for(const systems of [{a:{requestTransfers:false}},{a:{accounts:{b:{}}}},{b:{accounts:1}}])
  compare('invalid provider',api=>api.transfers.bind(systems));
function coupled(api,iteration,initial,extra={},kind='number',law='proportional'){
  const {systems,from,to,state,calls}=setup(kind);
  const plan=api.transfers.bind(systems),states=state(...initial);
  const config={law,iteration,links:{hot:{from,to,tolerance:1e-8,relativeTolerance:.001}},...extra};
  const solver=api.transferCoupling.create(config,plan);
  const before=structuredClone(states);
  const boundary={tick:4,dt:.25,requester:'solver',root:Object.freeze};
  const result=attempt(()=>solver.solve(states,boundary));
  assert.deepStrictEqual(states,before);
  const disabled=solver.solve(states,{...boundary,enabled:false});
  const invalid=attempt(()=>solver.solve(states,{...boundary,tick:0}));
  const posted=result.value?.requests.map(request=>plan.settle(states,request,4,'solver',Object.freeze));
  return {describe:solver.describe,calls,states,posted,disabled,invalid,result};
}
for(const onLimit of ['accept','reject','error'])for(const relaxation of [1,.65,.25]){
  for(const maxIterations of [1,8,24])for(const initial of [[8,0],[1,8],[5,5]]){
    const trial=compare('coupling',api=>coupled(api,{onLimit,relaxation,maxIterations},initial));
    assert.ok(trial);
    if(initial[0]===initial[1])assert.equal(trial.result.value.report.status,'converged');
    if(maxIterations===1&&initial[0]!==initial[1]&&onLimit==='error')assert.match(trial.result.error[1],/did not converge/);
  }
}
for(const patch of [{revision:2},{law:'unregistered'},{parameters:{gain:0}},{iteration:{maxIterations:0}},
  {links:{}},{iteration:{relaxation:1.1}},{links:{x:{from:'bad',to:'bad'}}}])
  compare('invalid law',api=>coupled(api,{},[1,2],patch));
const pair={from:'source/a',to:'dest/b'};
for(const onLimit of ['accept','reject','error']){
  const multi=compare('ordered trial settlements',api=>coupled(api,{maxIterations:4,relaxation:.5,onLimit},[4,1],
    {links:{z:{...pair,mode:'exact'},a:{...pair,tolerance:.01}},parameters:{gain:4}}));
  assert.ok(multi);
}
const law=()=>({link})=>{const {from,to}=link('hot');return {hot:from.balance.map((v,i)=>(v-to.balance[i])*.1)};};
assert.equal(port.transferCoupling.registerLaw('testVector',law,{revision:2}),'testVector');
for(const revision of [2,-1,0,Infinity,1.5])compare('law registration',api=>api.transferCoupling.registerLaw('testVector',law,{revision}));
const vectors=compare('custom vector law',api=>coupled(api,{maxIterations:32},[[10,-2],[1,4]],{revision:2},'vec2','testVector'));
assert.equal(vectors.result.value.report.status,'converged');
W.transferCoupling.registerLaw('legacyZero',()=>()=>({hot:0}));
assert.ok(compare('host registry',api=>coupled(api,{},[1,2],{},'number','legacyZero')));
s.report();
