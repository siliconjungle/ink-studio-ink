import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {functions as animation_retarget} from '../build/animation/retarget.mjs';
import {functions as animation_timing} from '../build/animation/timing.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as animation_pose} from '../build/animation/pose.mjs';
import {functions as animation_presentation} from '../build/animation/presentation.mjs';
import {functions as animation_events} from '../build/animation/events.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';

const modules={animation_retarget,animation_timing,animation_deform,animation_pose,animation_presentation,
  animation_events,animation_raised,geometry_math};
const {near,report}=suite('Retarget profiles, aim chains, channel conversion, stepped and multi-turn bakes');
const paths=new Map(),load=path=>{
  if(paths.has(path))return paths.get(path);
  const value=path.split('.').reduce((item,key)=>item[key],original);
  assert.notEqual(typeof value,'function',path);
  return value;
};
install({ink:name=>modules[name]??{},load,provide:(name,fn)=>paths.set(name,fn)});
const A=original.KIT.anim,B={clip:load('KIT.anim.clip'),retarget:{create:load('KIT.anim.retarget.create')}};
const identity=[1,0,0,0,1,0,0,0,1],zero=[0,0,0];
const profile={root:'pelvis',roles:{pelvis:{},limb:{aim:'joint'},joint:{aim:'tip'},tip:{marker:true},
  offset:{aim:'skipped'},skipped:{aim:'offset'},nose:{}},scaleChains:[['pelvis','limb','joint','tip']]};
function rig(target){
  const pivots=target?{root:zero,arm:[.8,1,.5],hand:[1.55,1.3,.1],nose:[.3,.8,.1],offset:[0,1,0]}:
    {hips:zero,fore:[.1,.6,.15],wrist:[.3,.7,.1],nose:[.3,.7,.2],offset:[.3,.2,.1]};
  const parts=Object.fromEntries(Object.entries(pivots).map(([key,pivot])=>[key,{pivot,frame:[]}]));
  const puppet={parts,pose:{saved:{}},solve(){return this;},point(part,p){
    return p.map((v,i)=>v+(this.pose[part]?.pos?.[i]??0));
  }};
  const roles=target?{pelvis:'root',limb:{part:'arm',up:[1,0,0]},tip:'hand',nose:'nose',offset:'offset'}:
    {pelvis:'hips',limb:'fore',tip:{part:'wrist',point:[.28,.71,.11]},nose:'nose',offset:{part:'offset',axis:[0,1,0]}};
  return {puppet,roles,...(target&&{forward:[.1,.3,-1],up:[.25,1,.2]})};
}
function setup(api,travel,units=false){
  const source=rig(false),target=rig(true);
  if(units){source.unit=2;target.unit=3;}
  const clip=api.clip({id:'reach',name:'Reach',dur:1,fps:24,loop:true,cues:[[.5,'hit']],events:[{name:'swap',time:.82}],
    tracks:{'hips.pos':[[0,zero],[.43,[1,.13,-.5]],[1,[2,-.24,1]]],
      'hips.rot':[[0,zero],[.44,[0,160,0]],[1,[0,720,0]]],
      'fore.pos':[[0,zero],[1,[.2,.3,.5]]],'fore.rot':[[0,zero],[.4,[10,26,-8]],[1,[18,28,6]]],
      'fore.turn':[[0,identity],[1,[.8,.12,.07,-.11,.7,.2,.03,-.2,1.1]]],
      'fore.scale':[[0,[1,1.2,.8]],[1,[.73,1,1.41]]],'nose.scale':[[0,1.1],[1,1.1]],
      'nose.show':[[0,0,'step'],[.35,1,'step'],[1,.5]],'offset.rot':[[0,zero],[.5,[4,7,8]],[1,[50,-15,0]]] }});
  return {clip,source,target,travel,profile};
}
for(const travel of ['scaled','unscaled','in-place']){
  const left=setup(A,travel,travel==='in-place'),right=setup(B,travel,travel==='in-place');
  const a=A.retarget.create(left),b=B.retarget.create(right);
  assert.ok(Object.isFrozen(b));assert.equal(b.status,'ready');
  near(a.report(),b.report(),'bindings');
  b.report().roles.length=0;
  near(a.report(),b.report(),'independent report');
  const saved=right.target.puppet.pose,frames=right.target.puppet.parts.arm.frame;
  for(const time of [-1,0,.01,.24,.3,.35,.5,.62,.79,.88,.92,1,2]){
    near(a.sample(time),b.sample(time),'pose '+travel);
    near(a.landmarks(time),b.landmarks(time),'landmarks');
  }
  assert.equal(right.target.puppet.pose,saved);assert.equal(right.target.puppet.parts.arm.frame,frames);
  for(const fps of [1,12.5,24]){
    const x=a.bake({fps}),y=b.bake({fps});
    assert.equal(x.frames,y.frames);
    near(x.definition,y.definition,'baked '+fps);
    for(const t of [0,.01,.3499999,.35,.66,.77,.99])near(x.clip.sample(t),y.clip.sample(t),'playback');
  }
}
for(const [id,spec] of Object.entries(A.retarget.profiles)){
  const rig=scale=>({puppet:{parts:Object.fromEntries(Object.keys(spec.roles).map((name,i)=>
    [name,{pivot:[Math.cos(i)*.1,scale*i,Math.sin(i)*.2]}]))}});
  const opts={profile:id,source:rig(.25),target:rig(.47),clip:{dur:1,tracks:[],sample:()=>({[spec.root]:{pos:[1,2,3]}})}};
  const a=A.retarget.create(opts),b=B.retarget.create(opts);
  assert.equal(b.status,'ready');
  near(a.report(),b.report(),id);near(a.sample(.5),b.sample(.5),id);
}
for(const update of [
  s=>{delete s.target.roles.pelvis;},s=>{s.target.roles.joint='missing';},
  s=>{s.target.roles.tip={part:'hand',marker:false};},
  s=>{s.clip.tracks.push({part:'fore',ch:'stretch'},{part:'other',ch:'rot'});}
]){
  const spec=setup(A,'scaled');update(spec);
  const a=A.retarget.create(spec),b=B.retarget.create(spec);
  near(a.report(),b.report(),'diagnostics');
  if(b.status==='unsupported')assert.throws(()=>b.sample(0));
}
for(const invoke of [
  (fn,s)=>fn({...s,profile:'unknown'}),(fn,s)=>fn({...s,target:{...s.target,unit:1}}),
  (fn,s)=>fn({...s,target:{...s.target,up:s.target.forward}}),
  (fn,s)=>fn({...s,source:{...s.source,roles:{pelvis:'hips',nose:'hips'}}}),
  (fn,s)=>fn(s).sample(NaN),(fn,s)=>fn(s).bake({fps:241}),
  (fn,s)=>fn({...s,clip:{...s.clip,dur:600}}).bake({fps:24}),
  (fn,s)=>fn({...s,clip:{...s.clip,tracks:[{part:'hips',ch:'rot',keys:[{t:0,v:zero},{t:1,v:[1e6,0,0]}]}]}}).bake(),
  ...[{rot:[1]},{pos:null},{turn:[...zero,...zero,...zero]},{scale:[1,2]},{show:NaN}]
    .map(value=>(fn,s)=>fn({...s,clip:{...s.clip,sample:()=>({hips:value})}}).sample(.2))
]){
  const spec=setup(A,'scaled');
  let failure;
  try{invoke(A.retarget.create,spec);}catch(e){failure=e;}
  assert.ok(failure);
  assert.throws(()=>invoke(B.retarget.create,spec),{name:failure.name,message:failure.message});
}
report();
