import {check,integer,number,coordinate,numbers,radialTables} from './geometry-spectral.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

const channels=Object.freeze(['signed','quadrature','magnitude','phase','energy']);
const pair=channel=>channel==='signed'||channel==='quadrature';
const record=v=>v!=null&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const tuple=(v,n,test=Number.isFinite)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(test);
const point=([x,y,z=0])=>({x,y,z});
const vector=({x,y,z},n)=>[x,y,z].slice(0,n).map(numberValue);

function controls(raw,index,defaultHz=0){
  check(record(raw),'each mode needs a record');
  const {id='mode-'+(index+1),amplitude=1,phase=0,frequency=defaultHz}=raw;
  check(typeof id==='string'&&/^[\w.-]{1,64}$/.test(id)&&coordinate(amplitude)&&coordinate(frequency)&&coordinate(phase),
    'mode needs a valid ID and bounded amplitude, frequency and phase');
  return {id,frequency,amplitude,phase};
}
function driveMode({info},drive){
  const {amplitude,frequency,phase,id,kind}=info;
  const value=drive&&Object.hasOwn(drive,id)?drive[id]:1;
  const {gain=1,phase:shift=0}=typeof value==='number'?{gain:value}:value??{};
  check((typeof value==='number'||record(value))&&coordinate(gain)&&coordinate(shift),
    'mode drive needs finite gain and optional phase');
  return {amplitude,gain,frequency,phase,shift,traveling:kind==='traveling'};
}

function bindFrame(module,load,bounds,time,chart,modes,mix){
  const dimensions=bounds.min.length;
  const {motion,...levels}=mix;
  const voices=motion.map(part=>{
    const {mode,knots=[]}=modes[part.index];
    return {mode,knots,motion:part};
  });
  // Keep the chart, driven mode coefficients and radial interpolation
  // tables together. Only one query point changes between sample calls.
  const bind=retained(module,{chart,voices,...levels});
  const valid=p=>p.length===dimensions&&p.every(Number.isFinite);
  function details(...p){
    if(!valid(p))return null;
    const {valid:inside,...values}=bind('details')(point(p));
    return inside?numbers(values):null;
  }
  function sample(name,...p){
    return channels.includes(name)?details(...p)?.[name]??null:null;
  }
  const direction=result=>result.valid?vector(result.d,dimensions):null;
  function gradient(name,...p){
    if(!channels.includes(name)||!valid(p))return null;
    return direction(bind('gradient')(point(p),name));
  }
  function towardNodes(p,{channel='signed',limit=.1}={}){
    check(tuple(p,dimensions)&&pair(channel)&&number(limit,1e-8,1e6),
      'node attraction needs a point, scalar phase component and positive limit');
    return direction(bind('toward')(point(p),channel==='signed',limit));
  }
  function nodalLines({channel='signed',cell,maxCells=120000}={}){
    check(dimensions===2&&pair(channel),'nodal lines need a 2D signed or quadrature field');
    const spacing=cell??numberValue(chart.spacing),signed=channel==='signed';
    check(Number.isFinite(spacing)&&spacing>=1e-6&&integer(maxCells,1,500000),'invalid nodal spacing or work budget');
    if(bind('silent')(signed))return Object.freeze([]);
    const level=bind('level');
    return load('KIT.procedural.contours.march')((x,y)=>{
      const hit=level({x,y,z:0},signed);
      return hit.valid?numberValue(hit.value):null;
    },{bounds,cell:spacing,maxCells});
  }
  function source(name,{bounds:world,project,units=null}={}){
    check(channels.includes(name)&&(dimensions===3?project===undefined&&world===undefined:world&&typeof project==='function'),
      'a chart source needs XYZ bounds and a projection');
    return load('KIT.fieldViews.source')({type:'number',bounds:world??bounds,units,sample(x,y,z){
      const p=project?project([x,y,z]):[x,y,z];
      return tuple(p,dimensions)?sample(name,...p):null;
    }});
  }
  function outputs(){
    const specs=Object.fromEntries(channels.map(key=>[key,key==='phase'?{units:'rad',range:[-Math.PI,Math.PI]}:{}]));
    return load('KIT.fieldOutputs.create')({bounds,channels:specs,sample:details,sampleChannel:sample});
  }
  return Object.freeze({time,dimensions,bounds,channels,details,sample,gradient,towardNodes,nodalLines,source,outputs});
}

