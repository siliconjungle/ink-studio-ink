import {numberValue} from './numeric-values.mjs';

export function motion(I,K){
  const T=K.procedural.takeTime,S=K.world.soundMeasurements;
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const fields=(x,names)=>record(x)&&Object.keys(x).every(key=>names.includes(key));
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const own=Object.hasOwn;
  const id=x=>typeof x==='string'&&I.id(x);
  const range=(input,output)=>({lo:Number(input[0]),hi:Number(input[1]),start:Number(output[0]),end:Number(output[1])});
  const format='ink-studio/motion-sound-plan', resultFormat='ink-studio/motion-sound-controls';
  const validRate=x=>Number.isFinite(x)&&I.sampleRate(x);
  const pair=value=>Array.isArray(value)&&value.length===2&&Number.isFinite(value[0])&&Number.isFinite(value[1]);
  const toSample=(at,rate)=>T.index(T.roundDown(T.mul(at,[BigInt(rate),1n])));
  function mapRange(value,input,output,shape='linear',exponent=2){
    return I.mapRange(Number(value),range(input,output),typeof shape==='string'?shape:'',Number(exponent));
  }

  function compile(plan,measurements){
    check(fields(plan,['format','version','id','sampleRate','lanes'])&&plan.format===format&&plan.version===1&&id(plan.id)&&
      validRate(plan.sampleRate)&&record(plan.lanes)&&Object.keys(plan.lanes).length>0&&Object.keys(plan.lanes).length<=64&&
      Object.keys(plan.lanes).every(id)&&record(measurements),'Expected a version 1 motion sound plan and named measurements');
    const rate=plan.sampleRate, cache=new Map();
    let work=0;
    const entries=Object.entries(plan.lanes).map(([name,lane])=>{
      check(fields(lane,['source','input','output','unit','shape','exponent','attack','release','missing','fallback','curve'])&&
        own(measurements,lane.source)&&pair(lane.input)&&pair(lane.output)&&
        I.validRange(range(lane.input,lane.output)),
      'Sound lane '+name+' needs a source, increasing input range and numeric output endpoints');
      const {source,input,output,unit,shape='linear',exponent=2,attack=0,release=0,
        missing='fallback',fallback=output[0],curve='linear'}=lane;
      const settings={shape,exponent,attack,release,missing,fallback,curve};
      check(id(source)&&(unit===undefined||typeof unit==='string'&&unit.length>0&&unit.length<=64)&&
        [shape,missing,curve].every(v=>typeof v==='string')&&[exponent,attack,release,fallback].every(Number.isFinite)&&
        I.validSettings(settings,lane.exponent!==undefined),'Invalid settings for sound lane '+name);
      if(!cache.has(source))cache.set(source,S.inspect(measurements[source]));
      const rows=cache.get(source);
      work+=rows.length;
      check(work<=250000,'Motion sound plan exceeds its observation budget');
      const readings=rows.map(({row,at})=>({sample:toSample(at,rate),raw:row.value??0,missing:row.value===null,cut:!!row.cut}));
      const {points,observations,missing:missingCount,error}=I.lane(settings,range(input,output),readings,rate);
      if(error==='duplicate')throw Error('Sound lane '+name+' has multiple observations at audio sample '+readings[observations.length].sample);
      check(error!=='overflow','Sound lane '+name+' smoothing exceeds the numeric range');
      check(error!=='limit','Sound lane '+name+' exceeds 2048 mixer points. Capture at a lower cadence or split the take.');
      const evidence=observations.map(({target,value},i)=>{
        const {row}=rows[i];
        return {sample:readings[i].sample,at:row.at,raw:row.value,target,value,...(row.cut&&{cut:true}),
          ...(row.detail!==undefined&&{detail:row.detail})};
      });
      return [name,{lane:{unit:'samples',curve,points},report:{source,inputUnit:measurements[source].unit,
        ...(unit!==undefined&&{outputUnit:unit}),input,output,shape,...(shape==='power'&&{exponent}),attack,release,missing,fallback,
        knots:points.length,missingCount,observations:evidence}}];
    });
    return {format:resultFormat,version:1,id:plan.id,sampleRate:rate,
      lanes:Object.fromEntries(entries.map(([name,{lane}])=>[name,lane])),
      report:Object.fromEntries(entries.map(([name,{report}])=>[name,report]))};
  }

  function sample(result,settings){
    check(result?.format===resultFormat&&result.version===1&&validRate(result.sampleRate)&&
      record(result.lanes)&&record(result.report)&&fields(settings,['sample','at'])&&
      (settings.sample!==undefined)!==(settings.at!==undefined),'Inspect a compiled sound control asset at one sample or time');
    const position=settings.sample??toSample(T.read(settings.at),result.sampleRate);
    check(Number.isFinite(position)&&I.position(position,result.sampleRate),'Sound control sample is outside its time range');
    const entries=Object.entries(result.lanes).map(([name,lane])=>{
      const {points,curve}=lane, report=result.report[name];
      check(points?.length&&Array.isArray(report?.observations),'Invalid compiled sound lane '+name);
      const observations=report.observations;
      const {value,next}=I.sample(points.map(({at,value})=>({at,value})),observations.map(row=>row.sample),position,curve==='hold');
      return [name,{value:numberValue(value),previous:observations[next-1]??null,next:observations[next]??null}];
    });
    return {sample:position,sampleRate:result.sampleRate,
      values:Object.fromEntries(entries.map(([name,{value}])=>[name,value])),lanes:Object.fromEntries(entries)};
  }

  return {mapRange,compile,sample};
}
