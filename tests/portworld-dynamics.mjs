import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/dynamics.mjs';
import {installDynamics} from '../web/portworld-dynamics.mjs';

const {near:compare,report}=suite('portworld-dynamics');
const near=(a,b,key)=>compare(a,b,key,0);
const lookup=key=>key.split('.').reduce((v,k)=>v[k],original);
const methods=new Map(),partial=new Set(),tested=new Set();
installDynamics({ink:name=>{assert.equal(name,'portworld_dynamics');return I},original:lookup,load:lookup,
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

const plan={format:'ink-studio/contact-excitation',version:1,id:'test',sampleRate:1000,seed:-9};
const sustained={start:.00025,end:.01525,load:.1,normal:[1,2,-3],slip:[1,-2,3],
  keys:[{time:.002,load:.25,point:[1,2,3]},{time:.007,slip:[1,1,0]},{time:.0115,load:2.5}]};
const tracks={
  hit:{kind:'impact',at:.000625,impulse:[1,-2,3]},
  knock:{kind:'impact',at:.002,duration:.0065,impulse:[-1,2,0]},
  string:{kind:'pluck',at:0,stiffness:35,deflection:-.5,tangent:[1,3,4]},
  bow:{...sustained,kind:'bow'},grain:{...sustained,kind:'scrape'},gear:{...sustained,kind:'chatter',spacing:.00035}
};
const compile='contactExciterPlans.compile',prepare='contactExciters.prepare';
for(const row of [null,{kind:'pluck',at:-1},{...tracks.bow,keys:[{time:Infinity}]},
  {...tracks.bow,normal:[0,0,0]},{...tracks.string,tangent:[0,1,0]},
  {...tracks.grain,roughness:2},{...tracks.hit,at:Number.MAX_VALUE},{...tracks.gear,duty:0}]){
  const bad={...plan,tracks:{test:row}};
  test(compile,bad);
  test(prepare,bad);
}
assert(test(compile,{...plan,tracks}));
for(const [key,track] of [...Object.entries(tracks),['all',null]]){
  const run=fn=>{
    const api=fn({...plan,tracks:track?{[key]:track}:tracks});
    const out=[api.info,api.view(),api.process(0),api.process(3),api.view()];
    const typed=api.snapshot({typed:true}),plain=api.snapshot();
    const block=api.process(16);
    out.push(plain,block,api.view(),api.snapshot());
    for(const saved of [typed,plain]){
      api.restore(saved);
      assert.deepEqual(api.process(16),block);
    }
    api.reset();
    const controls={[track?key:'gear']:{point:[1,0,0],slip:[0,0,0]}};
    out.push(api.process(7,{controls,collect:false}),api.process(2,{collectEvents:false}),api.view());
    for(const patch of [{cursor:-1},{buffers:{...plain.buffers,travel:[-1]}},{buffers:{...plain.buffers,active:[2]}}])
      out.push(outcome(()=>api.restore({...plain,...patch})));
    out.push(outcome(()=>api.process(65537)),outcome(()=>api.process(1,{controls:{bad:{}}})));
    return out;
  };
  near(...pair(prepare).map(run),key);
}
near(...pair(prepare).map(fn=>{
  const api=fn({...plan,tracks:{hit:tracks.hit,bad:{...tracks.gear,spacing:1e-8}}});
  const before=api.snapshot();
  const failure=outcome(()=>api.process(2));
  assert.equal(failure.message,'Chatter tooth rate exceeds its per-sample budget');
  assert.deepEqual(api.snapshot(),before);
  return failure;
}),'rollback');
{
  const profile={forward:[1,-2,4],points:[0,40,75,135,180].map((angle,i)=>({angle,db:{low:-i,mid:-3*i,high:-6*i}}))};
  const name='directionalAudio.compile';
  for(const patch of [{forward:[0,0,0]},{points:[]},{points:profile.points.slice(1)},{points:profile.points.toReversed()},
    {points:[...profile.points,{angle:185,db:{}}]}])test(name,{...profile,...patch});
  near(...pair(name).map(fn=>{
    const api=fn(profile),out=[];
    for(const rotation of [null,[0,-1,0,1,0,0,0,0,1],Array(9).fill(0)]){
      const axis=api.orient(rotation);
      out.push(axis);
      for(let i=-12;i<=12;i++)out.push(api.sample(axis,[i,2-i,i*.25]));
      out.push(api.sample(axis,[0,0,0]),api.sample(axis,axis),api.sample(axis,axis.map(x=>-x)));
    }
    return out;
  }),'radiation');
}
{
  const name='earlyReflections.compile',room={min:[-4,-2,-3],max:[4,2,3]},panel={center:[0,0,0],u:[0,1,0],v:[0,0,1]};
  for(const bad of [{order:3},{room:{min:room.min,max:room.min}},{panels:{p:{...panel,v:panel.u}}},{maxTaps:0}])test(name,bad);
  for(const config of [{},{room},{room,order:1},{room,panels:{divider:panel}},{room,gain:0},
    {room:{...room,faces:{west:false,east:'glass'}},materials:{glass:{gain:.4,cutoff:2100}},maxDelay:.025},
    {panels:{oblique:{...panel,u:[-2,2,0]}},order:1}]){
    const run=fn=>{
      const api=fn(config),calls=[],results=[];
      for(const at of [[1,1,1],[-1,.25,0],[4,0,1],[1,2,3]]){
        const target=[-2,1,-1];
        const taps=api.trace(at,target);
        if(config.room===room&&config.gain!==0&&!config.panels&&at[0]===1&&at[1]===1)assert(taps.length);
        for(const tap of taps)assert.equal(tap.apparentSource,tap.points.at(-1));
        results.push(taps,api.trace(at,target,{visible:(a,b)=>{calls.push([a,b]);return b[0]>=0},
          distanceGain:d=>{calls.push(d);return 1/(1+d)}}));
      }
      results.push(outcome(()=>api.trace([],[])));
      return [calls,results];
    };
    near(...pair(name).map(run),'echoes');
  }
}
{
  const at=[1,2,3],normal=[0,1,0],heading=[1,1,0];
  for(const profile of [null,{wetness:.5},{wetness:1,friction:0,temperature:-12,revision:3}])
    test('contactEffects.capture',{id:'car',tick:7,substep:profile?0:null,dt:.01},{point:at,id:'old'},5,'step',
      {speed:-3,load:2,travel:0,normal,heading,profile});
  const log={format:'ink-studio/story-events',version:1,id:'town',dt:.1,from:0,to:4,coverage:'complete',dropped:0,
    events:[{id:'2.1',tick:2,kind:'hit',system:'wall',contact:{point:at,normal,heading}}]};
  const rules={};
  for(const kind of ['mark','particles','contact','palette','light','fog','shader']){
    const detail=kind==='palette'?{channel:'fog',colors:['#123456']}:{};
    rules[kind]={on:{kind:'hit'},cue:{kind,detail:{...detail,attack:.2,release:.3,value:.75,offset:[0,0,1]}}};
  }
  const plan={format:'ink-studio/event-visual-effects-plan',id:'splash',version:1,rules};
  const fx='eventVisualEffects.';
  test(fx+'project',log,{...plan,rules:{bad:{on:{kind:'hit'},cue:{kind:'light',detail:{radius:-1}}}}});
  const sheet=test(fx+'project',log,plan);
  assert.equal(sheet?.presentationCues.cues.length,7);
  test(fx+'open',{...sheet,id:'other'});
  const sample=fn=>{
    const api=fn(sheet);
    return [0,.2,.25,.5,.95,1.2,2].flatMap(t=>[api.sample(t),api.sample(t,{throughTick:1}),api.sample(t,{branch:'other'})]);
  };
  near(...pair(fx+'open').map(sample),'sample effects');
  const value=pair(fx+'open')[0](sheet).sample(.5);
  const palette=[[0,0,0],[255,255,255],[255,220,140]];
  near(...pair(fx+'stamp').map(fn=>{
    const calls=[];
    fn({P:palette,count:()=>calls.length,iso:(...args)=>calls.push(args),disc:(...args)=>calls.push(args),
      describeSplats:(...args)=>calls.push(args)},value);
    assert(calls.length>30);
    return calls;
  }),'particles');
  test(fx+'paint',{renderSdfSources:()=>[]},value,palette);
  test(fx+'paint',{}, {active:[]},palette);
  const far={bounds:{min:[30,30,30],max:[31,31,31]}};
  assert.equal(test(fx+'paint',{P:palette,renderSdfSources:()=>[far]},value,palette).marks[0].samples,0);
  near(...pair(fx+'optics').map(fn=>{
    const row=value.active.find(row=>row.kind==='light');
    const scene={areaLights:[{id:'event-fx-'+row.id},{id:'event-fx-'+row.id+'-fx'}]};
    fn(scene,value);
    const {shapedAtmosphere,...rest}=scene;
    assert.equal(shapedAtmosphere.length,1);
    assert.equal(scene.areaLights.at(-1).id,'event-fx-'+row.id+'-fx-fx');
    return [rest,Object.keys(shapedAtmosphere[0])];
  }),'lights and fog');
  const recording=original.KIT.world.runtime.create({id:'town'}).recording();
  const [before,after]=pair(fx+'replay');
  near(await before(recording,plan),await after(recording,plan),'replay');
  for(const fn of pair(fx+'replay')){
    await assert.rejects(fn({},{}),{message:'Expected a version 1 event visual effects plan'});
  }
}
{
  const name='cameras.follow';
  for(const tuning of [{yaw:NaN},{followRate:-1},{distance:0},{maxPitch:2},{pitch:2},{airInfluence:2},{invalid:1}])
    test(name,{tuning});
  for(const localUp of [false,true]){
    const run=fn=>{
      const api=fn({localUp,tuning:{yaw:-.4,pitch:.45,armRate:3}}),calls=[];
      const actor={mode:'ground',position:[1,2,3],up:[0,-1,0]};
      const clearance=(p,r)=>{calls.push([p,r]);return calls.length<4?.85:Infinity};
      let state=api.start(actor,{clearance});
      const result=[api.tuning,state,api.step(null,actor,0)];
      assert(Object.isFrozen(state.pose));
      for(let i=0;i<18;i++){
        const next={position:[i,i%4-2,i===9?55:2],mode:i%3?'air':'swim',up:[i,-2,1]};
        state=api.step(state,next,.016,{yaw:i*.03,pitch:i%5===1?-.5:.24,clearance:i===5?()=>-.1:clearance});
        result.push(state,api.handoff(state,{actor:next}));
      }
      const {target,...camera}=state.pose;
      result.push(api.handoff(state,{actor,camera,link:{opening:{direction:a=>a.slice().reverse()}}}),
        api.handoff(state,{actor,camera:state.pose}),api.handoff(null,{actor}),
        outcome(()=>api.step(state,actor,-1)),outcome(()=>api.step(state,actor,1,{clearance:()=>NaN})),
        outcome(()=>api.start({})),outcome(()=>api.handoff(state,{actor,camera:{}})));
      return [result,calls];
    };
    near(...pair(name).map(run),'follow');
  }
}
{
  const overflow={...plan,tracks:{hit:{...tracks.hit,impulse:[1e308,0,0]}}};
  near(...pair(prepare).map(fn=>{
    const api=fn(overflow);
    const event=outcome(()=>api.process(2));
    assert.equal(event.message,'Contact impulse and average force disagree');
    assert.equal(api.view().sample,0);
    const result=outcome(()=>api.process(2,{collectEvents:false}));
    assert.equal(result.message,'Contact excitation exceeded its numeric range');
    assert.equal(api.view().sample,0);
    return [event,result];
  }),'overflow rollback');
  test(compile,{...plan,tracks:{bad:{...tracks.bow,normal:[Number.MIN_VALUE,0,0]}}});
  test('contactEffects.capture',{id:'rig',tick:0,dt:0},{},0,'impact',{profile:{wetness:0,friction:0,other:5}});
}
assert.equal(tested.size,methods.size);
console.log('Compared dynamics paths',tested.size,'partial',partial.size);
report();
