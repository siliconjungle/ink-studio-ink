import {check,fields,integer,label,pointer,readPointer,record,select} from './portgraph-abi.mjs';
import {projection} from './portgraph-measurements.mjs';
import {numberValue} from './numeric-values.mjs';

const finite=Number.isFinite,positiveOrZero=x=>finite(x)&&x>=0;
const unavailable=(unit,reason,evidence)=>({status:'unavailable',value:null,unit,reason,evidence});
const measured=(value,unit,evidence)=>finite(value)?{status:'ok',value,unit,evidence}:
  unavailable(unit,'measurement-overflow',evidence);
const initial={count:0,peak:0,squares:0,mean:0,worst:-1,signed:0};
const chunk=4096;

export function simulationMeasure(K,load,ink){
  const id=v=>load('KIT.world.data.id')(v);
  const traceMethod=method=>load('KIT.world.traceMeasurements.'+method);
  function names(table,min,max,what){
    check(record(table)&&integer(Object.keys(table).length,min,max)&&Object.keys(table).every(id),'Invalid named '+what);
    return Object.entries(table);
  }
  function finish(stats,mode,location){
    const {count,worst,signed}=stats;
    return {value:numberValue(K.summary(stats,mode)),count,worst:count?{...location(worst),signed}:null};
  }
  function steady(source,spec,trace){
    check(fields(spec,['source','path','kind','rows','valuePath','timePath','fromTime','toTime','unit',
      'channel','trace','window','target','mode'])&&finite(spec.target),'Steady state needs an explicit target');
    const {target,mode='rms',rows,valuePath,timePath,fromTime,toTime}=spec;
    check(['rms','peak','bias','mean-absolute'].includes(mode),'Invalid steady-state error reducer');
    let stats=initial,evidence,units,location;
    if(rows!==undefined){
      check(spec.channel===undefined&&spec.trace===undefined&&spec.window===undefined&&label(spec.unit)&&
        positiveOrZero(fromTime)&&finite(toTime)&&toTime>fromTime,'Row steady state needs a unit and an explicit time window');
      const sequence=readPointer(source,pointer(rows)),valueAt=pointer(valuePath??'/value'),timeAt=pointer(timePath??'/time');
      check(Array.isArray(sequence)&&sequence.length<=262144,'Steady-state series must be bounded timestamped rows');
      let previous=-Infinity,first;
      const batch=[];
      for(const [i,row] of sequence.entries()){
        const time=readPointer(row,timeAt);
        check(positiveOrZero(time)&&time>previous,'Steady-state row times must increase');
        previous=time;
        if(!K.windowError(time,fromTime,toTime,0,0).inside)continue;
        const value=readPointer(row,valueAt);
        check(finite(value)&&finite(numberValue(K.windowError(time,fromTime,toTime,value,target).error)),
          'Steady-state row needs a finite error at index '+i);
        first??=i;
        batch.push(value);
        if(batch.length===chunk){
          stats=K.observe(stats,batch,target,mode,first);
          batch.length=0;
          first=undefined;
        }
      }
      if(batch.length)stats=K.observe(stats,batch,target,mode,first);
      location=row=>({row,time:readPointer(sequence[row],timeAt)});
      evidence={rows,fromTime,toTime,valuePath:valuePath??'/value',timePath:timePath??'/time'};
      units=spec.unit;
    }else{
      check([spec.unit,valuePath,timePath,fromTime,toTime].every(v=>v===undefined),
        'Sampled steady state uses a native sample window and trace units');
      const range=traceMethod('withChannel')(trace(),spec);
      const {start,end,from,sampleRate,samples}=range;
      for(let i=start;i<end;i+=chunk){
        stats=K.observe(stats,samples.slice(i,Math.min(end,i+chunk)),target,mode,i);
        if(!finite(numberValue(stats.peak)))return unavailable(range.unit,'measurement-overflow',range.evidence);
      }
      location=index=>K.sampleLocation(from,index,start,sampleRate);
      evidence=range.evidence;
      units=range.unit;
    }
    const {value,count,worst}=finish(stats,mode,location);
    const details={...evidence,mode,target,count,worst};
    return count?measured(value,units,details):unavailable(units,'empty-steady-state-window',details);
  }
  function conservation(source,spec){
    check(fields(spec,['source','path','kind','metric','mode','unit'])&&id(spec.metric)&&
      (spec.unit===undefined||label(spec.unit)),'Choose a named conservation metric');
    const {metric,mode='absolute'}=spec;
    check(['absolute','signed','ratio'].includes(mode)&&source.format===load('KIT.world.diagnostics.format')&&source.version===1&&
      Array.isArray(source.metrics)&&source.metrics.length<=4096,'Conservation needs a native diagnostics report and a valid reducer');
    const row=source.metrics.find(row=>row?.code===metric);
    const defaults={'network-energy-balance':'J','wave-flow-balance':'m^3/s'};
    const unit=mode==='ratio'?'1':spec.unit??row?.details?.unit??row?.details?.units??defaults[metric]??'1';
    check(label(unit),'Conservation metric needs valid units');
    const evidence={metric,mode};
    if(!row)return unavailable(unit,'conservation-metric-not-found',evidence);
    check(finite(row.value)&&positiveOrZero(row.threshold),'Invalid conservation diagnostic '+metric);
    Object.assign(evidence,{signed:row.value,threshold:row.threshold,...(row.location!==undefined&&{location:row.location}),
      ...(row.time!==undefined&&{time:row.time}),...(row.severity!==undefined&&{diagnosticSeverity:row.severity})});
    const {available,value}=K.balance(row.value,row.threshold,mode);
    return available?measured(numberValue(value),unit,evidence):unavailable(unit,'zero-conservation-tolerance',evidence);
  }
  function contact(source,spec,trace){
    check(fields(spec,['source','path','kind','track','window','project','mode'])&&id(spec.track)&&
      source.format===load('KIT.world.contactExciters.traceFormat')&&source.version===1,'Contact force needs a named native contact trace');
    const {track,project='magnitude',mode='peak'}=spec;
    check(['rms','mean','peak'].includes(mode),'Invalid contact force reducer');
    const native=trace({track,measure:'force'}),{x,y,z}=native.channels,active=source.tracks[track].active;
    check((Array.isArray(active)||ArrayBuffer.isView(active))&&active.length===native.frames,'Invalid contact activity channel');
    const {start,end,from,to,sampleRate}=traceMethod('window')(native,spec.window);
    const I=ink('portgraph_nodes');
    const pick=projection({magnitude:I.graph_magnitude,axis:I.graph_axis,dot:I.graph_dot},project);
    const vector=i=>[x.samples[i],y.samples[i],z.samples[i]];
    const values=[],indices=[];
    let stats=initial;
    for(let i=start;i<end;i++){
      check(active[i]===0||active[i]===1,'Invalid contact activity flag');
      if(!active[i])continue;
      const value=pick(vector(i));
      check(finite(value),'Contact force needs a vector projection');
      values.push(value);
      indices.push(i);
      if(values.length===chunk){
        stats=K.observe(stats,values,0,mode,stats.count);
        values.length=0;
      }
    }
    if(values.length)stats=K.observe(stats,values,0,mode,stats.count);
    const {value,count,worst}=finish(stats,mode,n=>({
      ...K.sampleLocation(from,indices[n],start,sampleRate),vector:vector(indices[n])}));
    const evidence={track,project,mode,sampleRate,firstSample:from,endSample:to,activeSamples:count,worst};
    return count?measured(value,'N',evidence):unavailable('N','no-active-contact-samples',evidence);
  }
  function assertion(name,spec,measurements){
    check(fields(spec,['measurement','unit','min','max','expected','absolute','relative'])&&Object.hasOwn(measurements,spec.measurement),
      'Assertion '+name+' needs a known measurement');
    const {measurement,min,max,expected,absolute=0,relative=0}=spec,row=measurements[measurement];
    const exact=expected!==undefined,lower=min!==undefined,upper=max!==undefined;
    check((spec.unit===undefined||spec.unit===row.unit)&&(exact?finite(expected)&&!lower&&!upper&&
      positiveOrZero(absolute)&&positiveOrZero(relative):(lower||upper)&&(!lower||finite(min))&&(!upper||finite(max))&&
      (!lower||!upper||min<=max)&&spec.absolute===undefined&&spec.relative===undefined),
      'Invalid bounds, tolerances or unit for assertion '+name);
    const available=row.status==='ok',value=row.value;
    const {status,passed,tolerance}=K.gate({absolute,relative,expected:expected??0,available,exact,value:value??0,
      lower,min:min??0,upper,max:max??0});
    check(finite(numberValue(tolerance)),'Assertion tolerance exceeds the numeric range');
    return {measurement,passed,value,unit:row.unit,status,...(exact?{expected,absolute,relative,tolerance}:
      {...(lower&&{min}),...(upper&&{max})}),...(!available&&{reason:row.reason})};
  }
  return function run({plan,sources}){
    check(fields(plan,['format','version','id','measurements','assertions'])&&plan.format==='ink-studio/simulation-measurement-plan'&&
      plan.version===1&&id(plan.id)&&record(sources),'Expected a version 1 simulation measurement plan and named sources');
    const cache=new Map();
    const measurements=Object.fromEntries(names(plan.measurements,1,64,'measurements').map(([name,spec])=>{
      check(record(spec)&&id(spec.source)&&Object.hasOwn(sources,spec.source),'Missing source for measurement '+name);
      const source=select(sources[spec.source],spec.path);
      function trace(options=spec.trace??{}){
        check(record(options),'Expected trace measurement options');
        const key=JSON.stringify([spec.source,spec.path??null,options]);
        if(!cache.has(key))cache.set(key,load('KIT.world.outputAdapters.trace')(source,options));
        return cache.get(key);
      }
      let result;
      switch(spec.kind){
        case 'arrival':case 'frequency':case 'decay':result=traceMethod(spec.kind)(trace(),spec);break;
        case 'signal-compare':result=load('KIT.world.signalComparison.compare')(trace(),spec);break;
        case 'steady-state':result=steady(source,spec,trace);break;
        case 'conservation':result=conservation(source,spec);break;
        case 'contact-force':result=contact(source,spec,trace);break;
        default:throw Error('Unknown simulation measurement kind '+spec.kind);
      }
      return [name,{kind:spec.kind,source:spec.source,...(spec.path!==undefined&&{path:spec.path}),...result}];
    }));
    const assertions=Object.fromEntries(names(plan.assertions??{},0,128,'assertions')
      .map(([name,spec])=>[name,assertion(name,spec,measurements)]));
    const passed=K.passed(Object.values(assertions).map(row=>row.passed));
    const value={format:'ink-studio/simulation-measurement-report',version:1,id:plan.id,passed,measurements,assertions};
    return {value,measurements,assertions,passed};
  };
}
