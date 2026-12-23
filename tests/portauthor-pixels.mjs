import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/pixels.mjs';
import {installMeshes} from '../web/portauthor-meshes.mjs';

const K=original.KIT,{near,report,vec,random}=suite('authoring mesh recipes, texture sampling and GLB loading');
const api={},covered=new Set();
function compare(label,ref,fn,args){
  let expected;
  try{expected=ref(...args)}
  catch(e){assert.throws(()=>fn(...args),{name:e.name,message:e.message},label);return;}
  const actual=fn(...args);
  if(label.endsWith('.sampler')||label.endsWith('.colorSampler')){
    assert.ok(Object.isFrozen(actual));
    assert.deepEqual(Object.keys(actual),Object.keys(expected));
    for(const [method,call] of Object.entries(expected)){
      assert.equal(call.length,actual[method].length);
      for(const p of [[0,0,0],[.25,.25,.1],[1,0,0],[-.3,1.25,.4],[.72,.1,0]]){
        const params=method.endsWith('Point')?[0,...p]:[0,p[0],p[1]];
        near(call(...params),actual[method](...params),method,0);
        if(method.startsWith('material'))near(call(...params,[0,0,-1]),actual[method](...params,[0,0,-1]),method,0);
      }
    }
  }else if(label.endsWith('.read'))return [expected,actual];
  else{
    near(expected,actual,label,0);
    assert.equal(Object.isFrozen(actual),Object.isFrozen(expected));
  }
  covered.add(label);
  return actual;
}
installMeshes(I,K,(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.'),ref=K.authoring[domain][name];
  assert.equal(fn.length,ref.length,path);
  assert.equal(partial,!['highlight','shade','shadeMaterial','embeddedImage'].includes(name));
  if(domain==='assetSurfaces'){
    (api[domain]??={})[name]=fn;
    return;
  }
  (api[domain]??={})[name]=name==='importGLB'?async(...args)=>{
    let expected;
    try{expected=await ref(...args)}
    catch(e){await assert.rejects(fn(...args),{name:e.name,message:e.message});return;}
    const actual=await fn(...args);
    near(expected,actual,path,0);
    covered.add(path);
    return actual;
  }:(...args)=>compare(path,ref,fn,args);
},K.authoring.data,key=>original[key]);
const {assetTextures:T,assetMeshes:M}=api;
const positions=[0,0,0,1,0,0,0,1,0],triangles=[0,1,2],colors=[[.8,.6,.4]],faceColors=[0];
const sockets={pin:{p:[.2,.2,0],dir:[0,0,1]}};
const raw={type:'triangle-mesh',positions,triangles,colors,faceColors,sockets};
const stable=M.validate(raw);
assert.ok(Object.isFrozen(stable.positions));
for(const change of [{positions:[]},{triangles:[0,1,3]},{triangles:[1,1,1]},{colors:[[1,0,2]]},{faceColors:[.5]},
  {positions:[0,0,0,12,0,0,0,12,0]},{sockets:{pin:{p:[0,0,0],dir:[1,1,1]}}},{sockets:{pin:{dir:[]}}},{texture:{}}])
  M.validate({...raw,...change});
const source={pos:Float32Array.from(positions),tri:Uint16Array.from(triangles),mats:[{rgb:colors[0]}],sockets};
M.recipe(source);M.recipe(source,{size:0});M.recipe(source,{size:2.5});
M.recipe({...source,vcol:Float32Array.from([1,0,0,0,1,0,0,0,1])});
M.recipe({...source,tri:Array(66).fill(triangles).flat(),tmat:Array.from({length:66},(_,i)=>i),
  mats:Array.from({length:66},(_,i)=>({rgb:[(i%16)/15,Math.floor(i/16)/15,0]}))},{size:.5});
const encode=values=>btoa(String.fromCharCode(...values));
const uv=[-.25,.125,1.25,0,0,1.25],wrap=['mirror','repeat'],filter='linear';
const image={width:2,height:2,rgb:encode([255,32,12,128,240,1,40,20,165,128,128,255]),alpha:encode([180,0,255,150])};
const layer=(factor,extra={})=>({uv,faces:[0],maps:[{image:0,wrap,filter,factor,...extra}]});
const texture={...layer([.85,.8,.6],{alphaMode:'BLEND',opacity:.8}),images:[image],
  tints:encode([128,255,26,170,220,40,60,255,255]),alphaTints:encode([0,127,255]),
  layers:{normal:{...layer([1,1,1]),normals:encode(Array(3).fill([128,128,255]).flat()),
    tangents:encode(Array(3).fill([255,128,128,1]).flat())},roughness:layer([.6,.7,.8]),emission:layer([.1,.4,.2])}};
T.validate(texture,3,1);
for(const patch of [{images:[]},{images:[{...image,width:0}]},{uv:[0,0]},{faces:[1]},{faces:[-.5]},{tints:'abc'},{layers:{unknown:{}}},
  {maps:[{factor:[1,2,3]}]},{maps:[{factor:[1,1,1],alphaMode:'bad'}]},{layers:{normal:layer([-17,0,0])}}])T.validate({...texture,...patch},3,1);
