import {point,xyz,rows} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const pageSize=256,zero={x:0,y:0,z:0};
const vector=p=>(Array.isArray(p)||ArrayBuffer.isView(p))&&p.length===3&&Array.from(p).every(Number.isFinite);
const finite=(value,name)=>{if(!Number.isFinite(value))throw new RangeError(name+' must be finite');return value;};
const positive=n=>Number.isFinite(n)&&n>0;
const read=(data,i)=>({x:data[i],y:data[i+1],z:data[i+2]});
const legAt=(tape,id)=>{
  const i=id*6;
  return {start:tape[i],end:tape[i+1],from:tape[i+2],to:tape[i+3],v:tape[i+4],a:tape[i+5]};
};
// A lookup sends the page heads and one page to the compiled backend.
// A route can contain 200,000 samples and is queried for every vehicle.
function bracket(I,count,get){
  const heads=[];
  for(let i=0;i<count;i+=pageSize)heads.push(get(i));
  return value=>{
    const start=I.bracket(heads,value)*pageSize;
    const page=Array.from({length:Math.min(pageSize,count-start)},(_,i)=>get(start+i));
    return start+I.bracket(page,value);
  };
}
function normalized(I,v,label){
  const result=vector(v)&&I.normalize(point(v));
  if(!result.valid)throw new RangeError(label+' needs a finite nonzero vector');
  return result.axis;
}
function pathGeometry(I,path,grid,initialUp,orientation,bank){
  function position(d){
    const f=path.at(d);
    if(!vector(f?.p))throw new RangeError('Path must return finite positions');
    return Array.from(f.p);
  }
  function geometry(d){
    const query=I.query(grid,d),p=position(query.at);
    const tangent=I.tangent(point(position(query.before)),point(position(query.after)));
    const tan=tangent.valid?tangent.axis:normalized(I,path.at(d).tan,'Path tangent');
    return {p,tan:xyz(tan)};
  }
  const distances=I.spacing(grid.samples+1,0,grid.pitch),packed=new Float64Array(distances.length*6);
  const basis=i=>({tan:read(packed,6*i),up:read(packed,6*i+3)});
  for(let start=0;start<distances.length;start+=pageSize){
    const tangents=distances.slice(start,start+pageSize).map(d=>point(geometry(d).tan));
    const previous=start?basis(start-1):{up:initialUp,tan:zero};
    const normals=I.axes(previous,tangents,start===0);
    for(let i=0;i<tangents.length;i++){
      const k=(start+i)*6;
      packed.set(xyz(tangents[i]),k);
      packed.set(xyz(normals[i]),k+3);
    }
  }
  const twist=grid.closed?I.twist(basis(0),basis(grid.samples)):0;
  if(!Number.isFinite(bank)&&typeof bank!=='function'&&(!bank||typeof bank!=='object'))
    throw new RangeError('Bank must be radians, a callback or automatic bank controls');
  if(typeof bank==='object'&&(!Number.isFinite(bank.gain??1)||!positive(bank.limit??.5)||!positive(bank.lookAhead??.5)))
    throw new RangeError('Automatic banking needs finite gain and positive limit and lookAhead');
  function frame(distance){
    const d=I.distance(grid,finite(distance,'Route distance')),f=geometry(d);
    const {index,t}=I.lookup(grid,d);
    const vertical=I.vertical(grid,d,t,point(f.tan),basis(index),basis(index+1),twist,initialUp,orientation==='upright');
    let angle=typeof bank==='function'?bank(d,f):bank;
    if(typeof bank==='object'){
      const next=geometry(I.ahead(d,bank.lookAhead??.5));
      angle=I.automatic(point(f.tan),point(next.tan),vertical,bank.gain??1,bank.limit??.5);
    }
    const result=I.bank(point(f.tan),vertical,finite(angle,'Route bank'));
    return {...f,right:xyz(result.right),up:xyz(result.up),matrix:rows(result.matrix)};
  }
  return {geometry,frame,distances};
}
function schedule(I,grid,path,options,speed,acceleration,mode,maxSamples){
  const {length,closed}=grid;
  const sections=(options.sections??[]).map(({from,to,speed})=>{
    if(!Number.isFinite(from)||!Number.isFinite(to)||from<0||to>length||from>=to||!positive(speed))
      throw new RangeError('Speed sections need increasing route distances and a positive speed');
    return {from,to,speed};
  });
  const stops=new Map();
  for(const stop of options.stops??[]){
    if(!Number.isFinite(stop.at)||stop.at<0||stop.at>length||!Number.isFinite(stop.duration)||stop.duration<0)
      throw new RangeError('Stops need a route distance and nonnegative duration');
    const at=closed&&stop.at===length?0:stop.at;
    if(stops.has(at))throw new RangeError('Route stops must have distinct distances');
    stops.set(at,stop.duration);
  }
  const nodes=new Set(path.distances),stopped=d=>stops.has(d)||!!(closed&&d===length&&stops.has(0));
  for(const s of sections){nodes.add(s.from);nodes.add(s.to);}
  for(const d of stops.keys())nodes.add(d);
  const ordered=()=>Array.from(nodes).sort((a,b)=>a-b);
  let distances=ordered();
  if(stops.size){
    const mid=I.middle(distances);
    for(let i=1;i<distances.length;i++)if(stopped(distances[i-1])&&stopped(distances[i]))nodes.add(mid[i-1]);
    distances=ordered();
  }
  const count=distances.length;
  if(count>maxSamples)throw new RangeError('Route sections and stops exceed sampling budget');
  const middle=I.middle(distances),speeds=middle.map(at=>{
    const value=typeof speed==='function'?speed(at,path.geometry(at)):speed;
    if(!positive(value))throw new RangeError('Route speed sampler must return a positive finite speed');
    return value;
  });
  const caps=I.velocities(distances,middle,speeds,sections,distances.map(stopped),acceleration,closed);
  const tape=new Float64Array(6*(count+stops.size)),moving=new Uint32Array(count-1);
  const arrival=new Float64Array(count),departure=new Float64Array(count);
  let duration=0,legs=0,times=0,spans=0;
  for(let start=0;start<count-1;start+=pageSize){
    const end=Math.min(count,start+pageSize+1),page=distances.slice(start,end);
    const waits=page.map((d,i)=>closed&&start+i===count-1?0:stops.get(d)??0);
    const result=I.page(duration,page,caps.slice(start,end),waits,start===0);
    if(!result.valid)throw new RangeError('Route has an unreachable stopped span');
    for(const q of result.legs){
      if(q.to>q.from)moving[spans++]=legs;
      tape.set([q.start,q.end,q.from,q.to,q.v,q.a],legs++*6);
    }
    for(const stop of result.stops){arrival[times]=stop.arrival;departure[times++]=stop.departure;}
    duration=result.duration;
  }
  const byDistance=bracket(I,count,i=>distances[i]),byTime=bracket(I,legs,i=>tape[i*6]);
  const cycle=I.cycle(duration,length,mode,stops.get(0)??0,stops.get(length)??0);
  function timeAtDistance(distance,{departure:leave=false}={}){
    finite(distance,'Event distance');
    if(distance<0||distance>length)throw new RangeError('Event distance lies outside the route');
    const id=byDistance(distance);
    if(distances[id]===distance)return (leave?departure:arrival)[id];
    return I.invert(legAt(tape,moving[Math.min(id,spans-1)]),distance);
  }
  function state(time){
    const clock=I.clock(cycle,finite(time,'Route time'));
    return I.state(cycle,clock,time,legAt(tape,byTime(clock.time)));
  }
  return {cycle,timeAtDistance,state};
}
function routeEvents(I,E,cycle,timeAtDistance){
  function phases(events,offset){
    finite(offset,'Vehicle offset');
    if(!Array.isArray(events)||events.length>10000)throw new RangeError('Events must be a bounded array');
    const ids=new Set(),defs=[];
    for(const event of events){
      if(!event||!Number.isFinite(event.at)||event.at<0||event.at>cycle.length||event.id!==undefined&&ids.has(event.id))
        throw new RangeError('Events need route distances and distinct optional IDs');
      if(event.id!==undefined)ids.add(event.id);
      const site=I.site(cycle,event.at,offset);
      if(site.forward)defs.push({event,phase:timeAtDistance(site.at),reverse:false});
      if(site.reverse)defs.push({event,phase:I.reverse(cycle,timeAtDistance(site.back,{departure:true})),reverse:true});
    }
    return defs;
  }
  function eventsBetween(from,to,events,{offset=0,lead=0,maxEvents=10000}={}){
    finite(from,'Event start');finite(to,'Event end');finite(offset,'Vehicle offset');
    if(!Number.isFinite(lead)||lead<0||!Number.isSafeInteger(maxEvents)||maxEvents<1||maxEvents>100000)
      throw new RangeError('Events need nonnegative lead and a bounded output budget');
    const defs=phases(events,offset);
    if(to<from)return [];
    const out=[];
    for(const {event,phase,reverse} of defs){
      const hits=I.hits(cycle,from,to,lead,phase,reverse,maxEvents,maxEvents-out.length);
      if(!hits.valid)throw new RangeError('Route events exceed output budget');
      for(const hit of hits.rows)out.push({...event,...hit});
    }
    return E.order(out.map(item=>item.time)).map(i=>out[i]);
  }
  function nextEvent(time,events,{offset=0,lead=0}={}){
    finite(time,'Event time');
    if(!Number.isFinite(lead)||lead<0)throw new RangeError('Event lead must be nonnegative');
    let next=null;
    for(const {event,phase,reverse} of phases(events,offset)){
      const hit=I.next(cycle,time,lead,phase,reverse,next?.time??Infinity);
      if(hit.found)next={...event,...hit.event};
    }
    return next;
  }
  return {eventsBetween,nextEvent};
}
export function routes(I,E){
  return function route(path,options={}){
    if(!path||!positive(path.length)||path.length<1e-8||typeof path.at!=='function')
      throw new RangeError('A route needs a nonempty arc-length path');
    const length=path.length,closed=options.closed??Boolean(path.closed),mode=options.mode??(closed?'loop':'once');
    const step=options.step??.1,maxSamples=options.maxSamples??30000,orientation=options.orientation??'transport';
    const initialUp=normalized(I,options.up??[0,1,0],'Route up');
    const acceleration=options.acceleration??Infinity,speed=options.speed??1;
    if(!['loop','once','pingpong'].includes(mode)||!['transport','upright'].includes(orientation)||mode==='loop'&&!closed||
      !positive(step)||!Number.isSafeInteger(maxSamples)||maxSamples<4||maxSamples>200000||
      !(positive(acceleration)||acceleration===Infinity)||!(positive(speed)||typeof speed==='function'))
      throw new RangeError('Invalid route mode, orientation, speed or sampling budget');
    const grid=I.grid(length,!!closed,step,maxSamples);
    if(!grid.valid)throw new RangeError('Route exceeds sampling budget');
    const geometry=pathGeometry(I,path,grid,initialUp,orientation,options.bank??0),{frame}=geometry;
    const {state,timeAtDistance,cycle}=schedule(I,grid,geometry,options,speed,acceleration,mode,maxSamples);
    function vehicle(time,{offset=0,wheelbase=0}={}){
      finite(offset,'Vehicle offset');
      if(!Number.isFinite(wheelbase)||wheelbase<0)throw new RangeError('Wheelbase must be nonnegative');
      const motion=state(time),mount=I.mount(motion.distance,motion.direction,offset,wheelbase),f=frame(mount.distance);
      const front=mount.wheels?point(frame(mount.front).p):zero,rear=mount.wheels?point(frame(mount.rear).p):zero;
      const view=I.vehicle(grid,motion,mount,{up:point(f.up),tan:point(f.tan)},front,rear);
      return {...motion,distance:view.distance,active:view.active,p:f.p,tan:xyz(view.tan),right:xyz(view.right),
        up:xyz(view.up),velocity:xyz(view.velocity),matrix:rows(view.matrix)};
    }
    function vehicles(time,{count=1,spacing=1,offset=0,wheelbase=0}={}){
      if(!Number.isSafeInteger(count)||count<1||count>10000||!positive(spacing))
        throw new RangeError('Vehicles need a bounded count and positive spacing');
      return I.spacing(count,finite(offset,'Vehicle offset'),spacing).map(d=>vehicle(time,{offset:numberValue(d),wheelbase}));
    }
    return {path,length,closed,mode,duration:cycle.duration,period:cycle.period,frame,state,vehicle,vehicles,timeAtDistance,
      distanceAt:t=>state(t).distance,speedAt:t=>I.velocity(state(t)),...routeEvents(I,E,cycle,timeAtDistance)};
  };
}
