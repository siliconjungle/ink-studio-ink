import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {functions as animation_fx} from '../build/animation/fx.mjs';
import {functions as animation_frames} from '../build/animation/frames.mjs';
import {functions as animation_events} from '../build/animation/events.mjs';
import {functions as animation_puppet} from '../build/animation/puppet.mjs';
import {functions as animation_bones} from '../build/animation/bones.mjs';
import {functions as animation_correctives} from '../build/animation/correctives.mjs';
import {functions as animation_view_poses} from '../build/animation/view_poses.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as animation_surface} from '../build/animation/surface.mjs';
import {functions as animation_rig} from '../build/animation/rig.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';

const modules={animation_fx,animation_frames,animation_events,animation_puppet,animation_bones,
  animation_correctives,animation_view_poses,animation_deform,animation_raised,animation_surface,animation_rig,geometry_math};
const registered=new Map(),load=path=>{
  if(registered.has(path))return registered.get(path);
  const ref=path.split('.').reduce((v,k)=>v[k],original);
  assert.notEqual(typeof ref,'function','Unported FX dependency '+path);
  return ref;
};
install({ink:name=>modules[name]??{},load,provide:(path,fn)=>registered.set(path,fn)});
const A=original.KIT,B={puppet:load('KIT.puppet'),anim:{motionFx:{create:load('KIT.anim.motionFx.create')}}};
const {near,report}=suite('Motion FX masks, smears, volume, trails, sweep budgets and pose transactions');
const keys=[[1,.4],[.5,.9,'in-out-sine'],[.1,.35,'out-back'],[0,1,'step-start']];
const effects=[
  {id:'lift',kind:'stretch',parts:['arm','arm'],axis:[1,1,0],strength:-.35,keys},
  {id:'fast',kind:'stretch',preserveVolume:false,keys},
  {id:'reach',kind:'smear',lookback:.07,length:.15,gain:.08,threshold:.01,keys},
  {id:'after',kind:'trail',parts:['arm','body'],copies:3,opacity:.7,color:2,lookback:.2,keys},
  {id:'sweep',kind:'sweep',parts:['arm'],samples:4,width:.05,spacing:.14,
    base:[0,.2,0],tip:[.6,.25,0],keys}
];
function builder(first=0){
  return {P:[[0,0,0],[127,19,63],[63,198,26]],count:()=>first,iso(){first++;}};
}
function setup(K,capacity){
  const n=264,b=builder(n),fx=K.anim.motionFx.create(b,{duration:1,capacity,trailLimit:6,effects});
  assert.ok(Object.isFrozen(fx)&&Object.isFrozen(fx.effects()[0].keys[0]));
  assert.throws(()=>fx.apply(.2),TypeError);
  const count=b.count(),data=new Float32Array(count*16),world={count,data};
  for(let id=0;id<n;id++)data.set([id*.005,id*.01,id*.002,id===4?0:.83,.05,.01,.03,1234,.045,.01,.04],id*16);
  const parts={body:{pivot:[0,0,0],ids:Array.from({length:260},(_,i)=>i)},arm:{parent:'body',
    pivot:[.14,.5,.1],ids:[260,261,262,263],axis:[1,0,0]}};
  const actor=K.puppet(world,{parts}),log=[];
  actor.pose={body:{pos:[1,2,3]}};
  const pose=actor.pose,frame=actor.parts.arm.frame;
  actor.deformVisual('body',p=>p.slice());
  function sample(t,p){
    log.push(t);
    if(t===.413)throw new Error('Artist sampler');
    p.pose.body={pos:[t,.5*t*t,.1*t],rot:[20*t,6*t,-5*t]};
    p.pose.arm={rot:[0,0,80*t],show:t>=.7&&t<.8?0:1};
    p.deform('arm',q=>[q[0]+.02*q[1],q[1],q[2]]);
  }
  fx.bind(world,actor,sample);
  assert.throws(()=>fx.bind(world,actor,sample),TypeError);
  const visual=()=>actor.names.map(name=>actor.parts[name].visual.map(map=>map([.41,.27,.03])));
  function run(t,before=false){
    log.length=0;
    const state=fx.apply(t,{before});
    assert.equal(actor.pose,pose);
    assert.equal(actor.parts.arm.frame,frame);
    return {state,log:log.slice(),visual:visual(),rows:world.anim.rows,output:world.data.subarray(n*16)};
  }
  return {fx,run,actor,pose,frame};
}
for(const capacity of [7,240]){
  const a=setup(A,capacity),b=setup(B,capacity);
  near(a.fx.effects(),b.fx.effects(),'normalized');
  for(const time of [-.1,0,.018,.1,.18,.27,.5,.729,.93,1,1.01]){
    near(a.fx.at(time),b.fx.at(time),'mask');
    const left=a.run(time),right=b.run(time);
    for(const key of ['state','visual','log','rows'])near(left[key],right[key],key+' '+time);
    for(let j=0;j<left.output.length;j++)near(left.output[j],right.output[j],'stream '+time+' '+j,1e-7);
  }
  near(a.run(.6,true),b.run(.6,true),'before');
  for(const session of [a,b]){
    const {fx,actor,pose,frame}=session,old=fx.effects();
    for(const update of [{parts:['missing']},{color:3},{keys:[[0,0],[0,1]]},{threshold:NaN},{axis:[0,0,0]}]){
      assert.throws(()=>fx.edit('after',update));
      assert.equal(fx.effects(),old);
    }
    assert.throws(()=>fx.edit('missing',{}));
    assert.throws(()=>fx.setEffects([effects[0],effects[0]]));
    assert.throws(()=>fx.at(NaN));
    assert.throws(()=>session.run(.413),/Artist sampler/);
    assert.equal(actor.pose,pose);
    assert.equal(actor.parts.arm.frame,frame);
  }
  for(const [id,patch] of [['after',{copies:1,opacity:.25}],['lift',{enabled:false}],['sweep',{samples:2}]])
    near(a.fx.edit(id,patch),b.fx.edit(id,patch),'published edit');
  near(a.run(.3),b.run(.3),'after edit',1e-7);
}
for(const ease of A.anim.EASES){
  const spec={duration:1,capacity:1,effects:[{id:'s',kind:'stretch',keys:[[0,.1,ease],[1,.88]]}]};
  const a=A.anim.motionFx.create(builder(),spec),b=B.anim.motionFx.create(builder(),spec);
  for(let i=0;i<=12;i++)near(a.at(i/12),b.at(i/12),ease);
}
report();
