const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const finite=(v,a,b)=>Number.isFinite(v)&&v>=a&&v<=b;
const record=v=>v&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const fields=(v,keys)=>record(v)&&Object.keys(v).every(k=>keys.includes(k));
const clone=v=>JSON.parse(JSON.stringify(v));
const rounded=x=>Number(x.toFixed(9));
const six=x=>Number(x.toFixed(6));
const pack=rows=>rows.map(e=>({time:e.time,beat:e.beat,gate:e.gate??0,midi:e.midi??-1,velocity:e.velocity??0}));
const block=4096;

export function installArranging(I,provide,load){
  const music=key=>load('KIT.procedural.music'+key);
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  const id=x=>music('Instruments.id')(x);
  const compile=(source,assets)=>music('Production.compile')(source,assets);
  function revise(source,spec={},assets={}){
    check(fields(spec,['id','edits','pin','unpin','tracks','patches','harmonies','changes','room','gain','cueMap','grooveMap'])&&
      (spec.id===undefined||id(spec.id)),'Invalid production revision');
    const baseline=compile(source,assets),next=clone(source);
    const after=music('Composer.revise')(clone(baseline.arrangement.definition),
      {edits:spec.edits,pin:spec.pin,unpin:spec.unpin}).value;
    next.arrangement=clone(after.definition);
    const locked=music('Composer.locks')(after);
    for(const [key,patch] of Object.entries(spec.patches??{})){
      check(id(key)&&record(patch),'Invalid replacement patch');
      next.patches[key]=clone(patch);
    }
    for(const [key,track] of Object.entries(spec.tracks??{})){
      check(id(key)&&Object.hasOwn(after.parts,key)&&record(track),'Invalid track revision');
      next.tracks[key]={...next.tracks[key],...clone(track)};
    }
    for(const [key,h] of Object.entries(spec.harmonies??{})){
      check(id(key)&&record(h),'Invalid replacement harmony');
      next.arrangement.score.harmonies[key]=clone(h);
    }
    if(spec.changes!==undefined){
      check(Array.isArray(spec.changes)&&spec.changes.length<=64,'A revision needs bounded chord changes');
      const old=next.arrangement.score.changes??[],names=spec.changes.map(row=>row.id);
      check(new Set(names).size===names.length,'Chord change IDs must be unique');
      const ids=I.retained(old.map(row=>row.id??''),names.map(k=>k??''));
      next.arrangement.score.changes=ids.map(i=>old[i]).concat(clone(spec.changes));
    }
    if(spec.room!==undefined)next.room={...next.room,...clone(spec.room)};
    for(const key of ['cueMap','grooveMap']){
      if(spec[key]===null)delete next[key];
      else if(spec[key]!==undefined)next[key]=clone(spec[key]);
    }
    if(spec.gain!==undefined)next.gain=spec.gain;
    const compiled=compile(next,assets);
    for(const [name,reason] of Object.entries(locked)){
      const patch=source.tracks[name]?.patch;
      const signature=(score,spec)=>[score.arrangement.parts[name],score.events[name],spec.tracks[name],spec.patches[patch]]
        .map(v=>JSON.stringify(v)??'');
      check(I.unchanged(signature(baseline,source),signature(compiled,next)),
        'Production revision changes a pinned part '+name+' ('+reason.join(', ')+')');
      if(source.tracks[name]===undefined)for(const cue of baseline.arrangement.cues.filter(c=>c.part===name))
        check(JSON.stringify(baseline.program.pitch(name,cue.time))===JSON.stringify(compiled.program.pitch(name,cue.time)),
          'Production revision changes the pitch of a pinned cue '+name);
    }
    return freeze(next);
  }
  function context(score,section,names={}){
    check(fields(names,['lead','bass','kick','snare','hat','pad']),'Choose known phrase roles');
    const {arrangement,tracks}=score;
    function role(type,kind=type){
      if(names[kind]!==undefined){
        check(Object.hasOwn(tracks,names[kind])&&arrangement.parts[names[kind]].role===type,'Role has no matching part');
        return names[kind];
      }
      return Object.keys(tracks).find(k=>type==='percussion'?k===kind||arrangement.parts[k].voice.instrument===kind:
        arrangement.parts[k].role===type);
    }
    const lead=role('lead'),bass=role('bass'),kick=role('percussion','kick'),snare=role('percussion','snare');
    const pad=role('pad'),hat=role('percussion','hat');
    const s=I.section(section.beat,section.end,arrangement.score.tempoMap?.beatsPerBar??4);
    const at=beat=>score.clock.timeAt({beat:rounded(I.absolute(s,beat))});
    const delay=(part,beat)=>music('Production.grooveAt')(tracks[part].groove,beat).delay;
    const backing=k=>k?I.active(pack(score.events[k]),at(s.turn),at(s.end)):[];
    const events=score.program.events,times=events.map(e=>e.time);
    const harmonyAt=time=>events[I.chord(times,time)-1];
    const harmony=harmonyAt(at(s.turn)),destination=harmonyAt(at(s.end))??harmony;
    function tones(chord){
      const spec=arrangement.score.harmonies[chord.harmony],midi=music('Harmony.midi');
      return spec.notes?.filter(x=>x!==null).map(midi)??music('Harmony.chord')(chord.root,chord.quality);
    }
    function local(key){
      return arrangement.cues.filter(e=>e.part===key&&e.section===section.id).map(e=>({
        beat:rounded(I.offset(s,e.beat)),duration:rounded(I.duration(section.end,e.beat,e.duration)),
        velocity:e.velocity,degree:e.degree,...(e.midi!==undefined&&{midi:e.midi}),...(e.play&&{play:e.play})}));
    }
    function edit(part,notes){
      return {part,section:section.id,scope:'section',adopt:music('Motif.motif')({length:s.end,events:notes})};
    }
    function retain(notes){
      const kept=notes.filter(n=>n.beat<s.turn);
      const last=kept.at(-1);
      if(last)last.duration=I.duration(s.turn,last.beat,last.duration);
      return kept;
    }
    return {lead,bass,kick,snare,pad,hat,s,at,delay,backing,harmonyAt,harmony,destination,tones,local,edit,retain};
  }
  function proposeLead(score,section,c,seed){
    const {lead,kick,snare,hat,bass,backing,harmony,destination,at,s,tones,harmonyAt}=c;
    const notes=c.local(lead);
    if(!notes.length||!harmony||!destination)return null;
    const drums=[...backing(kick),...backing(snare),...backing(hat)].sort((a,b)=>a.time-b.time);
    const trials=I.candidates(s).map((beat,i)=>({beat,time:at(beat),delay:c.delay(lead,I.absolute(s,beat)),
      word:music('Instruments.hash')([seed,section.id,i+1])}));
    const choice=I.rank(s,drums,backing(bass),trials);
    if(!choice.opening||!choice.ending)return null;
    const a=trials[choice.opening-1],b=trials[choice.ending-1];
    const first=tones(harmonyAt(a.time)??harmony),last=tones(harmonyAt(b.time)??harmony),next=tones(destination);
    if(!first.length||!last.length||!next.length)return null;
    const anchor=I.before(pack(score.events[lead]),I.absolute(s,s.turn),64,false);
    const p=I.lead(s,anchor,choice.avoid,a.beat,b.beat,first,last,next);
    return c.edit(lead,[...c.retain(notes),{beat:a.beat,duration:p.pulse,midi:p.takeoff,velocity:.83,
      play:{brightness:.8,articulation:'pluck'}},{beat:b.beat,duration:p.hold,midi:p.landing,velocity:.68,
      play:{brightness:.48,vibrato:9,articulation:'hold'}}]);
  }
  function pocket(score,c,locked){
    const {bass,kick,snare,lead,backing,destination,at,s,tones,harmonyAt}=c,edits=[];
    const plan=I.pocket(s,backing(kick)),melody=backing(lead);
    if(bass&&!locked[bass]&&plan.eligible&&destination){
      const keep=c.retain(c.local(bass));
      const reference=I.before(pack(score.events[bass]),I.absolute(s,s.turn),38,true);
      const fill=plan.hits.map((e,i)=>{
        const beat=rounded(I.offset(s,e.beat)),time=at(beat);
        const {midi,velocity,duration,delay,brightness}=I.bass(s,plan,i,reference,beat,tones(harmonyAt(time)),time,c.delay(bass,e.beat));
        return {beat,midi,velocity,duration,play:{delay,brightness}};
      }).filter(e=>e.duration>=.012);
      const midi=I.root(fill.at(-1)?.midi??reference,music('Harmony.midi')(destination.root));
      fill.push({beat:plan.landing,midi,velocity:.76,duration:I.bass_gate(s.end,plan.landing),play:{glide:.025,brightness:.63}});
      edits.push(c.edit(bass,keep.concat(fill)));
    }
    if(snare&&!locked[snare]){
      const old=c.local(snare);
      const anchors=old.filter(e=>e.beat>=s.turn&&e.velocity>=.65);
      const pulse=old.length?I.pulses(s).find(b=>I.free(b,at(b),c.delay(snare,I.absolute(s,b)),melody,anchors.map(e=>e.beat))):undefined;
      if(pulse!==undefined){
        const fill=[...anchors,{beat:pulse,duration:.07,degree:1,velocity:.43,play:{articulation:'ghost'}}].sort((a,b)=>a.beat-b.beat);
        for(let i=0;i+1<fill.length;i++)fill[i].duration=I.duration(fill[i+1].beat,fill[i].beat,fill[i].duration);
        edits.push(c.edit(snare,c.retain(old).concat(fill)));
      }
    }
    return edits;
  }
  function suggest(source,options={},assets={}){
    check(fields(options,['section','parts','seed','unpin','intent'])&&Number.isSafeInteger(options.seed??0)&&
      (options.unpin===undefined||Array.isArray(options.unpin))&&[undefined,'lead','pocket','arrival'].includes(options.intent),
      'Invalid phrase suggestion options');
    const score=compile(source,assets),plan=score.arrangement;
    const section=options.section?plan.sections.find(s=>s.id===options.section):plan.sections.at(-2)??plan.sections[0];
    check(section&&section.end-section.beat<=256&&section.bars>=1,'Choose a bounded arrangement section');
    const c=context(score,section,options.parts),locked=music('Composer.locks')(plan,options.unpin),unpin=options.unpin??[];
    check(unpin.every(pin=>plan.pins.includes(pin)),'Suggestion unpin must name an active pin');
    const variants=[],blocked=[];
    function add(id,parts,summary,revision){
      const held=parts.filter(p=>locked[p]);
      if(held.length){blocked.push({id,parts:held,pins:[...new Set(held.flatMap(p=>locked[p]))]});return;}
      if(!revision)return;
      const variant={id,...revision,...(unpin.length&&{unpin})};
      revise(source,variant,assets);
      variants.push({id,section:section.id,parts,summary,revision:variant});
    }
    if(c.lead&&(!options.intent||options.intent==='lead')){
      const edit=locked[c.lead]?null:proposeLead(score,section,c,options.seed??0);
      add('lead',[c.lead],'Keep the hook and answer in gaps between audible drum attacks, aiming at the next harmony.',edit&&{edits:[edit]});
    }
    if(!options.intent||options.intent==='pocket'){
      const edits=pocket(score,c,locked);
      if(edits.length)add('pocket',edits.map(e=>e.part),
        'Anchor the bass to the kick, anticipate the next root, and place a snare pickup in a lead gap.',{edits});
    }
    if(c.pad&&score.tracks[c.pad].pad&&(!options.intent||options.intent==='arrival')){
      const old=source.tracks[c.pad].pad,config=score.tracks[c.pad].pad;
      const {anchor,every,length,offset}=I.pad(c.destination?c.tones(c.destination):[],config.min,config.max,config.top,c.s.meter);
      const row={...old.sections?.[section.id],anchor,spread:.042,tie:true,brightness:.68,rhythm:{every,length,offset,velocity:.76}};
      add('arrival',[c.pad],'Revoice the pad toward the destination chord and give it staggered pulses.',
        {tracks:{[c.pad]:{pad:{...old,sections:{...old.sections,[section.id]:row}}}}});
    }
    return freeze({section:section.id,variants,blocked});
  }
  function analysisWindow(raw,total,defaultRate){
    const {start=0,end=I.preview(+start,total),sampleRate=defaultRate}=raw;
    return {start,end,sampleRate,valid:finite(start,0,total)&&finite(end,start,total)&&end>start&&end-start<=30&&
      Number.isSafeInteger(sampleRate)&&finite(sampleRate,8000,48000)};
  }
  function rendered(score,raw){
    check(fields(raw,['start','end','sampleRate','kick','bass']),'Invalid rendered analysis options');
    const {start,end,sampleRate,valid}=analysisWindow(raw,score.end,16000);
    check(valid,'Rendered analysis needs a window of up to thirty seconds');
    const {report,stems}=music('Production.renderCompiled')(score,{start,end,sampleRate,stems:true});
    const first=report.firstSample,frames=report.endSample-first;
    function levels({samples}){
      let state={power:0,peak:0};
      for(let i=0;i<samples.length;i+=block)state=I.levels(Array.from(samples.subarray(i,i+block)),state);
      return {rms:I.rms(state.power,samples.length),peak:state.peak};
    }
    function energies({samples}){
      const sums=new Float64Array(frames+1);
      let state={low:0,high:0,energy:0};
      for(let i=0;i<samples.length;i+=block){
        const batch=I.band(Array.from(samples.subarray(i,i+block)),state,sampleRate);
        sums.set(batch.energy,1+i/2);
        state=batch.state;
      }
      return sums;
    }
    const names=Object.keys(score.tracks);
    const kick=raw.kick??names.find(k=>k==='kick'||score.arrangement.parts[k].voice.instrument==='kick');
    const bass=raw.bass??names.find(k=>score.arrangement.parts[k].role==='bass');
    check([kick,bass].every(k=>k===undefined||names.includes(k))&&(kick===undefined||kick!==bass),
      'Choose distinct production tracks for kick and bass analysis');
    const attacks=[];
    if(kick&&bass){
      const x=energies(stems[kick]),y=energies(stems[bass]);
      for(const {beat,time} of I.attacks(pack(score.events[kick]),start,end)){
        const {at,to}=I.attack(time,sampleRate,first,frames);
        if(to<=at)continue;
        const {kickRms,bassRms,defined,db}=I.low(x[at],x[to],y[at],y[to],at,to);
        attacks.push({beat,time,kickRms,bassRms,bassOverKickDb:defined?Number(db.toFixed(2)):null});
      }
    }
    return {...report,start,end,stems:Object.fromEntries(Object.entries(stems).map(([key,stem])=>[key,levels(stem)])),
      ...(kick&&bass&&{lowEnd:{tracks:[kick,bass],bandHz:[30,180],windowSeconds:.065,attacks}})};
  }
  function analyze(source,assets={},options={}){
    check(fields(options,['section','window','audio'])&&finite(options.window??.055,.005,.2),'Invalid production analysis options');
    const score=compile(source,assets),window=options.window??.055,plan=score.arrangement;
    const sections=plan.sections.filter(s=>options.section===undefined||s.id===options.section);
    check(sections.length,'Unknown production analysis section');
    const tracks=Object.entries(score.events).map(([part,notes])=>[part,pack(notes)]);
    const details=sections.map(s=>{
      const rows=tracks.map(([part,notes])=>[part,I.slice(notes,s.time,s.endTime)]);
      const pairs=[];
      for(const [i,[first,a]] of rows.entries())for(const [second,b] of rows.slice(i+1)){
        const {count,examples}=I.pairs(a,b,window);
        if(count)pairs.push({parts:[first,second],count,examples:examples.map(e=>({...e,milliseconds:rounded(e.milliseconds)}))});
      }
      const next=plan.sections.find(row=>row.beat===s.end);
      const crossing=next?tracks.flatMap(([part,events])=>plan.parts[part].role==='percussion'?[]:
        I.crossing(events,next.time).map(midi=>({part,note:music('Harmony.pitchName')(midi)}))):[];
      const harmony=score.program.events.filter(e=>e.time>=s.time&&e.time<s.endTime).map(({beat,root,quality})=>({beat,root,quality}));
      return {id:s.id,range:[s.time,s.endTime],pairs,harmony,crossing,
        attacks:Object.fromEntries(rows.map(([key,notes])=>[key,notes.length]))};
    });
    return freeze({duration:score.end,window,sections:details,...(options.audio!==undefined&&{audio:rendered(score,options.audio)})});
  }
  function scale(audio,gain){
    const samples=new Float32Array(audio.samples.length);
    for(let i=0;i<samples.length;i+=block)samples.set(I.scale(Array.from(audio.samples.subarray(i,i+block)),gain),i);
    return {...audio,samples};
  }
  function audition(source,variants,assets={},options={}){
    check(Array.isArray(variants)&&variants.length>=1&&variants.length<=8&&fields(options,['start','end','sampleRate','target','ceiling']),
      'Audition needs one to eight production variants');
    const baseline=compile(source,assets),{target=-17,ceiling=-1}=options;
    const {start,end,sampleRate,valid}=analysisWindow(options,baseline.end,48000);
    check(valid&&finite(target,-35,-9)&&finite(ceiling,-8,-.1),'Invalid production audition window or target');
    check(I.budget(end,start,sampleRate,variants.length,Object.keys(baseline.tracks).length),
      'Production audition exceeds its combined sample budget');
    const used=new Set(),meters=music('Production.meters');
    const takes=variants.map(revision=>{
      check(id(revision?.id)&&!used.has(revision.id),'Audition IDs must be unique');
      used.add(revision.id);
      const production=Object.keys(revision).length===1?source:revise(source,revision,assets);
      const {value,stems,report}=music('Production.render')(production,assets,{start,end,sampleRate,stems:true});
      return {id:revision.id,production,value,stems,report,before:meters(value,true)};
    });
    const match=I.balance(takes.map(({before})=>({active:before.lufs!==null,lufs:before.lufs??0,peak:before.truePeak})),target,ceiling);
    for(const [i,take] of takes.entries()){
      const {factor,peak:truePeak}=match.gains[i];
      take.value=scale(take.value,factor);
      take.stems=Object.fromEntries(Object.entries(take.stems).map(([k,v])=>[k,scale(v,factor)]));
      const {peak,rms}=meters(take.value);
      take.report={...take.report,peak,rms,clipped:0,lufs:take.before.lufs===null?null:six(match.target),
        gain:six(factor),truePeak:six(truePeak),stems:Object.fromEntries(Object.entries(take.stems).map(([k,v])=>[k,meters(v)]))};
    }
    return {takes,report:{start,end,sampleRate,target:match.target,takes:takes.map(t=>({id:t.id,...t.report}))}};
  }
  for(const base of ['KIT.music.production','KIT.procedural.musicProduction'])
    for(const [k,fn] of Object.entries({revise,suggest,analyze,audition}))provide(base+'.'+k,fn,{partial:true});
}
