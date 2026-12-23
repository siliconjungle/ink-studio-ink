import {numberValue} from './numeric-values.mjs';

const format='ink-studio/time-domains',roots=['simulation','animation','camera','interface'];
const settingKeys=['parent','rate','paused','fps','step','maxSteps','backlog','start'];
const record=v=>v&&typeof v==='object'&&!Array.isArray(v)&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const fields=(v,keys)=>record(v)&&Object.keys(v).every(k=>keys.includes(k));
const name=v=>typeof v==='string'&&/^[A-Za-z0-9_][A-Za-z0-9_.:-]{0,95}$/.test(v)&&
  !['__proto__','prototype','constructor','wall'].includes(v);
const count=n=>Number.isSafeInteger(n)&&n>=0;
const config=(s,parent=0,simulation=false)=>({parent,simulation,rate:s.rate,paused:s.paused,fps:s.fps??0,step:s.step??0,
  maxSteps:s.maxSteps,drop:s.backlog==='drop',start:s.start});
const resetFrame=clock=>({clock,first:clock.tick,limited:false,dt:0,sampleDt:0});
function check(ok,message){if(!ok)throw new TypeError('Time domains: '+message);}

function initial(I,raw={}){
  check(fields(raw,settingKeys),'unknown clock setting');
  const {parent=null,rate=1,paused=false,fps=null,step=null,maxSteps=8,backlog='retain',start=0}=raw;
  const error='invalid rate, cadence or fixed-step budget';
  check((parent===null||name(parent))&&Number.isFinite(rate)&&typeof paused==='boolean'&&
    (fps===null||Number.isFinite(fps)&&fps>0)&&(step===null||Number.isFinite(step)&&step>0)&&
    Number.isSafeInteger(maxSteps)&&['retain','drop'].includes(backlog)&&Number.isFinite(start),error);
  const settings={parent,rate,paused,fps,step,maxSteps,backlog,start};
  const prepared=I.prepare(config(settings));
  check(prepared.status!==1,error);
  check(prepared.status!==2,'fixed-step start must align to a safe tick');
  settings.start=prepared.start;
  return {settings,frame:resetFrame(prepared.clock)};
}
function topology(I,rows){
  const keys=[...rows.keys()],declared=new Map(keys.map((id,i)=>[id,i]));
  const parents=keys.map(id=>{
    const parent=rows.get(id).settings.parent;
    return parent===null?keys.length:declared.get(parent)??keys.length+1;
  });
  const graph=I.topology(parents);
  check(graph.status!==1,'clock parent depth exceeds 32');
  check(graph.status!==2,'clock parent cycle');
  if(graph.status===3)check(false,'unknown parent clock '+rows.get(keys[graph.at]).settings.parent);
  const order=graph.indices.map(i=>keys[i]),slot=new Map(order.map((id,i)=>[id,i]));
  const settings=order.map(id=>{
    const s=rows.get(id).settings;
    return config(s,slot.get(s.parent)??keys.length,id==='simulation');
  });
  return {order,slot,settings};
}

