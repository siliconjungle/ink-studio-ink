import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/core.mjs';
import {installCore} from '../web/portagents.mjs';

const {near,number,vec,report}=suite('world agents');
const W=original.KIT.world,installed={},pending=new Set();
installCore({
  ink(name){assert.equal(name,'portagents_core');return I;},
  original(path){assert.equal(path,'KIT.world');return W;},
  provide(path,fn,{partial}){
    const [kit,world,key,method]=path.split('.');
    assert.equal(kit+'.'+world,'KIT.world');
    assert.equal(typeof W[key][method],'function');
    assert(!pending.has(path));
    pending.add(path);
    (installed[key]??={})[method]=fn;
    assert.equal(partial,['configure','rank','definitions'].includes(method));
  }
});
function outcome(call){
  try{return {value:call()};}catch(e){return {error:[e.name,e.message]};}
}
function compare(group,name,call){
  const path='KIT.world.'+group+'.'+name;
  const expected=outcome(()=>call(W[group][name])),actual=outcome(()=>call(installed[group][name]));
  assert.deepStrictEqual(actual,expected,path);
  near(expected,actual,path,0);
  if(!expected.error)pending.delete(path);
  return actual.value;
}
const method=group=>(name,...args)=>compare(group,name,f=>f(...args));
const sensor=method('perceptionSensors');
for(const at of [null,[],[0,0,0],[1e-7,0,0],[1e6,-1e6,0],[1e6+1,0,1],[NaN,0,1],[Infinity,0,0],new Float32Array(3)]){
  sensor('point',at);sensor('facing',at);
}
for(const levelDb of [-201,-200,0,250,251,'5',Infinity,NaN])
  for(const band of [undefined,'low','mid','high','bad',null])sensor('validSound',{levelDb,band});
for(const raw of [null,{}, {sight:{range:1,rays:['a/b','a/b']}},{sight:{range:2,rays:['bad']}},
  {hearing:{range:.001,thresholdDb:-201}},{proximity:{range:10001}},{eyeHeight:17,proximity:{range:1}},
  {hearing:{range:10}},{sight:{range:1}},{sight:{range:10,fov:1}}])sensor('profile',raw);
for(let fov=1;fov<=360;fov++)sensor('profile',{sight:{range:2,fov}});
const spec=sensor('profile',{eyeHeight:1,sight:{range:10,fov:120,rays:['r/a','r/b','r/c']},
  hearing:{range:20,field:'h/a'},proximity:{range:2}});
