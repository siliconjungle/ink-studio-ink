import {native,pair} from './animation-timecode.mjs';

export function presentation(I,load){
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const id=name=>typeof name==='string'&&I.id(name);
  const fieldsOf=({system='',branch='',story,stage})=>({system,branch,story:story??'',stage:stage??''});
  const units=text=>Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
  const planFormat='ink-studio/presentation-cue-plan',format='ink-studio/presentation-cues',version=1;
  const maxCues=4096, maxRules=128;
  const fields=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));
  const seconds=value=>typeof value==='number'&&I.seconds(value);
  const tick=value=>typeof value==='number'&&I.tick(value,load('KIT.world.runtime.maxTick'));
  const story=value=>typeof value==='string'&&value.split('/').length===2&&value.split('/').every(id);
  const label=value=>typeof value==='string'&&value.length<=1024;
  const eventRef=row=>fields(row,['world','branch','id','tick','kind','system','timecode','beatId'])&&
    [row.world,row.branch,row.id,row.kind,row.system].every(id)&&tick(row.tick)&&
    (row.timecode===undefined||seconds(load('KIT.procedural.takeTime.seconds')(load('KIT.procedural.takeTime.read')(row.timecode))));
  const header=row=>fields(row,['world','dt','from','to','coverage','dropped'])&&id(row.world)&&
    [row.dt,row.from,row.to,row.dropped].every(Number.isFinite)&&typeof row.coverage==='string'&&
    I.header(row.dt,row.from,row.to,load('KIT.world.runtime.maxTick'),row.coverage,row.dropped);
  const timecode=(value,time)=>fields(value,['numerator','denominator'])&&load('KIT.procedural.takeTime.seconds')(load('KIT.procedural.takeTime.read')(value))===time;

  function cueDetails(row) {
    return id(row.kind)&&(row.label===undefined||label(row.label))&&
      (row.target===undefined||label(row.target)&&row.target.trim())&&(row.detail===undefined||record(row.detail))&&
      (row.assets===undefined||load('KIT.authoring.assetReferences.validSlots')(row.assets));
  }

  function read(sheet) {
    const W=load('KIT.world');
    check(fields(sheet,['format','version','id','source','cues'])&&sheet.format===format&&sheet.version===version&&
      id(sheet.id)&&(sheet.source===undefined||header(sheet.source))&&Array.isArray(sheet.cues)&&sheet.cues.length<=maxCues,
    'Expected a version 1 presentation cue sheet');
    const ids=new Set();
    for(const row of sheet.cues) {
      check(fields(row,['id','time','timecode','kind','label','target','detail','assets','rule','source','beatId'])&&id(row.id)&&!ids.has(row.id)&&
        seconds(row.time)&&(row.timecode===undefined||timecode(row.timecode,row.time))&&cueDetails(row)&&(row.rule===undefined||id(row.rule))&&
        (row.source===undefined||eventRef(row.source)&&(!sheet.source||I.within(row.source.tick,sheet.source.from,sheet.source.to,row.source.world===sheet.source.world))),'Invalid or duplicate presentation cue');
      const linked=row.source&&W.inspectionLinks.identify(row.source);
      check(row.beatId===undefined||W.inspectionLinks.parse(row.beatId)&&(!linked||linked===row.beatId),
        'Presentation cue beat ID differs from its source');
      ids.add(row.id);
    }
    return sheet;
  }

  function prepare(plan) {
    const W=load('KIT.world'),T=load('KIT.procedural.takeTime'),{selector,read:at}=W.data;
    check(fields(plan,['format','version','id','rules'])&&plan.format===planFormat&&plan.version===version&&
      id(plan.id)&&record(plan.rules)&&Object.keys(plan.rules).length<=maxRules,'Expected a version 1 presentation cue plan');
    const entries=Object.entries(plan.rules);
    return I.order(entries.map(([rule])=>units(rule))).map(i=>{
      const [rule,row]=entries[i];
      check(id(rule)&&fields(row,['on','cue'])&&fields(row.on,['kind','system','branch','story','stage','where'])&&
        id(row.on.kind)&&['system','branch','stage'].every(key=>row.on[key]===undefined||id(row.on[key]))&&
        (row.on.story===undefined||story(row.on.story)),'Invalid presentation cue filter '+rule);
      W.query.condition(row.on.where,undefined);
      const authored=row.cue;
      check(fields(authored,['kind','label','target','detail','assets','delay','bindings'])&&cueDetails(authored)&&
        (authored.delay===undefined||seconds(authored.delay))&&
        (authored.bindings===undefined||record(authored.bindings)&&Object.keys(authored.bindings).length<=32),
      'Invalid presentation cue template '+rule);
      const {delay=0,bindings={},detail={},...cue}=authored;
      const mappings=Object.entries(bindings).map(([path,source])=>{
        const into=selector(path), from=selector(source);
        check(at(detail,into)!==undefined,'Presentation binding needs an existing detail field '+path);
        return {into,from};
      });
      check(I.distinct(mappings.map(({into})=>into.map(key=>JSON.stringify(key)))),
      'Presentation bindings need distinct detail fields');
      return {rule,on:row.on,cue,delay:T.read(delay),detail,mappings};
    });
  }

  function project(recording,plan) {
    const W=load('KIT.world'),T=load('KIT.procedural.takeTime'),at=W.data.read;
    check(record(recording)&&recording.format===W.storyEvents.envelopeFormat&&recording.version===version&&
      Array.isArray(recording.events)&&recording.events.length<=110000,'Presentation cues need committed event envelopes');
    const {world,dt,from,to,coverage,dropped,events}=recording, source={world,dt,from,to,coverage,dropped};
    check(header(source),'Invalid committed event source coverage');
    const rules=prepare(plan), byKind=new Map(), cues=[], seen=new Set(), step=T.period(dt,recording.simulationRate);
    for(const rule of rules) {
      const kind=rule.on.kind;
      if (!byKind.has(kind)) byKind.set(kind,[]);
      byKind.get(kind).push(rule);
    }
    let last=from;
    for(const event of events) {
      check(record(event),'Invalid committed event envelope');
      const {id,tick,kind,system,world:eventWorld,branch}=event, ref={id,tick,kind,system,world:eventWorld,branch};
      const key=branch+'/'+id;
      check(event.version===version&&eventRef(ref)&&I.within(tick,last,to,eventWorld===world)&&
        !seen.has(key)&&record(event.payload)&&Array.isArray(event.subjects)&&Array.isArray(event.causes)&&
        (event.story===null||story(event.story))&&(event.stage===null||W.data.id(event.stage)),
      'Invalid, duplicate or unordered committed event envelope');
      seen.add(key);
      last=tick;
      const beatId=W.inspectionLinks.identify(event);
      for(const {rule,on,cue,delay,detail,mappings} of byKind.get(kind)??[]) {
        if (!I.matches(fieldsOf(on),fieldsOf(event))||
          !W.query.condition(on.where,event)) continue;
        check(cues.length<maxCues,'Presentation cue budget exceeded. Narrow the rules or event range.');
        const edits=mappings.map(({into,from})=>{
          const value=at(event,from);
          check(value!==undefined,'Presentation cue '+rule+' needs event value '+from.join('/'));
          return {op:'set',path:into,value};
        });
        const stamp=I.schedule(native(T.read(tick)),native(step),native(delay));
        const commit=pair(stamp.commit),timing=pair(stamp.at),time=T.seconds(timing);
        check(seconds(time),'Presentation cue time exceeds its range');
        const nativeTime=W.timedEvents.timeOf(event.payload);
        const original=nativeTime===undefined?commit:T.read(nativeTime);
        const data=W.data.copy(detail);
        cues.push({id:'cue-'+(cues.length+1),time,timecode:T.pack(timing),...cue,beatId,
          detail:edits.length?W.apply(data,edits,{validate:null}).world:data,rule,source:{...ref,beatId,timecode:T.pack(original)}});
      }
    }
    const sorted=I.sorted(cues.map(row=>row.time)).map(i=>cues[i]);
    return load('KIT.procedural.data.freeze')({format,version,id:plan.id,source,cues:sorted});
  }
  return {read,project};
}
