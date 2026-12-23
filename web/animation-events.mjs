import {numberValue} from './numeric-values.mjs';

const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
const validFields=new Set(['id','name','time','data']);
const positive=x=>Number.isFinite(x)&&x>0;
const allowed=(value,keys)=>Object.keys(value).every(key=>keys.includes(key));
const settingFields=['duration','amount','color','frequency','rotation','damping','x','y','easing','seed'];

export function animationEvents(I,load){
  const name=x=>typeof x==='string'&&I.valid_name(x.length,!!x.trim(),x in Object.prototype);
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
  function responses(value={}){
    if(!record(value))throw TypeError('Animation event bindings must be a record of named response lists');
    const contacts=new Set(),data=load('KIT.procedural.data');
    const routes=new Map(Object.entries(value).map(([event,items])=>{
      if(!name(event)||!Array.isArray(items)||!I.response_size(items.length))
        throw TypeError('Invalid animation event binding: '+event);
      const invalid=()=>{throw TypeError('Invalid animation event response: '+event);};
      const list=data.clone(items).map(item=>{
        if(!record(item))return invalid();
        const {type,cue,gain=1,contact,action,effect,settings={}}=item;
        if(type==='sound'&&name(cue)&&typeof gain==='number'&&I.gain(gain)&&
           allowed(item,['type','cue','gain','contact'])&&(contact===undefined||name(contact))){
          if(contact!==undefined)contacts.add(contact);
          return {type,cue,gain,...(contact!==undefined&&{contact})};
        }
        if(type==='contact'&&name(contact)&&['plant','release'].includes(action)&&allowed(item,['type','contact','action'])){
          contacts.add(contact);
          return {type,contact,action};
        }
        if(type==='effect'&&Object.hasOwn(load('KIT.anim.CUES'),effect)&&I.accepts_effect(effect)&&
           record(settings)&&allowed(item,['type','effect','settings'])&&allowed(settings,settingFields)&&
           (settings.duration===undefined||positive(settings.duration))&&
           Object.entries(settings).every(([key,v])=>key==='color'?
             Array.isArray(v)&&v.length===3&&v.every(x=>typeof x==='number'&&I.channel(x)):
             key==='easing'?name(v):Number.isFinite(v)))return {type,effect,settings};
        return invalid();
      });
      return [event,data.freeze(list)];
    }));
    return {routes,contacts};
  }
  function bind(machine,required,{world,puppet,contacts={},sockets,onEvent,onSound,presentation}={}){
    if(!world?.anim||puppet?.anim!==world.anim||typeof puppet?.setPoseSampler!=='function'||!record(contacts)||
       [onEvent,onSound].some(callback=>callback!==undefined&&typeof callback!=='function'))
      throw TypeError('Bind the animation machine with its world and puppet');
    for(const id of required)if(!Object.hasOwn(contacts,id))throw Error('Missing animation event contact: '+id);
    const holds=load('KIT.anim.contacts.create')({puppet,sample:()=>({}),duration:1,sockets,
      contacts:Object.entries(contacts).map(([id,row])=>({...row,id,start:0,end:1,fadeIn:0,fadeOut:0}))});
    let cursor=0,current;
    world.anim.stateful=true;
    puppet.setPoseSampler((time,dt,actor)=>{
      const step=I.cursor(cursor,time);
      if(!step.valid)throw RangeError('Reset the animation machine before playing backward');
      const frame=machine.advance(numberValue(step.dt));
      cursor=numberValue(step.next);
      machine.pose(actor.pose);
      const constraints=holds.apply(0,{active:new Set(frame.contacts)});
      load('KIT.anim.show')(world.anim,frame.presentation,world.pal,presentation);
      current={...frame,constraints:constraints.contacts};
      for(const event of frame.events){
        onEvent?.(event);
        if(event.type==='sound')onSound?.(event);
      }
    });
    return Object.freeze({frame:()=>current,reset(){
      cursor=0;
      current=undefined;
      return machine.reset();
    }});
  }
  return {due,prepare,track,between,nameOK:name,responses,bind};
}
