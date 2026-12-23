import {numberValue as num} from './numeric-values.mjs';
import {point,xyz} from './geometry-values.mjs';
import {flowMethods} from './portworld-flow.mjs';
import {durability} from './portworld-durability.mjs';
import {acousticRoutes} from './portworld-acoustic.mjs';
import {events} from './portworld-events.mjs';
import {worldData} from './portworld-data.mjs';
import {storage} from './portworld-storage.mjs';
import {causality} from './portworld-causal.mjs';
import {simulation} from './portworld-forecast.mjs';
import {installPhysics} from './portworld-physics.mjs';
import {installState} from './portworld-state.mjs';
import {installDynamics} from './portworld-dynamics.mjs';
import {installReview} from './portworld-review.mjs';
import {installScene} from './portworld-scene.mjs';
import {installAgents} from './portworld-agents.mjs';
import {installMaterial} from './portworld-material.mjs';
import {installComparison} from './portworld-compare.mjs';

const check=(ok,message)=>{if(!ok)throw Error(message)};
const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);

const unpack=v=>xyz(v).map(num);

export function install(studio){
  installCore(studio);
  installPhysics(studio);
  installState(studio);
  installDynamics(studio);
  installReview(studio);
  installScene(studio);
  installAgents(studio);
  installMaterial(studio);
  installComparison(studio);
}

