import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {numberValue} from '../web/numeric-values.mjs';
import {interchange} from '../web/geometry-interchange.mjs';
import {kitMesh} from '../web/geometry-mesh.mjs';
import {functions as I} from '../build/geometry/interchange.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';

const {near,calls,report}=suite('OBJ, MTL, binary glTF, UV bindings and material gamma');
const source=original.KIT.mesh,ink=kitMesh(M);
Object.assign(ink,interchange(I,ink));
assert.deepEqual(Object.keys(source).sort(),Object.keys(ink).sort());
const compare=calls(source,ink);
for(let i=0;i<=65535;i++){
  const x=i/65535,old=Math.pow(x,1/2.2),next=I.gamma(x);
  near(old,next,'gamma',5e-15);
  assert.equal(Math.fround(next),Math.fround(old));
  assert.equal(Math.round(next*255),Math.round(old*255));
}
for(const x of [-0,0,Infinity,-Infinity,NaN,-1,Number.MIN_VALUE,2**-1022,Number.MAX_VALUE,1+Number.EPSILON])
  near(Math.pow(x,1/2.2),numberValue(I.gamma(x)),'gamma boundary',5e-15);
const mtl=`# multiword material names
newmtl gold leaf
Kd .9 0.72 0.14
newmtl amber
newmtl pearl
Kd 0.1 0.24 0.13
Kd .3 .4 .5`;
const text=`v 0 0 0 0 0 1
v 1 0 0 0.25 0.03125 0.5
v .8 .9 0
v 0 1 0
vt 0 0
vt 1 0
vt 1 1
vt 0 1
vn 0 0 1
usemtl gold leaf
f 1/1/1 2/2/1 3/3/1 4/4/1
usemtl Moss 🌱
f -1/4/-1 -2/3/-1 -3/2/-1 -4/1/-1`;
compare('mtl',mtl);
for(const attrs of [true,false])for(const sample of ['',text,text+'\nf 1 2 3',text+'\nf 1//1 3//1 2//1',
  'v 0 0 0\nv 1 0 0\nv .25 .5 0\nv 1 1 0\nv 0 1 0\nf 1 2 3 4 5']){
  const converted=compare('obj',sample,mtl,{attributes:attrs});compare('toObj',converted);
}

function fixture(){
  const values=new Uint8Array(84),dv=new DataView(values.buffer);
  const points=[[0,1,0],[1,0,0],[0,0,1]];
  for(const [i,pos] of points.entries()){
    for(let j=0;j<3;j++)dv.setFloat32(i*16+j*4,pos[j],true);
    for(let c=0;c<4;c++)dv.setUint8(i*16+12+c,(i*127+c*87)%256);
    dv.setUint16(48+i*2,2-i,true);
    dv.setUint16(56+i*4,i*31739,true);dv.setUint16(58+i*4,65535-i*103,true);
    dv.setUint16(68+i*4,i*55,true);dv.setUint16(70+i*4,i*7592,true);
  }
  return {bytes:values,g:{
    asset:{version:'2.0'},buffers:[{byteLength:values.length}],
    bufferViews:[{buffer:0,byteStride:16},{buffer:0,byteOffset:48},{buffer:0,byteOffset:56},{buffer:0,byteOffset:68}],
    accessors:[
      {bufferView:0,type:'VEC3',componentType:5126,count:3},
      {bufferView:0,byteOffset:12,type:'VEC4',componentType:5121,count:3,normalized:true},
      {bufferView:1,type:'SCALAR',componentType:5123,count:3},
      {bufferView:2,type:'VEC2',componentType:5123,count:3,normalized:true},
      {bufferView:3,type:'VEC2',componentType:5123,count:3,normalized:true}
    ],
    materials:[{name:'🐉',pbrMetallicRoughness:{baseColorFactor:[.4,.5,.9,1],baseColorTexture:{texCoord:1}},
      normalTexture:{extensions:{KHR_texture_transform:{texCoord:0}}}},
      {pbrMetallicRoughness:{baseColorTexture:{texCoord:0}}}],
    nodes:[{name:'parent',rotation:[.2,.1,.6,.75],translation:[1,2,3],children:[1,2]},
      {name:'child',mesh:0,scale:[1,2,3]},{name:'again',mesh:0,translation:[0,0,1]}],
    meshes:[{primitives:[
      {attributes:{POSITION:0,COLOR_0:1,TEXCOORD_0:3,TEXCOORD_1:4},indices:2,material:0},
      {attributes:{POSITION:0},material:1},
      {attributes:{POSITION:0},mode:3}
    ]}]
  }};
}
function packageGLB(g,bytes){
  const json=new TextEncoder().encode(JSON.stringify(g));
  const n=(json.length+3)&~3;
  const out=new Uint8Array(28+n+bytes.length),data=new DataView(out.buffer);
  for(const [offset,value] of [[0,0x46546c67],[4,2],[8,out.length],[12,n],[16,0x4e4f534a],
    [20+n,bytes.length],[24+n,0x004e4942]])data.setUint32(offset,value,true);
  out.fill(32,20,20+n);out.set(json,20);out.set(bytes,28+n);
  return out;
}
for(const explicit of [false,true])for(const attributes of [false,true]){
  const {g,bytes}=fixture();
  if(explicit){
    g.meshes[0].primitives.splice(1,1);
    g.meshes[0].extras={inkStudioMaterialUV:{version:1,bindings:{normal:0,pigment:1,bake:0},paddingSets:[2]}};
    g.meshes[0].primitives[0].attributes.TEXCOORD_2=3;
    g.scenes=[{nodes:[0]}];g.scene=0;g.accessors[1].normalized=false;
  }
  const config={allUVSets:true,attributes,uvSet:1};
  const binary=packageGLB(g,bytes);
  compare('glbParts',binary);compare('glb',binary,config);
  const run=m=>{
    const calls=[];
    const out=m.gltf(g,[bytes],{...config,
      visitNode(name,matrix){calls.push([name,matrix]);},
      visitPrimitive(p,{firstVertex,vertexCount,firstFace,faceCount,accessor,matrix}){
        calls.push([firstVertex,vertexCount,firstFace,faceCount,accessor(1).get(0,2),matrix]);
      }});
    return {out,calls};
  };
  near(run(source),run(ink),'callbacks');
  g.buffers[0].uri='data:application/octet-stream;base64,'+Buffer.from(bytes).toString('base64');
  compare('gltf',JSON.stringify(g),null,config);
}
for(const method of [source,ink]){
  const {g,bytes}=fixture();
  assert.throws(()=>method.gltf(g,[],{}),/was not given/);
  assert.throws(()=>method.glbParts(new Uint8Array(4)),/not a GLB/);
  assert.throws(()=>method.gltf(g,[bytes],{attributes:true,uvSet:32}),/UV set/);
  g.meshes[0].extras={inkStudioMaterialUV:{version:1,bindings:{pigment:0}}};
  assert.throws(()=>method.gltf(g,[bytes],{allUVSets:true}),/conflicts/);
  g.meshes[0].extras.inkStudioMaterialUV.bindings.pigment=33;
  assert.throws(()=>method.gltf(g,[bytes],{allUVSets:true}),/Material UV bindings/);
  g.accessors[3].count=2;
  assert.throws(()=>method.gltf(g,[bytes],{attributes:true}),/UVs must match/);
}
report();
