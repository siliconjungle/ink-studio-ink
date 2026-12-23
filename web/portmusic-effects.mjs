import {numberValue as num} from './numeric-values.mjs';

// Snapshot cells retain Studio's typed-array formats. The transition kernels
// return new scalar state, while the rings stay in native sample storage.
function checkpoint(process,state,...rings){
  return Object.assign(process,{
    snapshot:()=>[{...state},...rings.map(ring=>ring.slice())],
    restore(values){
      Object.assign(state,values[0]);
      rings.forEach((ring,i)=>ring.set(values[i+1]));
    }
  });
}
export function installEffects(I,provide){
  function makeSessionRoom(room,rate){
    const config=I.room(room.size,room.decay,room.gain,room.damping,rate);
    const ring=new Float32Array(config.size*2),out=[0,0];
    const state={index:0,history:0,left:0,right:0};
    return checkpoint((inputL,inputR,cut)=>{
      const reads=I.reads(config,state,!!cut);
      const inputs=reads.map(({a,b,gain})=>({left:ring[a],right:ring[b],gain}));
      const next=I.room_step(config,state,!!cut,inputs);
      ring[2*state.index]=inputL;
      ring[2*state.index+1]=inputR;
      Object.assign(state,next);
      out[0]=state.left=num(next.left);
      out[1]=state.right=num(next.right);
      return out;
    },state,ring);
  }
  function tapeEcho(spec,rate){
    if(!spec)return null;
    const e=I.echo(rate,spec.delay,spec.damping,spec.wow,spec.flutter);
    const left=new Float32Array(e.frames),right=new Float32Array(e.frames),out=[0,0];
    const state={write:0,l:0,r:0};
    const read=(buffer,{a,b,t},signal)=>({a:+buffer[num(a)],b:+buffer[num(b)],t,signal});
    return checkpoint((frame,inputL,inputR,send)=>{
      const pos=I.locations(e,state.write,frame,spec.width);
      const update=I.echo_step(e,state,read(left,pos.l,inputL),read(right,pos.r,inputR),send,spec.width,spec.feedback);
      left[state.write]=num(update.left);
      right[state.write]=num(update.right);
      state.write=num(update.state.write);
      out[0]=state.l=num(update.state.l);
      out[1]=state.r=num(update.state.r);
      return out;
    },state,left,right);
  }
  // Request another window only when playback crossed its end. The source
  // rows stay live, including edits made after the reader was constructed.
  function windowAt(rows,slot,time,mixer=false){
    while(slot<rows.length){
      const row=rows[slot];
      const c=I.cursor(mixer?row.time:row.startTime,row.endTime,slot,time,mixer);
      if(c.slot===slot)return c;
      slot=c.slot;
    }
    return {slot,active:false,warm:false};
  }
  function cursor(rows){
    if(!rows.length)return null;
    let index=0;
    return time=>{
      const c=windowAt(rows,index,time);
      index=c.slot;
      return c.active?rows[index]:null;
    };
  }
  function equalizer(rows,rate){
    if(!rows.length)return null;
    let index=0,filter;
    const pair=[0,0],create=()=>[new Float64Array(2),new Float64Array(2)];
    return {
      snapshot:()=>({index,filter:filter?.map(a=>a.slice())}),
      restore(state){
        index=state.index;
        filter=state.filter&&create();
        filter?.forEach((a,i)=>a.set(state.filter[i]));
      },
      reset(){filter=null;},
      tick(left,right,frame,time){
        const c=windowAt(rows,index,time);
        if(index!==c.slot)filter=null;
        index=c.slot;
        const row=rows[index];
        if(!c.warm||row.gainDb===0)return null;
        filter??=create();
        const coeff=I.tune(rate,row.hz,row.q??1,row.gainDb);
        const wet=row.fadeSeconds?I.fade(time,row.fadeFrom??row.startTime,row.fadeTo??row.endTime,row.fadeSeconds):1;
        for(let i=0;i<2;i++){
          const next=I.band(i?right:left,filter[0][i],filter[1][i],coeff,wet,c.active&&!!row.fadeSeconds);
          filter[0][i]=num(next.one);
          filter[1][i]=num(next.two);
          pair[i]=num(next.out);
        }
        return c.active?pair:null;
      }
    };
  }
  const knots=points=>points.map(([t,value])=>({t,value}));
  function perform(placements,beat,base,color){
    const {slot,phase}=I.gesture(placements.map(({start,end})=>({start,end})),beat);
    const entry=placements[slot-1];
    if(!entry?.amount)return {play:base,accent:1,legato:false};
    const play={...base},{curves,amount}=entry;
    for(const name of ['gate','glide','vibrato','brightness','delay']){
      if(!curves[name])continue;
      const fallback=name==='gate'?1:name==='brightness'?color:0;
      play[name]=num(I.perform(knots(curves[name]),phase,amount,+(play[name]??fallback),name==='delay'));
    }
    const step=points=>points[I.step(points.map(p=>p[0]),phase)][1];
    if(curves.articulation&&amount>=.5)play.articulation=step(curves.articulation);
    const legato=!!(curves.legato&&amount>=.5&&step(curves.legato));
    return {play,legato,gesture:entry.gesture,accent:curves.accent?num(I.perform(knots(curves.accent),phase,amount,1,false)):1};
  }
  function automate(placements,defaults,rate){
    if(!placements.some(entry=>entry.amount&&Object.keys(entry.mixers).length))return null;
    const smooth=I.smoothing(rate),names=['gain','pan','cutoff','echo'],state={...defaults};
    // The source checkpoint covers the mixer values, leaving transport at
    // its current position when a snapshot is restored.
    let index=0;
    return checkpoint(time=>{
      const c=windowAt(placements,index,time,true);
      index=c.slot;
      const entry=c.active?placements[index]:null;
      const lanes=names.map(k=>({old:+state[k],base:+defaults[k],points:knots(entry?.mixers[k]??[])}));
      const values=I.automate(lanes,time,entry?.amount??0,smooth);
      names.forEach((k,i)=>state[k]=num(values[i]));
      return state;
    },state);
  }
  provide('KIT.procedural.musicGestures.perform',perform);
  provide('KIT.procedural.musicGestures.automate',automate);
  for(const base of ['KIT.music.production','KIT.procedural.musicProduction'])provide(base+'.makeSessionRoom',makeSessionRoom);
  provide('KIT.procedural.musicGestures.tapeEcho',tapeEcho);
  provide('KIT.procedural.musicCueMap.cursor',cursor);
  provide('KIT.procedural.musicCueMap.equalizer',equalizer);
}
