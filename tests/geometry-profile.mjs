import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {makeSculpt} from '../web/geometry-sdf.mjs';
import {profiles,shapeExtensions} from '../web/geometry-profile.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as f} from '../build/geometry/sdf.mjs';
import {functions as metadata} from '../build/geometry/metadata.mjs';
import {functions as I} from '../build/geometry/profile.mjs';

const {near,number,vec,report,calls}=suite('Profiles, signed fields, convex solids and clipping');
const K=original.KIT,P=profiles(I,K.svgPath);
const polygon=calls(K.poly2,P.poly2);
const join=calls(K.sdf.JOIN,P.JOIN);
assert.deepEqual(Object.keys(P.JOIN),Object.keys(K.sdf.JOIN));
for(const name of Object.keys(K.sdf.JOIN))
  for(let i=0;i<200;i++)join(name,number(),number(),.4+i%9*.1,1+i%8);
const paths=[polygon('rect',2,3),polygon('svg','M -1 0 L 0 1 Q 2 3 3 1 L 4 0 Z',4)];
for(let i=3;i<=18;i++){
  paths.push(polygon('ngon',i,number(2),number()),polygon('star',i,2,.9,number()),polygon('gear',i,1,.3));
  const p=vec(),a=number(),y=number(),t=number(20);
  near(K.revolvePoint(p,a,y,t),P.revolvePoint(p,a,y,t));
}
polygon('with',paths[0],paths[1]);
const G=K.procedural.geometry;
function outcome(operation){
  try{return operation();}catch(error){return error.message;}
}
const shapes=[...paths.map(p=>p[0]),[[0,0],[1,0],[2,0],[2,1],[0,1]],[[0,0],[0,0],[1,1],[1,0]]];
for(const ring of shapes){
  for(const order of [ring,ring.slice().reverse()])for(const retainBoundary of [false,true]){
    const run=g=>outcome(()=>g.triangulate2D(order,{retainBoundary}));
    near(run(G),run(P.geometry),'triangle winding '+JSON.stringify(order));
  }
  const d=G.profileDistance(ring),e=P.geometry.profileDistance(ring);
  for(let j=0;j<120;j++){const xy=vec(2,2);near(d(...xy),e(...xy),'profile distance');}
  near(d(1e200,1e200),e(1e200,1e200),'overflow');
}
for(const input of [null,[],[[0,1],[2,3],[Infinity,0]],[[0,0],[0,0],[0,0]],[[1e200,0],[0,1],[1,0]]]){
  for(const name of ['profileDistance','triangulate2D'])
    near(outcome(()=>G[name](input)),outcome(()=>P.geometry[name](input)),'reject '+name);
}
const create=makeSculpt(f,metadata,math(m),original.makeSculpt);
const extend=shapeExtensions(I,K.sculpt);
function scene(build,install){
  const S=install(build(original.makeBuilder(32)));
  assert.strictEqual(install(S),S);
  S.res=.3;
  const o={hold:true},mat=[1,2,3],c=[1,-1,0],ring=K.poly2.with(K.poly2.star(7,1.3,.9),K.poly2.rect(.65,.36));
  const body=S.extrude(ring,c,1,mat,{...o,rd:.15,ax:S.AZ});
  const ball=S.ball([1,0,0],.8,mat,o);
  const turned=S.revolve([[[.17,0],[.8,.25],[.7,.65],[.52,1],[.22,.85]]],c,mat,o);
  const forms=[body,turned,S.puff(ring,c,1.4,mat,{...o,back:.25}),S.puff(ring,c,1.3,mat,{...o,width:.5,ax:S.AX}),
    S.shell(body,.15,o),S.inflate(turned,.2,o),S.rough(ball,(x,y)=>Math.sin(x)*y,.3,o),
    S.bubbles(ball,{...o,flat:'x'}),S.bubbles(ball,{...o,h:.1,fill:.8})];
  for(const k of ['d4','d6','d8','d12','d20'])forms.push(S.regular(k,c,.7,mat,{...o,rd:.05,ax:S.AZ}));
  for(const k of Object.keys(K.sdf.JOIN))forms.push(S.join(k,[body,ball],turned,{...o,r:.15,n:5}));
  return forms;
}
const old=scene(original.makeSculpt,K.sculpt),now=scene(create,extend);
for(const [i,a] of old.entries()){
  const b=now[i];
  for(const key of ['bc','br','reach','faces'])near(a[key],b[key],key+' '+i);
  const sample=p=>{const out=[];p.sample((...q)=>out.push(q));return out;};
  near(sample(a),sample(b),'sample '+i);
  for(let j=0;j<96;j++){
    const q=vec(3,2);near(a.sd(...q),b.sd(...q),'distance '+i);
  }
}
report();
