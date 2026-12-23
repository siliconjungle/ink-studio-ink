import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/review.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as P} from '../build/animation/pose.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as S} from '../build/animation/presentation.mjs';
import {timing} from '../web/animation-timing.mjs';
import {presentation} from '../web/animation-presentation.mjs';
import {poses,clips} from '../web/animation-pose.mjs';
import {motionReview} from '../web/animation-review.mjs';

const {near,number,report}=suite('Motion review, drift, spacing spikes, arc kinks, loop corrections and pose isolation');
const K=original.KIT,load=path=>path.split('.').reduce((item,key)=>item[key],original);
const anim=timing(T,D);
Object.assign(anim,presentation(S,load),poses(P,T,anim,load));
anim.clip=clips(P,T,anim,load);
const A=K.anim.motionReview.create,B=motionReview(I,anim);
const probes=['foot','spike','arc','still'].map(id=>({id,part:id,point:[0,0,0],label:'Track '+id,foot:id==='foot'}));
const probePose=i=>({
  foot:{pos:[i*.004,i<=9?0:.2,0],rot:[i===0?174:-170,i,0],show:i>12?1:0,scale:1+.2*i/24},
  spike:{pos:[.01*i+(i>7?.18:0),.7,0],stretch:1+i/36,turn:i?K.M.id():K.M.rot([0,1,0],.25)},
  arc:{pos:[.015*Math.min(i,13),.35,.015*Math.max(0,i-13)],rot:[360*i/24,0,0]},
  still:{pos:[0,0,0],scale:[1.25,.9,1.15],...(i===0?{turn:K.M.id(),twist:.1}:{waist:.2})}
});
function scene(){
  const pose={live:{}},maps=[()=>{}];
  const puppet={pose,parts:Object.fromEntries(probes.map(p=>[p.part,{P:K.M.rot([0,1,0],.35),frame:maps}])),
    solve(){return this;},point(name){return this.pose[name].pos;}};
  const clip={dur:1,loop:true,time:t=>(t%1+1)%1,sample:(t,out={})=>Object.assign(out,probePose(Math.round(t*24)))};
  return {puppet,clip,probes,height:1,fps:24};
}
const layer=entry=>{
  if(!entry)return entry;
  const {source,...info}=entry;
  return {...info,dur:source.dur,fps:source.fps,tracks:source.tracks};
};
function inspect(create){
  const input=scene(),puppet=input.puppet,old=puppet.pose,maps=puppet.parts.arc.frame;
  const log=[],review=create(input);
  assert.equal(puppet.pose,old);
  assert.equal(puppet.parts.arc.frame,maps);
  assert.ok(Object.isFrozen(review)&&Object.isFrozen(review.findings)&&review.findings.every(Object.isFrozen));
  assert.deepEqual(new Set(review.findings.map(row=>row.kind)),new Set(['loop-pop','spacing-spike','foot-drift','arc-kink']));
  for(const {id} of review.findings){
    assert.equal(review.setEnabled(id,false),false);
    const first=review.accept(id),again=review.accept(id);
    assert.notEqual(first,again);
    assert.equal(first.source,again.source);
    log.push(layer(first));
    for(const before of [false,true]){
      const {timeAt,...focus}=review.focus(id,{before});
      log.push(focus,[-2,-.34,0,.12,.8,2,1e6].map(timeAt));
      assert.throws(()=>timeAt(NaN),/finite/);
    }
    assert.equal(review.setEnabled(id,false),true);
    log.push(review.sample(.92));
    review.setEnabled(id,true);
    assert.equal(puppet.pose,old);
    assert.equal(puppet.parts.arc.frame,maps);
  }
  for(const t of [-1,0,.1,.42,.55,.7,.9,1,1.1]){
    const out={live:{show:.5}};
    assert.equal(review.sample(t,out),out);
    log.push(out,review.sample(t,{}, {sourceTime:true}),review.sample(t,{},{before:true}));
  }
  log.push(review.layers().map(layer));
  const id=review.findings[0].id;
  assert.equal(review.remove(id),true);
  assert.equal(review.remove(id),false);
  assert.throws(()=>review.sample(Infinity),/finite/);
  assert.throws(()=>review.focus('bad'),/Unknown motion/);
  assert.throws(()=>review.accept('bad'),/Unknown motion/);
  assert.throws(()=>review.setEnabled('bad',true),/Unknown motion/);
  return [review.findings,log];
}
near(inspect(A),inspect(B),'findings and fixes');
function overrides(create){
  const input=scene();
  input.puppet.parts.foot.P=[0,0,0,0,0,0,0,0,0];
  const log=[];
  input.loopSource=t=>({head:{rot:[0,0,180+t],scale:t?1:1.2,pos:[t,0,-.3]}});
  input.applyFixes=(time,layers,out)=>Object.assign(out,{time,layers:layers.map(l=>l.id)});
  const review=create(input);
  for(const row of review.findings){
    const fix=review.accept(row.id);
    if(row.kind==='foot-drift')assert.equal(fix,null);
    log.push(layer(fix));
  }
  log.push(review.sample(-1,{}, {sourceTime:true}));
  review.setEnabled('loop-pop',false);
  log.push(review.sample(.8,{}));
  return log;
}
near(overrides(A),overrides(B),'custom correction stack');
for(const fps of [6,9.5,24,29.97,60,120]){
  const rows=Array.from({length:Math.ceil(fps)+1},(_,i)=>({
    foot:{pos:[i*.045/fps,0,.001*Math.sin(i)]},still:{pos:[0,0,0]},
    spike:{pos:[number(.12),number(.12),number(.12)]},arc:{pos:[number(.12),number(.12),number(.12)]}
  }));
  function mixed(create){
    const input=scene();
    input.fps=fps;
    input.ground=x=>x>.029?NaN:0;
    input.clip.sample=t=>rows[Math.round(t*(rows.length-1))];
    const review=create(input);
    return [review.findings,review.findings.slice(0,4).map(f=>layer(review.accept(f.id)))];
  }
  near(mixed(A),mixed(B),'ranked mixed motion');
}
for(const create of [A,B]){
  for(const patch of [{fps:3},{fps:Infinity},{height:0},{probes:[]},{probes:[...probes,probes[0]]},
    {loop:1},{loopSource:true},{ground:1},{applyFixes:[]},{clip:{dur:600,sample(){},time(){}}}])
    assert.throws(()=>create({...scene(),...patch}),TypeError);
  const input=scene(),saved=input.puppet.pose,old=input.puppet.parts.arc.frame;
  input.puppet.point=()=>[1,NaN,2];
  assert.throws(()=>create(input),/Non-finite probe/);
  assert.equal(input.puppet.pose,saved);
  assert.equal(input.puppet.parts.arc.frame,old);
}
report();
