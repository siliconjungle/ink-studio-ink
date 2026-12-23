const id=v=>typeof v==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(v)&&!['constructor','prototype','__proto__'].includes(v);
const fields=(v,keys)=>v&&[Object.prototype,null].includes(Object.getPrototypeOf(v))&&Object.keys(v).every(k=>keys.includes(k));
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const round=n=>Number(n.toFixed(9));
const modes=[undefined,'attacks','layer'];
const windows=rows=>rows.map(({from,to})=>({from,to}));

export function installClips(I,provide,load,original){
  function clip(raw){
    check(fields(raw,['id','beat','length','voices','mode','timing','loopBeats'])&&id(raw.id)&&
      Number.isFinite(raw.beat)&&Number.isFinite(raw.length)&&(raw.loopBeats===undefined||Number.isFinite(raw.loopBeats))&&
      modes.includes(raw.mode)&&(raw.timing===undefined||raw.timing==='played')&&Array.isArray(raw.voices)&&
      I.valid_clip(raw.beat,raw.length,raw.loopBeats??raw.length,raw.voices.length),
      'A note clip needs a name, beat range and one to eight named voices');
    const midi=load('KIT.procedural.musicHarmony.midi'),motif=load('KIT.procedural.musicMotif.motif');
    const voices=Array.from(raw.voices,voice=>{
      check(fields(voice,['id','notes'])&&id(voice.id)&&Array.isArray(voice.notes)&&voice.notes.length<=512,
        'A clip voice needs a name and editable notes');
      const ties=new Set();
      const events=Array.from(voice.notes,row=>{
        check(fields(row,['id','beat','duration','midi','velocity','play','tie'])&&id(row.id)&&
          (row.tie===undefined||typeof row.tie==='boolean')&&(!row.tie||row.play===undefined),
          'A clip note needs an ID, timing and MIDI pitch. A tie inherits its attack expression');
        const {tie,...note}=row;
        if(tie)ties.add(note.id);
        return {...note,midi:midi(note.midi)};
      });
      const normalized=motif({length:raw.loopBeats??raw.length,events});
      return {id:voice.id,notes:normalized.events.map(({degree,...note})=>
        ties.has(note.id)?{...note,tie:true}:note)};
    });
    check(new Set(voices.map(v=>v.id)).size===voices.length,'Note clip voice IDs must be unique');
    const result={id:raw.id,beat:raw.beat,length:raw.length,voices};
    for(const k of ['loopBeats','mode','timing'])if(raw[k]!==undefined)result[k]=raw[k];
    return original('KIT.procedural.data.freeze')(result);
  }
  function rows(raw,clock,program,end){
    check(Array.isArray(raw)&&raw.length<=256,'A track can place up to 256 note clips');
    const spans=Array.from(raw,clip),groups=[[],[],[]],ids=new Set();
    for(const i of I.order(spans.map(s=>s.beat),[],0)){
      const span=spans[i],mode=modes.indexOf(span.mode),group=groups[mode],last=group.at(-1);
      check(!ids.has(span.id)&&I.within({beat:span.beat,size:span.length,mode},end,
        last?I.end_beat(last.beat,last.length):0),
        'Note clip placements need unique IDs and nonoverlapping ranges within each mode');
      ids.add(span.id);
      group.push(span);
    }
    const result={windows:[],notes:[],attacks:[],extra:[]};
    let count=0;
    const at=beat=>clock.timeAt({beat:round(beat)});
    for(const [mode,group] of groups.entries()){
      const active=new Map();
      for(const span of group){
        const from=at(span.beat),to=at(I.end_beat(span.beat,span.length));
        check(from>=0&&from<to,'Note clips need a positive range on the cue clock');
        if(mode===0)result.windows.push({from,to});
        if(mode===1)result.attacks.push({from,to});
        const period=span.loopBeats??span.length,looped=span.loopBeats!==undefined;
        for(let i=0;I.next_loop(i,period,span.length);i++){
          for(const voice of span.voices)for(const note of voice.notes){
            const offset=round(I.offset(i,period,note.beat));
            const addr=I.address(span.beat,span.length,offset,note.duration);
            if(!addr.play)continue;
            check(++count<=4096,'The track exceeds its note-clip budget');
            const beat=round(addr.beat),time=clock.timeAt({beat}),stop=at(addr.stop);
            const crop=I.crop(looped,stop,to);
            if(note.tie){
              const prev=active.get(voice.id);
              check(prev&&I.adjacent(prev.end,time,prev.midi,note.midi,prev.velocity),
                'A clip tie needs an audible adjacent note with the same voice and pitch');
              check((prev.play.gate??1)===1&&(prev.play.retrigger??1)===1,
                'A tied clip attack needs a full gate and a single trigger');
              prev.end=stop;
              if(crop)prev.clipEnd=to;
              (prev.ties??=[]).push({clip:span.id,note:note.id});
            }else{
              const row={beat,time,end:stop,midi:note.midi,frequency:program.chordPitch(note.midi,time),
                velocity:note.velocity,voice:voice.id,clip:span.id,note:note.id,play:note.play??{},
                ...(looped&&{clipLaunch:from}),...(crop&&{clipEnd:to}),...(span.timing==='played'&&{played:true})};
              (mode===0?result.notes:result.extra).push(row);
              active.set(voice.id,row);
            }
          }
        }
      }
    }
    return result;
  }
  function overlay(base,compiled,clock){
    if(!compiled)return base;
    const cuts=windows(compiled.windows),kept=[];
    for(const row of base){
      for(const {time,end,split,unchanged} of I.retain(row.time,row.end,cuts)){
        kept.push(unchanged?row:{...row,time,beat:clock.sample(time).beat,...(split&&{end})});
      }
    }
    const notes=kept.concat(compiled.notes),all=notes.concat(compiled.extra);
    return I.order(all.map(r=>r.time),windows(compiled.attacks),notes.length).map(i=>all[i]);
  }
  function edit(clips,address,set){
    check(fields(address,['clip','voice','note'])&&Object.keys(address).length===3&&Object.values(address).every(id)&&
      fields(set,['beat','duration','midi','velocity','play','tie']),'Invalid addressed note edit');
    const clone=original('KIT.procedural.data.clone'),result=clone(clips??[]);
    const find=(rows,key)=>rows?.[I.find(rows.map(row=>row.id),key)];
    const item=find(result,address.clip),voice=find(item?.voices,address.voice),note=find(voice?.notes,address.note);
    check(note,'Unknown editable clip note');
    Object.assign(note,clone(set));
    return result;
  }
  for(const [name,fn] of Object.entries({clip,rows,overlay,edit}))
    provide('KIT.procedural.musicNoteClips.'+name,fn,{partial:name!=='overlay'});
}
