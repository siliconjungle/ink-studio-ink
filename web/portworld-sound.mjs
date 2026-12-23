import {point,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';

const zero=[0,0,0];
const vector=p=>xyz(p).map(num);
const sound=({delayScale,dopplerScale,maxDelay,maxShiftCents})=>({delayScale,dopplerScale,maxDelay,maxShiftCents});
function routeData(route){
  return {first:point(route?.first||zero),last:point(route?.last||zero),depart:!!route?.first,
    arrive:!!route?.last,timed:route?.seconds!=null,seconds:route?.seconds??0};
}
export function propagation(I,{check,fields}){
  function medium(raw={}){
    check(fields(raw,['metersPerWorld','speedOfSound']),'Invalid sound propagation medium');
    const {metersPerWorld=1,speedOfSound=343}=raw;
    check(Number.isFinite(metersPerWorld)&&Number.isFinite(speedOfSound)&&I.within(metersPerWorld,.00001,10000)&&
      I.within(speedOfSound,1,20000),'Invalid sound propagation scale or speed');
    return num(I.medium(metersPerWorld,speedOfSound));
  }
  function settings(raw){
    if(raw===undefined||raw===false)return raw;
    check(fields(raw,['delayScale','dopplerScale','maxDelay','maxShiftCents']),'Invalid cue propagation settings');
    const {delayScale=1,dopplerScale=1,maxDelay=8,maxShiftCents=1200}=raw;
    const args=[delayScale,dopplerScale,maxDelay,maxShiftCents];
    check(args.every(Number.isFinite)&&I.audio_valid(...args),'Invalid propagation delay, Doppler strength or limit');
    return {delayScale,dopplerScale,maxDelay,maxShiftCents};
  }
  function compile(speed,config,source,ear,{sourceVelocity=zero,listenerVelocity=zero,route,emissionLag=0,receiving=false}={}){
    const row=I.sound(speed,sound(config),point(source),point(ear),point(sourceVelocity),point(listenerVelocity),
      routeData(route),emissionLag,!!receiving);
    return {delaySeconds:num(row.delaySeconds),travelSeconds:num(row.travelSeconds),rateScale:num(row.rateScale),cents:num(row.cents),
      delayAt(seconds){return num(I.delay_at(row.motion,routeData(route),seconds,speed,sound(config)))},
      apparent:receiving&&!route?vector(row.apparent):null};
  }
  function session(speed){
    const poses=new Map(),clocks=new Map();
    let now=-Infinity;
    return {
      observe(time){
        if(time<now){poses.clear();clocks.clear()}
        now=time;
      },
      velocity(key,p,native){
        if(native)return native;
        const prior=poses.get(key);
        if(prior?.time===now)return prior.velocity;
        const estimate=I.estimate(speed,now,prior?.time??-Infinity,point(p),point(prior?.point??zero));
        const velocity=estimate.valid?vector(estimate.v):zero;
        if(poses.size>=1024&&!poses.has(key))poses.delete(poses.keys().next().value);
        poses.set(key,{point:p.slice(),time:now,velocity});
        return velocity;
      },
      clock(id,offset,baseRate,rate,reading,config){
        let clock=clocks.get(id);
        if(!clock){
          if(clocks.size>=128)clocks.delete(clocks.keys().next().value);
          clock=I.initial_clock(reading.delayAt(now),offset,now,baseRate,rate,reading.cents,reading.travelSeconds,sound(config));
        }else clock=I.advance_clock(clock,now,rate);
        clocks.set(id,clock);
        return {first:num(clock.first),offset:num(clock.offset),remaining:num(I.remaining(clock.first,now))};
      }
    };
  }
  return {medium,settings,compile,session};
}