export function waves(module,spectral,data,load){
  const I=module.functions,radial=radialTables(spectral);
  function domain({min,max},dimensions){
    check(tuple(min,dimensions,coordinate)&&tuple(max,dimensions,coordinate)&&min.every((v,i)=>max[i]-v>=1e-5),
      'expected finite increasing chart bounds');
    return data.freeze({min:min.slice(),max:max.slice()});
  }
  function field(bounds,chart,input,create){
    check(Array.isArray(input)&&integer(input.length,1,24),'expected between 1 and 24 modes');
    const modes=Array.from(input,create),ids=new Set(modes.map(({info})=>info.id));
    check(ids.size===modes.length,'mode IDs must be unique');
    const metadata=data.freeze(modes.map(row=>row.info));
    let previous;
    function frame(time=0,{drive}={}){
      check(coordinate(time)&&(drive===undefined||record(drive)&&Object.keys(drive).every(id=>ids.has(id))),
        'expected bounded time and known mode IDs in drive');
      if(drive===undefined&&previous?.time===time)return previous;
      const mix=I.mix(modes.map(row=>driveMode(row,drive)),time);
      const frame=bindFrame(module,load,bounds,time,chart,modes,mix);
      if(drive===undefined)previous=frame;
      return frame;
    }
    return Object.freeze({dimensions:bounds.min.length,bounds,modes:metadata,channels,frame});
  }
  function fourier({bounds:box,terms}={}){
    const dimensions=box?.min?.length??2;
    check([2,3].includes(dimensions),'Fourier fields need two or three chart dimensions');
    const bounds=domain(box??{min:[0,0],max:[1,1]},dimensions);
    const chart=I.chart(point(bounds.min),point(bounds.max),dimensions,false);
    return field(bounds,chart,terms,(term,index)=>{
      const base=controls(term,index),{cycles,spatialPhase=0,kind='traveling'}=term;
      check(tuple(cycles,dimensions,n=>number(n,-128,128))&&coordinate(spatialPhase)&&
        ['traveling','standing'].includes(kind),'Fourier terms need bounded chart cycles and a traveling or standing kind');
      const mode=I.fourier(chart,point(cycles),spatialPhase,kind==='traveling');
      return {mode,info:{...base,cycles:cycles.slice(),spatialPhase,kind}};
    });
  }
  function membrane({shape='rectangle',bounds:box,center=[0,0],radius=1,edge='fixed',speed=1,modes}={}){
    check(['rectangle','disk'].includes(shape)&&['fixed','free'].includes(edge)&&number(speed,1e-5,1e5),
      'invalid membrane shape, edge or wave speed');
    if(shape==='disk'){
      check(edge==='fixed'&&tuple(center,2,coordinate)&&number(radius,1e-4,1e5)&&box===undefined,
        'disk membranes need a center and radius and a fixed edge');
      const chart=I.circular(point(center),radius);
      const bounds=domain({min:vector(chart.lo,2),max:vector(chart.hi,2)},2);
      return field(bounds,chart,modes,(raw,index)=>{
        const {m,n,angle=0}=raw??{};
        check(integer(m,0,12)&&integer(n,1,8)&&coordinate(angle),'disk mode needs bounded angular and radial indices');
        const {zero,knots}=radial(m,n);
        const mode=I.disk(chart,m,angle,zero,speed),naturalFrequency=numberValue(mode.natural);
        const info=controls(raw,index,naturalFrequency);
        return {mode,knots,info:{...info,m,n,angle,root:zero,naturalFrequency,kind:'standing'}};
      });
    }
    const bounds=domain(box??{min:[0,0],max:[1,1]},2);
    const fixed=edge==='fixed',minimum=fixed?1:0;
    const chart=I.chart(point(bounds.min),point(bounds.max),2,fixed);
    return field(bounds,chart,modes,(raw,index)=>{
      const {m,n}=raw??{};
      check(integer(m,minimum,64)&&integer(n,minimum,64),'rectangle mode needs valid half-wave indices');
      const mode=I.rectangular(chart,m,n,speed),naturalFrequency=numberValue(mode.natural);
      const info=controls(raw,index,naturalFrequency);
      return {mode,info:{...info,m,n,naturalFrequency,kind:'standing'}};
    });
  }
  return {fourier,membrane};
}
