import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {installArt} from '../web/portcolor-art.mjs';
import {review as clothReview} from '../web/physics-review.mjs';
import {math} from '../web/geometry.mjs';
import {functions as animation_timeline} from '../build/animation/timeline.mjs';
import {functions as animation_timing} from '../build/animation/timing.mjs';
import {functions as animation_presentation} from '../build/animation/presentation.mjs';
import {functions as animation_contacts} from '../build/animation/contacts.mjs';
import {functions as animation_pose} from '../build/animation/pose.mjs';
import {functions as animation_events} from '../build/animation/events.mjs';
import {functions as animation_review} from '../build/animation/review.mjs';
import {functions as animation_blocking} from '../build/animation/blocking.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';
import {functions as portcolor_art} from '../build/portcolor/art.mjs';
import {functions as physics_xpbd} from '../build/physics/xpbd.mjs';

const modules={animation_timeline,animation_timing,animation_presentation,animation_contacts,animation_pose,
  animation_events,animation_review,animation_blocking,animation_deform,animation_raised,geometry_math,portcolor_art};
const {near,report}=suite('Animation timeline editing, focus, corrections, transfers and cloth cadence');
const paths=new Map(),load=path=>{
  if(paths.has(path))return paths.get(path);
  const value=path.split('.').reduce((v,k)=>v[k],original);
  assert.notEqual(typeof value,'function','Missing compiled dependency '+path);
  return value;
};
const bridge={ink:name=>modules[name]??{},load,provide:(path,fn)=>paths.set(path,fn),original:load};
install(bridge);installArt(bridge);
paths.set('KIT.cloth.review.clip',clothReview(physics_xpbd,math(geometry_math)).clip);
const A=original.KIT.anim,B={clip:load('KIT.anim.clip'),timeline:{create:load('KIT.anim.timeline.create')}};
const identity=[1,0,0,0,1,0,0,0,1],zero=[0,0,0];
function scene(api,kind='clip'){
  const log=[],body={name:'body',P:identity,frame:[],pivot:zero};
  const anim={rows:new Uint8Array(1),update(dt,time){actor.sampler(time,dt,actor);}};
  const actor={anim,parts:{body,prop:{...body,name:'prop',frame:[]}},pose:{},
    setPoseSampler(fn){this.sampler=fn;},solve(){return this;},point(name,p){return p.map((x,i)=>x+(this.pose[name]?.pos?.[i]??0));}};
  const world={count:32,data:new Float32Array(512),cam:{target:[0,1,0],yaw:.3},anim,
    look:{artDirection:{cadence:{cloth:12}}}};
  const clip=api.clip({dur:1,loop:true,fps:24,tracks:{
    'body.pos':[[0,zero],[.4,[.04,0,0]],[.5,[.51,0,0]],[1,[.6,0,0]]],
    'body.rot':[[0,zero],[.45,[55,0,0]],[1,[5,0,0]]]},cues:[[.5,'step'],[.9,'stop']]});
  const motionLayers={duration:1,layers:[{parts:['body'],id:'motion'}],
    apply(pose,time){pose.body.pos[2]+=time*.01;return pose;},at:(time,{enabled})=>({time,enabled})};
  let sample;
  const fx={duration:1,bind(w,p,f){assert.equal(w,world);assert.equal(p,actor);sample=f;},
    apply(t,{before}){const temp={};sample(t/2,temp);return {before,target:temp.pose.body.pos};},
    effects:()=>[{id:'trail',keys:[[.1,1],[.4,.3]]}]};
  const panel={first:4,count:4,nu:2,nv:2,drawPose(stage,points){
    assert.equal(stage.D,world.data);assert.equal(stage.base,world.data);log.push(Array.from(points));}};
  const payload={format:'ink-cloth-bake-v1',sourceTime:.15,nu:2,nv:2,regions:['pin','pin','free','protected'],fps:30,
    frames:Array.from({length:11},(_,i)=>Array.from({length:12},(_,j)=>Math.sin(.2*i+j)))};
  const take={nu:2,nv:2,sourceTime:.7,duration:.5,sample:t=>[t,2*t]};
  const cloth=[{id:'late',panel,take},{id:'early',panel,take:payload,before:t=>[0,t,-1]}];
  const contacts={sockets:{left:{point:[0,1,0]},right:{point:[1,.5,0]}},
    prop:{part:'prop',socket:'left',keys:[{id:'pass',time:.4,to:'right',settle:.24}]}};
  const review={height:1,fps:24,probes:[{id:'sole',part:'body',foot:true,point:zero}]};
  const sequence={duration:1,fps:18,markers:[],keys:[{time:.5}],steps:[{id:'one'}],handoffs:[],cues:[[.2,'foot']],
    change:{start:.1,end:.7},sample:(t,out,{held})=>clip.sample(held?0:t,out,{sourceTime:true})};
  const blocking={clip,markers:[{time:.2}],held:{sample:()=>clip.sample(.25)}};
  const opts={world,puppet:actor,fx,cloth,motionLayers,...(kind==='clip'?{clip,contacts,review}:kind==='blocking'?{blocking}:{sequence})};
  return {world,actor,log,opts,shot:api.timeline.create(opts)};
}
function reportData(shot,before){
  const data=shot.report({before});
  if(!data.focus)return data;
  const {timeAt,...focus}=data.focus;
  return {...data,focus,times:[-.05,0,.4,1,2].map(timeAt)};
}
for(const kind of ['clip','blocking','sequence']){
  const left=scene(A,kind),right=scene(B,kind),a=left.shot,b=right.shot;
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.sprite.pivot));
  near(a.snapshot(),b.snapshot(),'initial');near(a.cues(),b.cues(),'cues');
  near(reportData(a),reportData(b),'report');
  const part='body';
  for(const loop of [null,{start:.2,end:.75},{start:.7,end:.3,wraps:true}]){
    const patch={loop,part,time:.65,direction:5,stage:'spline'};
    near(a.set(patch),b.set(patch),'set');
    if(loop){b.snapshot().loop.start=10;assert.equal(b.snapshot().loop.start,loop.start);}
    for(const t of [-4,-.35,0,.1,.5,1,1.13,12345])near(a.timeAt(t),b.timeAt(t),'loop',0);
  }
  if(kind==='clip'){
    const review=a.motionReview(),other=b.motionReview();
    assert.ok(review.findings.length>1);
    const original=a.snapshot();
    for(const {id} of review.findings){
      near(a.focus(id),b.focus(id),'focus');
      near(reportData(a,true),reportData(b,true),'focus report');
      const prior=a.snapshot();
      near(a.clearFocus(),b.clearFocus(),'clear');
      near(a.restore(prior),b.restore(prior),'restore');
      assert.equal(!!review.accept(id),!!other.accept(id));
    }
    near(a.clearFocus(),b.clearFocus(),'nested focus');
    near(original,b.snapshot(),'focus restoration');
  }
  for(const stage of ['block','spline','polish'])for(const before of [false,true]){
    near(a.set({stage}),b.set({stage}),'stage');
    for(const t of [0,.14,.17,.31,.45,.68,.7,.85,1]){
      const out={stale:true},opts={before,artDirection:t===.17?false:t===.31?{cadence:{cloth:16}}:undefined};
      assert.equal(b.sample(t,out,opts),out);
      near(a.sample(t,{},opts),out,'pose');
      near(a.frame(t,opts),b.frame(t,opts),'frame');
      near(left.actor.pose,right.actor.pose,'live');
      near(left.log.at(-1),right.log.at(-1),'cloth');
    }
    near(reportData(a,before),reportData(b,before),'lanes');
  }
  for(const invoke of [
    x=>x.set({missing:1}),x=>x.set({stage:'other'}),x=>x.set({direction:8}),x=>x.set({part:'absent'}),
    x=>x.set({loop:{start:.1,end:0}}),x=>x.restore({version:0}),x=>x.restore({...x.snapshot(),focus:{id:'missing'}}),
    x=>x.focus('missing'),x=>x.frame(-1),x=>x.sample(2),x=>x.timeAt(NaN)
  ]){
    const saved=b.snapshot();
    let error;
    try{invoke(a);}catch(e){error=e;}
    assert.ok(error);
    assert.throws(()=>invoke(b),{name:error.name,message:error.message});
    near(saved,b.snapshot(),'transaction');
  }
  right.actor.setPoseSampler(()=>{});
  assert.throws(()=>b.frame(),/no longer owns/);
  const {opts}=right;
  for(const patch of [{clip:null},{clip:opts.blocking?.clip??{},blocking:{}},{sprite:{width:0}},
    {cloth:[opts.cloth[0],{...opts.cloth[0],id:'dup'}]},{motionLayers:{duration:2}}])
    assert.throws(()=>B.timeline.create({...opts,...patch}));
}
report();
