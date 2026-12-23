import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as core} from '../build/portlens/core.mjs';
import {functions as scalar} from '../build/portlens/scalar.mjs';
import {installCamera as install} from '../web/portlens.mjs';

const {near:compareExact,vec,number,random,report}=suite('Camera lens and staging');
const near=(expected,actual,label)=>compareExact(expected,actual,label,0);
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
import {functions as targets} from '../build/portlens/targets.mjs';
const modules={portlens_targets:targets,portlens_core:core,portlens_scalar:scalar};
const api={},pending=new Set();
install({ink:key=>modules[key],original:read,provide(path,fn,options){
  assert.equal(typeof read(path),'function');
  assert.equal(!!options?.partial,false);
  assert(!pending.has(path));
  pending.add(path);
  api[path]=fn;
}});
assert.equal(pending.size,30);
const L='CameraLens.',S='KIT.cameraStaging.';
function pair(path,...args){
  pending.delete(path);
  return [read(path)(...args),api[path](...args)];
}
function check(path,...args){
  const [a,b]=pair(path,...args);
  near(a,b,path);
  return b;
}
function invalid(path,...args){
  let error;
  try{read(path)(...args);}catch(e){error=e;}
  assert(error,path);
  assert.throws(()=>api[path](...args),{name:error.name,message:error.message});
}
for(const prefix of [L,S]){
  const resolve=prefix+(prefix===L?'resolve':'lens');
  const target=prefix+(prefix===L?'target':'frameTarget');
  for(const mm of [1,12,50,400,1e12]){
    const fov=check(prefix+'fieldOfView',mm);
    check(prefix+'focalLength',fov,32);
    check(resolve,{focalLength:mm},{sensorHeight:18,focusDistance:5});
    check(resolve,{}, {fov,focalLength:mm});
  }
  invalid(prefix+'fieldOfView',0);
  invalid(prefix+'fieldOfView',Number.MIN_VALUE);
  invalid(prefix+'focalLength',Math.PI);
  invalid(prefix+'focalLength',Number.MIN_VALUE);
  invalid(resolve,{}, {focalLength:35,fov:1});
  invalid(resolve,{}, {focusDistance:0});
  const uv=[0,1];
  assert.equal(check(prefix+'composition',uv),uv);
  invalid(prefix+'composition',[0,-1]);
  const v=check(prefix+'view',{},null,{composition:uv,projection:'orthographic'},{sensorHeight:36});
  assert.notEqual(v.composition,uv);
  invalid(prefix+'view',{dist:0});
  check(target,v,2);
  invalid(target,v,0);
  const bare={target:[1,2,3]};
  assert.equal(check(target,bare,1),bare.target);
  assert.equal(check(prefix+'constrain',v,null),v);
  for(let i=0;i<20;i++){
    const camera={...v,target:vec(),pitch:number(4),yaw:number(100),composition:[random(),random()]};
    check(target,camera,1.25);
    check(prefix+'constrain',camera,{yaw:[-1,2],pitch:[-.3,.4],distance:[1,4]});
  }
}
for(let i=0;i<24;i++){
  const p=check(L+'orbitPose',number(12),number(5),10,vec());
  const copy=check(L+'pose',p);
  assert.notEqual(copy.eye,p.eye);
  const m=check(L+'matrix',p);
  check(L+'fromView',new Float32Array(m));
  check(L+'listenerPose',p,3);
  check(L+'applyMotion',p,i?{translation:vec(),rotation:vec()}: {},{setback:4});
  check(L+'snapView',new Float32Array(m),12,vec());
  const sample={view:m,tangent:.7,ortho:true,dist:10};
  check(L+'artView',sample,100,true,{anchor:vec()},2);
  assert.equal(check(L+'artView',sample,100,true,false),m);
  const ortho=i%2===0;
  const [a,b]=pair(L+'rasterProjector',{view:m,focal:30,width:80,height:40,ortho});
  const [before,after]=pair(L+'rays',m,new Float64Array(p.eye),80,40,30,ortho);
  const reused=after(0,0);
  for(const [x,y] of [[0,0],[40,20],[17.5,21.5],vec(2,100)]){
    const v=vec();
    near(a.viewPoint(v),b.viewPoint(v));
    near(a.project([x,y,0]),b.project([x,y,0]));
    near(a.project(a.viewPoint(v)),b.project(b.viewPoint(v)));
    assert.equal(after(x,y),reused);
    near(before(x,y),reused);
    m[12]+=1;
  }
}
const pose=original.CameraLens.orbitPose(0,0,10,[0,0,0]);
invalid(L+'pose',{...pose,up:pose.right});
invalid(L+'fromView',[]);
invalid(L+'matrix',{...pose,back:[0,0,-1]});
invalid(L+'listenerPose',pose,NaN);
invalid(L+'applyMotion',pose,{rotation:[1]});
invalid(L+'artView',{ortho:true},100,{snap:true,anchor:null});
check(L+'frame',{}, {},640,360);
check(L+'frame',{cam:{composition:[.1,.9]},anim:{zoom:2,kick:[0,1,2]}},
  {ortho:true,zoom:3,cameraOrbitOffset:[.2,.8],target:new Float32Array([1,2,3])},120,80,
  {orbit:{pitch:[0,.3]},impulse:(_,options,listener)=>({rotation:[0,.5,0],translation:listener.up})});
