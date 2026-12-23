import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/camera.mjs';
import {functions as E} from '../build/animation/events.mjs';
import {cameraImpulses} from '../web/animation-camera.mjs';

const {near,vec,random,report}=suite('Camera playback, impact space, propagation, torque, noise, clocks and restoration');
const A=original.CameraImpulses,B=cameraImpulses(I,E);
assert.equal(A,original.KIT.cameraImpulses);
const standard={eye:[2,.4,-1],right:[1,0,0],up:[0,1,0],back:[0,0,1]};
const sideways={eye:[-1,.2,.7],right:[0,0,1],up:[0,1,0],back:[-1,0,0]};
const definition={
  seed:0xffffffff,translationLimit:.045,rotationLimit:.032,
  impulses:[
    A.preset('crash',{id:'west',source:[2,.4,-1],time:.1,lever:[.1,.3,.6]}),
    A.preset('recoil',{time:.1,id:'swap'}),
    A.preset('thunder',{id:'far',source:[5,10,-1],time:.1}),
    {id:'pulse',time:0,profile:'pulse',translation:[1,2,3],rotation:[.1,.3,-.6],space:'world',duration:.4},
    {id:'pending',source:[30,10,0],time:.1,propagationSpeed:4},
    {id:'north',time:.3,space:'impact',direction:[.04,.99,.01],profile:'shake',seed:99,rotation:[1,-1,1]},
    {id:'silent',enabled:false,translation:[3,4,5]}
  ],
  handheld:[{id:'walk',octaves:5},{id:'breathing',time:.2,frequency:.1,persistence:.8,space:'world'},
    {id:'still',enabled:false}]
};
function pair(def){
  const before=A.create(def),after=B.create(def);
  const compare=()=>near(before.snapshot(),after.snapshot(),'snapshot',1e-13);
  compare();
  return {before,after,compare};
}
for(const name of ['recoil','crash','thunder']){
  for(const keys of [{},{id:'test',time:.8,weight:3},{source:[1,0,0]}]){
    const preset=B.preset(name,keys);
    near(A.preset(name,keys),preset,'preset');
    assert.ok(Object.isFrozen(preset.translation));
  }
}
const {before,after,compare}=pair(definition);
for(const time of [0,.015,.05,.1,.10001,.22,.3,.4,.5,.7,.95,1,1.42,3,4,6,7.9,9,10,1e7,1e12]){
  for(const pose of [undefined,standard,sideways]){
    const a=before.sample(time,{pose}),b=after.sample(time,{pose});
    near(a,b,'camera sample '+time,1e-10);
    assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.pending)&&Object.isFrozen(b.contributions));
  }
}
for(let i=0;i<90;i++){
  if(i%10===0){
    const event={translation:vec(),rotation:vec(),space:'impact',source:vec(3,5),lever:vec(),angularGain:random(),
      profile:['spring','shake','pulse'][i%3],frequency:.1+random()*50,falloff:{inner:1,outer:12,power:.5+random()}};
    assert.equal(after.emit(event),before.emit(event));
  }
  if(i===13)for(const c of [before,after])c.setLayer({id:'walk',weight:0}).setLayer({id:'air',octaves:1,fadeIn:0});
  if(i===37)for(const c of [before,after])c.removeLayer('breathing').cancel('west');
  const dt=1/(30+i%7),context={pose:i%3?standard:sideways};
  near(before.advance(dt,context),after.advance(dt,context),'advance',1e-10);
  compare();
}
const saved=before.snapshot(),reloaded=[A.restore(saved),B.restore(saved)];
for(const time of [.1,1.2,.6,2,.81]){
  near(reloaded[0].seek(time),reloaded[1].seek(time),'reverse seek',1e-10);
}
for(const time of [.5,3,7,10]){
  for(const c of [before,after])c.prune(time);
  compare();
}
for(const c of [before,after])c.clear().setLayer({id:'walk',enabled:false});
compare();
for(const c of [before,after])c.reset();
compare();
for(const config of [{maxImpulses:2,impulses:[{id:'impulse.2'}]},{seed:0,impulses:[]} ]){
  const {before,after,compare}=pair(config);
  assert.equal(after.emit({}),before.emit({}));
  compare();
  if(config.maxImpulses)assert.throws(()=>after.emit({}),/history budget/);
}
const world={look:{cameraImpulses:definition},timeDomains:{read:()=>({sampleTime:.3})}};
for(const options of [{},{cameraTime:.7},{cameraTime:.4,cameraImpulseTime:.3},{time:42},{lockCamera:true}]){
  near(A.frame(world,options,sideways),B.frame(world,options,sideways),'world sampler',1e-10);
}
assert.equal(B.prepare(definition),B.prepare(definition));
assert.equal(B.prepare(after),after);
assert.equal(B.prepare(false),null);
const bind=after.bind(world);
assert.equal(world.cameraImpulses,after);
bind();
assert.equal(Object.hasOwn(world,'cameraImpulses'),false);
const unbind=after.bind(world);
world.cameraImpulses='replacement';
unbind();
assert.equal(world.cameraImpulses,'replacement');
for(const run of [c=>c.create({seed:-1}),c=>c.create({unknown:true}),c=>c.create({impulses:[{space:'impact'}]}),
  c=>c.create({impulses:[{falloff:{inner:0,outer:1}}]}),c=>c.create({impulses:[{direction:[0,0,0],space:'impact'}]}),
  c=>c.create({handheld:[{id:'x'},{id:'x'}]}),c=>c.create().setLayer({id:'a',octaves:6}),
  c=>c.create().sample(-1),c=>c.create().sample(0,{pose:{...standard,back:[0,0,-1]}}),
  c=>c.create().advance(-.1),c=>c.create().emit({id:'bad id'}),c=>c.restore({...saved,compensation:1}),
  c=>c.restore({...saved,serial:-1}),c=>c.create().bind(null),c=>c.preset('absent')]){
  assert.throws(()=>run(A),TypeError);
  assert.throws(()=>run(B),TypeError);
}
report();
