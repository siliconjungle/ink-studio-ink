import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/media.mjs';
import {functions as area} from '../build/portlens/area.mjs';
import {areas} from '../web/portlens-area.mjs';
import {installMedia} from '../web/portlens.mjs';

const {near:compareExact,report,vec}=suite('Scene optics media');
const near=(expected,actual,label)=>compareExact(expected,actual,label,0);
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const api={},pending=new Set();
installMedia({ink:key=>{assert.equal(key,'portlens_media');return I;},original:read,provide(path,fn,{partial}){
  assert.equal(typeof read(path),'function');
  const name=path.split('.')[1];
  assert(!pending.has(name));
  assert.equal(partial,['fog','sphere','shaft','box'].includes(name));
  api[name]=fn;
  pending.add(name);
}},areas(area,original.LightCookies));
assert.equal(pending.size,9);
function compare(name,run){
  near(run(original.SceneOptics[name]),run(api[name]),name);
  pending.delete(name);
}
function invalid(name,...args){
  let error;
  try{original.SceneOptics[name](...args);}catch(e){error=e;}
  assert(error,name);
  assert.throws(()=>api[name](...args),{name:error.name,message:error.message});
}
for(const [name,args] of Object.entries({fog:{bottom:-1,top:1},sphere:{at:vec(),radius:.2},
  box:{min:[-1,-2,-3],max:[1,2,3]},shaft:{from:vec(),to:vec(),radius:1}})){
  compare(name,fn=>fn(args));
  compare(name,fn=>fn({...args,optical:{scattering:.2},lit:true,anisotropy:.4,tags:['fog'],density:0}));
  invalid(name,{...args,density:-1});
  invalid(name,{...args,lit:true,step:0});
}
invalid('shaft',{from:[0,0,0],to:[0,0,0]});
invalid('box',{min:[0,0,0],max:[0,1,1]});
invalid('fog',{bottom:1,top:1});
const drops=[{at:[1,0,0],repeat:1},{at:[0,0,0],start:.2,strength:-.4}];
const points=Array.from({length:15},()=>vec());
for(const name of ['ripple','ringSampler'])compare(name,fn=>{
  const config={amplitude:.3,scale:.7,speed:1,width:2,damping:.3};
  const field=name==='ripple'?fn({...config,drops}):null;
  const sample=field?.sample??fn(()=>drops,{...config,along:[1,0,0],across:[0,0,1]});
  const values=[];
  for(const time of [-1,0,.3,1,2.2]){
    for(const at of points){
      const out=new Float32Array(3);
      assert.equal(sample(at,time,.3,out),out);
      values.push(out,sample(at,time),sample(at,time,2));
    }
    if(field)values.push(field.frame(time));
  }
  if(field){
    assert.equal(field.sample,field.normal.sample);
    const id=field.add({at:[0,1,0]});
    values.push(id,field.size,field.remove(id),field.prune(10,1),field.size,field.frame(10),field.clear(),field.size);
  }
  return values;
});
invalid('ripple',{axis:'z',cross:'z'});
invalid('ripple',{capacity:0});
compare('occluder',fn=>{
  const calls=[];
  const field=(x,y,z)=>{calls.push([x,y,z]);return 1-x;};
  const hit=fn(field);
  assert.equal(hit.field,field);
  return [hit(0,0,0,[1,0,0],3),hit.hitDistance(0,0,0,[1,0,0],3),hit(0,0,0,[-1,0,0],.5),calls];
});
invalid('occluder',()=>1,{bias:0});
for(const frames of [undefined,3])compare('volumeHistory',fn=>{
  const history=fn(),stats={historyPixels:0,historyFrames:0},output=[];
  for(let i=0;i<6;i++){
    const color=new Float32Array([i,.5,1,.3,i,i,.1,.7,0,1,i,.5]);
    const depth=new Float32Array([Infinity,i*.02,2]);
    const options={frames,stats,owners:[1,2,i],boundaries:[0,i===2,0]};
    assert.equal(history.filter(color,depth,i*.05,'same',options),color);
    output.push(color);
    if(i===3)history.clear();
  }
  return {output,stats};
});
invalid('volumeHistory',{weight:1});
for(const localShadows of [true,false])compare('addLocalLight',fn=>{
  const calls=[],out=new Float64Array([.1,0,0]);
  const cookie=Object.assign((to,cos)=>{calls.push([to,cos]);return .6;},{rgb:()=>[1,0,.5]});
  const point={at:[0,1,2],intensity:2,radius:4,rgb:[.5,1,.3]};
  const locals=[{...point,direction:[0,0,-1],outerCos:.5,innerCos:.95,cookie,mediumTransmission:()=>.7},
    {...point,at:[0,0,0]},{...point,radius:.2},{...point,intensity:0}];
  const media={point,locals,localShadows,shadow:(...args)=>{calls.push(args);return false;}};
  const result=fn(media,0,0,0,out,[0,0,1],.3);
  fn({point},0,0,0,out);
  return {calls,out,result};
});
compare('addLocalLight',fn=>{
  const lights=original.AreaLights.prepare([{id:'a',at:[0,0,2],normal:[0,0,-1],size:[1,1]}]);
  const output=[1,0,0];
  fn({areas:lights},0,0,0,output,[0,0,1],.35);
  return output;
});
assert.deepEqual([...pending],[]);
report();