check(L+'frame',{cameraRig:{sample:(time,{shot})=>({camera:{yaw:time,pitch:shot}})}},
  {cameraShot:.2,timeDomains:{read:()=>({sampleTime:2})},camera:{dist:100},target:{framebuffer:1}},40,30,{probe:true});
invalid(L+'frame',{}, {},0,2);
invalid(L+'frame',{cam:{pose}},{cameraOrbitOffset:[1,2]},10,20);
check(S+'orbit');
check(S+'orbit',{pitch:[-1,1],yaw:[0,2*Math.PI],distance:[2,10]},1);
invalid(S+'orbit',{pitch:[-2,1]});
invalid(S+'orbit',{distance:[1,10]},2);
check(S+'prepare',false);
check(S+'prepare',{depthOfField:[{depth:[1,2],radius:2},{depth:[0,1],radius:1}]});
invalid(S+'prepare',{depthOfField:[{depth:[1,3],radius:1},{depth:[1,2],radius:1}]});
invalid(S+'prepare',{subjects:[{id:'hero',select:{unknown:1}}]});
invalid(S+'prepare',{depthOfField:[{depth:[1,3],radius:1},{depth:[2,4],radius:1}]});
const profile=check(S+'prepare',{guides:{center:true},subjects:[
  {id:'a',select:{object:'a'},minPixels:5},{id:'b',select:{object:'b'}}],
  depthOfField:[{depth:[3,7],radius:2},{depth:[0,3],radius:1.5,feather:.4}]});
const inspected=check(S+'inspect',profile,{count:1,renderMetadata:{objects:['a']}},
  {w:10,h:3,splatId:new Uint32Array([1,0,1,2])});
const metadata={objects:['a'],targets:[{tags:['lit'],prefabs:['car']}]};
const subjects=Array.from({length:32},(_,i)=>({id:'subject'+i,select:i===31?{tag:'lit',prefab:'car',mediumKind:'glass'}:{object:i}}));
const world={count:1,renderMetadata:metadata,data:new Float32Array(16)};
world.data[11]=256;
const ids=new Uint32Array(1100);ids[1027]=1;
check(S+'inspect',check(S+'prepare',{subjects}),world,{w:55,h:20,splatId:ids});
check(S+'guideCommands',inspected);
check(S+'guideCommands',inspected,5,8);
check(S+'inspect',check(S+'prepare',true),{}, {w:4,h:4});
const frame={w:6,h:4,rgb:Uint8Array.from({length:72},()=>random()*255)};
assert.equal(check(S+'focus',frame,[],[]),frame);
for(const palette of [true,false])for(const alpha of [undefined,Uint8Array.from({length:24},(_,i)=>i*11)]){
  const depth=Float32Array.from({length:24},(_,i)=>i<10?1.3:i===10?4:4.05);
  check(S+'focus',{...frame,alpha},depth,profile.depthOfField,1,palette);
}
assert.deepEqual([...pending],[]);
report();
