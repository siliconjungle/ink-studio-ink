import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_filter} from '../build/portpixel/filter.mjs';
import {functions as portpixel_emission} from '../build/portpixel/emission.mjs';
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installFilters} from '../web/portpixel-filter.mjs';
import {installEmission} from '../web/portpixel-emission.mjs';
const {near,report}=suite('emission bands');
const R=raster(RI,RO),api={};
const lookup=p=>p.split('.').reduce((o,k)=>o[decodeURIComponent(k)],original);
const studio={ink:k=>({portpixel_filter,portpixel_emission})[k],original:lookup,
  provide:(p,f)=>api[p]=f,load:p=>api[p]??R[p.split('.').pop()]};
installFilters(studio);installEmission(studio);
const create='KIT.emissionBands.create',graph='KIT.procedural.pixelEffects.operations.fx%2EemissionBands.run';
const width=21,height=13,time=.25;
const plane=f=>({width,height,channels:1,data:Float64Array.from({length:width*height},(_,i)=>f(i))});
const field=plane(i=>i*.2-10),mask=plane(i=>i%256);
function run(fn,options){
  const plan=fn(options),out=[plan.period,plan.frame({width,height,time})];
  for(const part of ['combined','halo','value','crest']){
    const {source,...layer}=plan.layer({part});
    out.push(layer,source({w:width,h:height,time}));
  }
  return out;
}
for(const config of [{},{jagged:false,speed:-4,start:0,origin:[5,2],halo:false},
  {palette:'ember',start:0,gap:0,body:1,crest:2,jagged:{seed:-2,spokes:9},scale:[.4,1.2]},
  {field,mask,speed:0},{mask,start:0,phase:3.5,halo:{strength:1.3,radius:2}},
  {field:(x,y)=>x+y,mask:x=>x/width,end:15}]){
  near(run(lookup(create),config),run(api[create],config),'plan',0);
  const {field:source,mask:gate,...options}=config;
  const args=[{source,mask:gate,options:{width,height,...options}},{time}];
  near(lookup(graph)(...args),api[graph](...args),'graph',0);
}
for(const options of [{field,mask:plane(()=>256)},{jagged:{spokes:1}},{speed:Infinity},
  {field:()=>NaN},{field:plane(()=>1e22)},{palette:[]},{halo:true},{scale:[0,1]}]){
  let err;try{run(lookup(create),options);}catch(e){err=e;}
  assert.ok(err);assert.throws(()=>run(api[create],options),{name:err.name,message:err.message});
}
report();
