import {point,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';

export function simulation(I,{check,id,record,bounded,count}){
  const palette={baseline:'#f3be7f',proposal:'#a8f2d2',first:'#ffce85'};
  const names=['baseline','proposal'];
  const integer=(x,min,max)=>Number.isSafeInteger(x)&&bounded(x,min,max);
  function commands(forecast,{tick=forecast.endTick,branches=names,ghosts=7,radius=.14,markers=true,screenMarker,colors={}}={}){
    check(integer(tick,forecast.startTick,forecast.endTick)&&Array.isArray(branches)&&
      Array.from(branches).every(name=>names.includes(name))&&new Set(branches).size===branches.length&&
      integer(ghosts,0,24)&&bounded(radius,0,1000)&&radius>0&&typeof markers==='boolean'&&record(colors)&&
      (screenMarker===undefined||Array.isArray(screenMarker)&&screenMarker.length===2&&
        Array.from(screenMarker).every(n=>integer(n,1,8192))),'Invalid forecast drawing settings');
    const inks={...palette,...colors};
    check(Object.keys(inks).every(key=>Object.hasOwn(palette,key)&&/^#[0-9a-f]{6}$/i.test(inks[key])),
      'Forecast drawing colors need RGB hex swatches');
    const {start,last}=I.forecast_window(forecast.samples.map(row=>row.tick),tick,ghosts);
    const sample=forecast.samples[last],frames=forecast.samples.slice(start,last+1);
    const sources=branches.map(name=>({
      flows:sample[name].flows,
      tracks:start===last?[]:sample[name].tracks.map((_,i)=>frames.map(frame=>frame[name].tracks[i].at))
    }));
    const packed=sources.map(({flows,tracks},i)=>({
      arrows:flows.length,color:inks[branches[i]],
      tracks:tracks.map(track=>track.map(at=>({present:!!at,at:point(at||[0,0,0])})))
    }));
    const first=forecast.viewCompared?forecast.firstVisible:forecast.firstObserved;
    const marker={enabled:markers&&!!first,tick:first?.tick??0,located:!!first?.at,at:point(first?.at||[0,0,0]),
      pixel:!!(markers&&!first?.at&&first?.pixel&&first.tick<=tick&&screenMarker?.every((n,i)=>n===first.viewport[i])),
      x:first?.pixel?.[0]??0,y:first?.pixel?.[1]??0,color:inks.first};
    return I.commands(packed,marker,tick,radius).map(({kind,branch,row,index,points,rect,color,width})=>{
      if(kind==='rect')return {type:'rect',rect,color};
      if(kind==='arrow'){
        const flow=sources[branch].flows[row];
        return {type:'arrow',space:'world',from:flow.at,to:flow.to,width,headLength:4,headWidth:4,color};
      }
      if(kind==='trail'){
        const track=sources[branch].tracks[row];
        return {type:'path',space:'world',points:[track[index-1],track[index]],width,color};
      }
      if(kind==='diamond')return {type:'path',space:'world',closed:true,width,color,points:points.map(xyz)};
      return {type:'path',space:'world',points:points.map(xyz),color,width};
    });
  }
  function layer(forecast,options){return {draw:commands(forecast,options)}}
  function markers(entity,events,offset=0){
    check(id(entity)&&Array.isArray(events)&&events.length<=4096&&bounded(offset,-1e9,1e9),'Invalid animation marker feed');
    const rows=Array.from(events,row=>({animation:row?.type==='animation',time:row?.type==='animation'?+row.time:0}));
    return I.markers(rows,offset).map(({index,at})=>({op:'marker',entity,name:events[index].name,
      at:typeof events[index].time==='string'?events[index].time+offset:num(at)}));
  }
  function visible(value,kind,limit=24){
    const rows=I.visible(Array.from(value.active,row=>({matches:row.kind===kind,amount:row.kind===kind?+row.amount:0})));
    check(rows.length<=limit,'Too many simultaneous event '+kind+' effects. Narrow the plan or shorten the lifetimes.');
    return rows.map(i=>value.active[i]);
  }
  function population(roster,species){
    const keys=new Map();
    for(const key of species)if(!keys.has(key))keys.set(key,keys.size);
    const known=keys.size,slots=[];
    for(const page of roster.pages)for(const row of page.details){
      if(!keys.has(row.species))keys.set(row.species,keys.size);
      slots.push(keys.get(row.species));
    }
    const values=I.species_counts(keys.size,slots);
    const counts=Object.fromEntries(Array.from(keys,([key,i])=>[key,i<known?values[i]:NaN]));
    return {total:count(roster),counts};
  }
  return {commands,layer,markers,visible,population};
}
