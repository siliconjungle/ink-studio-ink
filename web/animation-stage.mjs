import {numberValue} from './numeric-values.mjs';

const initialStamp=()=>({frame:-1,epoch:-1});
function painting(I,st){
  const {D,N,rows,base}=st,flags=new Uint8Array(N),queue=new Int32Array(N),rgba=[0,0,0,0];
  let count=0;
  st.touch=id=>{rows[id>>9]=1;};
  st.repaint=id=>{
    if(!flags[id]){flags[id]=1;queue[count++]=id;}
  };
  st.repaintAll=ids=>{
    for(let i=0;i<ids.length;i++)st.repaint(ids[i]);
  };
  function paint(index){
    const id=queue[index],offset=id*16;
    flags[id]=0;
    const raw=I.unpack(+base[offset+7]);
    rgba[0]=numberValue(raw.x);rgba[1]=numberValue(raw.y);rgba[2]=numberValue(raw.z);rgba[3]=base[offset+3];
    for(const painter of st.painters)painter.paint(id,rgba,st);
    D[offset+7]=numberValue(I.pack({x:+rgba[0],y:+rgba[1],z:+rgba[2]}));
    D[offset+3]=rgba[3];
    rows[id>>9]=1;
  }
  return {get count(){return count;},paint,reset(){count=0;}};
}
function environment(I,st,V,pick,load){
  const {W}=st,sockets=st.sockets=Object.create(null);
  let source,direction,program,history;
  st.motionSettings=()=>{
    const next=W.look?.artDirection;
    if(next!==source){
      direction=load('ArtDirection.prepare')(next);
      source=next;
    }
    return Object.hasOwn(st,'motionDirection')?st.motionDirection:direction;
  };
  st.sceneWind=()=>{
    const options=st.motionEnvironment??{};
    const sampled=load('EnvironmentFrame.timeline')(W,options,0,null,load('KIT.weather.tracks'));
    const weather=load('EnvironmentFrame.opticalWeather')(W,options,sampled,options.weatherFronts!==false);
    const exposure=load('SceneExposure.settings')(W.sceneExposure,options.sceneExposure);
    const field=load('EnvironmentFrame.wind')(W,options,{...sampled,weather,exposure});
    return (x,y,z,t)=>{
      const time=options.skyTime??numberValue(I.air_time(+t,st.t0??0));
      const [vx,vz]=field.airAt(x,y,z,time).velocity;
      return [vx,0,vz];
    };
  };
  st.poke=(origin,direction)=>{
    let hit=null;
    for(const system of st.systems)if(system.poke){
      if(!hit)hit=pick(st,origin,direction);
      system.poke(hit,origin,direction,st.time,st);
    }
    return hit;
  };
  st.partOf=id=>st.rig?st.rig.bid[id]:0;
  st.socket=(name,p,part,dir)=>{sockets[name]={p,part:part||null,dir:dir||[0,1,0]};};
  st.where=name=>{
    const s=sockets[name];
    if(!s)return null;
    return s.part&&st.rig?.has(s.part)?st.rig.at(s.part,s.p):s.p;
  };
  function socketPose({socket:name}){
    const s=sockets[name];
    if(!s)return null;
    const p=st.where(name);
    const dir=s.part&&st.rig?.has(s.part)?V.sub(st.rig.at(s.part,V.add(s.p,s.dir)),p):s.dir;
    return {p,dir};
  }
  st.trackAtmosphere=next=>{
    if(next===program)return;
    program=next;
    const targets=next?.targets?.filter(target=>target.entity===undefined);
    history=targets?.length?load('KIT.atmosphere.emitters.history')(targets,next.lifetime):null;
  };
  st.atmosphereSocket=(target,time)=>history?.has(target)?history.at(target,time):socketPose(target);
  st.trackAtmosphere(W.atmosphereEmitters);
  return time=>history?.capture(time,socketPose);
}
function run(I,st,paint,capture){
  const routed=new WeakMap(),clothRoutes=new WeakMap(),cloth=[];
  const startRoute=domain=>({domain,cursor:I.route()});
  let domains=null,advance=true,previous=initialStamp();
  const stamp=()=>({frame:domains.frameId,epoch:domains.epoch});
  const assigned=system=>routed.get(system)??clothRoutes.get(system);
  st.useTimeDomains=(clocks,{advance:automatic=true}={})=>{
    if(!clocks?.read||typeof automatic!=='boolean')throw new TypeError('Expected shared time domains');
    for(const sys of st.systems){
      const route=assigned(sys);
      if(route&&!clocks.has(route.domain))throw new Error('Unknown clock '+route.domain);
    }
    for(const sys of st.systems){
      const route=assigned(sys);
      if(route)route.cursor=I.route();
    }
    domains=clocks;advance=automatic;previous=initialStamp();
    st.t0=0;
    st.W.timeDomains=clocks;
    return st;
  };
  st.clockFor=sys=>domains?.read(routed.get(sys)?.domain??'animation');
  function assign(sys,domain){
    if(typeof domain!=='string'||(domains&&!domains.has(domain)))throw new Error('Unknown system clock');
    routed.set(sys,startRoute(domain));
  }
  st.setTimeDomain=(sys,domain)=>{
    if(!st.systems.includes(sys))throw new Error('System must be installed on this stage');
    if(domain===null){routed.delete(sys);clothRoutes.delete(sys);}
    else assign(sys,domain);
    return sys;
  };
  st.add=(sys,options={})=>{
    if(options.domain!==undefined)assign(sys,options.domain);
    st.systems.push(sys);
    if(sys.independentCloth)cloth.push(sys);
    if(sys.paint)st.painters.push(sys);
    if(sys.bind)sys.bind(st);
    return sys;
  };
  function update(sys,{dt,time,clock,route}){
    if(!sys.update)return;
    if(!domains||!route){sys.update(dt,time,st,clock);return;}
    const fixed=clock.step!==null;
    const steps=fixed?clock.steps.map(({dt,time})=>({dt,time})):[];
    const plan=I.schedule(route.cursor,domains.epoch,time,clock.sampleDt,fixed,steps);
    route.cursor=plan.before;
    for(const {frame,after} of plan.updates){
      sys.update(frame.dt,frame.time,st,clock);
      // A failing callback must not consume its tick. Earlier successful
      // ticks on this route remain committed when the frame is retried.
      route.cursor=after;
    }
  }
  st.hasIndependentCloth=()=>cloth.length>0;
  st.advanceCloth=(dt,time)=>{
    for(const sys of cloth){
      if(!domains){
        sys.update(dt,numberValue(I.cloth(+time,+st.t0)),st);
        continue;
      }
      let route=assigned(sys);
      if(!route){route=startRoute('animation');clothRoutes.set(sys,route);}
      const clock=domains.read(route.domain);
      update(sys,{route,clock,dt:clock.sampleDt,time:clock.sampleTime});
    }
  };
  function tick(clock){
    return I.sampled(previous,stamp(),clock.sampleDt,clock.sampleTime);
  }
  st.update=(dt,time,{separateCloth=false}={})=>{
    const sceneTime=time;
    let frame;
    if(domains){
      if(advance)domains.advance(dt);
      frame=tick(domains.read('animation'));
    }else{
      if(st.t0===undefined)st.t0=time;
      frame=I.local(+dt,+time,+st.t0);
    }
    dt=numberValue(frame.dt);time=numberValue(frame.time);
    st.time=time;st.dt=dt;
    function context(sys){
      const route=routed.get(sys)??(domains&&sys.independentCloth?clothRoutes.get(sys):undefined);
      const clock=domains&&domains.read(route?.domain??'animation');
      return {route,clock,...(clock?tick(clock):{dt,time})};
    }
    let loop=I.begin(st.systems.length);
    while(true){
      const {kind,index,next}=I.next(loop,st.systems.length,paint.count);
      loop=next;
      if(kind===5)break;
      if(kind===2){paint.paint(index);continue;}
      if(kind===3){paint.reset();continue;}
      const sys=st.systems[index];
      if(kind===0){
        const c=context(sys);
        if(sys.pre)sys.pre(c.dt,c.time,st,c.clock);
      }else if(kind===1){
        if(!separateCloth||I.step_enabled(true,!!sys.independentCloth))update(sys,context(sys));
      }else if(sys.post){
        const c=context(sys);
        sys.post(c.dt,c.time,st,c.clock);
      }
    }
    capture(domains?domains.read('animation').sampleTime:sceneTime);
    if(domains)previous=stamp();
    return true;
  };
}
export function stages(I,raised,V,pick,load){
  function stage(W){
    load('KIT.seed')(raised.stage_seed({count:W.count}));
    const D=W.data,N=W.count,base=Float32Array.from(D),rows=new Uint8Array(Math.ceil(N/512));
    const st={W,D,N,base,rows,systems:[],painters:[],time:0,stateful:true,start:0,count:N,kick:null,grade:null,parts:null};
    const paint=painting(I,st),capture=environment(I,st,V,pick,load);
    run(I,st,paint,capture);
    W.anim=st;
    return st;
  }
  function palIndex(st){
    const palette=I.palette(Array.from(st.W.pal,Number)),out=new Uint8Array(st.N);
    for(let first=0;first<st.N;first+=512){
      const colors=Array.from({length:Math.min(512,st.N-first)},(_,i)=>st.base[16*(first+i)+7]);
      out.set(I.indices(palette,colors),first);
    }
    return out;
  }
  return {stage,palIndex};
}