export function installCore({ink,provide,original}){
  const I=ink('portworld_core');
  function publish(group,methods,partial=[]){
    for(const [name,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+name,fn,{partial:partial.includes(name)});
  }
  const finite=x=>typeof x==='number'&&I.finite(x);
  const nonnegative=x=>typeof x==='number'&&I.nonnegative(x);
  const positive=x=>typeof x==='number'&&I.positive(x);
  const vector=(v,n=3)=>Array.isArray(v)&&v.length===n&&v.every(finite);
  const safeKey=s=>typeof s==='string'&&I.safe_key(s);
  const id=s=>typeof s==='string'&&I.identifier(s);
  function fields(v,keys){
    if(!record(v))return false;
    const names=Object.keys(v);
    if(!names.length)return true;
    if(!Array.isArray(keys))return names.every(k=>keys.includes(k));
    return I.allowed(names,keys.filter(k=>typeof k==='string'));
  }
  const data=worldData(I,{check,safeKey,finite});
  publish('data',{vector,safeKey,id,...data},['copy','equal']);
  const agents=storage(I,{original,check,record,id,finite,equal:data.equal});
  publish('agentStorage',agents,
    ['rows','edit','get','view','legacyState']);
  const runnable=book=>!!book&&I.runnable(!!book.active,book.active?0:book.paused.length,
    book.active||book.paused.length?0:book.queue.length);
  publish('agentOrders',{runnable});
  const committed=events(I,{original,check,record,id});
  publish('committedEvents',committed,['stream','context','read']);
  publish('causality',causality(I,{original,check,record,id,fields,data,branchAt:committed.branchAt}),
    ['initial','begin','trace']);
  publish('enclosedFlow',flowMethods(I),['air','exchange']);
  const unitTolerance=n=>nonnegative(n)&&I.ordered(n,1);
  const norm=v=>num(I.norm(Array.from(v,x=>+x)));
  function solveVector(v,n,label){
    check((Array.isArray(v)||ArrayBuffer.isView(v)&&typeof v.length==='number')&&v.length===n,label+' needs '+n+' entries');
    for(let i=0;i<n;i++)check(finite(v[i]),'Non-finite '+label+' entry '+i);
    return v;
  }
  function controls(options,b){
    const {absoluteTolerance=0,relativeTolerance=1e-10,maxWork=40000000}=options;
    check(nonnegative(absoluteTolerance)&&unitTolerance(relativeTolerance)&&Number.isSafeInteger(maxWork)&&
      I.inside(maxWork,1,250000000),'Invalid solve tolerances or work limit');
    const scale=norm(b),threshold=num(I.threshold(absoluteTolerance,relativeTolerance,scale));
    let used=0;
    return {threshold,
      fits(count){return I.fits(used,count,maxWork)},
      take(count){
        if(I.exceeds(used,count,maxWork))return false;
        used=num(I.add(used,count));
        return true;
      },
      evidence(){return {used,limit:maxWork}},
      residual(absolute,row,signed){
        const ratio=scale>0?num(I.divide(absolute,scale)):null;
        return {absolute,relative:finite(ratio)?ratio:null,threshold,row,signed};
      }
    };
  }
  function solve(method,system,options){
    const {absoluteTolerance:absolute=0,relativeTolerance:relative=1e-10,maxWork:limit=40000000}=options;
    check(nonnegative(absolute)&&unitTolerance(relative)&&Number.isSafeInteger(limit)&&I.inside(limit,1,250000000),
      'Invalid solve tolerances or work limit');
    const {pivotTolerance:pivot=1e-14}=options;
    check(unitTolerance(pivot),'Invalid pivot tolerance');
    const run=system.band?I.banded:I.dense;
    const {x,status,used,steps,swaps,absolute:error,relative:ratio,threshold,row,signed}=run(system,{absolute,relative,limit,pivot});
    const converged=status==='converged';
    const residual=converged||status==='residual'?
      {absolute:error,relative:ratio<0?null:ratio,threshold:num(threshold),row,signed}:null;
    return {method,size:system.b.length,status,converged,solution:x.length?Float64Array.from(x):null,residual,
      work:{used,limit,steps,pivotSwaps:swaps}};
  }
  function dense(matrix,b,options={}){
    const n=b?.length;
    check(Number.isSafeInteger(n)&&I.inside(n,1,512)&&Array.isArray(matrix)&&matrix.length===n,
      'Dense solve requires a square matrix of up to 512 rows');
    solveVector(b,n,'right-hand side');
    for(const row of matrix)solveVector(row,n,'dense row');
    return solve('dense',{a:matrix.flatMap(row=>Array.from(row)),b:Array.from(b),lower:[],upper:[],band:false},options);
  }
  function tridiagonal(matrix,b,options={}){
    const n=b?.length;
    check(Number.isSafeInteger(n)&&I.inside(n,1,65536),'Tridiagonal solve supports 1–65536 rows');
    solveVector(b,n,'right-hand side');
    const lower=solveVector(matrix?.lower,n-1,'lower diagonal');
    const diagonal=solveVector(matrix?.diagonal,n,'main diagonal');
    const upper=solveVector(matrix?.upper,n-1,'upper diagonal');
    return solve('tridiagonal',{a:Array.from(diagonal),b:Array.from(b),lower:Array.from(lower),upper:Array.from(upper),band:true},options);
  }
  publish('directSolvers',{norm,vector:solveVector,tolerance:nonnegative,unitTolerance,controls,dense,tridiagonal});
  function interval(time,dt){
    const end=typeof time==='number'&&typeof dt==='number'?I.interval(time,dt):-1;
    check(end>=0,'Invalid boundary time interval');
    return end;
  }
  function tape(definition){
    if(finite(definition))return {value:()=>definition,integral:(a,b)=>num(I.constant_area(+a,+b,definition))};
    check(record(definition),'Boundary signal must be a level, keys, or pulse');
    if(definition.kind==='pulse'){
      const {at,duration,amplitude,shape='hann'}=definition;
      check(fields(definition,['kind','at','duration','amplitude','shape'])&&nonnegative(at)&&positive(duration)&&
        I.interval(at,duration)>=0&&finite(amplitude)&&['hann','box'].includes(shape),'Invalid boundary pulse');
      const hann=shape==='hann';
      return {value:t=>num(I.pulse(+t,at,duration,amplitude,hann)),
        integral:(a,b)=>num(I.pulse_area(+a,+b,at,duration,amplitude,hann))};
    }
    const {keys,interpolation='linear',outside='hold'}=definition;
    check(fields(definition,['keys','interpolation','outside'])&&Array.isArray(keys)&&keys.length>=1&&keys.length<=4096&&
      ['linear','step'].includes(interpolation)&&['hold','zero'].includes(outside),'Invalid boundary signal keys');
    const rows=Array.from(keys,(row,i)=>{
      check(fields(row,['time','value'])&&nonnegative(row.time)&&finite(row.value)&&(!i||row.time>keys[i-1].time),
        'Boundary signal keys must be finite and strictly increasing');
      return {time:row.time,value:row.value};
    });
    const linear=interpolation==='linear',sums=I.prefix(rows,linear).map(num);
    check(sums.every(finite),'Boundary signal integral exceeded numeric range');
    const tape={keys:rows,sums,linear,hold:outside==='hold'};
    return {value:t=>num(I.value_at(tape,+t)),integral:(a,b)=>num(I.integral(tape,+a,+b))};
  }
  publish('boundarySignals',{fields,finite,nonnegative,positive,interval,tape});

  function bounds(value,dimensions=3){
    check(record(value)&&vector(value.min,dimensions)&&vector(value.max,dimensions)&&
      value.min.every((n,i)=>I.ordered(n,+value.max[i])),'Invalid world bounds');
    return value;
  }
  function patchList(source,dimensions=3){
    check(Array.isArray(source)&&source.length<=4096,'Expected a bounded list of field regions');
    for(const row of source){
      bounds(row.bounds,dimensions);
      check(finite(row.value),'A field region needs a finite value');
    }
    return source;
  }
  const zone=(p,box)=>!box||p.every((x,i)=>I.inside(+x,+box.min[i],+box.max[i]));
  function regions(source,p,base=0){
    const entries=Array.from(source),index=I.last_region(entries.map(row=>zone(p,row.bounds)));
    return index===entries.length?base:entries[index].value;
  }
  publish('fields',{bounds,patchList,zone,regions});

  const zero=[0,0,0],bounded=(x,lo,hi)=>finite(x)&&I.inside(x,lo,hi);
  const {commands,layer,markers,visible,population}=simulation(I,{check,id,record,bounded,count:agents.count});
  publish('forecast',{commands,layer});
  publish('actionWindows',{markers});
  publish('eventVisualEffects',{visible});
  publish('aggregatePopulation',{population});
  publish('durability',durability(I,{check,record,fields,bounded,finite,vector}),['beam']);
  const acousticPoint=p=>vector(p)&&p.every(x=>bounded(x,-1e6,1e6));
  const spectrum=(v,max)=>vector(v)&&v.every(x=>bounded(x,0,max));
  const gain=db=>num(I.amplitude(db));
  const defaults={
    air:{speed:343,loss:[.002,.008,.04],interfaceLoss:zero},
    water:{speed:1480,loss:[.006,.02,.08],interfaceLoss:[22,30,42]},
    vacuum:{blocked:true,speed:1,loss:zero,interfaceLoss:zero}
  };
  function materials(input){
    check(record(input)&&Object.keys(input).length<=32,'Invalid acoustic media profiles');
    const catalog=new Map(Object.entries(defaults));
    for(const [name,spec] of Object.entries(input)){
      const error='Invalid acoustic medium '+name;
      check(id(name)&&fields(spec,['speed','loss','interfaceLoss','blocked']),error);
      const {speed=343,loss=zero,interfaceLoss=zero,blocked=false}={...defaults[name],...spec};
      check(bounded(speed,1,10000)&&spectrum(loss,100)&&spectrum(interfaceLoss,200)&&typeof blocked==='boolean',error);
      catalog.set(name,{speed,loss,interfaceLoss,blocked});
    }
    return catalog;
  }
  function openingStyle(spec,key){
    const error='Invalid acoustic opening settings '+key;
    check(fields(spec,['at','fromAt','toAt','openLossDb','closedLossDb','sealed']),error);
    const {at,fromAt,toAt,openLossDb=[.1,.35,1.2],closedLossDb=[18,32,52],sealed=false}=spec;
    check([at,fromAt,toAt].every(p=>p===undefined||acousticPoint(p))&&spectrum(openLossDb,200)&&
      spectrum(closedLossDb,240)&&closedLossDb.every((x,i)=>I.ordered(+openLossDb[i],x))&&typeof sealed==='boolean',error);
    return {at,fromAt,toAt,openLossDb,closedLossDb,sealed,openGain:openLossDb.map(gain),
      closedGain:sealed?zero:closedLossDb.map(gain)};
  }
  function junction(a,b){
    if(a&&b)return [0,1,2].map(i=>num(I.junction(a.min[i],a.max[i],b.min[i],b.max[i])));
    const box=a??b;
    return [0,1,2].map(i=>i===2?box.max[i]:num(I.junction(box.min[i],box.max[i],box.min[i],box.max[i])));
  }
  function mouth(at,box,port){
    if(!box)return at;
    return at.map((x,i)=>i===1&&port?num(I.mouth(x,port.sill,port.crown)):num(I.mouth(x,box.min[i],box.max[i])));
  }
  function compile(geometry,styles){
    check(record(geometry),'Invalid acoustic topology');
    const {rooms,exterior=[],openings}=geometry;
    check(Array.isArray(rooms)&&rooms.length>0&&rooms.length<=96&&Array.isArray(exterior)&&exterior.length<=32&&
      Array.isArray(openings)&&openings.length<=256,'Invalid acoustic topology');
    const cells=rooms.map(row=>{
      check(record(row)&&id(row.id),'Invalid acoustic room');
      const box=bounds(row.bounds);
      check(acousticPoint(box.min)&&acousticPoint(box.max)&&box.min.every((x,i)=>x<box.max[i]),'Invalid acoustic room bounds');
      return {name:row.id,box,nodes:[]};
    });
    for(const name of exterior){
      check(id(name),'Invalid acoustic exterior');
      cells.push({name,box:null,nodes:[]});
    }
    const lookup=new Map(cells.map((cell,i)=>[cell.name,i])),names=new Set(),nodes=[];
    check(lookup.size===cells.length,'Duplicate acoustic room');
    const portals=openings.map((row,i)=>{
      const from=lookup.get(row.from),to=lookup.get(row.to);
      check(id(row.id)&&!names.has(row.id)&&from!==undefined&&to!==undefined&&from!==to&&
        (cells[from].box||cells[to].box),'Invalid acoustic opening '+row.id);
      names.add(row.id);
      const style=styles.get(row.id)??openingStyle({},row.id);
      const at=style.at??row.at??junction(cells[from].box,cells[to].box);
      check(acousticPoint(at),'Invalid acoustic opening position '+row.id);
      for(const [room,position,port] of [[from,style.fromAt,row.fromPort],[to,style.toAt,row.toPort]]){
        const cell=cells[room],box=cell.box;
        if(port)check(record(port)&&box&&bounded(port.sill,box.min[1],box.max[1])&&bounded(port.crown,port.sill,box.max[1])&&
          port.sill<port.crown,'Invalid acoustic opening span '+row.id);
        cell.nodes.push(nodes.length);
        nodes.push({point:mouth(position??at,box,port),room,portal:i});
      }
      return {id:row.id,style};
    });
    for(const key of styles.keys())check(names.has(key),'Unknown acoustic opening '+key);
    function locate(at,hint){
      for(let i=0;i<rooms.length;i++){
        const {box,name}=cells[i];
        if(at.every((x,k)=>I.contains(+x,box.min[k],box.max[k])))return hint===undefined||hint===name?i:-1;
      }
      const named=lookup.get(hint??'outside');
      return named!==undefined&&zone(at,cells[named].box)?named:-1;
    }
    return {geometry,cells,nodes,portals,locate,rooms:rooms.length};
  }
  const propagation=acousticRoutes(I,{check,bounded,finite});
  publish('acousticPropagation',{point:acousticPoint,materials,openingStyle,compile,propagation},['compile','propagation']);

  const format='ink-studio/contact-sample';
  const tangent=(v,n)=>unpack(I.tangent(point(v),point(n)));
  const convert=(v,dt,inverse)=>unpack(I.convert(point(v),dt,inverse));
  const eventFormat='ink-studio/event-time';
  function timeOf(timing){
    if(timing?.format!==eventFormat)return undefined;
    const {time,deliveryTime=time,sample=0,fraction=0}=timing;
    check(record(timing)&&[time,deliveryTime,sample,fraction].every(x=>typeof x==='number')&&
      I.stamp(time,deliveryTime,sample,fraction),'Invalid timed event');
    return time;
  }
  function sample(row,{time=timeOf(row?.timing),sample,fraction}={}){
    const {kind,point:p,normal:axis,slip=zero,impulse,force,interval,source,target,track,phase='contact',
      pointBasis='authored',forceBasis='interval-average'}=row??{};
    const length=vector(axis)?num(I.magnitude(point(axis))):0;
    const label=v=>v===undefined||typeof v==='string'&&v.length>0&&v.length<=256;
    check(record(row)&&(row.format===undefined||row.format===format&&row.version===1)&&
      ['impact','pluck','bow','scrape','chatter'].includes(kind)&&vector(p)&&positive(length)&&vector(slip)&&
      (vector(impulse)||vector(force))&&(impulse===undefined||vector(impulse))&&(force===undefined||vector(force))&&
      positive(interval)&&nonnegative(time)&&[source,target,track].every(label)&&['contact','onset','tooth'].includes(phase)&&
      ['authored','ground','surface','overlap'].includes(pointBasis)&&['interval-average','step-average'].includes(forceBasis),
      'Invalid contact sample');
    const normal=convert(axis,length,true),velocity=tangent(slip,normal);
    const measured=impulse??convert(force,interval,false),load=force??convert(impulse,interval,true);
    check(vector(measured)&&vector(load)&&vector(velocity)&&measured.every((x,i)=>I.consistent(x,load[i],interval)),
      'Contact impulse and average force disagree');
    const timing={format:eventFormat,time,...(sample!==undefined&&{sample}),...(fraction!==undefined&&{fraction})};
    // Copy vectors before registering the immutable result in Studio's private WeakSet.
    const copy=(v,key)=>Array.from(v,(x,i)=>{
      check(finite(x),'$.'+key+'['+i+']: expected finite JSON data');
      return x;
    });
    const result={format,version:1,kind,phase,point:copy(p,'point'),normal,slip:velocity,
      impulse:copy(measured,'impulse'),force:copy(load,'force'),interval,pointBasis,forceBasis,
      ...(source!==undefined&&{source}),...(target!==undefined&&{target}),...(track!==undefined&&{track}),timing};
    timeOf(timing);
    return original('KIT.procedural.data.freeze')(result);
  }
  function impactTrack(row,{duration=0}={}){
    const hit=sample(row);
    check(hit.kind==='impact'&&nonnegative(duration),'Impact track needs an impact and nonnegative duration');
    return {kind:'impact',at:hit.timing.time,point:hit.point,normal:hit.normal,slip:hit.slip,impulse:hit.impulse,duration};
  }
  publish('contactSamples',{tangent,sample,impactTrack},['sample','impactTrack']);
}
