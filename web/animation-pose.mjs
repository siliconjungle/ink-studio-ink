import {timeOf,valueOf} from './animation-timing.mjs';
import {numberValue} from './numeric-values.mjs';

const components={x:0,y:1,z:2},zero=[0,0,0];
const union=(a,b)=>new Set([...Object.keys(a),...Object.keys(b)]);
const norm=k=>Array.isArray(k)?{t:k[0],v:k[1],ease:k[2],bezier:k[3]}:k;
const array=x=>Array.isArray(x)?x:[x];
const decode=(values,like)=>Array.isArray(like)?values.map(numberValue):numberValue(values[0]);

export function poses(I,T,A,load){
  const rest=(name,sample)=>{
    const value=A.multiplies(name)?1:0;
    return Array.isArray(sample)?sample.map(()=>value):value;
  };
  const owner=(pose,part)=>pose[part]||(pose[part]={});
  const put=(pose,part,ch,value)=>{owner(pose,part)[ch]=value;return pose;};
  const get=(pose,part,ch,fallback)=>pose[part]&&pose[part][ch]!==undefined?pose[part][ch]:fallback;
  const add=(pose,more,w=1)=>{
    for(const part in more){
      const dst=owner(pose,part),src=more[part];
      for(const ch in src){
        const value=src[ch],old=dst[ch]===undefined?rest(ch,value):dst[ch];
        dst[ch]=decode(I.add(array(old),array(value),A.multiplies(ch),w),value);
      }
    }
    return pose;
  };
  const blend=(a,b,w,out)=>{
    const result=out||{};
    for(const part of union(a,b)){
      const src=a[part]||{},dst=b[part]||{},next=result[part]={};
      for(const ch of union(src,dst)){
        const x=src[ch]===undefined?rest(ch,dst[ch]):src[ch];
        const y=dst[ch]===undefined?rest(ch,x):dst[ch];
        next[ch]=Array.isArray(x)||typeof x==='number'?decode(T.lerp(array(x),array(y),w),x):w<.5?x:y;
      }
    }
    return result;
  };
  const influence=(item,time,duration)=>{
    const {start=0,end=duration}=item;
    if(item.enabled===false||time<(start||0)||time>end)return 0;
    return numberValue(I.influence(start||0,end,duration,item.blend||0,time,A.param(item.weight,time,1)));
  };
  const driver=(d,pose)=>{
    if(!d)return 1;
    const path=String(d.ch||d.channel).split('.');
    let value=pose[d.part||d.joint];
    for(const field of path)value=value?.[Array.isArray(value)&&components[field]!==undefined?components[field]:field];
    if(value===undefined)value=rest(path[0]);
    return Number.isFinite(value)?numberValue(I.driver(value,!!d.absolute,d.from,d.to,d.ease==='linear'||d.easing==='linear')):0;
  };
  const layers=(pose,items,time,duration,phase)=>{
    if(!items?.length)return pose;
    const pass=I.pass(items.map(l=>({enabled:l.enabled!==false,solo:!!l.solo,driver:!!l.driver,
      corrective:!!l.driver||l.phase==='corrective'})),phase||'');
    const initial=pass.capture?JSON.parse(JSON.stringify(pose)):pose;
    for(const index of pass.order){
      const l=items[index],w=influence(l,time,duration)*driver(l.driver,initial);
      if(!w)continue;
      if(l.mode==='override'){
        load('KIT.anim.motionLayers.mix')(pose,l,time,w,duration);
        continue;
      }
      let values=l.values;
      if(l.source){
        const t=I.layer_time(time,l.start||0,l.speed===undefined?1:l.speed,l.offset||0,l.source.dur,l.loop!==false);
        const all=l.source.sample(t,{},{plain:true});
        values={};
        for(const part of l.parts||Object.keys(all))if(all[part])values[part]=all[part];
      }
      add(pose,values,w);
    }
    return pose;
  };
  const copy=(pose,c,w=1)=>{
    if(!w)return pose;
    const ch=c.ch||'rot',multiply=A.multiplies(ch),base=Array(3).fill(multiply?1:0);
    const old=pose[c.part]?.[ch]||base,src=c.from?pose[c.from]?.[ch]||base:null;
    const rows=base.map((_,i)=>({
      use:!!src&&(!c.axes||!!c.axes[i]),value:src?src[i]:0,
      multiplier:c.multiplier?c.multiplier[i]:1,offset:c.offset?c.offset[i]:0,
      lo:c.min?.[i]??-Infinity,hi:c.max?.[i]??Infinity
    }));
    return put(pose,c.part,ch,I.copy(old,rows,!!c.ownerOffset,multiply,w).map(numberValue));
  };
  const joystick=def=>({def,pose(handle,out){
    out=out||{};
    for(let i=0;i<2;i++){
      const source=i?def.y:def.x;
      if(!source)continue;
      const t=I.control(handle[i],!!(i?def.invertY:def.invertX),source.dur);
      add(out,source.sample(t,{},{plain:true}));
    }
    return out;
  }});
  const solo=(group,keys,time)=>{
    const count=keys?.length&&I.solo(keys.map(timeOf),time);
    return count?valueOf(keys[count-1]):group.active===undefined?group.parts[0]:group.active;
  };
  const soloPose=(group,keys,time,pose)=>{
    const active=solo(group,keys,time);
    const values=typeof active==='string'&&group.parts.every(p=>typeof p==='string')
      ?I.visibility(group.parts,active):group.parts.map(p=>Number(p===active));
    for(let i=0;i<group.parts.length;i++)put(pose,group.parts[i],'show',values[i]);
    return pose;
  };
  return {put,get,add,blend,influence,driver,layers,copy,joystick,solo,soloPose};
}

