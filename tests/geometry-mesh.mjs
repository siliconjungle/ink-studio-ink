import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {kitMesh,proceduralMesh} from '../web/geometry-mesh.mjs';
import {functions as L} from '../build/geometry/look.mjs';
import {functions as F} from '../build/geometry/field.mjs';
import {functions as I} from '../build/geometry/mesh.mjs';
const {near,calls,vec,number,random,report}=suite('Procedural mesh construction, conversion and grid queries');
const {mesh:J,procedural:P,V}=original.KIT;
const M=kitMesh(I,F,L),G=proceduralMesh(I,M,P.transforms.local,P.data);
const mesh=calls(J,M),geometry=calls(P.geometry,G),mat=calls(J.gltfTransforms,M.gltfTransforms);

for(let j=0;j<256;j++){
  const a=vec(),b=vec(),c=vec(),p=vec(),q=vec(4);
  geometry('closestTrianglePoint',p,{a,b,c,u:V.sub(b,a),v:V.sub(c,a)});
  mat('trs',{rotation:q,translation:a,scale:c});mat('mul',vec(16),vec(16));
  mesh('ramp',b,j%10);
}
for(let i=0;i<32;i++){
  const vertices=vec(96,4),faces=Array.from({length:i*3},()=>Math.floor(random()*32));
  const data=mesh('make',vertices,faces,i%2?vec(96):null);
  data.sockets={hand:{p:vec(),dir:vec()},foot:{p:vec(),dir:vec()}};
  mesh('box',data);mesh('info',data);
  mesh('fit',data,{up:i%2?'z':'y',turn:number(4),ground:i%3===0,size:random()*3,at:vec()});
}
const base=mesh('make',[],[]);mesh('box',base);mesh('info',base);
const builders=[P.geometry.builder(),G.builder()];
const samples=()=>near(...builders.map(b=>b.finish()),'mesh snapshot');
samples();
for(let i=0;i<60;i++){
  const a=vec(),b=vec(),c=vec(),d=vec(),meta={material:'wood',owner:'part'+(i>>3),user:{i}};
  const u=[vec(2),vec(2),vec(2),vec(2)],n=[vec(),vec(),vec(),vec()];
  for(const build of builders){
    if(i%3===0)build.triangle(a,a,c,meta);
    else if(i%3===1)build.triangle(a,b,c,meta,u.slice(0,3),n.slice(0,3));
    else build.quad(a,b,c,d,meta,i%2?u:null,i%2?n:null);
  }
}
samples();
const built=builders[1].finish();
assert.ok(Object.isFrozen(built.groups[0].user));
for(const scale of [1,[.2,2,-1]]){
  const t=P.transforms.local({rotation:vec(),scale,position:vec()});
  for(const b of builders)b.append(built,t);
  samples();
}
const resolved=geometry('toKitMesh',builders[1].finish(),(owner,m)=>[0,.1,.9]);
mesh('info',resolved);
for(const b of builders){
  assert.throws(()=>b.triangle([NaN,1,2],vec(),vec()),/must be finite/);
  assert.throws(()=>b.quad(vec(),vec(),vec(),vec(),null,[[.5,1]]),/must be finite/);
}
for(const g of [P.geometry,G]){
  assert.throws(()=>g.toKitMesh(built),/material resolver/);
  assert.throws(()=>g.toKitMesh(built,()=>[1,1,2]),/normalized RGB/);
}
const grid={lo:[-1,-1,-1],hi:[2,2,2],n:[4,3,6],open:false,h:.52,thick:.3,
  D:Float32Array.from(vec(72)),near:Int32Array.from(vec(72,32))};
const a=J.fieldFromData(grid),b=M.fieldFromData(grid);
assert.equal(grid.D,b.D);
for(let i=0;i<800;i++){
  const q=vec(3,2);near(a.sd(...q),b.sd(...q),'trilinear');near(a.tri(...q),b.tri(...q),'nearest');
}
const tetra=[0,0,0, 1,0,0, .1,1,0, .3,.2,1];
const cube=[-1,-1,-1, 1,-1,-1, 1,1,-1, -1,1,-1, -1,-1,1, 1,-1,1, 1,1,1, -1,1,1];
for(const [points,indices] of [[tetra,[0,1,2]], [tetra,[0,1,2,0,2,3,1,2,3,0,1,3]],
  [cube,[0,1,2,0,2,3,4,5,6,4,6,7,0,4,5,0,1,5,1,5,6,1,2,6,2,6,7,2,3,7,3,7,4,0,3,4]],
  [vec(30),[0,1,2,2,3,4,4,5,6,6,7,8,8,9,0]]]){
  const body=J.make(points,indices);
  for(const settings of [{cells:9},{cells:7,thick:.09}]){
    const a=J.field(body,settings),b=M.field(body,settings);
    for(const key of ['lo','hi','h','n','open','thick','D','near'])near(a[key],b[key],'field '+key,0);
    for(let k=0;k<64;k++){
      const p=vec(3,2);
      near(a.sd(...p),b.sd(...p),'surface distance');
      near(a.tri(...p),b.tri(...p),'face identity');
    }
  }
}
for(let i=0;i<18;i++){
  const body=J.make(vec(225),Array.from({length:180},()=>Math.floor(random()*75)),i%2?vec(225).map(Math.abs):null,
    Array.from({length:60},()=>Math.floor(random()*8)),
    Array.from({length:8},(_,j)=>({name:'mat'+j,rgb:vec().map(Math.abs)})));
  const opts={hues:3+i%7,shades:2+i%9,bg:0x127443,pal:i%3?[0,0x07273a,0x334488,0x66aa66,0xaabb77,0xffffff]:null};
  const x=J.look(body,opts),y=M.look(body,opts);
  for(const key of ['pal','ramps','triHue','hues'])near(x[key],y[key],'mesh palette '+key);
  const field={tri:t=>t,sd:()=>1,open:!!(i%2),thick:.2};
  const S={add:(p,mat)=>Object.assign(p,{mat,res:.21})};
  const a=J.solid(S,body,x,{field}),b=M.solid(S,body,y,{field});
  near(a.bc,b.bc,'center');near(a.br,b.br,'radius');
  const sample=p=>{const rows=[];p.sample((...v)=>rows.push(v));return rows;};
  if(i<4)near(sample(a),sample(b),'mesh samples');
  for(let j=-1;j<60;j++){
    const t=number(1.7);
    near(a.mat.tex(j,0,0,0,t),b.mat.tex(j,0,0,0,t),'tex');
  }
}
report();