export function timeDomains(I,R,take,load){
  const time=v=>Number.isFinite(v)&&R.domain_time(v);
  function create(definition={}){
    check(fields(definition,['domains','cues']),'unknown configuration field');
    const defaults={simulation:{step:1/60},animation:{},camera:{},interface:{}},defs={...defaults};
    for(const [id,raw] of Object.entries(definition.domains??{})){
      check(name(id)&&record(raw),'invalid clock definition');
      defs[id]={...(defaults[id]??{}),...raw};
    }
    check(record(definition.domains??{})&&Object.keys(defs).length<=256,'expected at most 256 domains');
    let rows=new Map(Object.entries(defs).map(([id,raw])=>[id,initial(I,raw)])),layout=topology(I,rows);
    let wall=0,wallCompensation=0,frameId=0,epoch=0,serial=0,rates;
    const cache=new Map();
    function requireClock(id){
      check(rows.has(id),'unknown clock '+id);
      return rows.get(id);
    }
    function parseCue(raw,available){
      check(record(raw)&&name(raw.id)&&available.has(raw.domain??'animation')&&['freeze','slow'].includes(raw.type)&&
        time(raw.time)&&Number.isFinite(raw.duration)&&raw.duration>0&&raw.duration<=1e6&&
        (raw.enabled===undefined||typeof raw.enabled==='boolean'),'invalid freeze/slow cue');
      const amount=raw.type==='freeze'?0:raw.amount??.25;
      check(Number.isFinite(amount)&&amount>=0&&amount<=4,'invalid cue rate');
      return {id:raw.id,domain:raw.domain??'animation',type:raw.type,time:raw.time,duration:raw.duration,
        amount,enabled:raw.enabled??true};
    }
    check(definition.cues===undefined||Array.isArray(definition.cues)&&definition.cues.length<=1024,'invalid cue list');
    let cues=(definition.cues??[]).map(c=>parseCue(c,rows));
    check(new Set(cues.map(c=>c.id)).size===cues.length,'duplicate cue');
    const packed=()=>cues.map(c=>({domain:layout.slot.get(c.domain),time:c.time,duration:c.duration,
      amount:c.amount,enabled:c.enabled}));
    let effects=packed();
    function invalidate(){effects=packed();rates=undefined;cache.clear();}
    function read(id){
      if(cache.has(id))return cache.get(id);
      const {frame,settings}=requireClock(id),index=layout.slot.get(id);
      rates??=I.rates(layout.settings,effects,wall);
      const view=I.view(layout.settings[index],frame,index,effects,wall);
      const {time,sampleTime,tick,dropped}=frame.clock;
      const result=load('KIT.procedural.data.freeze')({id,...settings,time,sampleTime,dt:frame.dt,sampleDt:frame.sampleDt,
        tick,sampleIndex:settings.fps===null&&settings.step===null?null:view.index,steps:view.steps,
        backlogSeconds:view.backlog,droppedSeconds:dropped,limited:frame.limited,effectiveRate:numberValue(rates[index]),
        activeCues:view.active.map(i=>cues[i].id),frame:frameId,epoch});
      cache.set(id,result);
      return result;
    }
    const source=(id,i)=>({config:layout.settings[i],clock:rows.get(id).frame.clock});
    function advanceTo(end,compensation,tick=-1){
      const result=I.advance(layout.order.map(source),effects,wall,end,tick);
      check(!result.status,['','clock exceeds its time budget','fixed tick budget exceeded',
        'clock precision budget exceeded'][result.status]);
      // Commit together so an overflow in one child cannot advance a parent.
      layout.order.forEach((id,i)=>{rows.get(id).frame=result.rows[i];});
      wall=end;
      wallCompensation=compensation;
      frameId++;
      cues=result.remaining.map(i=>cues[i]);
      invalidate();
      return api;
    }
    function advanceTake(snapshot){
      const timing=take.requireFrame(snapshot),sim=source('simulation',layout.slot.get('simulation'));
      const root=rows.get('simulation').settings.parent===null,cued=cues.some(c=>c.enabled&&c.domain==='simulation');
      check(I.take_start(wall,snapshot.start),'restore time domains before seeking to an earlier take frame');
      check(I.locked(sim,wall,timing.dt,snapshot.tick,root,cued),
        'take simulation needs a matching locked root clock with retained backlog');
      return advanceTo(snapshot.start,0,snapshot.tick);
    }
    function advance(seconds){
      const next=Number.isFinite(seconds)&&I.stamp(wall,wallCompensation,seconds);
      check(next.valid,'advance needs bounded nonnegative seconds');
      return advanceTo(next.end,next.compensation);
    }
    function replace(id,next){
      const candidate=new Map(rows);
      candidate.set(id,next);
      layout=topology(I,candidate);
      rows=candidate;
      invalidate();
      return api;
    }
    function configure(id,patch){
      const row=requireClock(id),old=row.settings,{clock}=row.frame;
      check(fields(patch,settingKeys),'unknown clock setting');
      const next=initial(I,{...old,...patch}),settings=next.settings;
      if(settings.step!==old.step||settings.start!==old.start){
        check(clock.time===old.start&&clock.requested===old.start,
          'fixed step and start can only change before that clock advances');
      }else if(settings.fps!==old.fps){
        next.frame={...row.frame,sampleDt:0,clock:{...clock,phase:clock.sampleTime,
          sampleTime:settings.fps===null?clock.time:clock.sampleTime}};
      }else next.frame=row.frame;
      return replace(id,next);
    }
    function cue(raw){
      check(cues.length<1024,'cue budget exceeded');
      const parsed=parseCue(raw,rows);
      check(!cues.some(c=>c.id===parsed.id),'duplicate cue '+parsed.id);
      cues.push(parsed);
      invalidate();
      return api;
    }
    function snapshot(){
      return {format,version:1,wall,wallCompensation,frame:frameId,serial,
        domains:Object.fromEntries([...rows].map(([id,row])=>[id,{settings:{...row.settings},...row.frame.clock}])),
        cues:cues.map(c=>({...c}))};
    }
    const baseline=snapshot();
    function restore(saved){
      check(record(saved)&&saved.format===format&&saved.version===1&&time(saved.wall)&&
        Number.isFinite(saved.wallCompensation??0)&&record(saved.domains)&&Object.keys(saved.domains).length<=256&&
        roots.every(id=>Object.hasOwn(saved.domains,id))&&count(saved.frame)&&count(saved.serial)&&Array.isArray(saved.cues)&&
        saved.cues.length<=1024,'invalid checkpoint');
      const candidate=new Map(Object.entries(saved.domains).map(([id,r])=>{
        check(name(id)&&record(r),'invalid clock checkpoint');
        const {settings}=initial(I,r.settings);
        const clock={time:r.time,requested:r.requested,sampleTime:r.sampleTime,phase:r.phase,tick:r.tick,
          dropped:r.dropped,compensation:r.compensation??0};
        check(Object.values(clock).every(Number.isFinite)&&I.consistent(config(settings),clock),'inconsistent clock checkpoint');
        return [id,{settings,frame:resetFrame(clock)}];
      }));
      const next=topology(I,candidate),parsed=saved.cues.map(c=>parseCue(c,candidate));
      check(new Set(parsed.map(c=>c.id)).size===parsed.length,'duplicate cue checkpoint');
      rows=candidate;
      layout=next;
      wall=saved.wall;
      wallCompensation=saved.wallCompensation??0;
      frameId=saved.frame;
      serial=saved.serial;
      cues=parsed;
      epoch++;
      invalidate();
      return api;
    }
    const api=Object.freeze({
      get wall(){return wall;},get frameId(){return frameId;},get epoch(){return epoch;},
      has:id=>rows.has(id),ids:()=>Array.from(rows.keys()),read,advance,advanceTake,configure,
      add(id,raw={}){
        check(name(id)&&!rows.has(id)&&rows.size<256,'invalid or duplicate clock ID');
        return replace(id,initial(I,raw));
      },
      pause:(id,paused=true)=>configure(id,{paused}),rate:(id,rate)=>configure(id,{rate}),
      fps:(id,fps)=>configure(id,{fps}),cue,
      hold(id,duration){
        requireClock(id);
        let next=serial+1;
        while(cues.some(c=>c.id==='hold.'+next))next++;
        const key='hold.'+next;
        cue({id:key,domain:id,type:'freeze',time:wall,duration});
        serial=next;
        return key;
      },
      cancel(id){cues=cues.filter(c=>c.id!==id);invalidate();return api;},
      snapshot,restore,reset:()=>restore(baseline),frame:options=>frame({timeDomains:api},options)
    });
    return api;
  }
  function frame(world,options={}){
    const clocks=options.timeDomains??world?.timeDomains,snapshot=options.take;
    if(!clocks&&snapshot===undefined)return options;
    if(snapshot!==undefined){
      take.requireFrame(snapshot);
      check(!clocks||clocks.wall===snapshot.start,'advance the time domains to the take frame first');
    }
    check(!clocks||typeof clocks.read==='function','expected a live time-domain set');
    return {...options,timeDomains:clocks,time:options.time??clocks?.read('animation').sampleTime??snapshot.start,
      cameraTime:options.cameraTime??clocks?.read('camera').sampleTime??snapshot.start,
      interfaceTime:options.interfaceTime??clocks?.read('interface').sampleTime??snapshot.start,
      simulationTime:options.simulationTime??clocks?.read('simulation').time??snapshot.simulationTime,
      ...(snapshot?.cut&&{resetRenderHistory:true}),stepAnimation:options.stepAnimation??false};
  }
  function simulation(clocks,run,{domain='simulation',maxSteps=240}={}){
    check(clocks?.read&&run?.view&&run?.step&&Number.isSafeInteger(maxSteps)&&maxSteps>=1&&maxSteps<=240,
      'expected clocks and a fixed-step simulation');
    const view=run.view(),dt=view.world.dt,c=clocks.read(domain);
    if(c.step!==dt||!I.synced(c.time,view.time)){
      check(c.time===c.start&&clocks.wall===0,'simulation clock must match the current run');
      clocks.configure(domain,{step:dt,fps:null,start:view.time});
    }
    let busy=false;
    function target(){
      const clock=clocks.read(domain),v=run.view();
      const result=I.target(+clock.step,+v.world.dt,dt,clock.time,+v.time,+v.tick,maxSteps);
      check(result.status!==1,'simulation step changed');
      check(result.status!==2,'restore the matching simulation checkpoint with its clocks');
      return result.end;
    }
    return Object.freeze({
      update(){
        check(!busy,'simulation update already in progress');
        const end=target();
        while(run.view().tick<end)run.step();
        return run.view();
      },
      async updateAsync(){
        check(!busy,'simulation update already in progress');
        busy=true;
        try{
          const end=target();
          while(run.view().tick<end)await run.stepAsync();
          return run.view();
        }finally{busy=false;}
      },
      status:()=>({domain,targetTime:clocks.read(domain).time,time:run.view().time,tick:run.view().tick,busy})
    });
  }
  function restore(saved){
    const domains=Object.fromEntries(Object.entries(saved.domains).map(([id,row])=>[id,row.settings]));
    return create({domains,cues:saved.cues}).restore(saved);
  }
  return {create,take:take.create,restore,frame,simulation};
}
