import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/story.mjs';
import {stories} from '../web/portsocial-story.mjs';

const W=original.KIT.world,port=stories(I,original.KIT),s=suite('story stages and windows'),seen=new Set();
function run(fn,args){
  try{return {value:fn(...args)};}catch(error){return {error:[error.name,error.message]};}
}
function test(group){
  return (name,...args)=>{
    const a=run(W[group][name],args),b=run(port[group][name],args);
    assert.deepStrictEqual(b,a,group+'.'+name);
    s.near(a,b,name,0);
    seen.add(group+'.'+name);
    return b.value;
  };
}
const b=test('storyBeats'),d=test('storyDecisions'),c=test('storyChildren'),st=test('storyStages'),t=test('storyTriggers');
for(const seconds of [.3,.31,0,1.1,-1,NaN,Infinity,1e12])for(const round of [Math.ceil,Math.floor,Math.round]){
  t('ticks',seconds,.1,round);
  for(const api of [b,d])api('compile',{a:{beat:{kind:'rush',for:seconds},decision:{mode:'intervene',for:seconds}},b:{}},.1);
}
assert.equal(t('ticks',.3,.1,()=>{throw Error('must snap');}),3);
const stage={objectives:{must:{},extra:{optional:true},pick:{optional:true,type:'choose',params:{options:{red:{}}}}},
  next:{go:{stage:'end'},exit:{outcome:'lost'},auto:{stage:'end',auto:true}},
  beat:{kind:'rush',for:.3,otherwise:'exit',resolve:['auto','go']},decision:{mode:'intervene',for:.3}};
