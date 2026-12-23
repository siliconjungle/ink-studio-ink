import {check,fields,record,integer,list,all,pointer,readPointer} from './portgraph-abi.mjs';
import {motion} from './portagents-motion.mjs';
import {numberValue} from './numeric-values.mjs';

const format='ink-studio/sound-measurements';
const unit=v=>typeof v==='string'&&v.length>0&&v.length<=64;
const vector=v=>list(v)&&integer(v.length,2,4)&&all(v,Number.isFinite);
function projectionSpec(K,project){
  if(project===undefined||project==='scalar')return {projection:'scalar'};
  if(project==='magnitude')return {projection:'magnitude'};
  if(integer(project,0,3))return {projection:'component',component:project};
  const length=Array.isArray(project)&&vector(project)&&numberValue(K.magnitude(project));
  check(Number.isFinite(length)&&length>0,'Use a scalar, magnitude, component or projection axis');
  return {projection:'axis',axis:K.axis(project,length)};
}
export function projection(K,project){
  const {projection,axis}=projectionSpec(K,project);
  if(projection==='scalar')return v=>v;
  if(projection==='magnitude')return v=>vector(v)?numberValue(K.magnitude(Array.from(v))):null;
  if(projection==='component')return v=>list(v)?v[project]:null;
  return v=>vector(v)&&v.length===axis.length?numberValue(K.dot(axis,Array.from(v))):null;
}

