import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {functions as animation_timing} from '../build/animation/timing.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as animation_pose} from '../build/animation/pose.mjs';
import {functions as animation_presentation} from '../build/animation/presentation.mjs';
import {functions as animation_blocking} from '../build/animation/blocking.mjs';
import {functions as animation_events} from '../build/animation/events.mjs';
import {functions as animation_sequence} from '../build/animation/sequence.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';

const modules={animation_timing,animation_deform,animation_pose,animation_presentation,animation_blocking,
  animation_events,animation_sequence,animation_raised,geometry_math};
const {near,report}=suite('Clip sequencing, nonlinear source keys, sole alignment, travel loops and cut suggestions');
const paths=new Map(),load=path=>{
  if(paths.has(path))return paths.get(path);
  const v=path.split('.').reduce((item,k)=>item[k],original);
  assert.notEqual(typeof v,'function',path);
  return v;
};
install({ink:name=>modules[name]??{},load,provide:(path,fn)=>paths.set(path,fn)});
const A=original.KIT.anim,B={clip:load('KIT.anim.clip'),poseShelf:{create:load('KIT.anim.poseShelf.create')},
  poseBlocking:{create:load('KIT.anim.poseBlocking.create')},sequence:{create:load('KIT.anim.sequence.create')}};
const parts={body:{name:'body',parent:null,frame:[]},foot:{name:'foot',parent:'body',frame:[]}};
function rig(){
  return {parts,pose:{original:true},solve(){return this;},point(name,p){
    const origin=this.pose.body.pos,offset=this.pose[name]?.pos??[0,0,0];
    return p.map((v,i)=>v+origin[i]+offset[i]);
  }};
}
function setup(api){
  const shelf=api.poseShelf.create({poses:[
    {id:'stand',pose:{body:{pos:[.05,0,0]},arm:{rot:[2,3,4],scale:1}}},
    {id:'aim',pose:{body:{pos:[.15,0,-.1]},arm:{rot:[80,7,19],scale:1.25}}}
  ]});
  const action=api.poseBlocking.create(shelf,{keys:[{time:0,pose:'stand'},{time:.35,bias:.3},{time:.55,pose:'aim'}]});
  const walk=api.clip({dur:1,fps:30,tracks:{
    'body.pos':[[0,[0,0,0]],[.2,[0,0,0]],[.8,[.2,0,.15]],[1,[.2,0,.15]]],
    'foot.pos':[[0,[.01,0,0]],[1,[.08,0,.02]]],
    'arm.rot':[[0,[179,0,0]],[.24,[-175,10,25]],[.56,[7,3,4]],[1,[2,3,4]]],
    'arm.stretch':[[0,1],[1,1.1]]},
    cues:[[0,'begin'],[.5,'foot'],[1,'last'],{id:'buzz',time:.31,duration:.95},{enabled:false,id:'mute',time:.2}],
    events:[{name:'named',time:.5,data:{side:'left'}}]});
  const steps=[{id:'enter',clip:'walk',duration:.95,ease:'in-sine'},
    {id:'pose',clip:'action',duration:.7,ease:'in-out-sine'},{id:'exit',clip:'walk',in:.05,out:.95,ease:'out-sine'}];
  return {clips:{action,walk},steps,root:'body',alignment:'foot',puppet:rig(),
    feet:[{id:'sole',part:'foot',point:[0,0,0]}],height:1.4};
}
function metadata(plan){
  const {steps,duration,fps,alignment,travel,markers,handoffs,keys,cues,change}=plan;
  let review=null;
  if(change){
    const {timeAt,...data}=change;
    review={...data,points:[-.45,0,.13,.7,1,123].map(timeAt)};
    assert.throws(()=>timeAt(Infinity),/finite/);
  }
  return {steps,duration,fps,alignment,travel,markers,handoffs,keys,cues,review};
}
function play(api){
  const input=setup(api),initial=input.puppet.pose,frame=input.puppet.parts.foot.frame;
  const sequence=api.sequence.create(input),log=[metadata(sequence)];
  assert.equal(input.puppet.pose,initial);
  assert.equal(input.puppet.parts.foot.frame,frame);
  assert.equal(sequence.handoffs[0].alignment,'foot');
  assert.equal(sequence.align('foot'),sequence);
  assert.equal(sequence.arrange(sequence.steps),sequence);
  assert.equal(sequence.edit('enter',{duration:.95}),sequence);
  assert.ok(Object.isFrozen(sequence)&&Object.isFrozen(sequence.keys)&&sequence.steps.every(Object.isFrozen));
  for(const mode of ['once','loop','travel-loop']){
    const duration=sequence.duration;
    for(const t of [-.2,0,.25,.95,1.12,1.65,2,duration-1e-12,duration,duration*9,duration*9+.01,
      ...sequence.keys.map(k=>k.time),...sequence.markers.map(m=>m.time)]){
      const at=sequence.at(t,{mode});
      assert.ok(sequence.steps.includes(at.step));
      const out={unrelated:{test:true}};
      assert.equal(sequence.sample(t,out,{mode}),out);
      assert.equal('unrelated' in out,false);
      log.push([at,out,sequence.sample(t,null,{held:true,mode})]);
    }
    for(const [from,to] of [[-4,-1],[-1,0],[0,.32],[.2,2],[0,duration],[duration,duration*2],[-1,duration*3+.1]])
      log.push(sequence.eventsBetween(from,to,{mode}));
  }
  for(const plan of [sequence.align('source'),sequence.align('root'),sequence.edit('pose',{in:.1,out:.47}),
    sequence.edit('exit',{ease:'linear',duration:.86}),sequence.arrange([...sequence.steps].reverse()),
    sequence.arrange(sequence.steps.slice(0,2)),sequence.arrange([...sequence.steps,{id:'again',clip:'walk'}])])
    log.push(metadata(plan));
  for(let i=0;i<2;i++)log.push(sequence.suggestCut(i,{radiusFrames:2}),metadata(sequence.applyCut(i,{radiusFrames:2})));
  return log;
}
near(play(A),play(B),'sequenced clips');
function cut(api){
  const left=api.clip({dur:1,fps:12,tracks:{'head.rot':[[0,[0,0,0]],[.75,[0,0,0]],[1,[0,85,0]]]}});
  const right=api.clip({dur:1,fps:12,tracks:{'head.rot':[[0,[0,0,0]],[1,[0,0,0]]]}});
  const plan=api.sequence.create({clips:{left,right},steps:[{id:'a',clip:'left'},{id:'b',clip:'right'}]});
  const result=plan.suggestCut(0),updated=plan.applyCut(0);
  assert.ok(result&&result.improvement>=6);
  assert.ok(updated.handoffs[0].score>plan.handoffs[0].score);
  assert.equal(plan.steps[0].out,1);
  assert.throws(()=>plan.at(1,{mode:'travel-loop'}),TypeError);
  return [result,metadata(updated)];
}
near(cut(A),cut(B),'retimed cut candidate');
for(const api of [A,B]){
  const input=setup(api),plan=api.sequence.create(input);
  for(const patch of [{steps:[]},{steps:[input.steps[0],input.steps[0]]},{root:'foot'},
    {height:0},{steps:[{id:'step',clip:'bad'}]},{steps:[{id:'step',clip:'walk',in:.5,out:.4}]}])
    assert.throws(()=>api.sequence.create({...input,...patch}));
  assert.throws(()=>plan.at(NaN),/finite/);
  assert.throws(()=>plan.at(Number.MAX_VALUE,{mode:'loop'}),/precision/);
  assert.throws(()=>plan.eventsBetween(1,0),/ordered/);
  assert.throws(()=>plan.eventsBetween(0,1e6,{mode:'loop'}),/too many/);
  assert.throws(()=>plan.suggestCut(1,{radiusFrames:0}),/radius/);
  assert.throws(()=>plan.edit('missing',{}),/Unknown/);
  assert.throws(()=>plan.edit('pose',{duration:1e-9}),RangeError);
}
report();
