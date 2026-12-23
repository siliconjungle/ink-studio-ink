import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_core} from '../build/portpixel/core.mjs';
import {functions as portpixel_mesh} from '../build/portpixel/mesh.mjs';
import {functions as portpixel_address} from '../build/portpixel/address.mjs';
import {functions as portpixel_scan} from '../build/portpixel/scan.mjs';
import {functions as portpixel_curve} from '../build/portpixel/curve.mjs';
import {installCurve} from '../web/portpixel-curve.mjs';
import {installScan} from '../web/portpixel-scan.mjs';
import {installWarp} from '../web/portpixel.mjs';
import {installAddress} from '../web/portpixel-address.mjs';
const {near,report}=suite('pixel address fields');
const api={},seen=new Set();
const load=path=>path.split('.').reduce((o,k)=>o[k.replaceAll('%2E','.')],original);
const studio={ink:name=>({portpixel_core,portpixel_mesh,portpixel_address,portpixel_scan,portpixel_curve})[name],load,
  provide(path,fn){assert.equal(typeof load(path),'function');api[path]=fn;}};
const warp=installWarp(studio);
installAddress(studio,warp);
function call(name,...args){
  const path='KIT.procedural.rasterWarp.'+name;
  let a;
  try{a=load(path)(...args);}catch(e){assert.throws(()=>api[path](...args),{name:e.name,message:e.message});return;}
  near(a,api[path](...args),name,0);seen.add(name);
}
const schedule=[{row:0,pixelScale:[2,3]},{row:2,offset:[1,-3]},{row:4,pixelScale:[1,2]}];
const rotate={type:'rotate',turns:-.4,rate:.25,pivot:[.2,.33]};
const tunnel={type:'tunnel',spinRate:2,travelRate:-1,clockwise:false};
const zoom={type:'zoom',scale:[.3,1.1]};
const rows={type:'rows',schedule};
for(const transforms of [[],[rotate],[tunnel],[zoom],[rows],[rotate,zoom,tunnel,rows],[rows,zoom,rotate],
  [{...tunnel,outer:.45}], [{type:'rows',schedule:({height,width,time})=>[{row:0,offset:[width,height+time]}]}]]){
  const spec={width:13,height:9,transforms};
  call('addressField',{...spec,time:-2});
  call('operations.warp%2Eaddress.run',{...spec,options:{}},{time:1});
}
call('addressField',{width:73,height:57,transforms:[rotate,rows]});
for(const step of [{},null,{...zoom,scale:0},{...tunnel,inner:2,outer:1},{...rotate,other:true},
  {...rows,schedule:[{}]},{...rows,schedule:[{row:0,palette:[]}]},{...rows,schedule:[null]}])
  call('addressField',{width:3,height:5,transforms:[step]});
installScan(studio,warp);
const source={width:5,height:4,channels:4,data:Uint8Array.from({length:80},(_,i)=>i*13)};
const anchors={base:[2.5,2],offscreen:[-1,-5],tip:[4,5]};
const maps={mask:{width:5,height:4,channels:1,data:Float32Array.from({length:20},(_,i)=>i/20)},
  color:source};
const keys=[{row:1,offset:[-1,.2],scale:2},{row:3,offset:[1,-.3],scale:.7}];
for(const rows of [[],keys,[{row:0,offset:[1,1]}],[{row:4,scale:.5}]]){
  for(const horizontal of ['linear','step']){
    const options={rows,horizontal,filter:'linear',padding:[2,3,1,2],pivot:[.5,1.5],wave:{amplitude:.7,period:4,rate:-.4}};
    call('scanlines',source,{...options,anchors,maps,pin:true,time:.4});
    call('operations.warp%2Escanlines.run',{source,anchors,maps,options},{time:1.5});
  }
}
call('scanlines',source);
for(const options of [{rows:[{row:0},{row:1,offset:[0,-1]}]},{wave:null},{anchors:{x:[2]}},{padding:[1]},{maps:{a:{...source,height:3}}}])
  call('scanlines',source,options);
installCurve(studio,warp);
const points=[[1,1],[8,6],[2,6],[8,1]];
for(const overlap of ['nearest','first','last'])for(const caps of ['butt','round']){
  for(const closed of [true,false]){
    const path={points,closed},options={caps,overlap,feather:1.3,strokeWidth:[2,4,0,3]};
    call('curveMap',path,{width:11,height:8,...options});
    call('operations.warp%2EcurveMap.run',{path,width:11,height:8,options});
  }
}
for(const path of [[],[[1,1],[1,1]],[[1,2,0],[3,4,1]],[[1,2],[1,2],[1,3]],[[20,30],[25,10]]])
  call('curveMap',path,{width:4,height:3});
call('curveMap',[[1,1],[1,1]],{width:4,height:3,strokeWidth:[1,2]});
call('curveMap',Array.from({length:52},(_,i)=>[i,i]),{width:1024,height:1024,strokeWidth:4096});
assert.equal(seen.size,6);
report();
