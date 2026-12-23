import {numberValue as num} from './numeric-values.mjs';

const record=x=>x&&[Object.prototype,null].includes(Object.getPrototypeOf(x));
const fields=(x,keys)=>record(x)&&Object.keys(x).every(k=>keys.includes(k));
const id=x=>typeof x==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(x)&&!['constructor','prototype','__proto__'].includes(x);
const worldId=x=>typeof x==='string'&&/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$/.test(x)&&!['constructor','prototype','__proto__'].includes(x);
const finite=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
const integer=(x,a,b)=>Number.isSafeInteger(x)&&finite(x,a,b);
const check=(ok,reason)=>{if(!ok)throw new RangeError(reason);};
const stamp=(time,serial)=>({time:+time,serial:+serial,timeKnown:time!==undefined,serialKnown:serial!==undefined});
const table=(value,valid)=>record(value)&&Object.keys(value).length<=64&&Object.entries(value).every(([name,v])=>id(name)&&valid(v));

export function installLive(I,provide,original){
  const validBands=value=>Array.isArray(value)&&value.length===3&&Array.from(value).every(Number.isFinite)&&I.bands(value);
  const validGains=value=>table(value,validBands);
  const validIntent=row=>record(row)&&row.kind==='music-ambience'&&table(row.zones,z=>
    fields(z,['bands','ramp'])&&validBands(z.bands)&&(z.ramp===undefined||Number.isFinite(z.ramp)&&I.ramp_valid(z.ramp)))&&
    Object.keys(row.zones).length>0;
  const layerIntent=row=>row!==null&&typeof row==='object'&&!Array.isArray(row)&&row.kind==='music-layer'&&worldId(row.part)&&
    (row.factor===undefined||worldId(row.factor))&&Number.isFinite(row.gain)&&(row.ramp===undefined||Number.isFinite(row.ramp))&&
    I.layer(row.gain,row.ramp??0);
  function open(rate,initial,stemGroups,log){
    const parts=new Set(stemGroups.flatMap(g=>g.parts.map(s=>s.part)));
    check(validGains(initial)&&Object.keys(initial).every(k=>parts.has(k)),
      'Ambience gains need declared PCM stem parts and three normalized band gains');
    const rows=new Map(Object.entries(initial).map(([part,bands])=>[part,{
      stamp:stamp(),envelope:{from:[...bands],target:[...bands],startFrame:0,endFrame:0},
      state:{lowL:0,lowR:0,upperL:0,upperR:0}
    }]));
    const filter=I.filter(rate);
    function update(intent,frame){
      const changed={},stale=[];
      for(const [part,{bands,ramp=.12}] of Object.entries(intent.zones)){
        const row=rows.get(part),next=stamp(intent.time,intent.serial);
        const result=I.update(row.envelope,row.stamp,next,bands,frame,ramp,rate);
        if(result.stale){stale.push(part);continue;}
        row.stamp=next;
        if(!result.changed)continue;
        // Targets and logged start values retain their public array identities.
        row.envelope={...result.envelope,target:bands};
        changed[part]={...row.envelope};
      }
      if(Object.keys(changed).length)log('ambience-gain',{zones:changed,trigger:intent});
      if(stale.length)log('ambience-ignored',{zones:stale,reason:'stale-intent',trigger:intent});
    }
    function process(part,frame,pair){
      const row=rows.get(part);
      if(!row)return false;
      const {left,right,...state}=I.process(row.envelope,frame,row.state,pair[0],pair[1],filter);
      row.state=state;
      pair[0]=num(left);pair[1]=num(right);
      return true;
    }
    function inspect(frame){
      return Object.fromEntries(Array.from(rows,([part,{envelope:e}])=>[part,{
        bands:I.gains(e,frame).map(num),target:e.target,startFrame:e.startFrame,endFrame:e.endFrame
      }]));
    }
    return {knows:intent=>Object.keys(intent.zones).every(k=>rows.has(k)),update,process,inspect};
  }
  provide('KIT.music.layerIntent',layerIntent);
  for(const [k,fn] of Object.entries({validBands,validGains,validIntent,open}))
    provide('KIT.procedural.musicAmbience.'+k,fn,{partial:k==='open'});

  function scoring(raw,{segments,compiled,stingers,streams,rate,maxEvents,frameAt,inputFrame,log,play}){
    check(fields(raw,['openings','cues'])&&record(raw.openings??{})&&record(raw.cues)&&
      integer(Object.keys(raw.cues).length,1,128)&&Object.keys(raw.openings??{}).length<=64,
      'Live scoring needs named cue rules and optional musical openings');
    const openings=new Map(),names=new Set();
    for(const [section,groups] of Object.entries(raw.openings??{})){
      check(Object.hasOwn(segments,section)&&record(groups)&&integer(Object.keys(groups).length,1,16),
        'Musical openings need a timeline section and up to 16 names');
      const {source,start,end}=segments[section],clock=compiled[source].clock,group=new Map();
      for(const [name,positions] of Object.entries(groups)){
        check(id(name)&&Array.isArray(positions)&&integer(positions.length,1,32),'Name up to 32 positions per musical opening');
        const points=Array.from(positions,p=>{
          const t=record(p)&&['beat','bar','phrase'].some(k=>Object.hasOwn(p,k))?clock.timeAt(p):p;
          check(Number.isFinite(t)&&I.opening(t,start,end,rate),'Musical opening lies outside the playable window');
          return t;
        });
        group.set(name,points.sort((a,b)=>a-b));
        names.add(name);
      }
      openings.set(section,group);
    }
    const rules=new Map(Object.entries(raw.cues).map(([name,row])=>{
      check(id(name)&&fields(row,['space','accent','passThrough'])&&(row.space!==undefined||row.accent!==undefined)&&
        typeof(row.passThrough??false)==='boolean','Invalid live scoring cue '+name);
      let space,accent;
      if(row.space!==undefined){
        check(fields(row.space,['gain','attack','hold','release']),'Invalid score space '+name);
        const {gain=0,attack=.025,hold=.24,release=.18}=row.space;
        check(finite(gain,0,1)&&[attack,hold,release].every(t=>finite(t,0,30)),'Invalid score space '+name);
        space=I.space(gain,attack,hold,release,rate);
        check(space.attack+space.hold+space.release>0,'Score space needs a positive duration');
      }
      if(row.accent!==undefined){
        check(fields(row.accent,['resource','opening','cooldown','expiresAfter']),'Invalid score accent '+name);
        const {resource,opening,cooldown=0,expiresAfter=2}=row.accent;
        check(id(resource)&&(Object.hasOwn(stingers,resource)||streams.has(resource))&&
          (opening===undefined||names.has(opening))&&finite(cooldown,0,120)&&finite(expiresAfter,0,30),
          'Score accent needs a mapped resource, known opening, and bounded timing');
        accent={resource,opening,cooldown:num(I.snap(cooldown,rate)),expiresAfter};
      }
      return [name,{name,space,accent,passThrough:row.passThrough??false}];
    }));
    const windows=new Map(),played=new Map(),pending=[],outcomes={};
    let wake=Infinity,lastClip;
    function level(frame){
      const keys=[...windows.keys()],mix=I.level([...windows.values()],frame);
      for(const i of mix.expired)windows.delete(keys[i]);
      return num(mix.gain);
    }
    function decision({rule,intent,expiresFrame},status,extra={}){
      outcomes[status]=(outcomes[status]??0)+1;
      log('score-accent',{cue:rule.name,resource:rule.accent.resource,expiresFrame,status,trigger:intent,...extra,
        ...(rule.accent.opening!==undefined&&{opening:rule.accent.opening})});
    }
    function offer(rule,intent,frame){
      if(rule.space){
        const old=windows.get(rule.name),window=I.window(old?[old]:[],rule.space,frame);
        windows.set(rule.name,window);
        log('score-space',{cue:rule.name,...window,trigger:intent});
      }
      if(!rule.accent)return;
      const expiresFrame=inputFrame(num(I.expiry(intent.time,rule.accent.expiresAfter)));
      const row={rule,intent,expiresFrame};
      switch(I.offer(frame,expiresFrame,pending.length,maxEvents)){
        case 1:decision(row,'expired');break;
        case 2:decision(row,'dropped',{reason:'queue-budget'});break;
        default:
          pending.push(row);wake=frame;
          if(rule.accent.opening!==undefined)decision(row,'queued');
      }
    }
    function step(frame,clip){
      if(!pending.length||lastClip===clip.id&&frame<wake)return;
      lastClip=clip.id;wake=Infinity;
      const markers=openings.get(clip.section);
      let retained=0;
      for(const row of pending){
        const {rule,intent,expiresFrame}=row;
        const {opening,resource,cooldown}=rule.accent;
        let at=frame;
        if(frame<=expiresFrame&&opening!==undefined){
          at=Infinity;
          if(!clip.finished)for(const position of markers?.get(opening)??[]){
            const candidate=frameAt(clip.phase,position);
            if(I.eligible(position,clip.position,candidate,frame,clip.stop)){at=candidate;break;}
          }
        }
        const action=I.action(frame,expiresFrame,at,wake,played.get(rule.name)??-Infinity,cooldown);
        wake=num(action.wake);
        switch(action.kind){
          case 1:decision(row,'expired');break;
          case 2:pending[retained++]=row;break;
          case 3:decision(row,'cooldown',{readyFrame:num(action.ready)});break;
          default:{
            const status=play(resource,intent);
            if(status==='played'||status==='scheduled'){
              played.set(rule.name,frame);
              decision(row,'played',{section:clip.section});
            }else decision(row,status);
          }
        }
      }
      pending.length=retained;
    }
    return {hasSpace:[...rules.values()].some(r=>r.space),ruleFor:intent=>rules.get(intent.cue??intent.resource),
      offer,step,level,resources:()=>new Set(pending.map(r=>r.rule.accent.resource)),
      inspect:frame=>({gain:level(frame),outcomes,pending:pending.map(({rule,expiresFrame})=>({
        cue:rule.name,resource:rule.accent.resource,opening:rule.accent.opening,expiresFrame
      }))})};
  }
  provide('KIT.procedural.musicLiveScoring.open',scoring,{partial:true});

  const text=x=>typeof x==='string'&&x.length>0&&x.length<=256;
  const beatId=x=>{
    if(x===undefined)return true;
    if(typeof x!=='string'||!/^ink:(?:public-)?beat:/.test(x))return false;
    const parts=x.slice(x.indexOf('beat:')+5).split('/');
    return parts.length===3&&parts.every(worldId);
  };
  const layerGains=x=>table(x,g=>finite(g,0,1));
  function layerFactors(x){
    let count=0;
    return table(x,group=>record(group)&&integer(Object.keys(group).length,1,8)&&
      Object.entries(group).every(([key,gain])=>++count<=64&&worldId(key)&&finite(gain,0,1)));
  }
  const gainsOK=x=>(x.layerGains===undefined||layerGains(x.layerGains))&&
    (x.layerFactors===undefined||layerFactors(x.layerFactors))&&
    (x.ambienceGains===undefined||validGains(x.ambienceGains));
  const serial=x=>x===undefined||integer(x,0,Number.MAX_SAFE_INTEGER);
  const order=rows=>I.order(rows.map(r=>({time:r.time,serial:r.serial??0}))).map(i=>rows[i]);
  function validateTrace(raw){
    const inside=row=>record(row)&&finite(row.time,0,raw.end)&&row.time<raw.end&&beatId(row.beatId);
    check(fields(raw,['format','version','id','label','entry','end','intents','worldEvents','requests','origin','layerGains','layerFactors','ambienceGains'])&&
      raw.format==='ink-studio/adaptive-score-trace'&&raw.version===1&&id(raw.id)&&id(raw.entry)&&finite(raw.end,.001,300)&&
      gainsOK(raw)&&(raw.label===undefined||text(raw.label))&&Array.isArray(raw.intents)&&raw.intents.length<=2048&&
      Array.from(raw.intents).every(r=>inside(r)&&serial(r.serial)&&(r.kind==='music-transition'?id(r.from)&&id(r.to):
        r.kind==='music-cue'?text(r.cue??r.resource):r.kind==='music-ambience'?validIntent(r):layerIntent(r))),
      'Invalid adaptive score trace or recorded music intents');
    const world=raw.worldEvents??[],requests=raw.requests??[];
    check(Array.isArray(world)&&world.length<=4096&&Array.from(world).every(r=>
      fields(r,['cue','time','strength','duration','beatId'])&&text(r.cue)&&inside(r)&&
      finite(r.strength??1,0,1)&&(r.duration===undefined||finite(r.duration,0,300)))&&
      Array.isArray(requests)&&requests.length<=4096&&Array.from(requests).every(r=>
        fields(r,['id','time','due','from','to','rule','outcome','resolvedAt','serial'])&&[r.id,r.from,r.to,r.rule].every(id)&&
        finite(r.time,0,raw.end)&&finite(r.due,r.time,1e7)&&['committed','cancelled','pending'].includes(r.outcome)&&
        (r.outcome==='pending'?r.resolvedAt===undefined:Number.isFinite(r.resolvedAt)&&I.resolved(r.time,r.resolvedAt,raw.end))&&
        serial(r.serial))&&new Set(requests.map(r=>r.id)).size===requests.length,
      'Invalid recorded world cues or pending transition history');
    return {...raw,intents:order(raw.intents),worldEvents:order(world),requests:order(requests)};
  }
  function fromTrace(raw,{arrivalOffset=0,worldCues={}}={}){
    const trace=validateTrace(raw);
    check(finite(arrivalOffset,0,60)&&record(worldCues)&&Object.values(worldCues).every(id),
      'Invalid live rehearsal arrival offset or world cue mapping');
    const intents=[...trace.intents,...trace.worldEvents.filter(r=>Object.hasOwn(worldCues,r.cue)).map(r=>({
      kind:'music-cue',time:r.time,cue:r.cue,resource:worldCues[r.cue],data:{strength:r.strength??1},
      ...(r.beatId&&{beatId:r.beatId})}))];
    const events=I.arrivals_before(intents.map(r=>r.time),arrivalOffset,trace.end)
      .map(({index,observedAt})=>({intent:intents[index],observedAt}));
    const route={end:trace.end,events};
    for(const k of ['layerGains','layerFactors','ambienceGains'])if(trace[k])route[k]=trace[k];
    return route;
  }
  function openReplay(sources,spec,route,options={},observe,endFrame){
    check(fields(route,['end','blockFrames','lookaheadFrames','events','layerGains','layerFactors','ambienceGains'])&&
      finite(route.end,.001,300)&&integer(route.blockFrames??512,1,16384)&&
      (route.lookaheadFrames===undefined||integer(route.lookaheadFrames,1,2880000))&&gainsOK(route)&&
      Array.isArray(route.events)&&route.events.length<=8192,'Live replay needs a bounded end, block size, and event list');
    const {end,blockFrames=512,lookaheadFrames,events}=route;
    const {sampleRate=48000,startTime=0}=options,frames=endFrame??num(I.snap(end,sampleRate));
    check(frames>=1&&frames*2<=32000000,'Live replay exceeds its PCM output budget');
    check(record(options)&&(options.layerGains===undefined||record(options.layerGains))&&
      (options.layerFactors===undefined||layerFactors(options.layerFactors))&&
      (options.ambienceGains===undefined||validGains(options.ambienceGains)),'Invalid live score options');
    const settings={...options};
    for(const k of ['layerGains','ambienceGains'])if(route[k]!==undefined)settings[k]={...options[k],...route[k]};
    if(route.layerFactors!==undefined){
      settings.layerFactors={...options.layerFactors};
      for(const [part,group] of Object.entries(route.layerFactors))
        settings.layerFactors[part]={...settings.layerFactors[part],...group};
    }
    const score=original('KIT.procedural.musicProduction.live.open')(sources,spec,settings,observe);
    const rows=events.map((event,index)=>{
      check(fields(event,['observedAt','intent'])&&finite(event.observedAt,startTime,startTime+end),
        'A live replay event needs its observed arrival time');
      return {...event,index};
    });
    const scheduled=I.schedule(rows.map(r=>r.observedAt),startTime,sampleRate).map(i=>rows[i]);
    const times=I.arrivals(scheduled.map(r=>r.observedAt),startTime,sampleRate);
    let cursor=0,event=0;
    async function pull(to=frames){
      const block=I.block(times,event,cursor,frames,to,blockFrames,options.pageSize??2048);
      if(!block.size)return null;
      while(event<block.stop){
        const row=scheduled[event++];
        score.dispatch(row.intent,{observedAt:row.observedAt},row.index);
      }
      if(options.streams&&Object.keys(options.streams).length)await score.prefetch(lookaheadFrames??block.prefetch);
      const output=score.pull(block.size);
      cursor+=block.size;
      return output;
    }
    return {sampleRate,frames,pull,inspect:score.inspect};
  }
  async function replay(sources,spec,route,options={},observe,endFrame){
    const run=openReplay(sources,spec,route,options,observe,endFrame);
    const {frames,sampleRate}=run,samples=new Float32Array(frames*2);
    for(let block;(block=await run.pull());)samples.set(block.samples,block.firstFrame*2);
    const value={samples,sampleRate,channels:2},report=run.inspect();
    const joins=report.joins.map(join=>({...join,audio:original('KIT.procedural.adaptiveRehearsalEvidence.audioEvidence')(value,join.time)}));
    return {value,report:{...report,joins}};
  }
  for(const base of ['KIT.music.production','KIT.procedural.musicProduction']){
    provide(base+'.rehearsal.validateTrace',validateTrace);
    for(const [key,fn] of Object.entries({fromTrace,openReplay,replay}))provide(base+'.live.'+key,fn,{partial:true});
  }
}
