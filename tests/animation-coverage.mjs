import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {install} from '../web/animation.mjs';
import {installTimeline} from '../web/portgraph-timeline.mjs';
import {installLinked} from '../web/studio-linked.mjs';
import {functions as animation_acts} from '../build/animation/acts.mjs';
import {functions as animation_reactions} from '../build/animation/reactions.mjs';
import {functions as animation_raised} from '../build/animation/raised.mjs';
import {functions as animation_pose} from '../build/animation/pose.mjs';
import {functions as animation_presentation} from '../build/animation/presentation.mjs';
import {functions as animation_timing} from '../build/animation/timing.mjs';
import {functions as animation_deform} from '../build/animation/deform.mjs';
import {functions as studio_linked} from '../build/studio/linked.mjs';
import {functions as geometry_math} from '../build/geometry/math.mjs';

// Exercise the actual public registration code. Only act dependencies
// have compiled modules here. Reaching back into a JS callable is a failure.
const modules={animation_acts,animation_reactions,animation_raised,animation_pose,animation_timing,
  animation_deform,animation_presentation,studio_linked,geometry_math};
const provideAct=new Map(),prefix='KIT.acts.';
const registered=new Map();
const bridge={
  ink:name=>modules[name]??{},
  provide(path,fn,options){
    assert.ok(!registered.has(path),'Duplicate implementation of '+path);
    registered.set(path,{fn,partial:!!options?.partial});
    if(!path.startsWith(prefix))return;
    assert.equal(typeof fn,'function',path);
    assert.ok(!options?.partial,'Partial implementation of '+path);
    assert.ok(!provideAct.has(path),'Duplicate implementation of '+path);
    provideAct.set(path,fn);
  },
  load(path){
    if(provideAct.has(path))return provideAct.get(path);
    const value=path.split('.').reduce((item,name)=>item[name],original);
    assert.notEqual(typeof value,'function','Unported JS dependency '+path);
    return value;
  }
};
installLinked(bridge);
install(bridge);
installTimeline(bridge);
// Include nested public methods, while skipping immutable key tables.
const missing=[],partial=[],covered=[];
function inventory(value,path){
  if(typeof value==='function'){
    const item=registered.get(path);
    if(typeof item?.fn!=='function')missing.push(path);
    else if(item.partial)partial.push(path);
    else covered.push(path);
  }else if(value&&typeof value==='object'&&!Array.isArray(value)&&!ArrayBuffer.isView(value)){
    for(const [key,entry] of Object.entries(value))inventory(entry,path+'.'+key.replaceAll('.','%2E'));
  }
}
for(const key of ['anim','acts','deform','bones','viewPoses','poseCorrectives','cameraImpulses','timeDomains','frameSplats','pool','dissolve',
  'motionMatching','puppet','rig','spine','ik2','grid','pick','stage','palIndex','creature','rot'])inventory(original.KIT[key],'KIT.'+key);
inventory(original.KIT.frameSplats.capture,'KIT.frameSplats.capture');
inventory(original.KIT.rig.fromGroups,'KIT.rig.fromGroups');
for(const key of ['takeTime','motionDeformation'])inventory(original.KIT.procedural[key],'KIT.procedural.'+key);
assert.deepEqual(missing,[],'Missing public motion methods');
assert.deepEqual(partial,[],'Partial public motion methods');
assert.equal(registered.get('KIT.timeDomains.take').fn,registered.get('KIT.procedural.takeTime.create').fn);
assert.equal(registered.get('KIT.deform.motion').fn,registered.get('KIT.procedural.motionDeformation.map3D').fn);
const A=original.KIT.acts,B=Object.fromEntries([...provideAct].map(([key,value])=>[key.slice(prefix.length),value]));
assert.deepEqual(Object.keys(B).sort(),Object.keys(A).filter(name=>typeof A[name]==='function').sort());
const {near,report}=suite(covered.length+' public motion registrations and composed KIT.acts calls');
const methods={
  poseAt:[A.SEQUENCES.attack,.5],frames:['dodge',-1],tracks:['press'],
  breathe:[.3],hit:[.2,'stone'],reaction:['idea'],envelope:[.65],accent:[{age:.32,id:'idea'}],
  swingFollow:[.61,'chop'],smear:[.5,t=>[100*t,40*t],.1],harvestLift:[.4],hitFlash:[.24,.2],
  treeFollow:[.4],fell:[.3],kick:[.03,.2],gait:[Math.PI,1],cloud:[A.CLOUDS[0],.25],
  butterflies:[{x:0,z:1},3],newLeaf:[[0,1,2],1,10],bird:[{at:0,duration:1,arc:1,
    from:{x:1,y:2,z:3},to:{x:-1,y:3,z:0}},.15]
};
for(const [name,args] of Object.entries(methods))near(A[name](...args),B[name](...args),name);
function composed(T){
  const emotes=T.emotes(),reactions=T.reactions(),clock=T.clock('fight');
  emotes.trigger('proud').trigger('nervous',{enqueue:true});
  reactions.trigger('hero','hurt',0);
  const leaf=T.newLeaf([0,.2,0],1,10);
  return [emotes.update(3.5),reactions.at('hero',.18),clock.advance(1),clock.phase(),
    T.clip('attack').sample(.18),T.spin().sample(.24),T.leaf(leaf,1),leaf];
}
near(composed(A),composed(B),'composed action methods');
report();
