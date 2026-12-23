import {native,pair} from './animation-timecode.mjs';

export function eventOutputs(I,load){
  const format='ink-studio/event-log';
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const fields=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const clock=()=>load('KIT.procedural.takeTime');
  const select=(source,path)=>load('KIT.world.outputGeometry.select')(source,path);
  function validate(value){
    const ratio=x=>fields(x,['numerator','denominator'])&&Number.isSafeInteger(x.numerator)&&
      x.numerator>=0&&Number.isSafeInteger(x.denominator)&&x.denominator>0;
    const decimal=x=>typeof x==='string'&&/^[1-9][0-9]{0,127}$/.test(x);
    const exact=x=>record(x)&&(x.numerator==='0'||decimal(x.numerator))&&decimal(x.denominator);
    const rows=value?.entries;
    check(value?.format===format&&value.version===1&&Array.isArray(rows)&&rows.length<=100000&&
      Number.isSafeInteger(value.dropped)&&value.dropped>=0&&Array.from(rows).every(row=>record(row?.event)&&
        (Number.isFinite(row.at)&&row.at>=0||ratio(row.at))&&(row.exact===undefined||exact(row.exact))),
    'Invalid simulation eventLog output');
    return value;
  }
  function mesh(source,options={}){
    check(fields(options,['path']),'Invalid simulation mesh output options');
    return load('KIT.procedural.sceneGraph.mesh')(select(source,options.path));
  }
  function eventTime(row){
    if(row.exact===undefined)return clock().read(row.at);
    return [BigInt(row.exact.numerator),BigInt(row.exact.denominator)];
  }
  function occurrence(event,period,rate,T){
    const time=load('KIT.world.timedEvents.timeOf')(event);
    const timed=time!==undefined;
    const kind=I.kind(timed,timed&&event.timing.sample!==undefined&&rate!==undefined,
      event.timecode!==undefined,!!period,typeof event.tick==='number'?event.tick:NaN);
    if(kind===1)return pair(I.stamp(native(T.read(event.timing.sample)),native(T.read(event.timing.fraction??0)),native(T.read(rate))));
    if(kind===2)return T.read(time);
    if(kind===3)return T.read(event.timecode);
    if(kind===4)return pair(I.tickTime(native(T.read(event.tick)),native(period)));
    const authored=event.time??event.at;
    check(authored!==undefined,'Event needs an occurrence time or a tick with an explicit period');
    return T.read(authored);
  }
  function events(source,options={}){
    check(fields(options,['path','dt','sampleRate']),'Invalid simulation event log options');
    const raw=select(source,options.path),T=clock();
    const {dt=raw.dt,sampleRate=raw.info?.sampleRate??raw.sampleRate}=options;
    const period=dt===undefined?undefined:typeof dt==='number'?T.period(dt):T.read(dt);
    check(I.clock(native(period??[1n,1n]),typeof sampleRate==='number'?sampleRate:NaN,sampleRate!==undefined),'Invalid event log clock');
    const normalized=raw.format===format;
    if(normalized)validate(raw);
    const rows=normalized?raw.entries:Array.isArray(raw)?raw:raw.events;
    check(Array.isArray(rows)&&rows.length<=100000,'Expected a bounded event array or native event report');
    const times=[];
    const timed=Array.from(rows,row=>{
      const event=normalized?row.event:row;
      check(record(event),'Simulation events need record payloads');
      const at=normalized?eventTime(row):occurrence(event,period,sampleRate,T);
      const point=native(at);
      check(I.valid(point),'Event occurrence precedes the simulation origin');
      times.push(point);
      return {at,event};
    });
    const copy=load('KIT.world.data.copy');
    const entries=I.order(times).map(({index,exact,whole})=>{
      const {at,event}=timed[index],[n,d]=at;
      const address=exact?{at:T.seconds(at),exact:{numerator:String(n),denominator:String(d)}}:
        {at:whole?T.index(n):{numerator:T.index(n),denominator:T.index(d)}};
      return {...address,event:copy(event)};
    });
    return validate({format,version:1,dropped:raw.dropped??0,entries});
  }
  function eventWindow(source,from,to){
    validate(source);
    const T=clock(),a=native(T.read(from)),b=native(T.read(to));
    check(I.window(a,b),'Event window needs increasing nonnegative times');
    const selected=I.select(source.entries.map(row=>native(eventTime(row))),a,b);
    return {...source,entries:selected.map(i=>source.entries[i])};
  }
  return {outputTiming:{events,eventTime,eventWindow},outputGeometry:{mesh},outputAdapters:{mesh,events,eventWindow}};
}