for(const alpha of ['AA==','AA=A','==AA','👀==','A===','AAAA','A@==']){
  T.validate({...texture,images:[{width:1,height:1,rgb:'AAAA',alpha}]},3,1);
}
const asset=M.validate({...raw,texture});
const sample=T.sampler(asset);
assert.equal(T.sampler(asset),sample);
T.sampler(raw);M.colorSampler(stable);M.colorSampler(asset);
const mask={...texture,...layer([1,1,1],{alphaMode:'MASK',wrap:['clamp','mirror'],filter:'nearest'})};
T.sampler({...raw,texture:mask});
T.sampler({...raw,positions:Array(9).fill(0),texture:{...texture,layers:{normal:layer([1,1,1])}}});
M.thumbnail(raw,{size:10});M.thumbnail(asset,{size:12});M.thumbnail({...raw,texture:mask},{size:16,yaw:1,pitch:-.2});
const layered={...raw,positions:[...positions,...positions.map((x,i)=>i%3===2?x+.12:x)],
  triangles:[0,1,2,3,4,5,3,4,5],faceColors:[0,0,0],texture:{images:[],uv:[...uv,...uv],
    faces:[0,1,1],maps:[[.1,.6,.4],[.8,.1,.3]].map(factor=>({factor,opacity:.4,alphaMode:'BLEND'}))}};
assert.ok(M.thumbnail(layered,{size:12,yaw:0,pitch:0}).pixels.includes(163));
M.thumbnail(raw,{size:2});M.thumbnail(raw,{light:[0,0,0]});
for(let i=0;i<35;i++){
  const color=[random(),random(),random()],normal=vec(),light=vec(),view=vec(),roughness=random();
  const material={color,normal,roughness,emission:vec(3,.1)},settings={light,view,irradiance:random()};
  T.shade(material,settings);M.shadeMaterial(material,settings);
  T.highlight(normal,roughness,light,view);M.highlight(normal,roughness,light,view);
}
T.shade({color:[0,.04045,1]});M.shadeMaterial({color:[.1,.7,.35]});
T.highlight([0,0,1],.3,[0,0,1],[0,0,1]);
const png=Uint8Array.from([137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,0,2,0,0,0,2]);
const uri='data:image/png;base64,'+encode(png);
const part={material:0,attributes:{POSITION:0,TEXCOORD_0:1}};
const transform={offset:[.11,-.3],scale:[1.2,.82],rotation:.5};
const mat={alphaMode:'BLEND',pbrMetallicRoughness:{baseColorFactor:[.7,.4,1,.8],roughnessFactor:.8,
  baseColorTexture:{index:0,extensions:{KHR_texture_transform:transform}}},emissiveFactor:[0,.1,0]};
const json={asset:{version:'2.0'},scenes:[{nodes:[0]}],nodes:[{mesh:0,name:'mount'}],meshes:[{primitives:[part]}],
  accessors:[{type:'VEC3',count:3,bufferView:0,componentType:5126},{type:'VEC2',count:3,bufferView:1,componentType:5126}],
  bufferViews:[{buffer:0,byteOffset:0,byteLength:36},{buffer:0,byteOffset:36,byteLength:24}],buffers:[{byteLength:60}],
  images:[{uri}],materials:[mat],textures:[{source:0,sampler:0}],samplers:[{wrapS:33648,wrapT:33071,magFilter:9728}]};
const bin=new Uint8Array(Float32Array.from([...positions,...uv]).buffer);
const glb={json,bin,vertices:3,triangles:1};
T.embeddedImage(glb,0);
T.embeddedImage({json:{images:[{bufferView:1,mimeType:'image/jpeg'}],bufferViews:json.bufferViews},bin},0);
T.embeddedImage({json:{images:[{uri:'remote.png'}]}},0);
T.embeddedImage({json:{images:[{bufferView:0,mimeType:'image/png'}],bufferViews:json.bufferViews},bin:png},0);
T.baseColor(json,part);T.baseColor({},{});
for(const patch of [{alphaMode:'bad'},{pbrMetallicRoughness:{baseColorFactor:[1,2,3]}}])T.baseColor({...json,materials:[patch]},part);
const calls=[];
T.checkPrimitive(json,part,3,(index,width)=>{calls.push([index,width]);return 3});
assert.deepEqual(calls,[[1,[2]],[1,[2]]]);
T.checkPrimitive(json,part,3,()=>4);
T.checkPrimitive(json,part,3,()=>{throw Error('cancel')});
const decode=(bytes,mime,options)=>{
  assert.equal(mime,'image/png');assert.equal(bytes.length,png.length);
  assert.deepEqual(options,{width:2,height:2,maxEdge:128});
  return {width:2,height:2,pixels:Uint8Array.from([255,50,45,100,30,90,60,255,10,80,30,255,5,175,100,0])};
};
const normalPart={...part,attributes:{...part.attributes,NORMAL:2,TANGENT:3,COLOR_0:4}};
const normalGLB={...glb,json:{...json,materials:[{...mat,normalTexture:{index:0,scale:.9}}]}};
const normalReaders=T.read(normalGLB);
const sources=[positions,uv,[0,0,1],[1,0,0,-1],[.3,.1,.8,.7]];
for(const reader of normalReaders)reader.visit(normalPart,{firstVertex:0,vertexCount:3,firstFace:0,faceCount:1,
  matrix:[1,0,0,0,0,1,0,0,0,0,-1,0,0,0,0,1],
  accessor:index=>({w:index===4?4:3,get:(i,c)=>index===1?uv[2*i+c]:sources[index][c]})});
