import assert from 'node:assert/strict';
import {KIT,suite,benchmark} from './physics-reference.mjs';
import {functions} from '../build/physics/contacts.mjs';
import {functions as numeric} from '../build/geometry/math.mjs';
import {math} from '../web/geometry.mjs';
import {contactSystems} from '../web/physics.mjs';

const {near,calls,report,number,vec}=suite('physics-contacts');
const systems=[KIT.world,contactSystems(functions,{world:KIT.world,procedural:KIT.procedural,...math(numeric)})];
const G=calls(...systems.map(w=>w.gravity)),C=calls(...systems.map(w=>w.colliders));
const F=calls(...systems.map(w=>w.fabricContact)),M=calls(...systems.map(w=>w.mechanics));
for(let i=0;i<160;i++){
  const angularVelocity=i%2?vec():[0,0,0];
  const frame=G('normalize',{acceleration:vec(),angularVelocity});
  const up=frame.up;
  G('inertial',frame,vec());G('advance',frame,vec(),.21,vec());
  G('turn',up,i%2?KIT.V.norm(vec()):KIT.V.mul(up,-1),number());
  G('tangent',vec(),up);G('basis',up,i%2?up:vec());
  G('ray',([x,y,z])=>Math.hypot(x,y,z)-.3,KIT.V.mul(up,3),KIT.V.mul(up,-1),9);
}
for(const gravity of systems.map(w=>w.gravity)){
  assert.throws(()=>gravity.normalize({up:[0,0,0]}),/gravity/);
  assert.throws(()=>gravity.checkField({field:()=>null},'bad'),/Gravity/);
}
const id=KIT.M.id(),half=[.4,.52,.33];
function body(key,position,collider,rotation=id){
  return {id:key,entity:'e'+key,material:'stone',position,half,rotation,collider,velocity:[0,0,0],angular:[0,0,0]};
}
const box={kind:'box',half,turn:.11},capsule={kind:'capsule',a:[0,-.17,0],b:[0,.28,.18],radius:.25};
const hull={kind:'convex',vertices:[[0,0,0],[1,0,0],[0,.6,0],[0,0,.9]],
  faces:[[0,2,1],[0,1,3],[1,2,3],[0,3,2]]};
const compound={kind:'compound',parts:[box,{...box,at:[.36,.34,0]},capsule]};
const shapes=[undefined,box,capsule,hull,compound,{...capsule,a:capsule.b}];
for(const shape of [...shapes.slice(1),{...capsule,flatBottom:true}])C('local',shape);
for(let i=0;i<80;i++){
  const a=body('a',vec(3,.35),shapes[i%6],KIT.M.rot(KIT.V.norm(vec()),number(2)));
  const b=body('b',vec(3,.7),shapes[(i+3)%6]);
  const p=vec(),axis=KIT.V.norm(vec()),delta=vec();
  C('geometry',a);C('distance',a,p);C('distance',a,p,true);M('distance',a,p);
  C('columns',a,p[0],p[2],-2,3);M('column',a,p[0],p[2],-2,3);
  C('ray',a,p,axis,6);M('raycast',{a,b},{point:p},{direction:axis,distance:6});
  C('contact',a,b);C('sweep',a,b,delta);
  C('sweepYaw',a,b,delta,.24);C('sweepRotation',a,b,delta,KIT.M.rot(axis,.37));
  M('changedBounds',{a},{a:b});
  C('capsuleColumn',capsule.a,capsule.b,capsule.radius,[number(.3),2,number(.3)],-1);
}
const surfaces={blanket:{id:'cloth',entity:'banner',material:'cotton',support:true,radius:.04,
  points:[[0,0,0],[0,.05,1],[1,.14,1],[1,0,0]],faces:[[0,1,2],[0,2,3]]},
  line:{id:'rope',entity:'vine',material:'wood',support:true,radius:.09,kind:'rope',faces:[],
    points:[[0,.21,.5],[1,.23,.5]],strands:[[0,[0,1]]]}};
for(let i=0;i<41;i++){
  const x=i/40;
  F('columns',surfaces,x,.5,-1,2);
  F('columns',surfaces,x,.5,-1,2,'vine');
  F('sweep',surfaces,[x,1,.5],[0,-2,0]);
  F('sweep',surfaces,[x,.04,.5],[0,0,0],.18);
}

function moving(k){
  const bodies={a:body('a',[0,.93,0]),b:body('b',[1.4,.71,0]),c:body('c',[3,.8,0])};
  bodies.a.velocity=[6,-3,.1];bodies.b.velocity=[1,-2,.07];bodies.c.fixed=true;
  const log=[];
  const prepared=systems[k].contactMotion.prepare(bodies,{a:'a',b:'b',c:'c'},{a:2,b:3,c:1},{
    measure:true,ground:0,fabric:[{system:'linen',surfaces}],onContact:(...args)=>log.push(args)});
  return {prepared,bodies,log};
}
const pairs=systems.map((_,k)=>moving(k));
for(let i=0;i<20;i++)near(...pairs.map(({prepared,bodies,log})=>[prepared.sweep(.05,3),bodies,log]),'impact '+i);
report();
const a=body('a',[0,0,0],capsule),b=body('b',[2,.2,.1],box);
benchmark('capsule-box sweep',k=>systems[k].colliders,(s,i)=>s.sweep(a,b,[2,.31-.0001*i,.04]),108);
benchmark('gravity',k=>systems[k].gravity,(g,i)=>g.advance({acceleration:[0,-9.81,0],angularVelocity:[0,.3,.73]},[0,i*.02,1],1/60),700);
benchmark('cloth contact',k=>systems[k].fabricContact,(f,i)=>f.sweep(surfaces,[.3,1,i*.001],[0,-2,0]),550);
benchmark('rigid impacts',moving,({prepared})=>prepared.sweep(.05,3),12);
