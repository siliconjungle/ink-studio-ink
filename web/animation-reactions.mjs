import {numberValue} from './numeric-values.mjs';

function state(c){
  return {time:numberValue(c.time),hold:numberValue(c.hold),hit:c.hit,effort:c.effort,finished:c.finished};
}
export function reactionPlayers(I,load){
  const performance=load('KIT.acts.PERFORMANCE');
  function reaction(id){
    const rows=load('KIT.acts.REACTIONS');
    if(typeof id!=='string')return undefined;
    return rows[I.reaction(rows.map(row=>row.id),id)];
  }
  function emotes(){
    const player={
      active:null,queue:[],sequence:0,
      trigger(id,options){
        const o=options||{},spec=reaction(id);
        if(!spec)throw Error('unknown reaction: '+id);
        const q=player.queue;
        const request=I.request(+o.intensity,!!o.enqueue,!!player.active,q.length,player.sequence);
        const ev={id,motion:spec.motion,expression:o.expression||spec.expression,duration:spec.duration,
          intensity:request.intensity};
        if(request.queued){
          if(request.drop)q.shift();
          q.push(ev);
        }else{
          player.sequence=numberValue(request.sequence);
          player.active=Object.assign(ev,{age:0,sequence:player.sequence});
          if(request.clear)q.length=0;
        }
        return player;
      },
      clear(){player.active=null;player.queue.length=0;},
      update(dt){
        while(player.active){
          const ev=player.active,step=I.advance(ev.age,ev.duration,dt);
          if(!step.complete){
            ev.age=numberValue(step.age);
            break;
          }
          dt=numberValue(step.remainder);
          player.active=null;
          const next=player.queue.shift();
          if(next)player.trigger(next.id,{intensity:next.intensity,expression:next.expression,enqueue:true});
        }
        return player.active;
      }
    };
    return player;
  }
  function reactions(){
    const player={
      events:{},
      trigger(side,kind,now){
        const spec=load('KIT.acts.COMBAT')[kind];
        if(!spec)throw Error('unknown combat reaction '+kind);
        const current=player.events[side];
        if(current&&I.blocked(now,current.at,current.duration,current.priority,spec.priority))return null;
        return player.events[side]=Object.assign({kind,at:now,motion:reaction(spec.icon).motion},spec);
      },
      at(side,now){
        const event=player.events[side];
        if(!event)return null;
        const frame=I.combat(now,event.at,event.duration,event.kind);
        if(frame.complete){
          player.events[side]=null;
          return null;
        }
        const age=numberValue(frame.age);
        return {event,age,envelope:load('KIT.acts.envelope')(age,event.duration),wobble:numberValue(frame.wobble)};
      },
      clear(){player.events={};}
    };
    return player;
  }
  function accent(ev){
    const {id='',age=NaN,intensity=1}=ev||{};
    const v=I.accent(age,id,intensity,ev?performance.gestures.strength:1);
    return {headX:numberValue(v.headX),headTilt:numberValue(v.headTilt),bodyY:numberValue(v.bodyY),
      armLift:numberValue(v.armLift),armSpread:numberValue(v.armSpread)};
  }
  function clock(name,phase=0){
    const kind=name||'work',spec=load('KIT.acts.ACTION');
    const dur=spec.duration[kind],contact=spec.contact[kind];
    if(!dur)throw Error('unknown action '+kind);
    const c={
      kind,...state(I.clock(dur,phase,contact,spec.effort)),
      phase:()=>numberValue(I.phase(c.time,dur)),
      advance(dt){
        const action=load('KIT.acts.ACTION');
        const tick=I.tick(state(c),dt,dur,contact,action.effort,action.hitStop);
        Object.assign(c,state(tick.state));
        return tick.events;
      }
    };
    return c;
  }
  return {reaction,emotes,reactions,accent,clock};
}
