export function projectionAPI({kernels,fields,plain,id,int,range,check,T,midi,stepsFor,compile,publish,service,perform,validate}){
  const real=x=>T.seconds(T.read(x));
  function bindings(rows,max,label){
    check(plain(rows)&&Object.keys(rows).length<=max&&Object.keys(rows).every(id),'Invalid rhythm '+label+' routes');
    return Object.entries(rows);
  }
  return function project(pattern,routes,settings={}){
    check(fields(pattern,['id','length','seed','steps','fills'])&&Array.isArray(pattern.steps)&&
      (pattern.fills===undefined||Array.isArray(pattern.fills))&&fields(routes,['notes','pads','foley'])&&
      fields(settings,['startBeat','cycles','seed','fills','map','sampleRate','timing','scale','clipId','mode']),
      'Choose a written pad pattern, its routes and a playback clock');
    const {startBeat=0,cycles=1,seed,fills=[],map,sampleRate=48000,timing=1,scale={root:'C4',mode:'major'},clipId=pattern.id,mode}=settings;
    check(int(sampleRate,8000,96000)&&range(timing,0,2)&&fields(scale,['root','mode']),
      'Choose an audio rate, scale and timing amount between zero and two');
    const root=midi(scale.root??'C4'),steps=stepsFor(scale.mode),I=kernels();
    function input(rows){
      const offsets=I.scale_offsets(Array.from(rows,x=>x.offset===undefined?0:real(x.offset)),timing);
      return Array.from(rows,(x,i)=>({...x,...(x.offset!==undefined&&{offset:offsets[i]})}));
    }
    const written={...pattern,steps:input(pattern.steps),...(pattern.fills&&{fills:pattern.fills.map(x=>{
      check(Array.isArray(x?.steps),'An addressed fill needs steps');
      return {...x,steps:input(x.steps)};
    })})};
    const {events,report}=perform(written,{startBeat,cycles,seed,fills,render:{sampleRate,...(map&&{map})}});
    const clock=compile(map),origin=real(startBeat),length=I.span(real(pattern.length),cycles);
    const authored=[...pattern.steps,...(pattern.fills??[]).flatMap(x=>x.steps)];
    const order=new Map(authored.map((x,i)=>[x.id,i])),logical=new Map(authored.map(x=>[x.pad,[]]));
    const entries=I.attacks(events.map((e,i)=>{
      check(id(e.pad),'Rhythm projection needs each step on a named logical pad');
      const trace=report.events[i];
      return {beat:real(e.time.beat),time:clock.timeAt(e.time),gate:e.until?real(e.until.beat):-1,
        until:e.until?clock.timeAt(e.until):0,velocity:e.velocity??.8,step:order.get(trace.step),cycle:trace.cycle,sub:trace.sub};
    }),sampleRate);
    entries.sort((a,b)=>a.beat-b.beat||events[a.index].id.localeCompare(events[b.index].id));
    for(const x of entries)logical.get(events[x.index].pad).push(x);
    check(logical.size>0&&[...logical.keys()].every(id),'Choose named logical pads for the rhythm');
    function hits(name){
      check(logical.has(name),'Unknown logical rhythm pad '+name);
      return logical.get(name);
    }
    const voices=bindings(routes.notes??{},8,'note').map(([name,row])=>{
      check(fields(row,['from','pitches','transpose','play'])&&Array.isArray(row.pitches)&&int(row.pitches.length,1,64)&&
        int(row.transpose??0,-48,48)&&(row.play===undefined||plain(row.play)),
        'A note voice needs a logical pad and a pitch sequence');
      const pitches=I.pitches(Array.from(row.pitches,x=>{
        if(!plain(x))return {degree:false,value:midi(x)};
        check(fields(x,['degree'])&&int(x.degree,-35,36),'Use a MIDI pitch or a scale degree');
        return {degree:true,value:x.degree};
      }),root,steps,row.transpose??0).map(midi);
      const rows=hits(row.from),times=rows.map(({beat})=>clock.timeAt({beat}));
      const notes=I.voice(rows,pitches,times,origin,length,sampleRate).map(({index,delay,...note})=>{
        check(note.duration>=1e-5,'Use distinct written attacks within each pitched rhythm voice');
        return {id:events[index].id,...note,play:{...row.play,delay}};
      });
      return {id:name,notes};
    });
    const clip=voices.length?service('musicNoteClips.clip')({id:clipId,beat:origin,length,voices,...(mode&&{mode})}):undefined;
    const pads=routes.pads??{};
    const rows=bindings(pads,64,'pad').flatMap(([name,row])=>{
      check(fields(row,['pad','note','articulation','play'])&&(row.pad!==undefined||row.note!==undefined),
        'A sampler route needs a destination pad or MIDI pitch');
      return hits(name);
    });
    const kit=I.kit(rows,clock.timeAt({beat:startBeat}),sampleRate);
    const seconds=numerator=>({numerator,denominator:sampleRate});
    const performance=validate({events:kit.events.map(({index,at,end})=>{
      const e=events[index],{pad,note,articulation,play}=pads[e.pad];
      const row={id:e.id,time:seconds(at),pad,note,velocity:e.velocity,articulation:e.articulation??articulation,
        play:{...play,...e.play},...(end>=0&&{until:seconds(end)})};
      return Object.fromEntries(Object.entries(row).filter(([,v])=>v!==undefined));
    }),options:{sampleRate}});
    const clips=bindings(routes.foley??{},64,'Foley').flatMap(([name,row])=>{
      check(fields(row,['track','take','takes','comp','fades','gain'])&&id(row.take)&&plain(row.takes)&&
        Object.hasOwn(row.takes,row.take)&&range(row.gain??1,0,4),'A Foley route needs an editorial take and source range');
      return I.foley(hits(name),row.gain??1).map(({index,sample,gain})=>({...row,id:events[index].id,spot:{samples:sample},gain}));
    });
    check(clips.length<=512,'Projected Foley exceeds the editorial clip budget');
    const summary=entries.map(({index,beat,sample,gate,velocity})=>({...report.events[index],logicalPad:events[index].pad,
      beat,sample,offset:real(events[index].time.offset??0),...(events[index].until&&{gate}),velocity}));
    return publish({...(clip&&{clip}),pads:{at:{samples:kit.start},performance},foley:{clips},
      report:{id:pattern.id,seed:report.seed,timing,scale:{root,steps},hits:summary}});
  };
}
