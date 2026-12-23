import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/presets.mjs';
import {installPresets} from '../web/portpixel-presets.mjs';
const {near,report}=suite('stamp presets');
const ref=original.KIT.pixelStamps,api={};
installPresets({ink:name=>{assert.equal(name,'portpixel_presets');return I;},
  provide(path,fn){api[path.split('.').at(-1)]=fn;}});
function call(name,...args){
  let a;
  try{a=ref[name](...args);}catch(e){assert.throws(()=>api[name](...args),{name:e.name,message:e.message});return;}
  near(a,api[name](...args),name,0);
}
call('catalog');
const {clips,presets}=api.catalog();
for(const {id,swatchRoles} of clips){
  call('clip',id);
  const options={swatches:{[swatchRoles[0]]:[.25,.5,.75]}};
  call('clip',id,options);
  const changed=api.clip(id,options);
  changed.palette[0][0]=1;
  changed.frames.length=0;
  assert.equal(options.swatches[swatchRoles[0]][0],.25);
  call('clip',id);
  swatchRoles.pop();
}
call('catalog');
call('clip','missing');
call('clip',clips[0].id,{swatches:{bad:'x'}});
for(const {id,variants} of presets){
  call('preset',id,{at:[0,0,0]});
  for(const variant of variants){
    const at=()=>[0,1,0];
    call('preset',id,{variant,at,offset:[-3,1],phase:-1,start:.1});
    call('preset',id,{variant,at,period:10,depth:false,opacity:.5,objectId:'x',keepSwatches:false});
    call('preset',id,{variant,at,period:.001});
  }
  call('preset',id,{variant:'missing'});
  call('preset',id,{at:[0,0]});
}
report();
