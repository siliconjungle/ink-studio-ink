const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const note=e=>({midi:e.midi??-1,beat:e.beat,velocity:e.velocity??0,duration:e.duration??0});
const event=e=>({beat:e.beat,time:+e.time,gate:+e.gate,choke:e.choke??Infinity});
const chords=rows=>rows.map(({beat,tones})=>({beat,tones}));
const chromatic=Array.from({length:12},(_,i)=>i);
const attempt=(id,fn)=>{
  try{return {id,...fn()};}
  catch(error){if(error instanceof RangeError)return {id,failure:error.message};throw error;}
};
const unique=(events,max)=>[...new Map(events.map(row=>[row.beat,row])).values()].slice(0,max);
const profiles=[
  {id:'pickup',delay:-.026,gate:.87,accent:[.78,1.16,1]},
  {id:'lean',delay:.018,gate:1.18,accent:[.96,1.18,.81]},
  {id:'short',delay:.004,gate:.55,accent:[1.17,.81,1.05]}
];
const expressive={attack:{attackFade:.10},release:{releaseLimit:.055},breath:{curves:{
  breath:[[0,.85],[.33,.32],[.78,.25],[1,.82]],amplitude:[[0,.44],[.25,.86],[.7,1],[1,.72]]}}};

export function installMoves(I,provide,load){
  const music=key=>load('KIT.procedural.music'+key);
  const round=x=>music('WholeForm.round')(x,8);
  const serialize=(notes,prefix)=>notes.map(({beat,duration,midi,velocity},i)=>({
    id:prefix+i,beat:round(beat),duration:round(duration),midi,velocity}));
  function hash(parts){
    const text=JSON.stringify(parts);
    return I.hash(Array.from({length:text.length},(_,i)=>text.charCodeAt(i))).toString(36);
  }
  const selected=(rows,a,b)=>I.within(rows.map(e=>e.beat),a,b).map(index=>rows[index]);
  const tracks=ctx=>Object.keys(ctx.score.tracks).map(name=>({name,locked:!!ctx.pins[name]}));
  function limits(ctx,part,anchor,width){
    const [low,high]=ctx.ranges[part]??[-1,-1];
    return I.register(anchor,low,high,width,ctx.scale?[...ctx.scale]:chromatic);
  }
  function silence(ctx,parts,from,to,marker){
    const map=ctx.source.cueMap??{};
    const id='search-'+marker+'-'+hash([from,to,parts]);
    const rows=(map.silence??[]).map(w=>({from:w.from,to:w.to,all:!w.parts,parts:w.parts??[]}));
    const previous=map.landmarks??[];
    const edit=I.map_edit(parts,Object.keys(ctx.score.tracks),rows,previous.map(row=>row.id??''),id,from,to);
    check(edit.cuts.length,'Existing silence already covers those tracks');
    const windows=edit.cuts.map(({from,to,part})=>({from,to,parts:[part],mode:'cut'}));
    const landmark={id,beat:to,kind:marker,parts:edit.members};
    return {...map,silence:[...(map.silence??[]),...windows],landmarks:[...edit.kept.map(i=>previous[i]),landmark]};
  }
  function opening(ctx,exposing){
    const {tracks:{lead,pulse},pins,from,to,meter}=ctx;
    const {parts,marker,choices}=I.entrances(tracks(ctx),lead??'',pulse??'',!pins[pulse],from,to,meter,exposing);
    check(lead&&parts.length,exposing?'Choose a melody and an unlocked supporting track':'Choose an unlocked pulse track');
    return choices.map(({bars,start,end,merit})=>attempt('bars-'+String(bars).replace('.','-'),()=>{
      const stop=round(end);
      return {revision:{cueMap:silence(ctx,parts,start,stop,marker)},merit,details:{from:start,to:stop,parts,lead}};
    }));
  }
  function emptyBeat(ctx){
    const {from,to,tracks:{lead},score}=ctx,parts=I.support(tracks(ctx),lead??'');
    check(parts.length,'Choose at least one unlocked supporting track');
    const fixed=Object.keys(score.tracks).filter(p=>!parts.includes(p)).flatMap(p=>score.events[p].map(event));
    const free=parts.flatMap(p=>score.events[p].map(event));
    const slots=I.slots(from,to).filter(w=>I.gap(fixed,free,score.clock.timeAt({beat:w.from}),score.clock.timeAt({beat:w.to})));
    check(slots.length,'No one-beat gap in the hook and protected parts');
    return slots.slice(0,6).map(({from,to},i)=>attempt('rest-'+i,()=>({
      revision:{cueMap:silence(ctx,parts,from,to,'rest')},merit:I.rest_merit(i),details:{from,to,parts,lead}})));
  }
  function clipRevision(ctx,track,id,notes){
    const {from,to}=ctx;
    const clips=(ctx.source.tracks[track].clips??[]).filter(c=>{
      const action=I.clip_action(c.beat,c.length,from,to);
      check(action!==2,'Choose the range of an existing clip or a gap between clips');
      return action===1;
    });
    const clip=music('NoteClips.clip')({id:'search-'+id+'-'+hash([from,to]),beat:from,length:round(I.delta(to,from)),
      voices:[{id:'line',notes}]});
    return {tracks:{[track]:{clips:[...clips,clip]}}};
  }
  function accompaniment(ctx,pedal){
    const {from,to,tracks:{bass,lead},pins,score}=ctx;
    check(bass&&!pins[bass]&&lead,'Choose an unlocked bass and an independent melody');
    const rows=chords(ctx.harmonies),index=I.current(rows,from);
    check(index,'Bass search needs a starting chord');
    const changes=I.changes(rows,index,from,to);
    check(!pedal||changes.length>=2,'A pedal requires a harmonic change inside the phrase');
    const anchor=selected(score.events[bass],from,to)[0]?.midi??music('Harmony.midi')(ctx.harmonies[index-1].root);
    const plan=I.bass(limits(ctx,bass,anchor,12),changes,from,to,pedal);
    check(plan.available,'No bass chord tone meets the register and scale');
    return plan.paths.map(({notes,merit,failure},i)=>attempt('path-'+i,()=>{
      check(failure<0,'No in-range bass chord tone at '+failure);
      return {revision:clipRevision(ctx,bass,pedal?'pedal':'bass-move',serialize(notes,'bass-')),merit,
        details:{from,to,bass,lead,pitches:notes.map(n=>n.midi),harmonicChanges:changes.length-1}};
    }));
  }
  function suspension(ctx,assets){
    const {from,to,tracks:{lead,inner,bass},preferences,pins,score}=ctx;
    check(inner&&lead&&bass&&!pins[inner],'Choose an unlocked inner track and two fixed outer parts');
    const anchor=I.anchor(selected(score.events[inner],from,to)[0]?.midi??-1,
      selected(score.events[lead],from,to)[0]?.midi??69,true);
    const reg=limits(ctx,inner,anchor,9),voice={id:'voice',low:reg.low,high:reg.high,anchor:I.bounded(reg)};
    const candidates=I.suspension(reg,chords(ctx.harmonies),from,to,+preferences.suspensionBeats);
    check(candidates.length,'No prepared stepwise suspension fits the local harmony and register');
    return candidates.map(({at,hold,resolve,delay,merit},i)=>attempt('resolution-'+i,()=>{
      const force={voice:'voice',at,hold,resolve,delay:round(delay)};
      const result=music('Production.voiceLead')(ctx.source,{track:inner,melody:lead,bass,from,to,voices:[voice],
        suspensions:[force],preferences:{dissonance:preferences.dissonance,ties:true}},assets);
      const row=result.variants.find(x=>x.id==='suspensions')??result.variants[0];
      check(row,'No distinct voice-leading result for that suspension');
      return {revision:row.revision,merit,details:{from,to,inner,lead,bass,...force}};
    }));
  }
  function contrary(ctx){
    const {from,to,tracks:{inner,lead},pins,score}=ctx;
    check(inner&&lead&&!pins[inner],'Choose a melody and unlocked inner track');
    const melody=unique(selected(score.events[lead],from,to),10).map(note);
    check(melody.length>=2,'Contrary motion needs at least two melody attacks');
    const anchor=I.anchor(selected(score.events[inner],from,to)[0]?.midi??-1,melody[0].midi,false);
    const reg=limits(ctx,inner,anchor,8),rows=chords(ctx.harmonies);
    return [-4,0,4].map((shift,i)=>attempt('line-'+i,()=>{
      const {notes,opposite,merit}=I.contrary(reg,rows,melody,from,to,shift);
      check(opposite>0,'No contrary steps fit the active chords and register');
      return {revision:clipRevision(ctx,inner,'contrary',serialize(notes,'line-')),merit,
        details:{from,to,inner,lead,oppositeMoves:opposite,pitches:notes.map(n=>n.midi)}};
    }));
  }
  function sectionNotes(ctx,part){
    const {section,score:{arrangement}}=ctx;
    check(!arrangement.materials[part].find(row=>row.section===section.id)?.sustain,'Choose a note-driven track');
    return arrangement.cues.filter(row=>row.part===part&&row.section===section.id).map(e=>({id:e.id,
      beat:round(I.delta(e.beat,section.beat)),duration:round(e.duration),degree:e.degree,velocity:e.velocity,
      ...(e.midi!==undefined&&{midi:e.midi}),...(e.play&&{play:e.play})}));
  }
  function adopt(ctx,part,events){
    const {section}=ctx;
    return {part,section:section.id,scope:'section',adopt:music('Motif.motif')({length:I.delta(section.end,section.beat),events})};
  }
  function percussionEdit(ctx,part,windows,hits,drops=[]){
    const start=ctx.section.beat;
    const kept=sectionNotes(ctx,part).flatMap(e=>{
      const duration=round(I.retained(e.beat,e.duration,start,windows,drops));
      return duration>1e-7?[{...e,duration}]:[];
    });
    const added=hits.map(({beat,duration,velocity},i)=>({id:'search-hit-'+hash([beat,part])+'-'+i,
      beat:round(I.delta(beat,start)),duration,velocity}));
    return adopt(ctx,part,[...kept,...added]);
  }
  function handoff(ctx){
    const {from,to,meter,score,tracks:{lead,percussion},pins}=ctx;
    check(lead&&percussion&&!pins[lead]&&pins[percussion]!=='all','Handoff needs an unlocked melody and percussion track');
    const notes=unique(selected(score.events[lead],from,I.hook_end(from,to,meter)),6).map(note);
    check(notes.length>=2,'Handoff needs at least two hook attacks');
    return I.handoffs(notes.length).map(count=>attempt('hits-'+count,()=>{
      const end=round(I.last(notes,count,to));
      const hits=I.handoff(notes,count,end).map(h=>({...h,duration:round(h.duration)}));
      return {revision:{cueMap:silence(ctx,[lead],from,end,'hook-return'),edits:[percussionEdit(ctx,percussion,[{from,to:end}],hits)]},
        merit:I.hook_merit(count),details:{from,to:end,lead,percussion,beats:hits.map(h=>h.beat)}};
    }));
  }
  function drumAnswer(ctx){
    const {from,to,score,tracks:{lead,percussion},pins}=ctx;
    check(lead&&percussion&&!pins[percussion],'Choose a melody and unlocked percussion track');
    const notes=selected(score.events[lead],from,to);
    check(notes.length,'Drum answer needs a lead phrase');
    const at=time=>score.clock.sample(time).beat;
    const carry=at(I.prior(score.events[lead].map(event),from));
    const rows=notes.map(e=>({from:at(e.time),to:at(I.release(event(e)))}));
    const gaps=I.gaps(rows,from,to,carry).map(w=>({from:round(w.from),to:w.to}));
    check(gaps.length,'No lead gaps with room for an answer');
    return [.32,.57,.77].map(fraction=>attempt('gap-'+String(fraction).slice(2),()=>{
      const hits=I.fits(I.answers(gaps,fraction).map(h=>({...h,beat:round(h.beat)})),to);
      check(hits.length,'No answer fits inside the phrase');
      return {revision:{edits:[percussionEdit(ctx,percussion,I.windows(hits),hits,notes.map(n=>n.beat))]},
        merit:I.answer_merit(hits.length,fraction),details:{from,to,percussion,lead,beats:hits.map(h=>h.beat)}};
    }));
  }
  function detail(ctx){
    const {tracks:{lead},pins,source,from,to,preferences}=ctx;
    check(lead&&pins[lead]!=='all','Choose an editable melody track');
    const track=source.tracks[lead],patch=source.patches[track.patch],clips=track.clips??[];
    const available=[...Object.keys(patch.articulations??{}),...(patch.zones??[]).flatMap(z=>z.articulation?[z.articulation]:[])];
    const articulation=preferences.articulation??available[0];
    check(!preferences.articulation||available.includes(articulation),'Lead patch has no requested articulation');
    const choices=[...profiles],gesture=preferences.gesture;
    if(Object.hasOwn(expressive,gesture))choices.push({id:gesture,delay:0,gate:1,accent:[1,1,1],play:expressive[gesture]});
    const native=I.native(clips.map(c=>({from:c.beat,to:c.length})),from,to);
    return choices.map(profile=>{
      let changed=0;
      function shape(notes,origin){
        const rows=notes.map(n=>({beat:n.beat,velocity:n.velocity??.8,delay:n.play?.delay??0,gate:n.play?.gate??1,tie:!!n.tie}));
        const touches=I.touches(rows,origin,from,to,changed,{delay:profile.delay,gate:profile.gate,play:!!profile.play},profile.accent);
        const output=notes.slice();
        for(const {index,delay,gate,velocity,art} of touches){
          const n=notes[index],old=n.play??{};
          const play={...old,...profile.play,...(profile.play?.curves&&{curves:{...old.curves,...profile.play.curves}}),
            delay,gate,...(art&&articulation&&{articulation})};
          output[index]={...n,velocity,play};
        }
        changed+=touches.length;
        return output;
      }
      const revision=native?{tracks:{[lead]:{clips:clips.map(c=>({...c,voices:c.voices.map(v=>({...v,notes:shape(v.notes,c.beat)}))}))}}}:
        {edits:[adopt(ctx,lead,shape(sectionNotes(ctx,lead),ctx.section.beat))]};
      check(changed>0,'No untied melody attacks in the note window');
      return {id:profile.id,revision,merit:I.gesture_merit(changed,profile.id===gesture),
        details:{from,to,lead,notes:changed,...(articulation&&{articulation})}};
    });
  }
  const moves={exposed:ctx=>opening(ctx,true),'late-pulse':ctx=>opening(ctx,false),handoff,
    'bass-move':ctx=>accompaniment(ctx,false),pedal:ctx=>accompaniment(ctx,true),suspension,
    'drum-answer':drumAnswer,contrary,'empty-beat':emptyBeat,'note-gesture':detail};
  for(const [key,fn] of Object.entries(moves))
    provide('KIT.procedural.musicCompositionMoves.moves.'+key,fn,{partial:key!=='exposed'&&key!=='late-pulse'});
}
