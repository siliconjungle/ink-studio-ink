import {all,check,fields,integer,record,select} from './portgraph-abi.mjs';
import {timeServices} from './portgraph-exact.mjs';

// The linked timecode module owns rational arithmetic and issued frames.
const safe=Number.MAX_SAFE_INTEGER;
const log='ink-studio/event-log';
function ratio(value){
  return record(value)&&Number.isSafeInteger(value.numerator)&&integer(value.denominator,1,safe)&&
    Object.keys(value).every(k=>k==='numerator'||k==='denominator');
}
function rate(T,fps){
  const n=ratio(fps)?T.seconds([fps.numerator,fps.denominator]):fps;
  if(!Number.isFinite(n)||n<.001||n>1000)throw new TypeError('Expected frame rate in frames per second');
  return T.read(fps);
}
function seconds(T,frame,fps){return T.seconds(T.div([frame,1n],fps));}
export function clockOutputs(K,load){
  const T=timeServices(load);
  const pack=([n,d])=>d===1n?T.index(n):{numerator:T.index(n),denominator:T.index(d)};
  function toSeconds({frame,fps}){
    if(!Number.isSafeInteger(frame))throw new TypeError('Expected integer frame index');
    const value=seconds(T,BigInt(frame),rate(T,fps));
    if(!Number.isFinite(value))throw new TypeError('Expected seconds');
    return {value};
  }
  function toFrames({time,fps,rounding='floor'}){
    const picture=rate(T,fps);
    if(!Number.isFinite(time))throw new TypeError('Expected seconds');
    const position=T.mul(T.read(time),picture);
    if(typeof rounding!=='string'||!K.clockMode(rounding))throw new RangeError('Frame rounding needs floor, ceil, nearest or exact');
    const lower=T.roundDown(position),upper=T.add([lower,1n],[1n,1n])[0];
    const half=T.compare(position,T.add([lower,1n],[1n,2n]));
    const step=K.chooseFrame(rounding,seconds(T,lower,picture)===time,seconds(T,upper,picture)===time,half);
    if(step<0)throw new RangeError('Seconds fall between frames. Choose a frame rounding mode');
    return {value:T.index([lower,upper][step])};
  }
  function validate(source){
    const {entries,dropped}=source??{};
    check(source?.format===log&&source.version===1&&Array.isArray(entries)&&entries.length<=100000&&
      integer(dropped,0,safe)&&all(entries,row=>record(row?.event)&&
        (Number.isFinite(row.at)&&row.at>=0||ratio(row.at)&&row.at.numerator>=0)&&
        (row.exact===undefined||record(row.exact)&&typeof row.exact.numerator==='string'&&
          /^(0|[1-9][0-9]{0,127})$/.test(row.exact.numerator)&&typeof row.exact.denominator==='string'&&
          /^[1-9][0-9]{0,127}$/.test(row.exact.denominator))),'Invalid simulation eventLog output');
  }
  function address(T,row){
    return row.exact===undefined?T.read(row.at):[BigInt(row.exact.numerator),BigInt(row.exact.denominator)];
  }
  function outputEvents({source,options={}}){
    check(fields(options,['path','dt','sampleRate']),'Invalid simulation event log options');
    const raw=select(source,options.path);
    const {dt=raw.dt,sampleRate=raw.info?.sampleRate??raw.sampleRate}=options;
    const period=dt===undefined?undefined:typeof dt==='number'?T.period(dt):T.read(dt);
    check((!period||T.compare(period,[0n,1n])>0)&&(sampleRate===undefined||integer(sampleRate,1,192000)),'Invalid event log clock');
    const normalized=raw.format===log;
    if(normalized)validate(raw);
    const rows=normalized?raw.entries:Array.isArray(raw)?raw:raw.events;
    check(Array.isArray(rows)&&rows.length<=100000,'Expected a bounded event array or native event report');
    const timeOf=load('KIT.world.timedEvents.timeOf'),copy=load('KIT.world.data.copy');
    function occurrence(event){
      const time=timeOf(event),stamp=event.timing;
      const kind=K.eventKind(time!==undefined,stamp?.sample!==undefined&&sampleRate!==undefined,
        event.timecode!==undefined,Boolean(period)&&integer(event.tick,0,safe));
      if(kind===1)return T.div(T.add(T.read(stamp.sample),T.read(stamp.fraction??0)),T.read(sampleRate));
      if(kind===2)return T.read(time);
      if(kind===3)return T.read(event.timecode);
      if(kind===4)return T.mul(T.read(event.tick),period);
      const authored=event.time??event.at;
      check(authored!==undefined,'Event needs an occurrence time or a tick with an explicit period');
      return T.read(authored);
    }
    const timed=Array.from(rows,row=>{
      const event=normalized?row.event:row;
      check(record(event),'Simulation events need record payloads');
      const at=normalized?address(T,row):occurrence(event);
      check(T.compare(at,[0n,1n])>=0,'Event occurrence precedes the simulation origin');
      return {event,at};
    });
    timed.sort((a,b)=>T.compare(a.at,b.at));
    const entries=timed.map(({event,at})=>{
      const [n,d]=at;
      const stamp=n<=safe&&d<=safe?{at:pack(at)}:
        {at:T.seconds(at),exact:{numerator:String(n),denominator:String(d)}};
      return {...stamp,event:copy(event)};
    });
    const value={format:log,version:1,dropped:raw.dropped??0,entries};
    validate(value);
    return {value};
  }
  function eventWindow({source,options},{take}){
    check(fields(options,['from','to'])&&(!Object.keys(options).length||options.from!==undefined&&options.to!==undefined),
      'Supply both event window endpoints');
    const frame=take&&T.requireFrame(take);
    check(frame||options.from!==undefined,'Event window needs a take frame or explicit endpoints');
    const from=options.from??pack(frame.start),to=options.to??pack(frame.end);
    validate(source);
    const a=T.read(from),b=T.read(to);
    check(T.compare(a,[0n,1n])>=0&&T.compare(a,b)<=0,'Event window needs increasing nonnegative times');
    const lower=[],upper=[];
    for(const row of source.entries){
      const t=address(T,row);
      lower.push(T.compare(t,a));
      upper.push(T.compare(t,b));
    }
    const entries=K.eventWindow(lower,upper).map(i=>source.entries[i]);
    return {value:{...source,entries},events:entries.map(row=>row.event)};
  }
  return {'time.toFrames':toFrames,'time.toSeconds':toSeconds,'sim.outputEvents':outputEvents,'sim.eventWindow':eventWindow};
}