function tracks(input,A){
  const tracks=[];
  if(Array.isArray(input)){
    for(const row of input)tracks.push({part:row.part||row.node,ch:row.ch||row.channel,
      keys:row.keys&&row.keys.map(norm),program:row.program});
  }else for(const key in input||{}){
    const pos=key.indexOf('.');
    tracks.push({part:key.slice(0,pos),ch:key.slice(pos+1),keys:input[key].map(norm)});
  }
  for(const row of tracks)if(row.program)row.run={
    variables:(row.program.variables||[]).map(([key,expr])=>[key,A.expr(expr)]),
    values:row.program.values.map(A.expr)
  };
  return tracks;
}

// Editable key records, callbacks and track names retain their Studio
// identities. All sampling clocks are derived from time, never past poses.
export function clips(I,T,A,load){
  return def=>{
    const dur=def.dur||def.duration||1,tools=def.tools||{},fps=def.fps||30;
    const tr=tracks(def.tracks,A);
    const c={id:def.id,name:def.name||def.id,dur,duration:dur,loop:!!def.loop,fps,tracks:tr,
      cues:def.cues||[],tools,parents:def.parents||{},events:(def.cues||[]).filter(q=>Array.isArray(q)||!q.type)};
    if(def.events!==undefined){
      c.animationEvents=load('KIT.anim.animationEvents.prepare')(def.events,dur);
      c.events.push(...c.animationEvents);
    }
    c.eventsBetween=(from,to,o)=>load('KIT.anim.animationEvents.between')(c,from,to,o);
    const plain=(t,out)=>{
      for(const row of tr){
        let value;
        if(row.run){
          const context={time:t,duration:dur,parameters:row.program.parameters||{}};
          for(const [key,read] of row.run.variables)context[key]=read(context);
          const values=row.run.values.map(read=>read(context));
          value=values.length===1?values[0]:values;
        }else value=A.keys(row.keys,t);
        if(value!==undefined)A.put(out,row.part,row.ch,Array.isArray(value)?value.slice():value);
      }
      return out;
    };
    const wrap=time=>T.wrap(time,dur,c.loop);
    c.time=time=>wrap(A.animTime(c,time));
    c.sample=(time,pose,o)=>{
      const t=o?.sourceTime?T.wrap(time,dur,false):o?.plain?wrap(time):c.time(time);
      const out=plain(t,pose||{});
      if(o?.plain)return out;
      A.layers(out,tools.layers,t,dur,'base');
      for(const f of tools.follow||[]){
        const w=A.influence(f,t,dur),source=f.source||c.parents[f.part];
        if(!w||!source)continue;
        const preset=f.preset?load('KIT.anim.FOLLOW')[f.preset]:null;
        const {lagFrames=preset?.lagFrames??3,strength=preset?.strength??.65,limit=45}=f;
        const now=plain(t,{})[source]?.rot||zero,old=plain(wrap(t-lagFrames/fps),{})[source]?.rot||zero;
        const rot=I.follow(out[f.part]?.rot||zero,now,old,limit,w,strength);
        A.put(out,f.part,'rot',rot);
      }
      return A.layers(out,tools.layers,t,dur,'corrective');
    };
    c.passed=(start,end)=>I.event_indices(c.events.map(timeOf),start,end,c.loop).map(i=>{
      const row=c.events[i];
      return Array.isArray(row)?row[1]:row.id;
    });
    c.ghosts=(time,o)=>o?.mode==='spacing'||!tr.some(row=>row.keys)
      ?I.ghost_spacing(time,dur,o?.spacing||.15)
      :I.ghost_keys(tr.flatMap(row=>(row.keys||[]).map(timeOf)),time);
    return c;
  };
}
