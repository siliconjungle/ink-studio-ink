import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/state.mjs';
import {installState} from '../web/portworld-state.mjs';

const {near:compare,report}=suite('portworld-state');
const near=(a,b,key)=>compare(a,b,key,0);
const lookup=key=>key.split('.').reduce((v,k)=>v[k],original);
const methods=new Map(),partial=new Set(),tested=new Set();
installState({ink:name=>{assert.equal(name,'portworld_state');return I},original:lookup,load:lookup,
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
for(const authored of [null,{}, {x:{}},{y:{},x:{}}])test('entityLifecycle.assertAvailable',['y','x'],authored);
test('entityLifecycle.create',{guard:true});
function lifecycle(create){
  let calls=0;
  const store=create({known:p=>['a','b'].includes(p),guard:()=>{calls++}}),{api}=store;
  const spec={id:'root',place:'a',entities:{root:{position:[1,0,3],sockets:{p:[0,0,0]}},
    item:{anchor:{entity:'root',socket:'p'}},child:{parent:'item'}}};
  const handle=api.spawn(spec),scene=api.scene('a'),out=[handle,scene,api.checkpoint()];
  assert.equal(api.scene('a'),scene);
  api.update(handle,{state:{points:1}});
  assert.equal(api.scene('a'),scene);
  api.update(handle,{position:[2,0,-1],rotation:[0,0,1,0,1,0,-1,0,0]});
  assert.notEqual(api.scene('a'),scene);
  out.push(api.scene('a'),store.view.get('root'),api.get('root',42));
  const actor=api.actor(handle,{name:'A'}),arrival={...actor,position:[4,5,6]};
  out.push(actor,store.mapActor(actor,{direction:([x,y,z])=>[z,y,-x]}),store.mapActor(actor,null));
  const args={actor,arrival,link:{from:{place:'a'},to:{place:'b'}},authored:{}};
  for(const patch of [{actor:{}},{actor:{...actor,id:'stale'}},{arrival:{...arrival,id:'wrong'}},{authored:{child:{}}}])
    out.push(store.planTravel({...args,...patch}));
  const unloaded=api.unload(handle);
  assert.equal(api.unload(handle),unloaded);
  out.push(api.scene('a'),store.planTravel(args));
  api.restoreEntity(handle);
  const travel=store.planTravel(args);
  assert.equal(api.get('root').place,'a');
  out.push(travel.status,travel.entity,travel.commit(),api.scene('a'),api.scene('b'));
  const saved=api.checkpoint(),plan=store.planRestore(saved);
  const duplicate={...saved,groups:[...saved.groups,saved.groups[0]]};
  out.push(outcome(()=>store.planRestore(duplicate)));
  assert.equal(api.get(handle.id),saved.groups[0]);
  out.push(api.despawn(handle),plan.view.scene('b'),api.scene('b'));
  out.push(outcome(()=>api.actor(handle)));
  plan.commit();
  out.push(api.scene('b'),api.checkpoint());
  for(const patch of [{place:'c'},{rotation:[1,2,3]},{rotation:[1,0,0,0,1,0,0,0,-1]},
    {entities:{root:{},x:{parent:'y'},y:{parent:'x'}}},{entities:{root:{},x:{}}},{entities:{root:{parent:'x'},x:{}}},{}])
    out.push(outcome(()=>api.spawn({...spec,...patch})));
  out.push(outcome(()=>store.planRestore({...saved,nextGeneration:1})),outcome(()=>store.view.assertPlace('b',{root:{}})));
  return {out,calls};
}
near(...pair('entityLifecycle.create').map(lifecycle),'lifecycle');
for(const config of [{cycle:0},{needs:{x:{min:2,max:2}}},{needs:{x:{initial:Infinity}}}])test('agentNeeds.create',config);
function meterRun(create){
  const needs=create({cycle:12,needs:{food:{initial:3,perTick:-1},sleep:{min:-10,max:20,initial:-1}}});
  const rule={duration:2,schedule:[{start:10,end:2},{start:4,end:6}],needPriority:{food:.5,sleep:-2},
    needRates:{food:2,sleep:-1},needEffects:{food:-2,sleep:50},needWhen:{all:[{path:'/food',op:'gte',value:1},
      {not:{path:'/sleep',op:'in',value:[8,9]}}]}};
  const program=needs.compile('eat',rule),values=needs.values();
  assert.equal(needs.advance(values,0,program),values);
  assert.equal(needs.apply(values,null),values);
  const out=[needs.enabled,needs.hasMeters,needs.compile('none',{}),values,[...program.rates]];
  for(const t of [-1,0,1,2,4,6,9,10,12,16,1e7,1e8]){
    const next=needs.advance(values,t,program);
    out.push(next,needs.score(program,next),needs.terms(program,next,t),needs.gate(program,next,t),
      needs.apply(next,program),needs.validate(next,t));
  }
  for(const patch of [{schedule:[{start:4,end:4}]},{urgent:1},{needEffects:{unknown:1}},
    {needWhen:{all:null}},{needWhen:{op:'bad'}},{needWhen:{any:[{op:'exists'}]}}])
    out.push(outcome(()=>needs.compile('eat',{...rule,...patch})));
  out.push(needs.validValue('missing',0),outcome(()=>needs.values({food:-1})));
  const blank=create({});
  out.push(blank.enabled,blank.hasMeters,blank.values(),blank.gate(null,{},0));
  return out;
}
near(...pair('agentNeeds.create').map(meterRun),'agent needs');
const controller={format:'ink-studio/controller',version:1,id:'pilot',revision:1};
for(const patch of [{mode:'bad'},{mode:'pid',settings:{integralMin:1}},{mode:'follow',limits:{rise:0}}])
  test('controllers.prepare',{...controller,...patch});
for(const spec of [{mode:'follow',settings:{timeConstant:.2}},{mode:'hysteresis',settings:{active:true,low:-1,high:1}},
  {mode:'pid',settings:{kp:2,kd:.2,ki:.1,bias:-1,derivativeTime:.1}},
  {mode:'pid',type:'vec3',settings:{kp:[1,2,3],ki:4,kd:.5,integralMax:1},limits:{min:-3,max:2,rise:2,fall:3}}]){
  const asset={...controller,...spec},vector=value=>spec.type==='vec3'?[value,-value,value*.5]:value;
  const samples=[0,1,2,1,-1,-3,0].map((v,i)=>({target:vector(v),...(spec.mode==='follow'?{}:{measurement:vector(i*.25)}),
    ...(spec.mode==='pid'?{feedForward:vector(.25)}:{})}));
  const trace=test('controllers.trace',asset,{dt:.1,samples});
  assert(trace);
  test('controllers.trace',asset,{samples:samples.map(row=>({...row,dt:.05})),checkpoint:trace.checkpoint});
  const runs=pair('controllers.prepare').map(fn=>{
    const model=fn(asset),run=model.open(),initial=model.initial();
    const out=[model.identity,model.inputs,model.outputs,initial,model.ports(initial),run.view()];
    run.step(.2,samples[1]);
    const saved=run.snapshot();
    for(const patch of [{value:1e307},{integral:-1e307},{measurement:null},{rateLimited:1}]){
      const axes=[{...saved.axes[0],...patch},...saved.axes.slice(1)];
      out.push(outcome(()=>model.validate({...saved,axes})));
    }
    run.reset();
    out.push(run.view());
    run.restore(saved);
    out.push(run.view(),model.report(saved),outcome(()=>run.step(0,{})),outcome(()=>run.restore({...saved,steps:-1})));
    return out;
  });
  near(...runs,'controller');
}
test('controllers.trace',{...controller,mode:'pid',settings:{kp:1e308}},{dt:1,samples:[{target:5,measurement:-2}]});
{
  const source={x:[1,2],y:{a:1},keep:{}};
  const edit=(...ops)=>test('apply',source,ops,{validate:null});
  assert.equal(edit({op:'set',path:'/x/1',value:2}).world,source);
  const updated=edit({op:'test',path:'/y/a',value:1},{op:'set',path:['x',2],value:3},
    {op:'merge',path:'/y',value:{b:2}},{op:'remove',path:'/x/0'});
  assert.equal(updated.world.keep,source.keep);
  assert.deepEqual(updated.world.x,[2,3]);
  assert(Object.isFrozen(updated.world.y));
  for(const path of ['/x/01','/x/-1','/x/0','/x/2','/x/3','/x/4294967296','/x/0/a','/y/a','/y/b','/y','/__proto__'])
    for(const op of ['test','set','merge','remove','other'])edit({path,op,value:{b:1}});
  const world={format:'ink-studio/world',version:1,id:'sample',entities:{
    kit:{kind:'assembly'},'kit.child':{parent:'kit',position:[1,2,3]},'kit.part':{parent:'kit.child'}},
    systems:{},connections:[],prefabs:{}};
  const binding={op:'bind-look',select:{tag:'metal'},binding:'steel'};
  const bound=test('apply',world,[binding],{validate:null});
  assert.equal(bound.world.visual.look.targets[0].asset,'steel');
  test('apply',bound.world,[{...binding,binding:null}],{validate:null});
  const captured=test('capture',world,'kit','block');
  assert(captured);
  test('capture',world,'unknown','block');
  test('capture',{...world,entities:{...world.entities,'kit.part':{parent:'outside'}}},'kit','block');
  const prefab={entities:{child:{position:{$param:'xyz'}},part:{parent:{$local:'child'}}},
    systems:{unit:{target:{$local:'@root'},src:{$port:'unit/out'}}},ports:{out:'unit/out'},params:{xyz:[1,2,3]}};
  const parts=options=>test('data.prefabParts',{prefabs:{block:prefab}},'block','obj',options);
  assert.equal(parts({params:{xyz:[4,5,6]}}).entities['obj.part'].parent,'obj.child');
  parts({params:{invalid:5}});
  for(const path of ['/entities/obj.child/position/2','/entities/other','/systems/obj'])
    parts({overrides:[{op:'set',path,value:9}]});
}
{
  const fields={gravity:'g',clearance:'c',support:'floor',medium:'m',climb:'ladder',surfaceBodies:'bodies',exclude:'self'};
  const at=[1,-2,3],body={position:at};
  for(const name of ['boarding.fromQuery','carry.fromQuery','characters.fromQuery']){
    test(name,null);
    test(name,{probe:()=>({status:'missing'})},{...fields,bodies:'bodies'});
    const run=fn=>{
      const calls=[],values={bodies:{item:body},c:1.5,floor:[]};
      const probe=(...args)=>{
        calls.push(args);
        return Object.hasOwn(values,args[0])?{status:'ok',value:values[args[0]]}:{status:'missing'};
      };
      const api=fn({probe,trace:probe},{...fields,bodies:'bodies'});
      assert(Object.isFrozen(api));
      if(api.solids){
        assert.equal(api.solids[0],body);
        assert(Object.isFrozen(api.solids));
        api.supports?.(1,2,-5,6);
        delete values.floor;
        api.supports?.(1,2,1e308,1e308);
        return calls;
      }
      assert.equal(api.surfaceMotion('item'),body);
      const result=[api.surfaceMotion('other'),api.clearance(at),api.clearance(at,1,'seat'),
        api.supportAlong(at,at,3),api.gravityAt(at),api.mediumAt(at),api.climbAt(at)];
      for(const g of [at,[0,0,0],[1e-10,0,0],[1e308,-1e308,1e308],{up:at},{up:[0,0,0]},{buoyancy:-1},{acceleration:[2]}]){
        values.g=g;
        result.push(outcome(()=>api.gravityAt(at)));
      }
      for(const value of [0,1,-1,true,{normal:at},{enabled:false,normal:at},{surface:0,current:[1,3]},{kind:'ice',velocity:at}]){
        values.m=values.ladder=value;
        result.push(api.mediumAt(at),api.climbAt(at));
      }
      return [calls,result];
    };
    near(...pair(name).map(run),name);
  }
  const echo=(...args)=>args,frame={supports:echo,distance:echo,view:{mediumAt:echo}};
  for(const supportPadding of [-1,Infinity,null,'1'])test('characters.fromBiome',frame,{supportPadding});
  near(...pair('characters.fromBiome').map(fn=>{
    const api=fn(frame,{gravityAt:echo,climbAt:echo});
    return [api.supports(1,2,3,4),api.clearance(at),api.mediumAt(at),api.gravityAt(at),api.climbAt(at),api.supportPadding];
  }),'biome');
  for(const row of [{launch:{direction:[0,0,0]}},{launch:{restitution:2}},{downhill:-1},{traction:'1'},{drift:[1,2]}])
    test('characters.surfaces',{bySupport:{item:row}});
  near(...pair('characters.surfaces').map(fn=>{
    const surface=fn({bySupport:{item:null},byMaterial:{ice:{launch:{direction:at},traction:.2}}});
    assert(Object.isFrozen(surface({material:'ice'})));
    return [surface({support:'item',material:'ice'}),surface({material:'ice'}),surface({})];
  }),'surfaces');
}
{
  const name='agentTravel.create',a=[0,0,0],b=[5,0,0],c=[.5,0,0];
  const paths={walk:{points:[a,b]},loop:{points:[b,c,a],closed:true}};
  const docks={a:{at:a,queue:[c]},b:{at:b}};
  const lift={entity:'platform',seats:[c,a],docks};
  const bounds={min:[-5,-5,-5],max:b};
  for(const points of [[],[a],[a,a],[a,[1e-7,0,0]],[a,[2e6,0,0]],[a,[0,0,NaN]]])
    test(name,{walk:{points}});
  for(const seats of [[],[a,b,a],[a,[1e-8,0,0]],[a,[1,2]]])test(name,paths,{lift:{...lift,seats}});
  test(name,paths,{lift},{...bounds,max:a});
  const run=fn=>{
    const api=fn(paths,{lift},bounds),events=[],results=[api.inputs,api.hasRides];
    const moving=fn(paths,{cart:{path:'walk',docks}},bounds);
    results.push(moving.report([],{time:1,signals:{},system:'sys'}));
    const agent={id:'x',entity:'agent',position:a,velocity:a,direction:[0,0,1],mode:'walk'};
    let pose={point:a,rotation:[1,0,0,0,1,0,0,0,1]};
    const ctx={time:1,dt:1/60,tick:4,emit:(...args)=>events.push(args),query:{frame:()=>pose},
      input:{'dock.lift.a':true,'dock.lift.b':true},signals:{'sys/dock.lift.a':true},system:'sys'};
    const move={walk:(row,position)=>({...row,position}),arrived:()=>true,hold:(row,position=row.position)=>({...row,position}),
      fit:p=>p,transfer:()=>true,seatClear:()=>true,release:(row,at)=>({...row,position:at,mode:'walk',travelPlan:null})};
    const step=row=>api.begin([row],ctx).step(row,move);
    for(const path of ['walk','loop'])for(const reverse of [true,false]){
      const args={path,reverse};
      api.checkAction('follow-path',args);
      let row={...agent,travelPlan:api.start('follow-path',args,agent,ctx)};
      for(let i=0;i<4&&row.travelPlan;i++){
        api.validate(row);
        results.push(row);
        row=step(row);
      }
    }
    const args={ride:'lift',from:'a',to:'b'};
    api.checkAction('board-ride',args);
    const waiting={...agent,travelPlan:api.start('board-ride',args,agent,ctx)};
    api.validate(waiting);
    const line=[{...waiting,id:'z'},{...waiting,id:'f',travelPlan:{...waiting.travelPlan,approach:1}},waiting];
    results.push(api.report(line,ctx),api.begin(line,ctx).step(line[0],move));
    const riding=step(waiting);
    assert.equal(riding.mode,'ride');
    api.validate(riding);
    results.push(riding,api.report([riding],ctx),step(riding));
    assert.equal(api.carry(riding,ctx,new Map()),riding);
    pose={point:b,rotation:[0,0,.8,0,1,.6,-1,0,0]};
    results.push(api.carry(riding,ctx,new Map()),step(riding));
    pose=null;
    results.push(step(riding),api.carry(riding,ctx,new Map()));
    for(const patch of [{seat:-1},{since:Infinity},{approach:-1},{since:'4'},{phase:'queueing'},{to:'a'}])
      results.push(outcome(()=>api.validate({...riding,travelPlan:{...riding.travelPlan,...patch}})));
    results.push(outcome(()=>api.ledger([riding,riding])),outcome(()=>api.checkAction('board-ride',{...args,to:'a'})));
    api.start('cancel-travel',{},waiting,ctx);
    return [results,events];
  };
  near(...pair(name).map(run),name);
}
assert.equal(tested.size,methods.size);
console.log('Compared state paths',tested.size,'partial',partial.size);
report();
