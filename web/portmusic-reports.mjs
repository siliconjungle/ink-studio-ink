const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const finite=(x,min,max)=>Number.isFinite(x)&&x>=min&&x<=max;
const json=x=>JSON.parse(JSON.stringify(x));
const gestures=track=>track.gestures.map(({curves,mixers,...rest})=>rest);
export function installReports(I,provide,load){
  const get=k=>load('KIT.procedural.music'+k);
  const freeze=x=>load('KIT.procedural.data.freeze')(x);
  const clone=x=>load('KIT.procedural.data.clone')(x);
  const compile=(production,assets)=>get('Production.compile')(production,assets);
  function score(raw,patch,plan,clock){
    if(raw===undefined)return [];
    check(Array.isArray(raw)&&raw.length<=128,'A track allows up to 128 gesture placements');
    const total=plan.sections.at(-1).end;
    const rows=Array.from(raw,entry=>{
      check(get('Instruments.fields')(entry,['gesture','section','from','to','amount'])&&Object.hasOwn(patch.gestures,entry.gesture),
        'A placement needs a gesture from the track patch');
      const section=entry.section===undefined?null:plan.sections.find(s=>s.id===entry.section);
      check(entry.section===undefined||section,'Unknown gesture section');
      const origin=section?.beat??0,length=section?I.length_of(origin,section.end):total;
      const {from=0,to=length,amount=1}=entry;
      check(finite(from,0,length)&&finite(to,from+1e-5,length)&&finite(amount,0,1),'Invalid gesture range or strength');
      const span=I.span(origin,from,to),curves=patch.gestures[entry.gesture];
      const mixers=Object.fromEntries(['gain','pan','cutoff','echo'].filter(k=>curves[k]).map(k=>{
        const beats=I.phases(span,curves[k].map(p=>p[0]));
        return [k,beats.map((beat,i)=>[clock.timeAt({beat}),curves[k][i][1]])];
      }));
      return {gesture:entry.gesture,...(section&&{section:section.id}),...span,amount,curves,mixers,
        time:clock.timeAt({beat:span.start}),endTime:clock.timeAt({beat:span.end})};
    });
    const order=I.sequence(rows);
    check(order.length===rows.length,'Gesture placements on a track cannot overlap');
    return order.map(i=>rows[i]);
  }
  function report(music){
    const {cue,events,program}=music;
    const windows=[{startTime:0,endTime:music.end},...cue.groups,...cue.foreground];
    const summaries=Object.entries(events).map(([name,rows])=>{
      const track=music.tracks[name];
      const data=I.active(rows.map(n=>+n.velocity)).map(index=>{
        const n=rows[index],duration=track.external?1:track.play.prepare(n,48000,n.gate).duration;
        return {index,time:+n.time,midi:+n.midi,duration:+duration};
      });
      const results=I.summaries(data,music.arrangement.parts[name].role==='percussion',windows);
      return {name,rows,results};
    });
    const summary=i=>Object.fromEntries(summaries.map(({name,rows,results})=>{
      const {onsets,first,pitched,low,high}=results[i],note=onsets?rows[first]:null;
      return [name,{onsets,first:note?.time??null,firstBeat:note?.beat??null,register:pitched?[low,high]:null}];
    }));
    const beats=I.beats(program.events.map(row=>row.beat));
    return freeze(clone({beats:cue.beats,duration:music.end,seed:cue.seed,
      groups:cue.groups.map((row,i)=>({...row,tracks:summary(i+1)})),landmarks:cue.landmarks,
      ...(cue.foreground.length&&{foreground:cue.foreground.map((row,i)=>({...row,tracks:summary(1+cue.groups.length+i)}))}),
      lanes:cue.lanes,harmony:program.events.map(({id,harmony,time},i)=>({id,harmony,beat:beats[i],time})),
      tracks:summary(0),roomCuts:cue.roomCuts}));
  }
  function mapCue(source,map,assets){
    const production={...source,cueMap:clone(map)},music=compile(production,assets);
    return {production:freeze(clone(production)),report:report(music)};
  }
  function inspect(source,assets){
    const music=compile(source,assets),entries=Object.entries(music.tracks);
    const selected=I.placements(entries.map(([,track])=>track.gestures.length));
    const list=Object.fromEntries(selected.map(i=>[entries[i][0],gestures(entries[i][1])]));
    return freeze({arrangement:music.arrangement,events:json(music.events),duration:music.end,
      ...(selected.length&&{gestures:list}),...(music.cue&&{cueMap:report(music)}),...(music.ensemble&&{ensemble:music.ensemble})});
  }
  function planPerformances(source,takes,assets={}){
    check(Array.isArray(takes)&&takes.length>=1&&takes.length<=8,'Choose one to eight performance takes');
    const variants=[],reports=[],used=new Set();
    const fields=get('Instruments.fields'),id=get('Instruments.id'),record=get('Instruments.record');
    for(const take of Array.from(takes)){
      check(fields(take,['id','tracks','unpin'])&&id(take.id)&&!used.has(take.id)&&record(take.tracks??{})&&
        Object.keys(take.tracks??{}).length<=8&&(take.unpin===undefined||Array.isArray(take.unpin)),'Invalid performance take');
      used.add(take.id);
      const tracks=Object.fromEntries(Object.entries(take.tracks??{}).map(([name,rows])=>{
        check(id(name)&&Object.hasOwn(source.tracks??{},name)&&Array.isArray(rows),
          'A performance take maps existing tracks to gesture placements');
        return [name,{gestures:json(rows)}];
      }));
      const count=Object.keys(tracks).length;
      const variant={id:take.id,...(count&&{tracks}),...(take.unpin&&{unpin:take.unpin.slice()})};
      const production=I.revise(count,!!take.unpin)?get('Production.revise')(source,variant,assets):source;
      const result=compile(production,assets);
      const parts=Object.fromEntries(Object.entries(result.events).map(([name,rows])=>[name,{
        ...I.part(rows.map(n=>({shaped:!!n.gesture,connected:!!n.connected}))),gestures:gestures(result.tracks[name])}]));
      variants.push(variant);reports.push({id:take.id,parts});
    }
    return freeze({variants,report:{takes:reports}});
  }
  provide('KIT.procedural.musicGestures.score',score,{partial:true});
  provide('KIT.procedural.musicCueMap.report',report,{partial:true});
  for(const base of ['KIT.music.production','KIT.procedural.musicProduction'])
    for(const [key,fn] of Object.entries({inspect,mapCue,planPerformances}))provide(base+'.'+key,fn,{partial:true});
}