near(await normalReaders[0].finish(decode),await normalReaders[1].finish(decode),'authored normals',0);
const [left,right]=T.read(glb);
for(const reader of [left,right])reader.visit(part,{firstVertex:0,vertexCount:3,firstFace:0,faceCount:1,
  accessor:()=>({get:(i,c)=>uv[2*i+c]})});
near(await left.finish(decode),await right.finish(decode),'decoded texture',0);
covered.add('KIT.authoring.assetTextures.read');
function file(doc){
  const body=new TextEncoder().encode(JSON.stringify(doc));
  const n=Math.ceil(body.length/4)*4,bytes=new Uint8Array(28+n+bin.length),view=new DataView(bytes.buffer);
  const put=(i,v)=>view.setUint32(i,v,true);
  put(0,0x46546c67);put(4,2);put(8,bytes.length);put(12,n);put(16,0x4e4f534a);
  bytes.fill(32,20,20+n);bytes.set(body,20);
  put(20+n,bin.length);put(24+n,0x004e4942);bytes.set(bin,28+n);
  return bytes;
}
const bytes=file(json);
assert.ok(M.fromGLB(bytes,{socketNodes:{hook:'mount'}}).sockets.hook);
const malformed=bytes.slice();
new DataView(malformed.buffer).setUint32(12,3,true);
M.fromGLB(malformed);
M.fromGLB(bytes.slice(1));M.fromGLB(file({...json,nodes:[{children:[0]}]}));
M.fromGLB(file({...json,accessors:[{...json.accessors[0],count:20}]}));
await M.importGLB(bytes);
await M.importGLB(bytes,{decodeImage:()=>{throw Error('cancel decode')}});
assert.ok((await M.importGLB(bytes,{decodeImage:decode})).texture);
const originalSurfaces=K.authoring.assetSurfaces,S=api.assetSurfaces;
function run(key,action){
  let expected;
  try{expected=action(originalSurfaces[key]);}
  catch(error){assert.throws(()=>action(S[key]),{name:error.name,message:error.message});return;}
  const actual=action(S[key]);
  near(expected,actual,key,0);
  covered.add('KIT.authoring.assetSurfaces.'+key);
  return actual;
}
function capture(fn,input,options){
  const points=[],calls=[],descriptions=[];
  const builder={count:()=>points.length,P:[0,1,2],
    surfaceNext(settings,...args){
      const results=[[.05,.1,0],[12,12,0]].map(position=>{
        const values=[0,0,0,1,1];
        settings.layers.atlas.pattern({sample:{position,normal:[0,0,1],view:[.2,.5,1]}},values);
        return values;
      });
      calls.push({args,results});
    },
    disc(...args){points.push(args)},
    describeSplats(...args){descriptions.push(args)}};
  const placed=fn(builder,input,options);
  return {points,calls,descriptions,count:placed.count,first:placed.first};
}
assert.ok(run('splat',fn=>capture(fn,asset,{size:1,res:.35,at:[.5,0,0],object:'awning'})).count>0);
run('splat',fn=>capture(fn,raw,{res:.25,ambient:.45,light:[.1,.1,1]}));
for(const options of [{res:0},{ambient:2},{geometry:'unknown'},{maxSplats:1},{geometry:'sdf',field:{}}])
  run('splat',fn=>capture(fn,raw,options));
for(const input of [raw,{...raw,texture:mask}]){
  const result=run('field',fn=>{
    const f=fn(input,{cells:6,thick:.1,alphaCutoff:.2});
    return {n:f.n,h:f.h,sourceFaces:f.sourceFaces,positions:f.sourcePositions,
      probes:[[0,0,0],[.1,.5,-.1]].map(p=>[f.sourceFace(...p),f.sd(...p)])};
  });
  assert.ok(result.sourceFaces.length);
}
for(const options of [{cells:1},{thick:-1},{alphaCutoff:0},{alphaCutoff:2}])run('field',fn=>fn(raw,options));
const world=run('world',fn=>{
  const w=fn(asset,{seed:3,size:1,res:.4,cam:{pitch:.1}});
  return {cam:w.cam,count:w.count,data:w.data,mesh:w.mesh,radius:w.radius};
});
assert.ok(world.count>0);
const reconstructed=run('world',fn=>{
  const w=fn(raw,{geometry:'sdf',cells:6,thick:.18,size:1,res:.25});
  return {count:w.count,mesh:w.mesh,sdf:w.sdf,data:w.data};
});
assert.ok(reconstructed.count>0);
assert.equal(covered.size,19);
report();