const observer=sensor('listener',{position:[0,0,0],forward:[0,0,0],exclude:['a']},spec);
sensor('listener',{position:[1,2,3]},spec,[0,1,1]);
const target={position:[2,0,0],aim:[5,1,0],exclude:['a','b']};
const sound={position:[5,1,0],band:'low',levelDb:80};
const query={
  inspect:()=>({traces:spec.sight.rays.map(name=>({name,role:'occlusion-ray'}))}),
  field:()=>({role:'acoustic-hearing'}),
  probe:()=>({status:'ok',value:{audible:true,status:'heard',levelDb:44,fromRoom:1,toRoom:2,apparentSource:[1,2,3]}}),
  trace:()=>({status:'empty'})
};
sensor('checkFields',[],null);
sensor('checkFields',[spec],query);
sensor('checkFields',[spec],{...query,field:()=>null});
sensor('checkFields',[spec],{inspect:()=>({traces:[]})});
for(const mode of ['active','dormant','missing'])for(const at of [[1,2,3],{entity:'e'},{agent:{id:'a',system:'s',generation:2},socket:'hand'},{agent:{id:'a'}}]){
  compare('perceptionSensors','anchor',fn=>{
    const calls=[];
    const value=fn({
      frame(...args){calls.push(args);return {point:[1,2,3],rotation:[0,-1,0,1,0,0,0,0,1]};},
      probe(...args){calls.push(args);return {status:mode==='missing'?mode:'ok',value:{mode,position:[3,2,1],entity:'e',id:'a'}};}
    },at);
    return {calls,value};
  });
}
for(const aim of [[11,1,0],[0,1,0],[-1,1,0],target.aim]){
  sensor('seen',query,observer,{...target,aim},spec.sight);
  sensor('heard',query,observer,{...sound,position:aim},{range:10,thresholdDb:80});
}
for(const hits of [['missing','empty','empty'],[3,1,2],['missing',3,3],[5,6,7]]){
  compare('perceptionSensors','seen',fn=>{
    const calls=[];
    const value=fn({trace(...args){
      const hit=hits[calls.length];calls.push(args);
      return typeof hit==='string'?{status:hit}:{status:'ok',value:{distance:hit,id:args[0],point:target.aim}};
    }},observer,target,spec.sight);
    return {calls,value};
  });
}
sensor('nearby',observer,{position:[NaN,0,0]},{range:10});
sensor('nearby',observer,{position:[Infinity,0,0]},{range:10});
sensor('heard',{probe:()=>({status:'missing'})},observer,sound,spec.hearing);
sensor('test',query,spec,observer,target,sound);
sensor('test',query,spec,observer,target);
sensor('test',query,{},observer,target);
for(let i=0;i<80;i++){
  const position=vec(3,10);
  sensor('nearby',observer,{position},{range:6});
  sensor('heard',query,observer,{...sound,position,levelDb:number(20)},{range:20,thresholdDb:0});
  sensor('seen',query,observer,{...target,aim:position},spec.sight);
  sensor('listener',{position},spec,vec());
}
const hydro=method('hydraulicFlow');
const nodes=[0,1,2].map(i=>({elevation:i-1,precharge:i/3,capacity:3,area:i+1}));
const pipes=[{from:0,to:1,conductance:8,maxFlow:5,piston:{area:1.2,stroke:1}},
  {from:1,to:2,conductance:4,maxFlow:3,oneWay:true},{from:2,to:0,conductance:5,maxFlow:20}];
const leaks=[{node:1,conductance:4,outsideHead:-1,maxFlow:1}];
const state={volume:[0,2,3],position:[.5,0,0]};
for(const stock of [0,.2,3])hydro('head',nodes[1],stock);
for(const pipe of pipes)hydro('drop',nodes,state.volume,pipe,-1);
for(const dt of [0,.01,.05,.051,.4,20])for(const boost of [-10,0,15])
  hydro('advance',{nodes,pipes,leaks,specificWeight:9.8},state,
    {valves:[1,.5,1],leaks:[1],boosts:[boost,boost,0],loads:[3]},dt);
hydro('advance',{nodes:[],pipes:[],leaks:[]},{volume:[],position:[]},{},1);

const dispatch=method('powerDispatch');
for(const rows of [[],[1,2],Array(3),new Float32Array(4)])dispatch('zeros',rows);
const battery={capacity:20,chargeWatts:4,dischargeWatts:6,chargeEfficiency:.8,dischargeEfficiency:.9};
const layout={buses:[0,1,2,3],lines:[{from:0,to:1},{from:2,to:1},{from:2,to:3},{from:0,to:3}],
  generators:[{bus:0},{bus:2}],batteries:[{...battery,bus:3},{...battery,bus:1}],
  loads:[{bus:1},{bus:3}],loadOrder:[1,0]};
for(const closed of [[false,false,false,false],[true,true,true,false],[true,true,true,true]])
  for(const demand of [[10,3],[0,0],[5,30]])for(const dt of [.1,10])
    dispatch('dispatch',layout,{energy:[1,19]},{supply:[5,6],demand},closed,dt);

for(let i=0;i<45;i++){
  const graph={...layout,lines:[...layout.lines,{from:1,to:3},{from:2,to:0}]};
  const result=dispatch('dispatch',graph,{energy:vec(2,10).map(n=>n+10)},{
    supply:vec(2,4).map(n=>n+4),demand:vec(2,7).map(n=>n+7)},graph.lines.map(()=>number()>-.5),.1+i/5);
  assert(result.allocations);
  let previous;
  for(const {to} of result.allocations){
    if(previous?.kind===to.kind&&previous.index===to.index)assert.equal(to,previous);
    previous=to;
  }
}
dispatch('dispatch',{lines:[],generators:[],loads:[],batteries:[],buses:[],loadOrder:[]},
  {energy:[]},{supply:[],demand:[]},[],1);