const stages={start:stage,end:{next:{finish:{outcome:'won'}}}};
const beats=b('compile',stages,.1),decisions=d('compile',stages,.1),beat=beats.start,policy=decisions.start;
assert.equal(beat.windowTicks,3);
assert.equal(policy.windowTicks,3);
const initial=b('initial',beat);
for(const branch of ['auto','exit','go','other'])b('controlled',beat,branch);
b('controlled',undefined,'go');
for(const elapsedTicks of [-1,0,1,2,3,4,1.2]){
  const current={beat:{...initial,elapsedTicks},enteredAt:1};
  for(const resolution of [undefined,'go','auto']){
    const calls=[];
    const step=b('step',beat,current,id=>{calls.push(id);return id===resolution;});
    assert.deepEqual(calls.slice(0,calls.length/2),calls.slice(calls.length/2));
    if(elapsedTicks===3)assert.equal(step.beat,current.beat);
    b('valid',beat,current,5,()=>false);
    b('valid',beat,{...current,branch:step.branch,reason:step.reason,beat:{...step.beat,by:step.by}},6,id=>id===resolution);
  }
}
const opening=d('advance',policy,{},2,()=>true);
assert.equal(opening.event,'story-decision-opened');
assert.equal(d('advance',policy,{},2,()=>false),null);
let window=opening.window;
for(let i=0;i<=3;i++){
  d('describeWindow',policy,window);
  const change=d('advance',policy,{intervention:window},3+i,()=>{throw Error('unexpected ready');});
  for(const config of [undefined,policy,{mode:'autonomous'},{mode:'manual'}]){
    d('playerBlocker',config,window);d('playerBlocker',config,undefined);
    for(const by of ['player','autonomous','fallback']){
      const decision=d('proof',config,by);
      const visit={enteredAt:1,decision,intervention:window,reason:'intervention-window-elapsed'};
      d('valid',config,visit,6,true);
      d('valid',config,{enteredAt:1,intervention:window},6,false);
    }
  }
  if(change)window=change.window;
}
assert.equal(window.closedAt,5);
const child=(to,tick=4)=>({transitions:[{from:null,to,tick,reason:'done',outcome:'won'}]});
const rows={a:child('completed'),b:child('active'),c:child('failed',3)};
const read=id=>rows[id],branch={requiresChildren:{a:{outcome:'won'},c:{status:'failed'}}};
for(const x of [undefined,null,...Object.values(rows),child('withdrawn'),child('expired')])c('result',x);
for(const wait of [{any:['a','b']},{all:['a','b']},{all:['c','b','a']},undefined]){
  const group={children:{open:['b','a'],wait},next:{go:branch}};
  const captured=c('capture',group,branch,read);
  assert.equal(captured.a.status,'completed');
  c('inspect',group,read);
  c('opened',group,{visit:2,enteredAt:1},read,()=>({visit:1}));
  c('opened',group,{visit:2,enteredAt:1},read,()=>undefined);
  for(const children of [captured,{}, {...captured,a:{status:'expired'}},{...captured,b:{status:'completed'}},{c:captured.c}]){
    c('gate',group,branch,children);
    for(const leftAt of [2,4,5])c('validResults',group,branch,{children,leftAt},read);
  }
  st('eligibility',group,branch,{},read);
}
for(let n=0;n<45;n++){
  const keys=['a','prefix','π','a0','0','a1','prefix-more','𐀀','\ue000','x','a'];
  const ids=Array.from({length:n},()=>keys[Math.floor(s.random()*keys.length)]);
  const stage={children:{open:ids,wait:{all:ids.slice(3)}},next:{x:{requiresChildren:{a:{},b:{}}}}};
  for(const method of ['capture','inspect']){
    const call=api=>{
      const calls=[],lookup=id=>{calls.push(id);return {transitions:[{to:'completed',tick:3,reason:id}]};};
      const result=api.storyChildren[method](stage,...(method==='capture'?[stage.next.x]:[]),lookup);
      return {result,calls};
    };
    const a=call(W),b=call(port);
    assert.deepStrictEqual(b,a);s.near(a,b,method,0);
  }
}
c('inspect',{next:{}},read);
c('capture',{}, {},read);
c('opened',{children:{open:['x']}},{enteredAt:4},()=>({transitions:[{from:null,tick:3,deadline:{clock:'world'}}]}),()=>null);
const args={stage:'start',visit:1,reason:'go',branch:'go',objective:'must',result:'completed'};
for(const action of ['story-select','story-choose','story-objective']){
  for(const patch of [{},{visit:0},{stage:'x'},{branch:'x'},{objective:'x'},{result:'invalid'},
    {objective:'pick',option:'red'},{objective:'pick',option:'blue'},{objective:'extra',result:'skipped'}]){
    st('checkAction',action,stages,{...args,...patch});
  }
}
for(const target of [{stage:'abc'},{outcome:'won'},{stage:null,outcome:'x'},{}])st('targetOf',target);
for(const rule of [{},{requires:['extra']},{requiresFailed:['must']},{requiresChoice:{pick:'red'}},
  {requires:['must'],requiresFailed:['extra'],requiresChoice:{pick:'blue'}}]){
  for(const result of [undefined,'completed','failed','skipped']){
    st('eligibility',stage,rule,{must:{result},pick:{receipt:{option:'red'}}},read);
  }
}
const def={info:{stage:'start'},stages,evidence:new Map(),decisions:{},beats:{},outcomes:{won:{}}};
const flow=st('initial','start',1,{}),withBeat=st('initial','start',1,beats);
assert.deepEqual(withBeat.current.beat,initial);
assert.equal(st('clearProgress',flow),flow);
const progress={...flow,current:{...flow.current,progress:{must:{since:1,tick:2}}}};
st('clearProgress',progress);
const credit={agent:'a',system:'grid',generation:1};
const confirmed=st('confirm',progress,new Map([['must',{state:{field:'x'}}]]),2,()=>[],()=>({probe:()=>({status:'ok',value:1})}),credit);
assert.equal(confirmed.changes.must.credit,credit);
assert.equal(st('confirm',flow,new Map(),2).flow,flow);
const advance=(action,base,patch={},definition=def)=>st('advance',action,definition,base,{...args,...patch},3,read);
advance('story-choose',flow);
advance('story-choose',withBeat,{}, {...def,beats});
advance('story-choose',flow,{}, {...def,decisions});
advance('story-choose',flow,{visit:2});
advance('story-objective',flow,{result:'skipped'});
advance('story-select',progress,{objective:'pick',option:'red'});
const resolved=advance('story-objective',flow).flow;
advance('story-objective',resolved);
const next=advance('story-choose',resolved).flow;
assert.equal(next.current.stage,'end');
const end=advance('story-choose',next,{stage:'end',visit:2,branch:'finish'}).flow;
assert.equal(end.current,null);
const overflow=advance('story-choose',{...resolved,route:Array(64).fill(next.route[0]),dropped:3}).flow;
assert.equal(overflow.dropped,4);
assert.equal(overflow.route.length,64);
const status={to:'completed',tick:3,reason:'go',outcome:'won'};
for(const saved of [flow,resolved,next,end,{...end,dropped:1},{...end,route:[]}]){
  const state=saved.current?{to:'active'}:status;
  st('validate',saved,def,state,4,1,Boolean,'bad',read,()=>null);
  if(saved===end||saved===flow)port.storyStages.validate(saved,def,state,4,1,Boolean,'bad',read,()=>null);
}
for(const activation of [1,undefined,'1',NaN,null,0,2])
  st('validate',end,def,status,4,activation,Boolean,'bad',read,()=>null);
for(const patch of [{visit:1},{enteredAt:2},{enteredAt:4},{stage:'start'},{leftAt:2},{target:null}]){
  const route=[end.route[0],{...end.route[1],...patch}];
  st('validate',{...end,route},def,status,4,1,Boolean,'bad',read,()=>null);
}
st('validate',{...end,route:[...end.route,...end.route]},def,status,4,1,Boolean,'bad',read,()=>null);
const docs=[{id:'doc',stories:{s:{stages}}}],state={'doc/s':{flow:withBeat,transitions:[{to:'active'}]}};
for(const story of [undefined,'doc/s','unknown']){
  b('inspect',{'doc/s':beats},state,docs,{story});
  d('inspect',{'doc/s':decisions},state,docs,{story});
}
assert.equal(seen.size,28);
s.report();
