import {functions as portpixel_raised} from '../build/portpixel/raised.mjs';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_world} from '../build/portpixel/world.mjs';
import {functions as portpixel_core} from '../build/portpixel/core.mjs';
import {functions as portpixel_mesh} from '../build/portpixel/mesh.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installWarp} from '../web/portpixel.mjs';
import {installWorld} from '../web/portpixel-world.mjs';
const {near,report,random}=suite('raster projection');
const lookup=p=>p.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
import {functions as effects} from '../build/splats/effects.mjs';
import {installEffects} from '../web/splats-effects.mjs';
import {functions as state} from '../build/portlook/state.mjs';
import {installState} from '../web/portlook.mjs';
const deps={};
const provide=(p,fn)=>deps[p]=fn;
installEffects({ink:()=>effects,provide,load:lookup});
installState({ink:()=>state,provide,original:lookup,load:lookup});
const R=raster(RI,RO);
const api={},studio={ink:k=>({portpixel_raised,portpixel_world,portpixel_core,portpixel_mesh})[k],
  provide:(path,fn)=>api[path]=fn,load:p=>p.endsWith('.rgba')?R.rgba:deps[p]??lookup(p)};
installWorld(studio,installWarp(studio));
const source={width:5,height:4,channels:4,data:Uint8Array.from({length:80},()=>random()*256)};
const mesh={positions:[[0,0,0],[1,0,0],[0,1,0]],uvs:[[0,0],[1,0],[0,1]],faces:[[0,1,2]]};
const seen=new Set();
function compare(name,options,geometry=mesh){
  for(const [key,args] of [[name,name==='surface'?[source,geometry,options]:[source,options]],
    ['operations.warp%2E'+name+'.run',[{source,options,mesh:geometry}]]]){
    const path='KIT.procedural.rasterWarp.'+key;
    let a;
    try{a=lookup(path)(...args);}catch(e){assert.throws(()=>api[path](...args),{name:e.name,message:e.message});continue;}
    near(a,api[path](...args),key,0);seen.add(key);
  }
}
compare('project');
compare('project',{projection:{type:'ribbon',points:[[0,0,0],[2,0,1]]},space:'world',stage:'lit',strength:.4,wrap:true});
compare('project',{projection:{constructor:2}});
compare('project',{projection:{extra:[Infinity]}});
compare('project',{scale:0});
compare('surface');
compare('surface',{alphaThreshold:1,projection:{subdivisions:2}},{...mesh,pos:undefined,points:Float32Array.from(mesh.positions.flat())});
compare('surface',{alphaThreshold:0});
compare('surface',{}, {...mesh,uvs:[[1,2,3]]});
assert.equal(seen.size,4);
report();
