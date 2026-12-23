import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {functions as animation_puppet} from '../build/animation/puppet.mjs';
import {functions as animation_bones} from '../build/animation/bones.mjs';
import {functions as animation_correctives} from '../build/animation/correctives.mjs';
import {functions as animation_view_poses} from '../build/animation/view_poses.mjs';
import {functions as animation_surface} from '../build/animation/surface.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as animation_rig} from '../build/animation/rig.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';
import {functions as targets} from '../build/lighting/targets.mjs';
import {selectors} from '../web/lighting-targets.mjs';

const modules={animation_puppet,animation_bones,animation_correctives,animation_view_poses,animation_surface,animation_deform,
  animation_rig,animation_raised,geometry_math};
const registered=new Map(),load=path=>{
  if(registered.has(path))return registered.get(path);
  const ref=path.split('.').reduce((v,k)=>v[k],original);
  assert.notEqual(typeof ref,'function','Unported puppet dependency '+path);
  return ref;
};
install({ink:name=>modules[name]??{},load,provide:(path,fn)=>registered.set(path,fn)});
for(const [name,fn] of Object.entries(selectors(targets)))registered.set('TargetSelectors.'+name,fn);
const {near,vec,number,report}=suite('Puppet constraints, hierarchy, motion, stage, corrective skin and camera-relative poses');
const K=original.KIT,A=K.puppet,B=load('KIT.puppet');