export function measurementNodes(K,T,ink){
  function entries(points,label){
    check(Array.isArray(points)&&integer(points.length,1,20000),'Invalid '+label+' length');
    let previous;
    return Array.from(points,row=>{
      check(record(row)&&(row.cut===undefined||typeof row.cut==='boolean'),'Invalid '+label+' point');
      const at=T.read(row.at);
      check(T.compare(at,[0n,1n])>=0&&T.compare(at,[3600n,1n])<=0&&(!previous||T.compare(at,previous)>0),
        label+' needs increasing timestamps within one hour');
      previous=at;
      return {row,at};
    });
  }
  function inspect(source){
    check(fields(source,['format','version','unit','points'])&&source.format===format&&source.version===1&&unit(source.unit),
      'Expected version 1 sound measurements with an explicit unit');
    const readings=entries(source.points,'Sound measurements');
    for(const {row} of readings)
      check(fields(row,['at','value','cut','detail'])&&(row.value===null||Number.isFinite(row.value))&&
        (row.detail===undefined||record(row.detail)),'Sound measurements need finite values or null');
    return readings;
  }
  function soundMeasurements({rows,options}){
    check(fields(options,['unit','path','project','rate','wrap'])&&unit(options.unit)&&
      (options.rate===undefined||typeof options.rate==='boolean')&&
      (options.wrap===undefined||options.rate===true&&Number.isFinite(options.wrap)&&options.wrap>0),
      'Invalid telemetry measurement options');
    const {unit:name,rate=false,wrap=0}=options,pick=projection(K,options.project);
    const path=options.path===undefined?null:pointer(options.path);
    let previous;
    const points=entries(rows,'Telemetry').map(({row,at})=>{
      const projected=pick(path?readPointer(row,path):row.value);
      const raw=Number.isFinite(projected)?projected:null;
      let value=rate?null:raw;
      if(K.derive({rate,cut:!!row.cut,current:raw!==null,previous:!!previous})){
        value=numberValue(K.rate(raw,previous.raw,wrap,T.seconds(T.sub(at,previous.at))));
        check(Number.isFinite(value),'Measured rate exceeds the numeric range');
      }
      previous=raw===null?null:{at,raw};
      return {at:row.at,value,...(row.cut&&{cut:true}),
        ...((rate||row.detail!==undefined)&&{detail:{...row.detail,...(rate&&{raw})}})};
    });
    const value={format,version:1,unit:name+(rate?'/s':''),points};
    inspect(value);
    return {value};
  }
  const controls=motion(ink('portagents_motion'),{procedural:{takeTime:T},world:{soundMeasurements:{inspect}}});
  function motionControls({plan,measurements}){
    const value=controls.compile(plan,measurements);
    return {value,lanes:value.lanes,report:value.report};
  }
  function pack([n,d]){
    return d===1n?T.index(n):{numerator:T.index(n),denominator:T.index(d)};
  }
  function sampleMotionControls({source,options},{time,take}){
    const timing=Object.keys(options).length?options:{at:take?pack(T.requireFrame(take).start):time};
    const value=controls.sample(source,timing);
    return {value,values:value.values};
  }
  function measureRender({frame,options,timing},{time,take}){
    const message='Choose a native art pass for sound measurement';
    check(fields(options,['channel','object','material','part','region','reduce','project','weight','above','perSecond']),message);
    const {channel,region,reduce='mean',weight,above=.5,perSecond=false}=options;
    const {size,unit,depth,correspondence}=K.pass(String(channel));
    check(size,message);
    check(['mean','rms','peak','min','max','fraction'].includes(reduce)&&(weight===undefined||['coverage','mask'].includes(weight))&&
      Number.isFinite(above)&&(options.above===undefined||reduce==='fraction')&&typeof perSecond==='boolean'&&(!perSecond||size===2),
      'Invalid art-pass sound reduction, weight or time unit');
    const scope={};
    for(const key of ['object','material','part'])if(options[key]!==undefined){
      const target=options[key];
      check(typeof target==='string'&&target.length>0&&target.length<=160||integer(target,1,0xffffffff),
        'Use an art-pass label or positive ID for '+key);
      scope[key]=target;
    }
    check(region===undefined||Array.isArray(region)&&region.length===4&&Array.from(region).every((n,i)=>integer(n,i<2?0:1,2048)),
      'Use an art-pixel rectangle [x, y, width, height]');
    const project=options.project??(size===1?'scalar':'magnitude'),spec=projectionSpec(K,project);
    check(fields(timing,['at','cut','interval']),'Invalid render sound measurement timing');
    const exact=take&&T.requireFrame(take);
    const at=timing.at??(exact?pack(exact.start):time),cut=timing.cut??take?.cut??false,{interval}=timing;
    T.read(at);
    check(typeof cut==='boolean'&&(interval===undefined||Number.isFinite(interval)&&interval>0),
      'Render sound measurements need a time and positive previous-frame interval');
    const passes=frame?.passes,{w,h}=passes??{},count=w*h;
    check(integer(w,1,2048)&&integer(h,1,2048)&&count<=1048576&&passes[channel]?.length===count*size,
      'Render did not capture native pass '+channel);
    const [x,y,width,height]=region??[0,0,w,h];
    check(x+width<=w&&y+height<=h,'Sound measurement region exceeds the native art grid');
    const tests=Object.entries(scope).map(([key,target])=>{
      const pass=key+'Id',ids=passes[pass],labels=passes[key+'s'];
      check(ids?.length===count,'Render did not capture selector pass '+pass);
      if(typeof target==='number')return i=>ids[i]===target;
      check(Array.isArray(labels),'Render did not include labels for '+pass);
      const matches=new Set();
      for(let i=1;i<labels.length;i++)if((key==='part'?labels[i]?.part:labels[i])===target)matches.add(i);
      return i=>matches.has(ids[i]);
    });
    const valid=passes[channel+'Valid'],values=passes[channel],weights=weight&&passes[weight];
    check(!correspondence||valid?.length===count,'Render did not capture validity for '+channel);
    check(!weight||weights?.length===count,'Render did not capture weight pass '+weight);
    check(!depth||passes.depth?.length===count,'Render did not capture ownership depth');
    const can=K.canMeasure({correspondence,cut,perSecond,interval:interval!==undefined});
    const selected=tests.length?Array.from({length:count},(_,i)=>tests.every(test=>test(i))):[];
    const mask=valid||depth?Array.from({length:count},(_,i)=>(!valid||!!valid[i])&&(!depth||Number.isFinite(passes.depth[i]))):[];
    const scalar=n=>typeof n==='number'?n:NaN;
    const result=K.render({x,y,width,height,stride:w,size},
      {mode:reduce,above,interval:perSecond&&interval!==undefined?interval:1,can,correspondence,axis:[],component:0,...spec},
      Array.from(values,size===1?scalar:Number),selected,mask,weights?Array.from(weights,scalar):[]);
    const {eligible,used}=result,value=result.available?numberValue(result.value):null;
    check(value===null||Number.isFinite(value),'Art-pass sound measurement exceeds the numeric range');
    const detail={channel,reduce,project,region:[x,y,width,height],...scope,eligible,used,...(weight&&{weight}),
      ...(reduce==='fraction'&&{above}),...(perSecond&&interval!==undefined&&{interval})};
    return {value:{at,value,...(cut&&{cut:true}),detail},unit:reduce==='fraction'?'1':perSecond?'art-px/s':unit};
  }
  return {soundMeasurements,motionControls,sampleMotionControls,measureRender};
}
