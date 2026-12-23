import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {functions as animation_puppet} from '../build/animation/puppet.mjs';
import {functions as animation_bones} from '../build/animation/bones.mjs';
import {functions as animation_surface} from '../build/animation/surface.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as animation_rig} from '../build/animation/rig.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';

const modules={animation_puppet,animation_bones,animation_surface,animation_deform,animation_rig,animation_raised,geometry_math};
const registered=new Map(),load=path=>{
  if(registered.has(path))return registered.get(path);
  const ref=path.split('.').reduce((v,k)=>v[k],original);
  if(typeof ref==='function')assert.ok(['KIT.poseCorrectives.bind','KIT.viewPoses.bind'].includes(path),path);
  return ref;
};
install({ink:name=>modules[name]??{},load,provide:(path,fn)=>registered.set(path,fn)});
const {near,vec,number,report}=suite('Puppet hierarchy, deformation transport, reach, pin, gaze, paths and stage integration');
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
report();
