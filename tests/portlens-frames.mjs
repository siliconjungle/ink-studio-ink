import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as frames} from '../build/portlens/frames.mjs';
import {functions as motion} from '../build/portlens/motion.mjs';
import {functions as targets} from '../build/portlens/targets.mjs';
import {functions as core} from '../build/portlens/core.mjs';
import {functions as scalar} from '../build/portlens/scalar.mjs';
import {installFrames} from '../web/portlens.mjs';
const {near,report}=suite('Camera rig, graph feedback and frame sampling');
const api={},lookup=p=>p.split('.').reduce((v,k)=>v[k],original),pending=new Set();
installFrames({ink:key=>({frames,motion,core,scalar,targets})[key.slice(9)],original:lookup,provide(path,fn){
  assert.equal(typeof lookup(path),'function');assert(!pending.has(path));pending.add(path);api[path]=fn;
}});
assert.equal(pending.size,15);
function check(key,run){
  const p='KIT.'+key;
  pending.delete(p);
  let expected;
  try{expected=run(lookup(p));}catch(e){if(key==='cameraRig.bind')throw e;assert.throws(()=>run(api[p]),{name:e.name,message:e.message});return;}
  near(expected,run(api[p]),p,0);
}
const call=(path,...args)=>check(path,f=>f(...args));
for(const a of [null,'',NaN,Infinity,-1,0,.1,Math.PI,3.14])call('cameraRig.fovOK',a);
for(const a of [{},{sensorHeight:32,focalLength:40,focusDistance:7},{fov:-1}])call('cameraRig.lens',a,{sensorHeight:24});
for(const t of [0,1,.5,.499,1e-8,.83,NaN,-1,2]){
  call('cameraRig.blend',{},{},t);
  call('cameraRig.blend',{target:[1,-2,3],yaw:3,pitch:.1,focalLength:42,dist:3,extra:12},
    {target:[-4,5,6],yaw:-3,pitch:-.43,fov:.9,sensorHeight:27,dist:19,focusDistance:3,projection:'orthographic',composition:[.2,.9]},t);
}
call('cameraRig.blend',{ortho:0},{ortho:1},.5);
for(const rotation of [0,1,-7.5])for(const elapsed of [0,.01,-.125,1,250]){
  const warp={rotation,zoom:1.4,phase:-.36,rate:rotation,period:9,blockSize:3,center:[.2,.8],velocity:[1,-2],wave:[-1,2]};
  call('renderGraph.feedbackMotion',{warp},15,elapsed,320,200);
}
for(const options of [undefined,{fps:10,start:-.2,cuts:[.1,.21,.21]},{fps:250},{cuts:[-1]},{maxSteps:2}]){
  check('renderGraph.replay',make=>{
    const session=make(options),events=[];
    for(const t of [0,.1,.3,.15,.32])events.push(session.sample(t,(time,cut)=>{events.push([time,cut]);return time;}));
    session.reset();events.push(session.sample(0,t=>t));return events;
  });
}
check('renderGraph.replay',make=>make().sample(0,()=>Promise.resolve()));
for(const projection of ['perspective','orthographic',null]){
  const camera=projection&&{projection,origin:[2,-3,1],right:[0,0,-1],up:[0,1,0],forward:[1,0,0],center:[1.25,.75],scale:[.5,2]};
  const frame=original.KIT.renderOutputs.create({width:3,height:2,data:new Uint8Array(24).fill(255),
    ids:new Uint16Array([0,1,2,2,1,0]),depth:new Float64Array([Infinity,1,2,3,0,Infinity]),
    uv:Float32Array.from({length:12},(_,i)=>i/12),owners:[null,{id:'a'},{id:'b',kind:'tile'}],camera});
  for(const xy of [[0,0],[1,0],[.45,.61],[1,1],[2.9,.99],[-1,1],[NaN,0]]){
    call('renderOutputs.pick',frame,...xy);
    for(const surface of [false,true])call('renderOutputs.pickUV',frame,...xy,{surface});
  }
  call('renderOutputs.image',frame);
  call('renderOutputs.image',{...frame});
  call('renderOutputs.layer',frame);
  call('renderOutputs.layer',frame,{source:123,blend:'add'});
  call('renderOutputs.layer',{...frame});
  assert.equal(api['KIT.renderOutputs.layer'](frame).source.rgba,frame.data);
  for(const id of [undefined,'a','b','missing','',null,0])call('renderOutputs.mask',frame,id);
  for(const name of [undefined,'color','ids','uv','depth','position','unknown']){
    for(const miss of [-3,NaN])call('renderOutputs.raster',frame,name,{miss});
  }
  call('renderOutputs.pick',{...frame},1,1);
}
for(const key of ['shot','railProgress','yaw','fov','other'])for(const shots of [undefined,['a','b']])
  check('cameraRig.channel',fn=>{
    const c=fn(key,shots);
    return key==='shot'&&c?[c.mode,c.validate('a'),c.validate('c')]:c;
  });
for(const handoff of [0,.65])for(const damping of [0,12]){
  for(const key of ['cameraRig.control','cameraControl'])check(key,control=>{
    const source={sample:t=>({camera:{target:[t,-t,t/2],dist:5+t,yaw:3+t,pitch:.1},shot:'idle'})};
    const c=control(source,{handoff,damping,limits:{distance:[1,20]}});
    const frames=[c.read(),c.update(.2),c.update(.1)];
    c.input({yaw:.35,pitch:-.16,dolly:.11,pan:[-.15,.12],composition:[.3,.4]});
    frames.push(c.update(.1),c.update(.6),c.update(.04));
    c.input({pitch:5,dolly:8,focalLength:60});
    frames.push(c.update(.5),c.release().update(.2),c.update(.7),c.update(.2,0));
    frames.push(c.take({duration:0}).update(0),c.release({duration:0}).read());
    assert(Object.isFrozen(frames[0].camera.target));
    return frames;
  });
}
check('cameraRig.control',fn=>fn(()=>({})).input({pan:[1]}));
assert.equal(api['KIT.cameraControl'],api['KIT.cameraRig.control']);
for(const kind of ['none','field','ray'])check('cameraRig.bind',bind=>{
  const timeline={sample:time=>({edits:[{path:['camera','yaw'],value:time},{path:['other','pitch'],value:99}]})};
  const world={cam:{target:[1,2,3]},timeline,count:1,pal:[0x4488ff],data:Float32Array.from(
    [0,0,0,1,.5,.5,.5,0x4080ff,0,0,0,0,0,0,0,1])};
  const query={field:()=>({type:'number'}),probe:(_,p,{exclude})=>({status:'ok',value:p[0]+exclude.length}),
    frame:row=>({point:[1,2,3],row})};
  const program={duration:4,shots:['shot'],avoidance:kind==='none'?null:{field:kind==='field'?'distance':null,ignore:[]},
    sample(time,args){
      const {channels,shot,base,resolveTarget,clearance,occlusion}=args;
      const ray=direction=>occlusion?.({origin:[0,0,2],direction,maxDistance:5,radius:.3,exclude:[]});
      return {channels,shot,base,entity:resolveTarget({entity:'a'}),part:resolveTarget({part:'b',point:[0,0,0]}),
        gap:clearance?.([3,0,1],{exclude:['abc']}),z:ray([0,0,-1]),y:ray([0,1,0])};
    }};
  assert.equal(bind(world,program,{query}),world);
  assert(Object.isFrozen(world.cameraRig));
  return [world.cameraRig.sample(.5),world.cameraRig.sample(1,{shot:'shot',channels:{yaw:.4}})];
});
assert.equal(pending.size,0);report();
