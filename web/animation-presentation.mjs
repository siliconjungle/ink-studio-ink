import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const choose=(x,y)=>x===undefined?y:x;
function timeline(clip){
  const items=[],points=[];
  for(const c of clip?.cues||[]){
    if(c.enabled===false||c.type!=='freeze'&&c.type!=='slow')continue;
    const end=c.time+c.duration;
    points.push(c.time,end);
    items.push({start:c.time,end,rate:c.type==='freeze'?0:c.amount});
  }
  return {items,points:points.sort((a,b)=>a-b)};
}
function describe(c){
  return {kind:c.type,time:c.time,duration:c.duration,amount:c.amount,hold:!!c.hold,easing:c.easing||'',
    lightning:c.profile==='lightning',seed:c.seed||1,frequency:choose(c.frequency,28),damping:choose(c.damping,4),
    x:choose(c.x,1),y:c.type==='pan'?c.y||0:choose(c.y,1),rotation:choose(c.rotation,1.5)};
}

export function presentation(I,load){
  const cue=(id,type,time,more)=>{
    const base=load('KIT.anim.CUES')[type];
    if(!base)throw Error('unknown presentation cue '+type);
    return Object.assign({id,type,time:time||0,duration:base.duration,amount:base.amount,
      color:type==='impact'?[17,20,37]:[255,227,173],frequency:28,rotation:1.5,damping:4,x:1,y:1,
      easing:'out-cubic',seed:1,hold:false},more||{});
  };
  const preset=(name,time=.5)=>I.preset(name).map(({kind,duration,amount},index)=>cue(name+'-'+index,kind,time,
    {duration,amount,profile:name==='contact-impact'?'contact':name==='lightning'?'lightning':undefined}));
  const animTime=(clip,time)=>numberValue(I.elapsed(timeline(clip),time));
  const wallTime=(clip,target)=>numberValue(I.wall(timeline(clip),target,clip?.dur||clip?.duration||target));
  const present=(clip,time)=>{
    const list=(clip?.cues||[]).filter(c=>c.type&&c.enabled!==false);
    const {camera,overlays}=I.present(list.map(describe),time);
    return {time,animTime:animTime(clip,time),x:numberValue(camera.x),y:numberValue(camera.y),
      rotation:numberValue(camera.rotation),scale:numberValue(camera.scale),
      overlays:overlays.map(o=>({color:list[o.index].color,opacity:numberValue(o.opacity),blend:o.blend})),
      letterbox:numberValue(camera.letterbox),sprite:numberValue(camera.sprite)};
  };
  const show=(anim,s,palette,o)=>{
    anim.kick=s.x||s.y?xyz(I.kick(point(o?.right||[1,0,0]),s.x,s.y,choose(o?.unit,.02))):null;
    anim.zoom=s.scale!==1?s.scale:null;
    anim.bars=s.letterbox>0?s.letterbox:null;
    if(!s.overlays.length||!palette){anim.grade=null;return anim;}
    const n=3*palette.length,hold=o?.hold||[0];
    if(anim._grade?.length!==n)anim._grade=new Float32Array(n);
    const colors=Array.from(palette,value=>value>>>0),held=colors.map((_,i)=>hold.includes(i));
    const layers=s.overlays.map(o=>({color:point(o.color),opacity:o.opacity,blend:o.blend||''}));
    anim._grade.set(I.palette(colors,held,layers));
    anim.grade=anim._grade;
    return anim;
  };
  const camera=def=>{
    const config=Object.assign({rate:50,decay:12,channels:[
      {frequency:12.9898,phase:0},{frequency:78.233,phase:1},{frequency:0,phase:0}
    ]},def||{});
    const cam={clock:0,amplitude:0,offset:[0,0,0]};
    const decay=dt=>{cam.amplitude=numberValue(I.decay(cam.amplitude,dt,config.decay));};
    const update=time=>{
      cam.clock=time;
      if(Number.isFinite(time))cam.effects.seek(Math.max(0,time));
      cam.offset=I.offset(config.channels,time,config.rate,cam.amplitude).map(numberValue);
      return cam.offset;
    };
    cam.impulse=(amount,mode)=>{
      if(amount&&typeof amount==='object')cam.emit(amount);
      else cam.amplitude=numberValue(I.impulse(cam.amplitude,amount,mode||''));
      return cam;
    };
    cam.advance=dt=>{decay(dt);return update(cam.clock+dt);};
    cam.seek=(entries,time)=>{
      cam.amplitude=0;
      let t=0;
      for(const [at,amount,mode] of entries.slice().sort((a,b)=>a[0]-b[0])){
        if(at>time)break;
        decay(at-t);
        cam.impulse(amount,mode);
        t=at;
      }
      decay(Math.max(0,time-t));
      return update(time);
    };
    Object.defineProperty(cam,'time',{get:()=>cam.clock});
    cam.effects=load('KIT.cameraImpulses.create')(def?.effects??{});
    cam.emit=event=>cam.effects.emit({...event,time:event.time??cam.clock});
    cam.sample=(time=cam.clock,context)=>cam.effects.sample(time,context);
    cam.bind=world=>cam.effects.bind(world);
    return cam;
  };
  return {cue,preset,animTime,wallTime,present,show,camera};
}
