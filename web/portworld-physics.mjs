import {numberValue as num} from './numeric-values.mjs';
import {worldData} from './portworld-data.mjs';
import {diagnostics} from './portworld-diagnostics.mjs';
import {waterBlocks} from './portworld-water.mjs';
import {logistics} from './portworld-logistics.mjs';
import {boundaries} from './portworld-boundaries.mjs';
import {atmosphere} from './portworld-atmosphere.mjs';
import {propagation} from './portworld-sound.mjs';

const numbers=values=>values.map(num);

export function installPhysics({ink,provide,original,load}){
  const I=ink('portworld_physics');
  const check=(ok,message)=>{if(!ok)throw Error(message)};
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const fields=(x,names)=>record(x)&&I.allowed(Object.keys(x),names);
  const id=x=>typeof x==='string'&&I.identifier(x);
  const nonnegative=x=>typeof x==='number'&&I.nonnegative(x);
  const data=worldData(I,{check,finite:Number.isFinite});
  const helpers={check,id,record,fields,nonnegative,original,load,...data};
  for(const [key,fn] of Object.entries(boundaries(I,helpers)))provide('KIT.world.boundaryConditions.'+key,fn,{partial:true});
  for(const [key,fn] of Object.entries(propagation(I,helpers)))provide('KIT.world.audioPropagation.'+key,fn,{partial:key==='session'});
  provide('KIT.world.aggregateWater',waterBlocks(I,helpers),{partial:true});
  provide('KIT.world.aggregateLogistics',logistics(I,helpers),{partial:true});
  const detail=atmosphere(I,helpers);
  provide('KIT.world.atmosphere.options',detail.options);
  provide('KIT.world.atmosphere.upRes',detail.upRes,{partial:true});
  for(const [key,fn] of Object.entries(diagnostics(I,helpers)))provide('KIT.world.diagnostics.'+key,fn,{partial:true});
  function airflow(size,openings,settings){
    const vents=openings.map(({from:a,to:b,conductance:g},i)=>({a,b,g,open:+settings[i].open,drive:settings[i].drive}));
    const {pressure,flow}=I.airflow(size,vents);
    return {pressure:numbers(pressure),flow:numbers(flow)};
  }
  function transport(rooms,exterior,openings,settings,flow,tracers,stock,emissions,dt){
    const vents=openings.map(({from:a,to:b,mixing:g},i)=>({a,b,g,open:+settings[i].open,drive:flow[i]}));
    const rows=tracers.map(({decay},j)=>({decay,stock:Array.from(stock[j]),emissions:Array.from(emissions[j]),
      storage:ArrayBuffer.isView(stock[j])&&!(stock[j] instanceof Float64Array)?
        stock[j] instanceof Uint8Array?'Uint8Array':stock[j].constructor.name:'double'}));
    return I.transport(rooms.map(r=>r.volume),exterior.map(row=>Array.from(row)),vents,rows,dt)
      .map(({stock,emitted,imported,exported,removed})=>({stock:numbers(stock),emitted:num(emitted),
        imported:num(imported),exported:num(exported),removed:num(removed)}));
  }
  function relays(systems,query){
    const links=systems.flatMap(system=>system.spatialCouplings(query));
    const targets=new Map(links.map(link=>[link.to,link]));
    const names=[...targets.keys()],indices=new Map(names.map((name,i)=>[name,i]));
    const {error,index}=I.relay_check(Array.from(targets.values(),link=>({
      source:indices.get(link.from)??names.length,count:+link.stencil.count
    })));
    if(error)throw Error([null,'Cyclic spatial coupling at ','Spatial coupling chain exceeds 12 channels at ',
      'Spatial coupling sample budget exceeded at '][error]+names[index]);
    return links.map(link=>({...link,area(area){
      const {bounds,stencil}=link;
      if(!area)return bounds??null;
      const axes=bounds?'xyz':area.axes;
      const rows=Array.from(axes,(axis,i)=>{
        const j=area.axes.indexOf(axis);
        return {present:j>=0,padded:stencil.axes.includes(axis),low:j>=0?+area.min[j]:0,high:j>=0?+area.max[j]:0,
          min:bounds?+bounds.min[i]:0,max:bounds?+bounds.max[i]:0};
      });
      const result=I.affected(rows,+stencil.radius,!!bounds);
      if(result.valid)return {axes,min:numbers(result.min),max:numbers(result.max)};
    }}));
  }
  provide('KIT.world.fieldCoupling.relays',relays);
  provide('KIT.world.airTransport.airflow',airflow);
  provide('KIT.world.airTransport.transport',transport);
}
