import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/scene.mjs';
import {installScene} from '../web/portworld-scene.mjs';

const {near:compare,report}=suite('portworld-scene');
const near=(a,b,key)=>compare(a,b,key,0);
const lookup=key=>key.split('.').reduce((v,k)=>v[k],original);
const methods=new Map(),partial=new Set(),tested=new Set();
installScene({ink:name=>{assert.equal(name,'portworld_scene');return I},original:lookup,load:lookup,
  provide(path,fn,{partial:incomplete=false}={}){
    assert(!methods.has(path));
    assert.equal(typeof lookup(path),'function');
    methods.set(path,fn);
    if(incomplete)partial.add(path);
  }});
function pair(name){
  const key='KIT.world.'+name;
  assert(methods.has(key));
  tested.add(key);
  return [lookup(key),methods.get(key)];
}
function test(name,...args){
  const [before,after]=pair(name);
  let expected;
  try{expected=before(...args)}catch(error){
    assert.throws(()=>after(...args),{name:error.name,message:error.message});
    return;
  }
  const actual=after(...args);
  near(expected,actual,name);
  return actual;
}
function outcome(fn){
  try{return fn()}catch(error){return {name:error.name,message:error.message}}
}

const W=original.KIT.world,zero=[0,0,0],world={solids:[]},place='town';
const collider={kind:'box',half:[.1,.1,.1]};
const actor={id:'rider',position:[0,1,0],velocity:[.5,0,1],radius:.15,height:1,
  sockets:{left:[.5,0,0],right:[-.5,0,0]}};
