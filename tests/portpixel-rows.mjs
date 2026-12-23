import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/rows.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installRows} from '../web/portpixel-rows.mjs';
const {near,report}=suite('pixel row effects');
const R=raster(RI,RO),ports=new Map(),seen=new Set();
const lookup=path=>path.split('.').reduce((v,k)=>v[decodeURIComponent(k)],original);
installRows({ink:name=>{assert.equal(name,'portpixel_rows');return I;},
  load:path=>R[path.split('.').at(-1)],
  provide(path,fn){assert.equal(typeof lookup(path),'function');ports.set(path,fn);}});
function check(name,source,options){
  for(const [key,args] of [[name,[source,options]],['operations.fx%2E'+name+'.run',[{source,options}]]]){
    const path='KIT.procedural.pixelEffects.'+key;
    let expected;
    try{expected=lookup(path)(...args);}catch(e){assert.throws(()=>ports.get(path)(...args),{name:e.name,message:e.message});continue;}
    near(expected,ports.get(path)(...args),path,0);seen.add(path);
  }
}
for(const channels of [1,2,3,4]){
  const source={width:5,height:6,channels,pivot:[.5,1],data:Uint8Array.from({length:30*channels},(_,i)=>i*73)};
  for(const edits of [[],[{mode:'skip',start:0,count:2},{mode:'repeat',start:2,count:4},{mode:'blank',start:4}],
    [{mode:'repeat',source:20,start:0},{mode:'repeat',source:1,start:4},{mode:'skip',start:9}],null,[{}],[{mode:'blank',start:-1}]]){
    check('scanlineRemap',source,{edits});
    check('scanlineRemap',{...source,data:Array.from(source.data,n=>n/7)},{edits});
  }
  for(const options of [{},{radius:0},{radius:3,sigma:2,threshold:80,color:'#00fa01b0',mode:'add',placement:'over'},
    {channel:'luma',strength:5,placement:'over'},{channel:0,strength:.3},{channel:null},{color:'bad'},{radius:65},{mode:'bad'}])
    check('glow',source,options);
}
assert.equal(seen.size,4);
report();
