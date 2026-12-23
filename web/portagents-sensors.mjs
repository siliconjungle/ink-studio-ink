// Adapted from pu68-perception-sensors. Keep query handles and returned objects on the host.
import {point as vec,xyz,axes,vector} from './geometry-values.mjs';

export function sensors(I,endpoint){
  const east=[1,0,0], zero=[0,0,0];
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  function check(ok,message){if(!ok)throw Error(message);}
  const keys=(row,allowed)=>record(row)&&Object.keys(row).every(key=>allowed.includes(key));
  const bounded=(n,min,max)=>typeof n==='number'&&I.bounded(n,min,max);
  const point=at=>vector(at)&&at.every(n=>bounded(n,-1e6,1e6));
  const facing=at=>vector(at)&&I.facing(vec(at));
  const decibels=n=>bounded(n,-200,250);
  const range=n=>bounded(n,.001,10000);

  function profile(raw){
    check(keys(raw,['sight','hearing','proximity','eyeHeight'])&&
      [raw.sight,raw.hearing,raw.proximity].some(value=>value!==undefined)&&
      (raw.eyeHeight===undefined||bounded(raw.eyeHeight,-16,16)),'Invalid perception profile');
    const {sight,hearing,proximity,eyeHeight=0}=raw;
    if(sight!==undefined){
      check(keys(sight,['range','fov','rays'])&&range(sight.range)&&
        (sight.fov===undefined||bounded(sight.fov,1,360))&&
        (sight.rays===undefined||Array.isArray(sight.rays)&&sight.rays.length<=8&&
          new Set(sight.rays).size===sight.rays.length),'Invalid sight profile');
      for(const name of sight.rays??[])endpoint(name);
    }
    if(hearing!==undefined){
      check(keys(hearing,['range','field','thresholdDb'])&&range(hearing.range)&&
        (hearing.thresholdDb===undefined||decibels(hearing.thresholdDb)),'Invalid hearing profile');
      if(hearing.field!==undefined)endpoint(hearing.field);
    }
    if(proximity!==undefined)
      check(keys(proximity,['range'])&&range(proximity.range),'Invalid proximity profile');
    return {eyeHeight,
      ...(sight&&{sight:{...sight,rays:sight.rays??[],angle:I.halfAngle(sight.fov??360)}}),
      ...(hearing&&{hearing:{...hearing,thresholdDb:hearing.thresholdDb??30}}),...(proximity&&{proximity})};
  }
  function checkFields(profiles,query){
    if(!profiles.some(item=>I.fieldNeeded(!!item.hearing?.field,item.sight?.rays.length??0)))return;
    const traces=new Map(query.inspect().traces.map(row=>[row.name,row]));
    for(const {sight,hearing} of profiles){
      for(const name of sight?.rays??[])check(I.fieldRole(false,traces.get(name)?.role??''),'Unknown occlusion ray '+name);
      if(hearing?.field)check(I.fieldRole(true,query.field(hearing.field)?.role??''),'Unknown acoustic hearing field '+hearing.field);
    }
  }
  function anchor(query,at){
    if(at.agent){
      const {system,id:agent,generation}=at.agent;
      const read=query.probe(system+'/agent',undefined,{agent,generation});
      if(read.status!=='ok'||read.value.mode==='dormant')return null;
      const row=read.value, position=at.socket?query.frame({entity:row.entity,socket:at.socket})?.point:row.position;
      return point(position)?{position,forward:row.direction,exclude:[row.id,row.entity]}:null;
    }
    const resolved=Array.isArray(at)?{point:at}:query.frame(at);
    return point(resolved?.point)?{position:resolved.point,
      ...(resolved.rotation&&{forward:xyz(I.forward(axes(resolved.rotation)))}),exclude:at.entity?[at.entity]:[]}:null;
  }
  function listener(source,spec,heading){
    const {position}=source;
    return {...source,eye:xyz(I.eye(vec(position),spec.eyeHeight)),
      facing:xyz(I.heading(vec(heading??source.forward??east)))};
  }
  function seen(query,observer,target,spec){
    const aim=target.aim??target.position, delta=I.delta(vec(aim),vec(observer.eye)), distance=I.span(delta);
    const result=(status,blocker)=>({status,visible:status==='visible',distance,...(blocker&&{blocker})});
    if(I.outside(distance,spec.range))return result('out-of-range');
    if(I.coincident(distance))return result('visible');
    const direction=xyz(I.direction(delta,distance));
    if(I.offAxis(vec(direction),vec(observer.facing),spec.angle))return result('outside-view');
    let blocker, unavailable=false;
    const exclude=[...new Set([...observer.exclude,...target.exclude])];
    for(const trace of spec.rays){
      const sample=query.trace(trace,observer.eye,{direction,distance:I.reach(distance),exclude});
      if(sample.status==='ok'&&I.blocks(sample.value.distance,distance,blocker?.distance??Infinity)){
        const hit=sample.value;
        blocker={trace,id:hit.id,position:hit.point,distance:hit.distance};
      }else if(!['empty','ok'].includes(sample.status))unavailable=true;
    }
    return result(I.visibility(!!blocker,unavailable),blocker);
  }
  function nearby(observer,target,spec){
    const distance=I.distance(vec(observer.position),vec(target.position)), near=I.near(distance,spec.range);
    return {status:near?'near':'out-of-range',near,distance};
  }
  function heard(query,observer,sound,spec){
    const delta=I.delta(vec(sound.position),vec(observer.eye)), distance=I.span(delta);
    if(I.outside(distance,spec.range))return {status:'out-of-range',audible:false,distance};
    if(spec.field){
      const sample=query.probe(spec.field,observer.eye,{from:sound.position,band:sound.band,
        sourceLevelDb:sound.levelDb,thresholdDb:spec.thresholdDb});
      if(sample.status!=='ok')return {status:sample.status,audible:false,distance};
      const {audible,status,levelDb,direction,apparentSource,fromRoom,toRoom}=sample.value;
      return {status,audible,distance,levelDb,direction:direction??zero,
        ...(apparentSource&&fromRoom!==toRoom&&{apparentSource})};
    }
    const levelDb=I.level(sound.levelDb,distance), audible=I.audible(levelDb,spec.thresholdDb);
    return {status:audible?'audible':'attenuated',audible,distance,levelDb,
      direction:I.coincident(distance)?zero:xyz(I.direction(delta,distance))};
  }
  function test(query,spec,observer,target,sound){
    return {
      ...(spec.sight&&{sight:seen(query,observer,target,spec.sight)}),
      ...(spec.proximity&&{proximity:nearby(observer,target,spec.proximity)}),
      ...(spec.hearing&&{hearing:sound?heard(query,observer,sound,spec.hearing):{status:'silent',audible:false}})
    };
  }
  function validSound(sound){
    return keys(sound,['levelDb','band'])&&decibels(sound.levelDb)&&(sound.band===undefined||typeof sound.band==='string'&&I.soundBand(sound.band));
  }

  return {profile,checkFields,anchor,listener,seen,nearby,heard,test,point,facing,validSound};
}
