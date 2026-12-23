import {numberValue} from './numeric-values.mjs';

const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
const name=x=>typeof x==='string'&&x.length<=128&&!!x.trim()&&!(x in Object.prototype);
const validFields=new Set(['id','name','time','data']);
const positive=x=>Number.isFinite(x)&&x>0;

export function animationEvents(I,load){
  const due=(time,now)=>I.due(time,now);
  const prepare=(input,duration)=>{
    if(!Array.isArray(input)||input.length>I.budget()||!positive(duration))
      throw TypeError('Named events need a bounded list and positive clip duration');
    // Keep the Studio-owned JSON containers on the host. Consumers use
    // data.isImmutable and event payload identity when resolving contacts.
    const data=load('KIT.procedural.data'),seen=new Set();
    const rows=Array.from(input,(event,index)=>{
      if(!record(event)||!name(event.name)||!Number.isFinite(event.time)||!I.legal(event.time,duration)||
         Object.keys(event).some(k=>!validFields.has(k)))
        throw TypeError('Named animation events need a name and source time within their clip');
      const id=event.id??('event:'+index);
      if(!name(id)||seen.has(id))throw Error('Duplicate or invalid named animation event ID: '+id);
      seen.add(id);
      const row={id,name:event.name,time:event.time};
      if(event.data!==undefined)row.data=data.clone(event.data);
      return row;
    });
    return data.freeze(I.order(rows.map(r=>r.time)).map(index=>rows[index]));
  };
  function lane(clip,{playback='clip',speed=1}={}){
    if(!['clip','once','loop'].includes(playback)||!Number.isFinite(speed)||!positive(clip.dur))
      throw TypeError('Animation event playback needs a finite speed and positive clip duration');
    const events=[];
    (clip.cues??[]).forEach((cue,index)=>{
      if(!cue||cue.type!==undefined||cue.enabled===false)return;
      const [t,label]=Array.isArray(cue)?cue:[cue.time,cue.name??cue.id];
      if(name(label)&&Number.isFinite(t)&&I.legal(t,clip.dur))
        events.push({id:'cue:'+index,name:label,time:t});
    });
    events.push(...(clip.animationEvents??[]));
    const loop=playback==='loop'||playback==='clip'&&clip.loop;
    const compiled=I.track(events.map(event=>event.time),clip.dur,speed,!!loop);
    const plan={...compiled,span:numberValue(compiled.span)};
    if(plan.rate&&!positive(plan.span))throw RangeError('Animation event playback exceeds timing precision');
    return {events,plan,loop:plan.rate>0&&loop};
  }
  function track(clip,options){
    const {events,plan,loop}=lane(clip,options);
    const rows=plan.rows.map(row=>({event:events[row.index],at:numberValue(row.at)}));
    const {span,rate,reverse}=plan;
    return {rows,span,loop,
      time(index,cycle){
        if(!Number.isSafeInteger(cycle))throw RangeError('Animation event cycle exceeds timing precision');
        return rows[index]?numberValue(I.event_time(rows[index].at,span,cycle)):Infinity;
      },
      sample(age){return numberValue(I.sample(age,clip.dur,span,rate,reverse,!!loop));}
    };
  }
  function between(clip,from,to,options){
    if(!Number.isFinite(from)||!Number.isFinite(to)||to<from)
      throw RangeError('Animation event range must be finite and ordered');
    const {events,plan}=lane(clip,options),window=I.between(plan,from,to);
    if(window.cycles)throw RangeError('Animation event range exceeds its cycle budget');
    if(window.overflow)throw RangeError('Too many animation events in one range');
    return window.events.map(({index,time,cycle})=>{
      const row=events[index];
      return {...row,time:numberValue(time),sourceTime:row.time,cycle};
    });
  }
  return {due,prepare,track,between};
}