const item={id:'box',place,collider,pose:[1,1,0]};
const obstacle={id:'wall',position:[.5,1,0],half:[.3,.3,.3]};
{
  const name='carry.create';
  for(const items of [[item,item],[{...item,held:{carrier:'box',socket:'left'}}],[{...item,pose:{position:zero,rotation:Array(9).fill(1)}}]])
    test(name,{items});
  function run(fn){
    const api=fn({items:[item,{...item,id:'other',pose:[-1,1,0]}]}),out=[api.checkpoint()];
    const options={item:'box',place,actor,socket:'left',world};
    const before=api.item('box');
    out.push(api.pickup({...options,reach:.01}),api.pickup({...options,world:{solids:[obstacle]}}));
    assert.equal(api.item('box'),before);
    const picked=api.pickup(options);
    assert.equal(picked.status,'held');
    out.push(picked,api.pickup(options),api.pickup({...options,item:'other'}),api.poses(place,actor));
    const to={...actor,position:[0,1,2],up:[1,2,1],forward:[0,0,-1]};
    out.push(api.move({place,from:actor,to,world}),api.move({place,from:actor,to,world:{solids:[obstacle]}}));
    const opening={direction:([x,y,z])=>[z,y,-x]};
    out.push(api.mapActor(place,actor,opening),api.mapActor(place,{...actor,rotation:[1,0,0,0,1,0,0,0,1]},opening));
    const link={from:{place},to:{place:'gate'}};
    const travel={actor,arrival:to,link,previous:[0,1,-1],destination:{carryWorld:world}};
    const sweep={shape:'ellipse',halfWidth:2,halfHeight:2,from:{origin:actor.position,right:[1,0,0],up:[0,1,0],normal:[0,0,1]}};
    out.push(api.planTravel({...travel,link:{...link,sweep:{...sweep,halfWidth:.1}}}),
      api.planTravel({...travel,destination:{}}));
    const plan=api.planTravel({...travel,link:{...link,sweep}});
    assert.equal(plan.status,'ready');
    const held=api.checkpoint(),restore=api.planRestore(held);
    plan.commit();
    out.push(plan.cargo,api.itemsAt('gate'),outcome(()=>plan.commit()),outcome(restore));
    out.push(api.restore(held),api.throw({...options,velocity:[1,2,3]}),api.updateLoose('box',{data:{value:1}}));
    out.push(api.restore(held),api.place({...options,pose:[0,1,2]}),api.checkpoint());
    return out;
  }
  near(...pair(name).map(run),'carry');
}
{
  const name='boarding.create',pose={position:zero,yaw:.3};
  const seat={at:[0,1,0],exits:[[2,0,0]]};
  const carriers={cart:{collider,seats:{seat}}};
  test(name,{carriers:{bad:{collider,seats:{}}}});
  const run=fn=>{
    const api=fn({carriers}),out=[];
    const args={actor,carrier:'cart',seat:'seat',pose,world};
    const offer={id:'short',carrier:'cart',seat:'seat',boardAt:actor.position,leaveAt:[18,1,0],rideSeconds:2};
    const route={actor,to:[20,1,0],walkSpeed:1,walk:(from,to)=>({status:'ok',points:[from,to]}),
      offers:[offer,{...offer,id:'slow',rideSeconds:30},{...offer,id:'bad',seat:'missing'}]};
    out.push(api.plan(route),api.board({...args,seat:'unknown'}),api.board({...args,actor:{...actor,position:[0,0,20]}}));
    const boarded=api.board(args);
    assert.equal(boarded.status,'boarded');
    const saved=api.checkpoint(),body=api.body('cart',pose);
    assert.equal(body.collider,api.body('cart',pose).collider);
    out.push(boarded,saved,body,api.board(args),api.plan(route),api.poses('cart',pose));
    for(const solids of [[],[obstacle]])out.push(api.move({carrier:'cart',from:pose,to:{position:[1,0,1],yaw:5},world:{solids}}));
    out.push(outcome(()=>api.restore({...saved,riders:[...saved.riders,...saved.riders]})),api.checkpoint());
    out.push(api.dismount({rider:actor.id,pose,world:{solids:[],supports:()=>[]}}));
    out.push(api.release(actor.id),api.release(actor.id),api.restore(saved));
    out.push(api.dismount({rider:actor.id,pose,world:{solids:[],supports:()=>[{y:0,normal:[0,1,0],support:'road'}]}}));
    return out;
  };
  near(...pair(name).map(run),'boarding');
}
{
  const inspect='entityPromotion.inspect',plan='entityPromotion.plan';
  const visual={half:[.5,.2,.3]};
  const scene={format:W.format,version:1,id:'test',seed:1,dt:.01,systems:{},entities:{
    root:{visual,position:zero},arm:{parent:'root',visual,position:[1,0,0]},other:{visual,position:[2,0,0]}}};
  const runtime=W.runtime.create(scene);
  const snapshot=test(inspect,runtime);
  assert.equal(snapshot.objects.length,3);
  test(inspect,runtime.checkpoint());
  test(inspect,runtime.recording());
  test(inspect,null);
  const request={id:'tools',select:[{entity:'root',descendants:true},{within:{point:zero,radius:.5}}]};
  const result=test(plan,runtime,request);
  assert.equal(result.report.added,2);
  assert.equal(test(plan,runtime,request,{base:result.scene}).report.added,0);
  assert(Object.isFrozen(result.scene.solids));
  const occupied=structuredClone(result.scene);
  occupied.solids[0].half=[1,2,3];
  test(plan,runtime,request,{base:occupied});
  for(const selection of [[],[{entity:'missing'}],[{body:'missing',field:'world/row'}],[{within:{point:zero,radius:0}}]])
    test(plan,runtime,{...request,select:selection});
  const store=W.entityLifecycle.create().api;
  const handle=store.spawn({id:'root',place,entities:{root:{},arm:{parent:'root'}}});
  const active={current:()=>({id:place,asset:runtime}),lifecycle:store};
  assert.equal(test(inspect,active).objects[0].lifetime.id,'root');
  assert.equal(test(plan,active,{...request,select:[{spawn:handle}]}).report.added,2);
  store.unload(handle);
  test(plan,active,{...request,select:[{spawn:handle}]});
  store.despawn(handle);
  test(plan,active,{...request,select:[{spawn:handle}]});
}
{
  const name='branches.create';
  test(name,{id:'town'},{maxStepsPerFrame:0});
  function run(create){
    const session=create({id:'town',dt:.1},{maxStepsPerFrame:3}),events=[];
    const unsubscribe=session.subscribe(state=>events.push(state));
    assert.equal(session.status(),session.pause());
    session.play();
    assert.equal(session.status(),session.update(.03));
    session.update(.07);
    assert.equal(session.status().tick,1);
    session.update(15);
    assert.equal(session.status().tick,4);
    session.mark('four');
    session.advance(6);
    session.fork('test',{mark:'four'});
    session.step();
    const result=[session.status(),session.select('main'),session.queue({}),session.select('test'),session.play(),session.pause()];
    result.push(outcome(()=>session.fork('main')),outcome(()=>session.select('bad')),outcome(()=>session.advance(0)),
      outcome(()=>session.update(-1)),outcome(()=>session.mark('four')));
    unsubscribe();
    const saved=session.save();
    assert(Object.isFrozen(saved));
    const restored=create(saved);
    result.push(restored.status(),restored.checkpoint(),restored.forecast({steps:2,tracks:[{id:'spot',at:[1,2,3]}]}));
    return [events,result,saved];
  }
  near(...pair(name).map(run),'branches');
}
{
  const run='forecast.run',asyncRun='forecast.runAsync';
  const options={steps:5,every:2,tracks:[{id:'at',at:[2,3,4],offset:[1,-3,0]}]};
  const source=W.runtime.create({id:'town'});
  const observed=test(run,source,options);
  assert.deepEqual(observed.samples.map(row=>row.tick),[0,2,4,5]);
  assert.equal(source.view().tick,0);
  test(run,source.checkpoint(),options);
  test(run,source,{});
  test(run,source,{...options,every:0});
  for(const channels of [3,4]){
    const render=({branch,tick})=>{
      const data=new Uint8Array(2050*channels).fill(120);
      if(branch==='proposal'&&tick>=2){data[5*channels]=201;data[2049*channels+1]=255;}
      return {w:2050,h:1,channels,data,alpha:new Uint8Array(2050).fill(180)};
    };
    const visual={...options,compareView:{render,minPixels:2,threshold:2,anchor:({x,y})=>[x,y,0]}};
    const value=test(run,source,visual);
    assert.equal(value.firstVisible.tick,2);
    assert.equal(value.firstVisible.pixel[0],2049);
    const [before,after]=pair(asyncRun);
    near(await before(source,visual),await after(source,visual),'async forecast');
  }
  test(run,source,{...options,compareView:{render:()=>({w:1,h:1,rgb:[0,0,0]})}});
  function fork(proposal=false){
    let tick=0;
    return {fork:()=>fork(),checkpoint(){},schedule(){proposal=true},advance:t=>tick=t,view:()=>({tick,time:tick*.5}),
      query:()=>({target:point=>({point}),probe:field=>({status:'ok',value:field==='water'?1:
        field==='speed'?[2,3]:{score:proposal&&tick>2?3:0}})})};
  }
  const value=test(run,fork(),{...options,actions:[{}],watch:[{id:'score',field:'field',path:'/score'}],
    flows:[{id:'wind',field:'speed',at:zero,heightField:'water',lift:.2}]});
  assert.equal(value.firstObserved.tick,3);
}
{
  const compile='binauralProfile.compile',describe='binauralProfile.describe';
  const side={azimuth:-90,elevation:35,left:[1,-.5,0],right:[0,0,0]};
  const profile={format:'ink-studio/binaural-profile',version:1,id:'ears',sampleRate:44100,
    directions:[side,{...side,azimuth:90}]};
  for(const patch of [{},{credit:'author',sha256:'b'.repeat(64),transition:0}]){
    const compiled=test(compile,{...profile,...patch});
    assert(Object.isFrozen(compiled.directions[0].left));
    assert.notEqual(compiled.directions[0].left,side.left);
    assert.equal(pair(compile)[1](compiled),compiled);
    const other=new Map();
    installScene({ink:()=>I,load:lookup,provide:(key,fn)=>other.set(key,fn)});
    const recompile=other.get('KIT.world.'+compile);
    assert.equal(recompile(compiled),compiled);
    const native=lookup('KIT.world.'+compile)(profile);
    const imported=recompile(native);
    near(native,imported,'imported profile');
    assert.equal(pair(compile)[1](imported),imported);
    const fresh=recompile(Object.freeze({...compiled}));
    assert.notEqual(fresh,compiled);
    assert.notEqual(fresh.directions,compiled.directions);
    test(describe,compiled);
  }
  for(const directions of [[],[side,side],[{...side,left:[0,0,0]}],[{...side,left:[Infinity,0,1]}],
    [{...side,left:[4.5,0,0]}],[{...side,elevation:90},{...side,elevation:90,azimuth:30}]])
    test(compile,{...profile,directions});
  test(compile,null);
  test(describe,{directions:[]});
}
{
  const name='causalInspection.inspect';
  const source={world:{dt:.1,id:'test',systems:{water:{kind:'water'}},entities:{}},tick:4};
  const nodes=[
    {id:'first',type:'command',kind:'edit',data:{args:{entity:'agent'}},parents:[],system:'water',tick:1},
    {id:'next',type:'event',kind:'splash',data:{point:[0,0,0]},parents:['first'],system:'water',tick:2},
    {id:'last',type:'decision',kind:'field-edit',data:{field:'water',bounds:{min:[-1,-1],max:[1,1]}},parents:['next'],system:'water',tick:3}
  ];
  const view={...source,causality:{nodes,outputs:{'water/out':'last'},inputs:{},dropped:0}};
  const query={target:()=>({point:zero}),field:()=>({spatial:{axes:'xz',space:'world'}}),
    probe:(name,point,args)=>({status:'ok',value:{name,point,args}})};
  const accounts=[{name:'pond',at:zero}];
  const regions=[zero,{point:[1,0,1],radius:.75},{bounds:{min:[-1,-2],max:[1,2]}},{entity:'agent'}];
  for(const site of regions){
    assert(test(name,source,query,accounts,site));
    assert(test(name,view,query,accounts,site,{ports:['water/out'],maxDepth:1}));
    test(name,view,query,[],site,{since:4});
  }
  test(name,view,query,[],{bounds:{min:[2],max:[0]}});
  test(name,view,query,[],zero,{maxRoots:0});
}
{
  const name='executionPlan.describe';
  const order=['a','b','c','d','e','f'],table=fn=>Object.fromEntries(order.map(key=>[key,fn(key)]));
  const world={id:'fixture',dt:.125,assetPacks:[],systems:table(()=>({kind:'custom'}))};
  const systems=table(()=>({step(){},estimate:()=>({workPerStep:{cells:9},workspaceBytes:50})}));
  const schedule={active:false,subdivision:1,rates:table(key=>({every:key==='a'?2:1,substeps:3}))};
  const scene={world,order,systems,schedule,contracts:new Map(),timedSolvers:new Map(),transfers:{producers:[]},
    couplings:[],ports:{inputs:{},outputs:{}},incoming:new Map()};
  const state={tick:2,world,states:table(()=>({x:0})),delays:{},sampling:{},observers:[]};
  assert(test(name,scene,state));
  const incoming=new Map(),inputs={},outputs={};
  for(const [a,b] of [['a','b'],['b','a'],['b','c'],['c','d'],['d','e'],['e','c'],['f','f']]){
    const from=a+'/out',to=b+'/in'+a;
    inputs[to]={type:'number'};outputs[from]={type:'number'};
    incoming.set(to,{from,to,sample:'hold',delay:b==='c'?1:0});
  }
  const plan={...scene,incoming,ports:{inputs,outputs}};
  assert.equal(test(name,plan,state).feedback.length,3);
  let seed=91;
  const random=()=>((seed=Math.imul(seed,1664525)+1013904223>>>0)/4294967296);
  for(let trial=0;trial<40;trial++){
    const contracts=new Map(order.map(target=>{
      const reads={};
      for(const system of order)if(random()<trial/40)reads[system]={system,sample:'previous'};
      return [target,{reads}];
    }));
    assert(test(name,{...scene,contracts},state));
  }
  test(name,{...plan,systems:{...systems,a:{estimate:()=>({workspaceBytes:-1})}}},state);
}
assert.equal(tested.size,methods.size);
console.log('Compared scene paths',tested.size,'partial',partial.size);
report();