function actor(build,staged=false,n=12){
  const count=n+9,data=new Float32Array(16*count),world={count,data};
  const definitions={
    hand:{pivot:[.99,1.15,.08],parent:'fore',pieces:[[1,1.14,.05]]},
    other:{pivot:[-.42,1.1,.08],parent:'body',slices:2},
    fore:{pivot:[.53,1.18,.05],parent:'upper',axis:[1,.25,.1]},
    upper:{pivot:[.07,1.09,.1],parent:'body',grid:[2,1,1]},
    loose:{pieces:[[2,1,.1]]},
    body:{slices:3,axis:[.01,1,.02],side:[1,0,.1]}
  };
  let id=0;
  for(const [name,part] of Object.entries(definitions)){
    const at=part.pivot||part.pieces?.[0]||[0,.5,.05],length=name==='body'?n:name==='loose'?1:2;
    part.ids=Array.from({length},(_,i)=>{
      const row=count-1-id++,y=length===1?0:i/(length-1)-.5;
      data.set([at[0]+y*.1,at[1]+y,at[2]-y*.03,.5,.04,.01,.01,.1,.05,0,.03,row%5===2?6:0],row*16);
      return row;
    });
  }
  const log=[];
  if(staged)world.anim={rows:new Uint8Array(Math.ceil(count/512)),systems:[],add(s){this.systems.push(s);return s;}};
  const puppet=build(world,{parts:definitions,react:true,pose(t,dt,p){
    log.push(['authored',t,dt]);
    p.pose.body={pos:[.1*t,.01*t,0]};
  }});
  assert.equal(puppet.anim,world.anim);
  assert.equal(puppet.parts.body.pivot,puppet.parts.body.center);
  assert.equal(puppet.parts.upper.pivot,definitions.upper.pivot);
  if(staged)assert.equal(puppet.system,world.anim.systems[0]);
  return {puppet,world,log};
}
function read({puppet:p,world,log}){
  return {names:p.names,order:p.order,count:p.count,splats:p.splats,time:p.time,bones:p.bones,pose:p.pose,log,
    data:world.data,rows:world.anim.rows,boned:world.anim.boned,parts:p.names.map(name=>{
      const {first,parent,ids,pivot,base,center,height,axis,skin,A,t,rotation,P,Pt,D}=p.parts[name];
      return {name,first,parent,ids,pivot,base,center,height,axis,A,t,rotation,P,Pt,deformed:!!D,
        bid:skin.bid,bid2:skin.bid2,w2:skin.w2,cells:skin.cells,at:p.point(name,pivot)};
    })};
}
for(const staged of [false,true]){
  const a=actor(A,staged,staged?514:12),b=actor(B,staged,staged?514:12);
  near(read(a),read(b),'bind');
  for(const {puppet:p,log} of [a,b]){
    assert.throws(()=>p.setPoseSampler(null),TypeError);
    const anim=p.system??p.anim;
    anim.update(.016,.2);
    assert.equal(p,p.setPoseSampler((t,dt,actor)=>{
      assert.equal(actor,p);
      log.push(['override',t,dt,Object.keys(p.pose)]);
      actor.pose.body={stretch:1.15,waist:-.35,bend:[.08,.05],pos:[.06,-.02,.06]};
      actor.pose.upper={arc:.1,twist:10};
    }));
    anim.update(.015,.215);
    if(staged){p.anim.rows.fill(0);anim.update(.015,.23);}
  }
  near(read(a),read(b),'stage and sampler');
}
const left=actor(A),right=actor(B),a=left.puppet,b=right.puppet;
function check(label){near(read(left),read(right),label);}
for(let i=0;i<7;i++){
  const pose={
    body:{rot:vec(3,23),scale:i%2?[1.21,.9,1.05]:1.02,pos:vec(3,.12)},
    upper:{rot:vec(3,10),turn:K.M.rot([0,1,0],.2),scale:i===2?0:.97},
    fore:{rot:vec(3,3),show:i===3?0:1},hand:{scale:[.95,.9,1.15]}
  };
  const target=vec(3,1.5),pole=vec(),rotation=K.M.rot(K.V.norm(vec()),number());
  for(const p of [a,b]){
    const ref=p.pose;
    assert.equal(p,p.clear());
    assert.equal(p.pose,ref);
    Object.assign(p.pose,structuredClone(pose));
    assert.equal(p,p.solve());
    assert.equal(p.parts.upper.P,p.parts.body.A);
    assert.equal(p.parts.upper.Pt,p.parts.body.t);
    assert.equal(p,p.rotate('upper',rotation));
    assert.equal(p,p.look('fore',target,i%2?{forward:[1,.5,0],limit:33,w:.4}:null));
    assert.equal(p,p.pin('hand',[1.02,1.15,.08],target,.1));
  }
  check('affine constraints');
  const reach=p=>p.reach('upper','fore',[1.1,1.13,.09],target,i%2?{w:.8,pole,effector:'hand'}:undefined);
  near(reach(a),reach(b),'reach error');
  check('arm solve');
  for(const p of [a,b]){
    for(const mode of ['closer','further',undefined])p.distance('other',target,1.25,{mode,w:.65});
    const path={at:t=>i%2?{p:[t,t*t],tan:[1,2*t]}:{p:[1,t,0],tan:[1,-1,0]}};
    assert.equal(p,p.onPath('body',path,.25,{orient:true,w:.5,offset:i%3?[0,.15,0]:null}));
    assert.equal(p,p.flush());
  }
  check('distance, path and bone packing');
}
for(const p of [a,b]){
  p.clear();
  p.pose.body={stretch:.84,waist:.15,bend:[.04,.02],inflate:.08,taper:.11,arc:.05,twist:18,fold:{angle:.1}};
  p.pose.other={fold:{axis:1,angle:-.2,offset:.2,width:.05}};
  p.solve();
  const {body,morph,fold}=p.parts.body;
  assert.equal(p,p.deform('upper',([x,y,z])=>[x+.1*y,y,z]));
  assert.equal(p,p.deformVisual('hand',([x,y,z])=>[x,y,z+.03]));
  p.flush();
  assert.equal(p.parts.body.body,body);
  assert.equal(p.parts.body.morph,morph);
  assert.equal(p.parts.body.fold,fold);
}
check('deformed parent transport and visible-only offset');
for(const p of [a,b]){
  const at=p.point('hand',p.parts.hand.pivot);
  p.distance('hand',at,.5);
  p.clear().flush();
  assert.equal(p.parts.hand.visual.length+p.parts.upper.frame.length,0);
}
check('clear and reset');
for(const build of [A,B]){
  const invalid=parent=>build({count:1,data:new Float32Array(16)},{parts:{part:{ids:[0],parent}}});
  assert.throws(()=>invalid('absent'),/puppet: part hangs from absent, which is not a part/);
  assert.throws(()=>invalid('part'),RangeError);
}
const kernels=Object.fromEntries(Object.keys(K.poseCorrectives.kernel).map(k=>[k,load('KIT.poseCorrectives.kernel.'+k)]));
for(let i=0;i<24;i++){
  const mat=K.M.rot(K.V.norm(vec()),number(Math.PI));
  const joints=[{part:'body',radius:90,at:mat},{part:'hand',radius:150,at:K.M.id()}];
  const motions=new Map([['body',K.M.id()],['hand',mat]]);
  for(const matrix of [mat,mat.slice(1),[...mat.slice(0,8),1.8],new Float32Array(mat)])
    near(K.poseCorrectives.kernel.rotation(matrix),kernels.rotation(matrix),'rotation');
  near(K.poseCorrectives.kernel.weight(joints,motions),kernels.weight(joints,motions),'angular radius');
  const raw=Array.from({length:1+i%5},()=>({at:vec(3,.7),move:vec(3,.15),radius:1.2})),at=vec();
  const first=K.poseCorrectives.kernel.brush(raw),second=kernels.brush(raw);
  near(first,second,'brush');
  near(K.poseCorrectives.kernel.sculpt(at,first),kernels.sculpt(at,second),'stroke gradient');
  assert.notEqual(second[0].move,raw[0].move);
}
function corrected(build,forWorld){
  const {puppet:p,world}=actor(build,false,211),api=p.correctives;
  assert.equal(forWorld(world),api);
  assert.equal(Object.isFrozen(api),true);
  world.renderMetadata={objects:['actor','other'],objectIds:Uint16Array.from({length:world.count},(_,i)=>+(i%8===0))};
  const raw=world.data.slice(),log=[];
  const binding={mesh:{},drivers:['body'],joints:['body','override'],pose(matrices,{rotations}){
    log.push([matrices,rotations]);
  }};
  const slots={bones:{override:0}},detach=api.attachMesh(binding,slots);
  assert.throws(()=>api.attachMesh(binding,slots),RangeError);
  assert.throws(()=>api.meshPose(['unknown']),RangeError);
  p.pose.body={rot:[3,2,-7],scale:[1.1,1,.85]};
  p.pose.upper={rot:[12,-8,.02]};
  const def={id:'elbow',drivers:[{part:'upper',radius:45},{part:'body',radius:70}],
    strokes:[{at:[.1,.6,0],move:[.04,.1,-.05],radius:2.5}],select:{object:'actor'}};
  const capture=api.capture(def);
  assert.ok(capture.rows.length>128);
  assert.ok(capture.rows.some(row=>row.rest[5]>0));
  assert.ok(capture.rows.every(row=>row.index%8!==0));
  const other=api.capture({...def,id:'second',strokes:[{at:[0,.5,.2],move:[.02,.1,.01],radius:.75}]});
  assert.equal(api.set([capture,other]),api);
  const assets=api.assets(),samples=[];
  assert.notEqual(assets[0].rows,capture.rows);
  const rerun=api.capture({...def,id:'again'});
  const snapshot=()=>samples.push({state:api.state(),bones:p.anim.bones.slice(),rows:p.anim.rows.slice()});
  snapshot();
  assert.equal(detach(),true);
  assert.equal(detach(),false);
  for(const t of [.1,.5,1,2]){
    p.pose.body.rot=[3+t*9,2,-7];
    p.pose.upper.rot=[12,-8+25*t,.02];
    p.flush();
    snapshot();
  }
  const mask=p.anim.physicsOwned=new Uint8Array(world.count);
  p.pose.upper.rot=[12,-8,.02];
  p.pose.body.rot=[3,2,-7];
  mask[capture.rows[0].index]=1;
  p.flush();
  snapshot();
  assert.throws(()=>api.set([]),/restore detached/);
  mask.fill(0);
  assert.throws(()=>api.set([capture,capture]),/duplicate/);
  const mismatch=structuredClone(capture);
  mismatch.rows[0].rest[0]+=1;
  assert.throws(()=>api.set([mismatch]),/different bake/);
  const damaged=structuredClone(capture);
  damaged.rows[0].gradient=[-2,0,0,0,0,0,0,0,0];
  p.flush();
  api.set([damaged]);
  snapshot();
  const pose=api.meshPose(binding.joints,slots),data=world.data.slice();
  api.set([]);
  assert.deepEqual(world.data,raw);
  assert.equal(api.size,0);
  return {data,assets,samples,rerun,log,pose};
}
near(corrected(A,K.poseCorrectives.forWorld),corrected(B,load('KIT.poseCorrectives.forWorld')),'corrective skin');
function validation(build){
  const {puppet:p,world}=actor(build),failures=[];
  const stroke={at:[0,.1,.05],move:[.04,.1,-.05],radius:2.5};
  const definition={id:'test',drivers:[{part:'body',radius:90}],strokes:[stroke]};
  for(const extra of [{drivers:[]},{drivers:definition.drivers.concat(definition.drivers)},
    {strokes:[]},{strokes:[{...stroke,move:[25,0,0]}]},{strokes:[{...stroke,move:[0,0,0]}]},
    {select:{}},{strokes:[{at:[-.6,0,.05],move:[1,0,0],radius:1}]}]){
    try{failures.push(p.correctives.capture({...definition,...extra}));}catch(e){failures.push([e.name,e.message]);}
  }
  p.pose.body={scale:0};
  assert.throws(()=>p.correctives.capture(definition),/invertible bone/);
  p.clear();
  const asset=p.correctives.capture(definition);
  world.rest=world.data;
  world.data=world.data.slice();
  p.correctives.set([asset]);
  assert.equal(world.data,world.posedBuf);
  return {failures,displayed:world.data};
}
near(validation(A),validation(B),'invalid sculpts and rebaking in a displayed world');
const viewAPI=Object.fromEntries(Object.keys(K.viewPoses).map(key=>[key,load('KIT.viewPoses.'+key)]));
function views(build,api){
  const {puppet:p,world}=actor(build),editor=p.viewPoses;
  const camera={ortho:true,back:[0,0,1]},arm={upper:'upper',lower:'fore',wrist:'hand',point:[1.08,1.19,.03],grip:'loose'};
  const definition={format:'ink-studio/view-poses',version:1,anchor:'body',
    chains:{arm},locks:{other:{part:'other',point:[-.52,1,.02]}},sectors:[
      {id:'front',yaw:360,width:118,elbows:{arm:44},props:{loose:{move:[.24,.2,.1],rotation:[0,30,10]}}},
      {id:'right',yaw:30,width:160,elbows:{arm:-61},props:{loose:{move:[.01,0,.01]}}},
      {id:'rear',yaw:180,width:90,elbows:{arm:123}}
    ]};
  assert.equal(api.forWorld(world),editor);
  assert.equal(api.frame(world,camera),world);
  assert.equal(editor.sample(camera),null);
  assert.equal(editor.asset(),undefined);
  assert.throws(()=>editor.sample({eye:[1,1,1]}),/resolved camera/);
  assert.equal(editor.set(definition),editor);
  assert.equal(editor.active,true);
  for(const extra of [{anchor:'invalid'},{version:2},{anchor:'hand'},{sectors:[]},
    {sectors:[{id:'empty',yaw:0,width:1}]},{chains:{arm:{...arm,wrist:'other'}}},
    {chains:{arm,mirror:arm}},{chains:{arm:{...arm,grip:'body'}}},
    {locks:{lock:{part:'fore',point:[0,0,0]}}},{sectors:[{id:'x',yaw:0,width:90,elbows:{arm:205}}]},
    {sectors:[{id:'x',yaw:0,width:90,props:{loose:{rotation:[0,91,0]}}}]}])
    assert.throws(()=>editor.set({...definition,...extra}),RangeError);
  assert.deepEqual(editor.asset(),definition);
  assert.notEqual(editor.asset().chains.arm.point,arm.point);
  p.pose.body={scale:[1.14,.99,.86],rot:[0,6,0]};
  p.pose.fore={rot:[0,0,38]};
  p.flush();
  p.correctives.set([p.correctives.capture({id:'wrist',drivers:[{part:'hand',radius:90}],
    strokes:[{at:[1,1,0],move:[.02,.03,-.01],radius:1.2}]})]);
  const previous=p.pose,body=p.pose.body,originalBones=p.bones.slice(),samples=[];
  for(const view of [camera,{eye:[1,1,3],back:[.1,0,.9]},{ortho:true,back:[0,1,0]},
    ...[[.001,1,.04],[1,0,0],[0,0,-1],[-1,0,0],[-.01,0,-1],[0,0,0]].map(back=>({ortho:true,back}))]){
    samples.push(editor.sample(view));
    assert.equal(p.pose,previous);
    assert.equal(p.pose.body,body);
    assert.deepEqual(p.bones,originalBones);
  }
  assert.equal(samples[0].report.applied,true);
  assert.equal(samples[0].report.limited,'prop reach');
  assert.equal(samples[2].report.yaw,null);
  assert.equal(samples[2].bones,null);
  const rendered=api.frame(world,camera),headless=api.frame(rendered,camera,{headless:true});
  const restored=api.frame(headless,null,{enabled:false,headless:true});
  assert.notEqual(rendered,world);
  assert.equal(api.forWorld(headless),editor);
  assert.equal(api.source(headless),world);
  assert.equal(restored.anim.bones,world.anim.bones);
  assert.equal(headless.rest,world.data);
  const originalRotate=p.rotate;
  p.rotate=()=>{throw new Error('user callback');};
  assert.throws(()=>editor.sample(camera),/user callback/);
  p.rotate=originalRotate;
  assert.equal(p.pose,previous);
  editor.set({...definition,chains:{arm:{...arm,grip:undefined}},sectors:[{id:'free',yaw:0,width:180,elbows:{arm:59}}]});
  samples.push(editor.sample(camera));
  assert.equal(samples.at(-1).report.contacts.arm.kind,'wrist');
  editor.set(false);
  assert.equal(editor.active,false);
  assert.equal(editor.asset(),null);
  return {samples,rendered:rendered.anim.bones,headless:headless.data,restored:restored.data};
}
near(views(A,K.viewPoses),views(B,viewAPI),'camera-relative joints, reach limits, grips and view restoration');
report();