const choice=method('influenceChoices'),population=method('populationModel');
for(const [a,b] of [['a','ab'],['z','a'],['😀','\ue000'],[2,1],[0,0],[NaN,0]]){
  choice('compare',a,b);population('order',a,b);
}
for(const [obj,keys] of [[null,[]],[{a:1},['a']],[{b:1},['a']],[{},[]]]){
  choice('keys',obj,keys);population('keys',obj,keys);
}
const config={board:'board',profiles:{p:{templates:['job']}},members:{b:{profile:'p'},a:{profile:'p',wallet:'s/w'}}};
choice('configure',{});
choice('configure',{...config,profiles:{p:{templates:['job','job']}}});
const {members}=choice('configure',config);
const responders=members.map((member,i)=>({...member,available:true,system:'x',row:{id:member.agent,position:[i,0,1]}}));
const offers=[0,1,2].map(i=>({id:'o'+i,posted:i,template:i===2?'other':'job',position:[i,0,0],priority:3,reward:i}));
for(const maxPairs of [0,1,4,6,10])for(const cursor of [0,3,12]){
  compare('influenceChoices','rank',fn=>{
    const calls=[];
    const result=fn(responders,offers,{cursor,maxPairs,report:(...args)=>calls.push(args)});
    return {result,calls};
  });
}
choice('rank',[],offers,{cursor:1,maxPairs:3});
for(const row of [{available:'busy'},{row:{position:[NaN,0,0]}},{profile:{...members[0].profile,minScore:500}},
  {profile:{...members[0].profile,when:{any:[]}}}]){
  compare('influenceChoices','rank',fn=>{
    const calls=[];
    fn([{...responders[0],...row}],offers,{cursor:0,maxPairs:3,report:(...args)=>calls.push(args)});
    return calls;
  });
}
const bid={score:1,distance:2,offer:offers[0],responder:responders[0]};
for(const patch of [{},{score:3},{distance:4},{offer:offers[1]},{offer:{...offers[0],id:'a'}},{responder:responders[1]}])
  choice('byBid',bid,{...bid,...patch});

for(const bag of [{},{z:2,a:3},{a:1e20,c:-1e20,b:.5}]){
  population('entries',bag);population('numbers',bag);
}
for(const at of [[1,2,3],[],{entity:'room'},{entity:'room',socket:'bad/id'},null])population('at',at);
for(const name of ['_','9','a.b-c','😀','constructor','prototype','__proto__','a'.repeat(96),'a'.repeat(97),'x:y']){
  population('actor',{system:name,agent:'ok'});
  population('at',{entity:name});
  sensor('profile',{hearing:{range:1,field:name+'/sound'}});
}
for(const generation of [undefined,0,1,Number.MAX_SAFE_INTEGER,1.5,Infinity]){
  const actor={system:'roster',agent:'a',generation};
  population('actor',actor);population('actorKey',actor);
}
const census={groups:{child:{after:12,next:'adult'},adult:{work:true}},districts:{town:{at:[0,0,0],capacity:12}},
  resources:{water:'litre'},households:{home:{district:'town',groups:{child:1}}},
  workplaces:{farm:{district:'town',groups:['adult'],capacity:2}},
  rules:{grow:{kind:'transition',from:'child',group:'adult',rate:.2,when:[{field:'farm',when:{all:[]}}]},
    arrive:{kind:'immigrate',district:'town',group:'adult',count:2}}};
for(const patch of [{},{interval:0},{householdDemand:{water:1e7}},{rules:{bad:{kind:'move',district:'town',count:2,to:'town'}}}]){
  compare('populationModel','definitions',fn=>{
    const {cohorts,demand,person,household,...data}=fn({...census,...patch});
    return {data,counts:cohorts({child:0,adult:4}),water:demand({water:2}),person:person({group:'child'}),
      home:household(census.households.home),invalid:outcome(()=>cohorts({adult:1e9,child:1}))};
  });
}
assert.deepEqual([...pending],[]);
report();
