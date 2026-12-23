import {all,check,fields,integer,label,list,record,select} from './portgraph-abi.mjs';

const format='ink-studio/sample-trace';
const sample=n=>integer(n,0,Number.MAX_SAFE_INTEGER);
const own=(v,k)=>v!=null&&Object.hasOwn(v,k);
const validId=id=>label(id)&&/^[a-z0-9_][\w.-]*$/i.test(id)&&!['__proto__','constructor','prototype'].includes(id);
const samples=data=>Float64Array.from(data);
function validateTrace(v,message='Invalid simulation trace output'){
  const {sampleRate:rate,startSample:start,frames,channels}=v??{};
  check(v?.format===format&&v.version===1&&integer(rate,1,192000)&&sample(start)&&integer(frames,0,8000000)&&
    sample(start+frames)&&record(channels)&&integer(Object.keys(channels).length,1,64)&&
    frames*Object.keys(channels).length<=8000000&&Object.entries(channels).every(([id,row])=>
      validId(id)&&label(row?.unit)&&row.samples?.length===frames&&all(row.samples,Number.isFinite)),message);
}
function validAudio(v){
  const {sampleRate,channels,samples}=v??{};
  return Number.isSafeInteger(sampleRate)&&sampleRate>0&&Number.isSafeInteger(channels)&&channels>0&&
    list(samples)&&samples.length<=32000000&&samples.length%channels===0&&all(samples,n=>Number.isFinite(n)&&n>=-1&&n<=1);
}
function pcm(v){
  if(!validAudio(v)||v.sampleRate>768000||v.channels>64)throw new RangeError('Expected bounded interleaved normalized audio');
  return v;
}
function named(rows,unit){
  check(record(rows)&&Object.keys(rows).length<=64,'Native trace needs bounded named channels');
  return Object.fromEntries(Object.entries(rows).map(([name,samples])=>[name,{unit:unit(name),samples}]));
}
export function timingOutputs(K){
  // The compiler marshals entire lists. Bound each temporary transfer by
  // sample count, including when the input has dozens of channels.
  const span=(data,start,end)=>data.subarray?data.subarray(start,end):data.slice(start,end);
  function blocks(frames,channels,transfer){
    const size=Math.floor(65536/channels);
    for(let first=0;first<frames;first+=size)transfer(first,Math.min(size,frames-first));
  }
  function split(data,channels,frames){
    const planes=Array.from({length:channels},()=>new Float64Array(frames));
    blocks(frames,channels,(first,count)=>{
      const chunk=span(data,first*channels,(first+count)*channels);
      K.split(chunk,channels,count).forEach((row,i)=>planes[i].set(row,first));
    });
    return planes;
  }
  function interleave(rows,frames,gain){
    const out=new Float64Array(rows.length*frames);
    blocks(frames,rows.length,(first,count)=>{
      const chunk=rows.map(row=>span(row,first,first+count));
      out.set(K.interleave(chunk,count,gain),first*rows.length);
    });
    return out;
  }
  function outputTrace({source,options:o={}}){
    check(fields(o,['path','measure','track','unit']),'Invalid simulation trace output options');
    const raw=select(source,o.path);
    let {sampleRate,startSample=0,frames,channels}=raw;
    const kind=K.traceKind(typeof raw.format==='string'?raw.format:'',
      raw.format===undefined&&Number.isSafeInteger(channels)&&list(raw.samples));
    if(kind>=1&&kind<=5){
      check(raw.version===1&&sample(raw.start)&&integer(raw.end,raw.start,Number.MAX_SAFE_INTEGER),
        'Native trace needs a version 1 sample range');
      sampleRate=raw.info?.sampleRate??sampleRate;
      startSample=raw.start;
      frames=K.frameCount(raw.start,raw.end);
      const {key,field,unit}=K.traceSelection(kind,typeof o.measure==='string'&&o.measure?o.measure:o.measure==null?'':'?',
        typeof o.unit==='string'?o.unit:'');
      if(kind===1){
        check(['pressure','flow'].includes(key)&&o.track===undefined,'Choose wave pressure or flow');
        channels=named(raw[field],()=>unit);
      }else if(kind===2){
        check(o.measure===undefined&&o.track===undefined,'Modal traces publish their named displacement pickups');
        channels=named(raw[field],()=>o.unit??unit);
      }else if(kind===3){
        check(['displacement','velocity'].includes(key)&&own(raw[field],o.track),'Choose a coupled body and displacement or velocity');
        channels=named(raw[field][o.track],()=>o.unit??unit);
      }else if(kind===4){
        check(raw.kind==='wave'&&o.measure===undefined&&o.track===undefined,'Select a sample-rate wave sensor report');
        channels=named(raw[field],name=>raw.rig?.sensors?.[name]?.quantity?.unit);
      }else{
        check(['force','impulse','point','slip'].includes(key)&&own(raw.tracks,o.track)&&frames<=2000000,
          'Choose a contact track and vector measure');
        const data=raw.tracks[o.track][key];
        check(list(data)&&data.length===3*frames,'Contact trace vector is misaligned');
        check(all(data,Number.isFinite),'Simulation trace needs aligned finite channels, units and a bounded integer sample clock');
        const planes=split(data,3,frames);
        channels=Object.fromEntries(['x','y','z'].map((axis,i)=>[axis,{unit,samples:planes[i]}]));
      }
    }else if(kind===6){
      const audio=pcm(raw);
      check(audio.sampleRate<=192000&&audio.samples.length<=8000000&&o.measure===undefined&&o.track===undefined,
        'Audio traces need at most 8 million samples and a clock up to 192 kHz');
      frames=K.channels(audio.samples.length,audio.channels,1);
      channels=Object.fromEntries(split(audio.samples,audio.channels,frames).map((row,i)=>['ch'+(i+1),
        {unit:o.unit??'FS',samples:row}]));
    }else{
      check((raw.format===undefined||raw.format===format&&raw.version===1)&&o.measure===undefined&&o.track===undefined,
        'Expected a native or authored integer-sample trace');
      check(record(channels)&&Object.keys(channels).length<=64,'Expected named sample trace channels');
      channels=Object.fromEntries(Object.entries(channels).map(([name,v])=>[name,list(v)?{samples:v,unit:o.unit??'1'}:v]));
      frames??=Object.values(channels)[0]?.samples?.length;
    }
    const value={format,version:1,sampleRate,startSample,frames,channels};
    validateTrace(value,'Simulation trace needs aligned finite channels, units and a bounded integer sample clock');
    if(kind===5||kind===6)return {value};
    return {value:{...value,channels:Object.fromEntries(Object.entries(channels).map(([name,row])=>
      [name,{unit:row.unit,samples:samples(row.samples)}]))}};
  }
  function traceWindow({source,options={}}){
    validateTrace(source);
    check(fields(options,['from','to']),'Invalid trace window options');
    const {startSample:start,frames}=source;
    const {from=start,to=start+frames}=options;
    check(integer(from,start,start+frames)&&integer(to,from,start+frames),'Trace window must lie within the native sample range');
    const window=K.window(start,frames,from,to);
    return {value:{...source,startSample:from,frames:window.frames,channels:Object.fromEntries(
      Object.entries(source.channels).map(([name,row])=>[name,{unit:row.unit,
        samples:samples(span(row.samples,window.first,window.last))}]))}};
  }
  function outputAudio({source,options:o={}}){
    check(fields(o,['path','channels','gain','startSample']),'Invalid simulation audio output options');
    const raw=select(source,o.path),start=o.startSample??raw.startSample??0;
    let value;
    if(raw.format===format){
      validateTrace(raw);
      const {channels=Object.keys(raw.channels),gain}=o;
      check(Number.isFinite(gain)&&Array.isArray(channels)&&integer(channels.length,1,8)&&
        new Set(channels).size===channels.length&&Array.from(channels).every(k=>own(raw.channels,k)),
        'Trace audio needs an explicit finite gain and one to eight named channels');
      const rows=channels.map(key=>raw.channels[key].samples);
      value={sampleRate:raw.sampleRate,channels:rows.length,samples:interleave(rows,raw.frames,gain)};
    }else{
      check(o.channels===undefined&&o.gain===undefined,'Channel selection and gain apply to a trace');
      const audio=pcm(raw.audio??raw);
      value={sampleRate:audio.sampleRate,channels:audio.channels,samples:audio.samples.slice()};
    }
    check(validAudio(value),'Simulation audio exceeded normalized PCM. Adjust its explicit trace gain.');
    check(sample(start),'Invalid simulation audio sample origin');
    const report=K.report(value.sampleRate,value.channels,value.samples.length,start);
    check(sample(report.endSample),'Invalid simulation audio sample origin');
    return {value,report};
  }
  return {'sim.outputTrace':outputTrace,'sim.traceWindow':traceWindow,'sim.outputAudio':outputAudio};
}
