import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/creature.mjs';
import {functions as A} from '../build/animation/raised.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as B} from '../build/animation/bones.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {bones} from '../web/animation-bones.mjs';
import {creatureRig,cutaways} from '../web/animation-creature.mjs';

const {near,vec,number,calls,report}=suite('Creature joints, spine binding, limb reach and cutaway materials');
const geometry=math(G),skinning=bones(B,deformation(D,geometry),name=>{throw Error(name);});
const kit={creature:creatureRig(I,A,geometry,skinning),rot:cutaways(I),bones:skinning};
const kits=[original.KIT,kit];
const norm=p=>{
  const s=Math.hypot(...p)||1;
  return p.map(v=>v/s);
};
const rigs=kits.map(k=>k.creature({norm},{}));
const compare=calls(...rigs);
assert.deepEqual(Object.keys(rigs[1]),Object.keys(rigs[0]));
for(const key of ['I3','AX','AY','AZ'])near(rigs[0][key],rigs[1][key]);
for(const keys of [[],[.2],[0,1],[0,1,.25,3,.8,-1,1,0],[0,2,0,4],[0,1,.5]]){
  for(const p of [-1,0,.1,.25,.5,1,2])compare('kf',p,keys);
}
for(let i=0;i<96;i++){
  const p=vec(),q=vec(),v=vec(),angle=number(5);
  const a=compare('rot',norm(p),angle),b=compare('scl',...q);
  compare('dot',p,q);compare('cross',p,q);compare('len',p);
  compare('sub',p,q);compare('lerp',p,q,angle);compare('add',p,q,angle);
  compare('app',a,p);compare('mul',a,b);compare('aim',norm(p),norm(q));
  compare('ease',angle);compare('frac',angle);
  const [left,right]=rigs.map(r=>{
    const parent=r.J(null,a,p,q),child=r.J(parent,b,v);
    assert.equal(parent.R,a);assert.equal(parent.p,q);
    return [parent.at(v),child.R,child.p,child.at(q),r.J(parent,b,v,p).at(q)];
  });
  near(left,right,'joint chain');
  compare('limb','thigh','shin',{h:[0,1,0],k:[.3,.5,.2],f:[0,0,0]},p,i===0?p:q);
}

const centerline=[[0,0,0],[0,.3,0],[0,.3,0],[.2,.6,.4],[.2,1.2,.3]];
const count=271,source=Float32Array.from(vec(count*16));
for(let i=0;i<count;i++)source[i*16+11]=i%7?0:27;
source.set([0,.15,0],0);
function fixture(k){
  const trace=[],surface={},world={count,data:source.slice()};
  let n=0;
  const r=k.creature({count:()=>n,norm:v=>{trace.push(['norm',...v]);return norm(v);}},surface);
  assert.throws(()=>r.modelFrame(0,0),/Bind the creature/);
  surface.emit({},0,4);
  surface.emit({tag:'tail'},1,259);
  n=259;
  r.part('body',()=>{n+=6;});
  surface.emit({tag:'leg'},265,269);
  const spine=r.spine('tail',structuredClone(centerline));
  const added=r.split('body',(x,y,z)=>{trace.push(['body',x,y,z]);return ['chest','head',x>.5?.001:.3];});
  r.split('chest',x=>x<0?'coat':'chest');
  r.bone('shin');r.bone('later');
  function pose(t,dt){
    trace.push(['pose',t,dt]);
    const parent=r.J(null,r.rot(r.AY,t),[0,0,0],[.01,t,.1]);
    r.use('coat',parent);
    const moved=centerline.map(p=>parent.at(p));
    const orient=t>.3?((i,v)=>{trace.push(['orient',i,...v]);return r.rot(r.AZ,i*.2);}):null;
    const twist=i=>{trace.push(['twist',i]);return r.scl(1,1,1+.01*i);};
    trace.push(['tip',...spine.pose(moved,twist,orient)]);
    r.limb('leg','shin',{h:[0,1,0],k:[.3,.5,.2],f:[0,0,0]},[0,t,0],[1,.15,.1]);
    r.set('unknown',null,null,null);
  }
  assert.equal(r.bind(world,pose),world);
  assert.throws(()=>r.modelFrame(.1,.01,()=>{throw Error('abort pose');}),/abort pose/);
  r.set('later',r.I3,[1,1,1],[2,2,2]);
  assert.equal(r.modelJoint('later').head,undefined);
  return {r,added,spine,world,trace,posed:()=>k.bones.posed(world)};
}
const [left,right]=kits.map(fixture);
near(left.added,right.added);
near(left.world.note,right.world.note);
near(left.spine.T0,right.spine.T0);
const rigCall=calls(left.r,right.r);
for(const p of [[0,.15,0],[0,0,0],[0,1,0],[-1,0,0],[1e9,1e9,0],...Array.from({length:27},()=>vec())]){
  for(const tag of ['tail','body','leg',null])rigCall('modelWeights',tag,p);
}
for(const t of [0,.2,.6,.015]){
  rigCall('modelFrame',t,.02);
  for(const joint of ['coat','shin','tail#0','tail#1','tail#3','tail#4','unknown'])rigCall('modelJoint',joint);
  near(left.spine.JT.map(j=>j.at([1,2,3])),right.spine.JT.map(j=>j.at([1,2,3])),'carried joints');
  for(const actor of [left,right])actor.world.anim.update(.02,t);
  assert.deepEqual(right.world.data,left.world.data,'CPU skinning');
  assert.deepEqual(right.posed(),left.posed(),'GPU skinning');
}
near(left.trace,right.trace,'normalization, splitting and pose callbacks');
for(const r of rigs){
  const world={count:1,data:new Float32Array(16)};
  assert.equal(r.bind(world),world);
  assert.equal(world.anim,undefined);
  near({},r.modelFrame(.1,.1));
}

function textures(k){
  const trace=[],list=[[0,0,0,1],[.5,1.9,.4,.6,.4,.2]],rim=[1,2,3];
  const B={n3(x,y,z){trace.push(['noise',x,y,z]);return .5+.25*Math.sin(y);}};
  const S={pick(p,t){assert.equal(p,rim);trace.push(['pick',t]);return 4;}};
  const material={shade:7,tex(...args){assert.equal(this,material);trace.push(['tex',...args]);return this.shade;}};
  const R=k.rot(B,S,list,rim);
  assert.equal(R.list,list);
  return {R,trace,surfaces:[R.skin(material),R.under(material,.2),R.skin({}),R.under({},0)]};
}
const [a,b]=kits.map(textures);
const cut=calls(a.R,b.R);
for(const p of [[0,0,0],[1,0,0],[1.05,0,0],[2,2,2],[.5,1.9,.4],...Array.from({length:54},()=>vec(3,2))]){
  cut('at',...p);
  cut('near',[p,[1,0,0],[0,0,0]],.4);
  for(let i=0;i<4;i++)calls(a.surfaces[i],b.surfaces[i])('tex',...p,.5,.1,2,3);
}
for(const {R} of [a,b])R.list.splice(0,2,[1,1,1,.3,0,.4]);
cut('at',1,1.1,1);
for(const {R} of [a,b])R.list.length=0;
cut('at',0,0,0);cut('near',[[0,0,0]]);
near(a.trace,b.trace,'material sampling order');
report();
