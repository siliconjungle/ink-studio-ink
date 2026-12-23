import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/track.mjs';
import {functions as D} from '../build/portfield/draw.mjs';
import {functions as O} from '../build/portfield/ops.mjs';
import {functions as R} from '../build/portfield/raster.mjs';
import {functions as C} from '../build/geometry/contours.mjs';
import {contours} from '../web/geometry-contours.mjs';
import {installDraw} from '../web/portfield-draw.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installTracking} from '../web/portpixel-track.mjs';
const {near,report,random}=suite('pixel region tracking');
const P=original.KIT.procedural,ref=P.pixelEffects,api={},deps={};
installDraw({ink:()=>D,provide:(p,f)=>deps[p]=f},raster(R,O));
deps['KIT.procedural.contours.march']=contours(C,P.data).march;
const load=p=>deps[p]??p.split('.').reduce((o,k)=>o[k],original);
installTracking({ink:()=>I,load,provide:(p,f)=>api[p.split('.').at(-1)]=f});
const frame=(...rects)=>{
  const width=14,height=8,data=new Uint8Array(width*height);
  for(const [x,y,w,h] of rects)for(let j=y;j<y+h;j++)data.fill(255,j*width+x,j*width+x+w);
  return {width,height,channels:1,data};
};
const blob=frame([1,2,9,3]),split=frame([1,2,3,3],[7,2,3,3]),empty=frame();
const frames=[empty,blob,split,blob,empty,blob,frame([2,2,9,3]),split,empty,empty,empty,split];
const events=new Set();
function sequence(input,settings){
  const a=ref.createRegionTracker(settings),b=api.createRegionTracker(settings);
  assert.ok(Object.isFrozen(b));
  for(let i=0;i<input.length;i++){
    const t=i*.19;
    const expected=a.update(input[i],t),actual=b.update(input[i],t);
    near(expected,actual,'tracking '+i,0);
    assert.ok(P.data.isImmutable(actual.value)&&P.data.isImmutable(actual.events));
    for(const e of actual.events)events.add(e.type);
    actual.labels.data.fill(0);
    assert.throws(()=>b.update(input[i],t),RangeError);
  }
  a.reset();b.reset();
  near(a.update(blob,-2),b.update(blob,-2),'reset',0);
  for(const contours of [false,true]){
    const options={...settings,contours,fps:21};
    near(ref.regionObservations(input,options),api.regionObservations(input,options),'observations',0);
  }
}
sequence(frames,{});
sequence(frames,{maxDistance:.5,minAreaRatio:.99,maxMissed:0});
sequence(Array.from({length:14},()=>frame(...Array.from({length:8},()=>[Math.floor(random()*12),Math.floor(random()*6),2,2]))),
  {minAreaRatio:.15,connectivity:8,eventOverlap:.2,maxRegions:9});
for(const run of [e=>e.createRegionTracker({maxMissed:-1}),e=>e.createRegionTracker({maxRegions:1}).update(split,0),
  e=>e.regionObservations([]),e=>e.regionObservations(frames,{fps:0}),e=>e.regionObservations(frames,{contours:1})]){
  let err;try{run(ref);}catch(e){err=e;}
  assert.ok(err);assert.throws(()=>run(api),{name:err.name,message:err.message});
}
assert.deepEqual([...events].sort(),['disappear','merge','reappear','split']);
report();
