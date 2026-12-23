const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const round=x=>Number(x.toFixed(9));
const key=(part,time,midi)=>JSON.stringify([part,time,midi]);
const rank=r=>({last:r.last,count:r.notes.length,ordinal:r.order,pitched:r.pitched});

export function installRecall(I,provide,load){
  const get=k=>load('KIT.procedural.musicInstruments.'+k);
  const midi=x=>load('KIT.procedural.musicHarmony.midi')(x);
  function compile(raw,vocabulary,known){
    check(get('record')(raw)&&Object.keys(raw).length<=64,'Invalid motif recall table');
    return new Map(Object.entries(raw).map(([segment,row])=>{
      check(known(segment)&&get('fields')(row,['theme','part','preserve','offset','length','spacing','anchor','minNotes','level'])&&
        Object.hasOwn(vocabulary,row.theme)&&get('id')(row.part),'A motif recall needs a mapped theme, destination and part');
      const {theme,part,preserve='both',offset=0,length=4,spacing=.5,anchor,minNotes=3,level=.8}=row;
      check(typeof preserve==='string'&&[offset,length,spacing,minNotes,level].every(Number.isFinite)&&
        I.valid(preserve,offset,length,spacing,minNotes,level),'Invalid motif recall settings');
      return [segment,{theme,part,preserve,offset,length,spacing,minNotes,level,...(anchor!==undefined&&{anchor:midi(anchor)})}];
    }));
  }
  const sorted=(rows,field)=>I.order(rows.map(r=>r[field])).map(i=>rows[i]);
  function history(indexes,compiled,themes){
    const catalog=new Map(),visits=new Map(),retained=new Map();
    let waiting=[],order=0;
    for(const [source,hits] of indexes){
      const list=sorted(hits.filter(hit=>themes.has(hit.theme)),'onset'),lookup=new Map();
      for(const hit of list){
        const k=key(hit.part,hit.time,hit.midi);
        if(!lookup.has(k))lookup.set(k,[]);
        lookup.get(k).push(hit);
      }
      catalog.set(source,{list,lookup,times:list.map(h=>h.onset)});
    }
    function record(source,segment,visit,hits,on,local,off){
      const score=compiled[source],beat=round(score.clock.sample(local).beat);
      const gate=round(I.gate(score.clock.sample(I.local_end(local,off)).beat,beat));
      if(!visits.has(visit))visits.set(visit,new Map());
      const lanes=visits.get(visit);
      for(const hit of hits){
        const {appearance,theme,part}=hit,k=JSON.stringify([source,appearance,part]);
        if(!lanes.has(k))lanes.set(k,{theme,source,segment,appearance,part,
          pitched:score.arrangement.parts[part].role!=='percussion',total:hit.count,order:++order,
          last:on,first:on,notes:[],ids:new Set()});
        const row=lanes.get(k);
        if(row.ids.has(hit.note))continue;
        row.ids.add(hit.note);
        row.notes.push({id:hit.note,midi:hit.midi,beat,gate,velocity:hit.velocity});
        row.last=on;
        if(!retained.has(theme))retained.set(theme,new Map());
        const choices=retained.get(theme),slot=row.pitched+':'+row.notes.length,prev=choices.get(slot);
        if(!prev||I.better(rank(row),rank(prev)))choices.set(slot,row);
      }
    }
    function select({theme,minNotes,preserve}){
      const rows=[...new Set(retained.get(theme)?.values())];
      const row=rows[I.preferred(rows.map(rank),Number(minNotes),preserve!=='rhythm')];
      if(!row)return null;
      const beats=I.relative(row.notes.map(n=>n.beat));
      return {source:row.source,segment:row.segment,appearance:row.appearance,part:row.part,
        first:row.first,last:row.last,complete:row.notes.length===row.total,pitched:row.pitched,
        notes:row.notes.map(({beat,...note},i)=>({...note,beat:round(beats[i])}))};
    }
    function schedule({source,segment,from,to,at,layers,gain},end){
      const entry=catalog.get(source);
      if(!entry?.list.length||!gain)return;
      const {list,times}=entry,visit={};
      const hits=list.slice(I.lower(times,from),I.lower(times,to));
      const slots=I.slots(hits.map(h=>({onset:h.onset,off:h.off,muted:layers[h.part]===0})),from,to,at);
      let last;
      for(const slot of slots){
        const on=round(slot.on);
        if(on>=end)continue;
        check(waiting.length<65536,'Motif memory exceeds its pending onset budget');
        last={source,segment,visit,hit:hits[slot.index],on,off:slot.off};
        waiting.push(last);
      }
      if(last)last.finish=true;
    }
    function advance(time){
      if(!waiting.length)return;
      waiting=sorted(waiting,'on');
      const n=I.lower(waiting.map(r=>r.on),time);
      for(const {source,segment,visit,hit,on,off,finish} of waiting.slice(0,n)){
        record(source,segment,visit,[hit],on,hit.onset,off);
        if(finish)visits.delete(visit);
      }
      waiting.splice(0,n);
    }
    return {schedule,advance,record,
      matches(source,part,note){return catalog.get(source)?.lookup.get(key(part,note.time,note.midi));},
      finish(visit){visits.delete(visit);},select,
      inspect(){return Object.fromEntries([...themes].map(theme=>[theme,select({theme,minNotes:1,preserve:'rhythm'})]));}};
  }
  function realize(config,version,score,entry,stop,layers={}){
    const {theme,part,preserve,offset,length,spacing,level}=config;
    const skip=status=>({report:{theme,part,preserve,status,...(version&&{version})},notes:[]});
    if(!version)return skip('unheard');
    if(layers[part]===0)return skip('muted');
    const {clock}=score,start=I.beginning(clock.sample(entry).beat,offset);
    const until=clock.sample(stop).beat;
    if(I.no_room(start,until,length))return skip('no-room');
    const plan=I.fit(version.notes,start,until,length,preserve==='intervals',spacing,level);
    if(!plan.length&&version.notes.length)return skip('no-room');
    const chord=score.program.events.findLast(r=>I.chord(r.time,clock.timeAt({beat:start})));
    const root=score.arrangement.parts[part].role==='percussion'?(score.events[part][0]?.midi??36):
      midi(chord?.root??score.arrangement.score.key?.root??'C4');
    const pitches=I.transpose(version.notes,config.anchor??root,preserve==='rhythm',version.notes[0].midi);
    if(!pitches.length)return skip('pitch-range');
    const notes=plan.map((p,i)=>{
      const beat=round(p.beat),time=round(clock.timeAt({beat})),pitch=pitches[i];
      const gate=round(I.sustain(clock.timeAt({beat:p.end}),time));
      return {part,beat,time,gate,midi:pitch,velocity:p.velocity,frequency:score.program.chordPitch(pitch,time),
        play:{},roundRobin:i,salt:get('hash')([theme,version.appearance,part,version.notes[i].id,beat,pitch])};
    });
    const events=score.events[part].map(n=>({velocity:+n.velocity,start:n.start??n.time,time:n.time,gate:n.gate,choke:n.choke??Infinity}));
    if(I.occupied(notes,events,score.cue?.perTrack[part]?.cuts??[]))return skip('occupied');
    return {notes,report:{theme,part,preserve,status:'scheduled',version,notes:notes.map(({beat,time,midi,gate})=>({beat,time,midi,gate}))}};
  }
  function additions(clip,other){
    if(!clip.recallNotes)return other;
    const part=clip.recall.part,left=[...(other?.[part]??[])],right=[...clip.recallNotes];
    const indices=I.merge([...left.keys()],[...right.keys()]);
    return {...other,[part]:indices.map(({added,index})=>(added?right:left)[index])};
  }
  for(const [k,fn] of Object.entries({compile,history,realize,additions}))
    provide('KIT.procedural.musicMotifRecall.'+k,fn,{partial:k==='history'||k==='realize'});
}
