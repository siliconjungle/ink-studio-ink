import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portlens_atlas} from '../build/portlens/atlas.mjs';
import {functions as portlens_signals} from '../build/portlens/signals.mjs';
import {functions as portlens_capture} from '../build/portlens/capture.mjs';
import {installAtlas} from '../web/portlens.mjs';
const {near,report}=suite('Direct camera atlas and composite video');
const api={},ref=original.KIT.cameraAtlas,load=p=>api[p]??p.split('.').reduce((v,k)=>v[k],original);
installAtlas({ink:k=>({portlens_atlas,portlens_capture,portlens_signals})[k],load,provide(path,fn,{partial}){
  assert.equal(partial,['KIT.cameraAtlas.create','KIT.cameraAtlas.raster'].includes(path));api[path]=fn;
}});
assert.equal(Object.keys(api).length,6);
const get=k=>load('KIT.cameraAtlas.'+k);
const image=(w,h,rgba)=>{const bytes=n=>Uint8ClampedArray.from({length:n},(_,i)=>i*49%256);
  return {w,h,...(rgba?{rgba:bytes(w*h*4)}:{rgb:bytes(w*h*3),alpha:bytes(w*h)})};};
for(const config of [true,false,{phase:-1.29,phaseRate:-3.2,artifacts:0},{phaseRate:0,lumaBandwidth:1},
  {chromaBandwidth:1,lumaBandwidth:1}]){
  const expected=ref.video.prepare(config),actual=get('video.prepare')(config);
  near(expected,actual,'kernel',1e-14);
  if(actual){
    assert(Object.isFrozen(actual.luma));
    near(ref.video.carrier(expected,123),get('video.carrier')(actual,123),'carrier',1e-14);
  }
  for(const frame of [image(1,1,false),image(23,6,true),image(19,3,false)])
    near(ref.video.filter(frame,expected,.143),get('video.filter')(frame,actual,.143),'filter',0);
}
const options={width:11,height:7,maxViewsPerFrame:1,views:[
  {id:'a',rect:[0,0,5,4],compositeVideo:true},{id:'b',rect:[5,1,6,6]}]};
const plan=get('prepare')(options);
near(ref.prepare(options),plan,'plan');
assert(Object.isFrozen(plan.tiles[0].uv));
function run(make,backend){
  const calls=[],render=(_,f)=>image(f.width,f.height,f.width===5);
  const obj=backend?make(plan,{capture:(_,frame,tile)=>calls.push([tile.id,frame]),clear(){calls.push('clear');}}):make(options,render);
  for(const time of [1,1,1.1,0,3]){
    calls.push(obj.capture({},{time}));
    if(!backend)calls.push(obj.read());
  }
  obj.dispose();return calls;
}
for(const key of ['create','raster']) near(run(ref[key],key==='create'),run(get(key),key==='create'),key,0);
for(const views of [[...options.views,{id:'x',rect:[1,3,2,2]}],[{id:'z',rect:[11,1,1,1]}]]){
  assert.throws(()=>ref.prepare({...options,views}),e=>{
    assert.throws(()=>get('prepare')({...options,views}),{message:e.message});return true;
  });
}
assert.throws(()=>get('video.prepare')({phaseRate:300}),RangeError);
assert.throws(()=>get('video.carrier')({},NaN),TypeError);
assert.throws(()=>get('video.filter')({}),RangeError);
report();
