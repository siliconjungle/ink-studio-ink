const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
export function installForm(I,provide,load){
  const get=name=>load('KIT.procedural.music'+name);
  const hash=parts=>get('Instruments.hash')(parts);
  let catalog;
  const forms=()=>catalog??=Object.fromEntries(I.catalog().map(({id,sections,...info})=>[id,{info,
    sections:sections.map(({minimum:min,bass,keys,lead,melody,...row})=>({
      id:row.id,label:row.label,min,weight:row.weight,pulse:row.pulse,pace:row.pace,
      chords:row.chords,roles:{bass,keys,lead},melody
    }))}]));
  const draw=(seed,...at)=>I.draw(hash([seed,...at]));
  function stock(root,steps,seed){
    const accents=Array.from({length:7},(_,i)=>hash([seed,'accent',i]));
    const notes=I.hook(root,steps,hash([seed,'hook']),accents);
    return {length:8,events:notes.map((note,i)=>({id:'tone-'+i,...note}))};
  }
  function brief(raw={}){
    const fields=get('Instruments.fields'),names=Object.keys(forms());
    check(fields(raw,['title','goal','seed','duration','tempo','key','palette','forms','hook']),'Invalid whole-piece brief fields');
    const {title='Untitled cue',goal='',seed=0,duration=104,tempo=106,key={},palette='chamber',forms:requested=names}=raw;
    check(typeof title==='string'&&title.trim().length>0&&title.length<=120&&typeof goal==='string'&&goal.length<=400&&
      Number.isSafeInteger(seed)&&Number.isFinite(duration)&&Number.isFinite(tempo)&&I.valid(duration,tempo)&&fields(key,['root','mode'])&&
      ['minor','major','dorian','mixolydian'].includes(key.mode??'minor')&&['chamber','electric'].includes(palette)&&
      Array.isArray(requested)&&requested.length>=1&&requested.length<=names.length&&new Set(requested).size===requested.length&&
      Array.from(requested).every(name=>names.includes(name)),'Invalid whole-piece title, duration, tempo, key, palette or forms');
    const root=I.root(get('Harmony.pitchClass')(key.root??'D')),mode=key.mode??'minor',steps=get('Harmony.scaleSteps')(mode);
    const source=get('Motif.motif')(raw.hook??stock(root,steps,seed));
    check(source.length>=2&&source.length<=8&&source.events.length>=3&&source.events.length<=12&&source.events.every(e=>e.velocity>0),
      'A whole-piece hook needs 3–12 audible notes across 2–8 beats');
    const pitches=I.pitches(source.events.map(e=>({absolute:e.midi!=null,midi:e.midi??0,degree:e.degree??0})),root,steps);
    check(pitches.length,'A whole-piece hook must fit inside a three-octave register');
    const hook={length:source.length,events:source.events.map((e,i)=>({...e,midi:pitches[i]}))};
    return {title,goal,seed,duration,tempo,root,mode,steps,palette,forms:requested.slice(),hook};
  }
  function arrange(id,{duration,tempo,seed}){
    const source=forms()[id],rows=source.sections;
    const plan=I.arrange(rows.map(r=>({...r,minimum:r.min})),duration,tempo,rows.map(r=>hash([seed,id,r.id,'span'])));
    return {id,...source.info,bars:plan.bars,sections:rows.map((r,i)=>({...r,...plan.sections[i]})),map:plan.map};
  }
  function round(x,digits=6){
    if(typeof x==='number'&&Number.isInteger(digits)&&digits>=0&&digits<=15&&Math.abs(x)*10**digits<2**52)
      return I.decimal(x,10**digits);
    return Number(x.toFixed(digits));
  }
  const beat=row=>round(row.beat,9);
  function address(row){
    return {beat:beat(row),...(row.clip?{clip:row.clip,voice:row.voice,note:row.note}:{midi:row.midi})};
  }
  function key(row){
    return JSON.stringify(row.clip?[beat(row),row.clip,row.voice,row.note]:[beat(row),row.midi]);
  }
  for(const [k,fn] of Object.entries({brief,arrange,draw,round}))
    provide('KIT.procedural.musicWholeForm.'+k,fn,{partial:k==='brief'||k==='round'});
  provide('KIT.procedural.musicCompositionMoves.round',x=>round(x,8),{partial:true});
  provide('KIT.procedural.musicArrangementLocks.round',x=>round(x,9),{partial:true});
  provide('KIT.procedural.musicTimingEdits.address',address,{partial:true});
  provide('KIT.procedural.musicTimingEdits.key',key,{partial:true});
}
