import {numberValue} from './numeric-values.mjs';

// The character owns a single public, mutable state object. Missing ability
// fields stay absent until the game enables them or Ink emits the event.
function body(s){
  return {x:s.x,y:s.y,z:s.z,vx:s.vx,vy:s.vy,vz:s.vz,face:s.face,ground:!!s.ground,gh:s.gh,
    wet:s.wet,climb:!!s.climb,climbT:s.climbT,ctop:s.ctop,grab:!!s.grab};
}
function combat(s){
  return {atk:s.atk,cast:s.cast,connected:!!s.connected,struck:!!s.struck,slammed:!!s.slammed,
    slam:+s.slam,slamY:+s.slamY,slamT:+s.slamT,slamE:+s.slamE,slamOK:!!s.slamOK,
    hitT:s.hitT,vuln:s.vuln,hp:s.hp,dead:s.dead,fat:s.fat,goo:s.goo};
}
function drive(s){
  return {dash:s.dash,dashAge:s.dashAge,dfx:s.dfx,dfz:s.dfz,land:s.land,landK:+s.landK,
    launch:s.launch,turnAge:s.turnAge,freeze:s.freeze,jbuf:s.jbuf,coy:s.coy,cut:!!s.cut,
    crouch:s.crouch,dir:s.dir,auto:s.auto,autoStep:s.autoStep};
}
function wall(s){
  return {wnx:+s.wnx,wnz:+s.wnz,wallT:+s.wallT,wallLock:+s.wallLock,
    lastWall:s.lastWall===null?-1000:+s.lastWall,wrunWall:s.wrunWall===null?-1000:+s.wrunWall,
    wrun:+s.wrun,wrunN:+s.wrunN,wdir:+s.wdir,sliding:+s.sliding};
}
function flight(s){
  return {leap:+s.leap,lsp:+s.lsp,lfx:+s.lfx,lfz:+s.lfz,leapE:!!s.leapE,wjE:!!s.wjE,
    djOK:!!s.djOK,djUsed:s.djUsed===undefined?-1:+!!s.djUsed,djE:!!s.djE,jE:!!s.jE};
}
function controls(q){
  return {move:+q.move,mz:q.mz||0,run:!!q.run,jump:!!q.jump,dash:!!q.dash,attack:!!q.attack,
    cast:!!q.cast,auto:!!q.auto,face:+q.face,hasFace:q.face!==undefined,keep:!!q.keep,
    held:!!q.jumpHeld,released:q.jumpHeld===false,full:q.jumpHeld===true,ice:!!q.ice,
    air:q.air||9,rush:q.rush||0};
}
function shot(p){
  return {active:!!p,x:+p?.x,z:+p?.z,y:+p?.y,vx:+p?.vx,vz:+p?.vz,life:+p?.life};
}
function restore(s,group){
  for(const key of Object.keys(group)){
    let value=numberValue(group[key]);
    if(key==='djOK'||key==='slamOK')continue;
    if(key==='djUsed'){
      if(value===-1)continue;
      value=!!value;
    }
    if((key==='lastWall'||key==='wrunWall')&&value===-1000)value=null;
    if(!Object.hasOwn(s,key)&&((value===false&&key!=='djUsed')||Number.isNaN(value)))continue;
    if(!Object.is(s[key],value))s[key]=value;
  }
}
function move(T,state,world,frame,dt){
  const {b,w,q,d}=frame;
  if(!world?.height){
    restore(state,T.free(b,dt,!!world,+world?.rad));
    return;
  }
  let sweep=T.start(b,w,dt,q.move,q.mz,d.dash,d.crouch);
  for(;;){
    restore(state,sweep.b);
    restore(state,sweep.w);
    const {op,p,y}=sweep.ask;
    if(op==='done')return;
    const x=numberValue(p.x),z=numberValue(p.z);
    let sample;
    if(op==='height')sample=world.height(x,z,numberValue(y));
    else if(op==='slick')sample=+(!!world.slick?.(x,z));
    else if(op==='water')sample=world.water?world.water(x,z):-99;
    else throw Error('Unknown character terrain query '+op);
    sweep=T.answer(sweep,+sample);
  }
}

// The host owns scene queries, particle allocation and the public shot
// object. Ink decides when each effect fires, including its order in a tick.
export function characterControl(I,T,state,spec,height,{puff,spark,place}){
  const speed={walk:2.6,run:5.6,jump:8.5,dash:15,...spec.speed};
  const settings=I.settings(speed.walk,speed.run,speed.jump,speed.dash,spec.atk||'slash',
    spec.lunge||4,spec.wind||0,spec.windAdd||0,height,!!spec.cast,spec.castWind||.14,
    spec.boltSpeed||10,!!spec.goo);
  const st=state;
  function effects(events){
    for(const event of events){
      if(event.spark)spark(event.n,event.x,event.y,event.z);
      else puff(event.n,event.x,event.spread,event.up);
    }
  }
  function apply(frame){
    restore(st,frame.b);restore(st,frame.a);restore(st,frame.d);
  }
  function step(dt,input){
    const config={...settings,lunge:spec.lunge||4,cast:!!spec.cast,goo:!!spec.goo};
    const frame=I.step(body(st),combat(st),drive(st),wall(st),flight(st),shot(st.bolt),controls(input),config,dt);
    apply(frame);
    if(frame.frozen)return false;
    if(st.dead>=0)return true;
    restore(st,frame.w);
    restore(st,frame.g);
    const p=frame.bolt;
    if(frame.newBolt)st.bolt={x:p.x,z:p.z,y:p.y,vx:p.vx,vz:p.vz,life:p.life};
    if(st.bolt){
      st.bolt.x=numberValue(p.x);st.bolt.z=numberValue(p.z);st.bolt.life=numberValue(p.life);
      if(!p.active)st.bolt=null;
    }
    effects(frame.events);
    move(T,st,spec.world,frame,dt);
    restore(st,I.clocks(st.vuln,st.land,st.launch,st.turnAge,dt));
    return true;
  }
  function hurt(kx,kz){
    const frame=I.hurt(body(st),combat(st),drive(st),kx,kz,!!spec.goo,!!spec.gulp,!!spec.mortal);
    apply(frame);
    effects(frame.events);
  }
  function respawn(x){
    st.x=x;
    if(spec.world?.height)st.gh=I.elevation(spec.world.height(x,st.z,7));
    const frame=I.respawn(body(st),combat(st),drive(st),spec.hp||3);
    apply(frame);
    st.born=0;
    place();
    effects(frame.events);
  }
  return {settings,step,hurt,respawn,striking:()=>I.striking(combat(st),settings.wind,settings.strike)};
}
