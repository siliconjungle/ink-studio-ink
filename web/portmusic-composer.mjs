const format='ink-studio/phrase-arrangement';
const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const record=v=>v&&typeof v==='object'&&[null,Object.prototype].includes(Object.getPrototypeOf(v));
const fields=(o,keys)=>record(o)&&Object.keys(o).every(k=>keys.includes(k));
const integer=(n,a,b)=>Number.isSafeInteger(n)&&n>=a&&n<=b;
const clone=v=>JSON.parse(JSON.stringify(v));
const fixed=v=>Number(v.toFixed(9));
const roles={
  bass:{register:-12,voice:{waveform:'sine',gain:.23,attack:.023,release:.095,partials:[[2,.27],[3,.09]]}},
  percussion:{register:0,voice:{instrument:'hat',gain:.13,attack:.005,release:.04,motion:{follow:'fixed'}}},
  pad:{register:0,voice:{waveform:'sine',gain:.115,attack:.19,release:.28,partials:[[2,.14],[3,.06]]}},
  lead:{register:0,voice:{waveform:'triangle',gain:.15,attack:.019,release:.10,partials:[[3,.12],[5,.05]]}},
  visual:{register:0,voice:{gain:0,attack:.035,release:.22,motion:{follow:'fixed'}}}
};

export function installComposer(I,provide,load){
  const music=key=>load('KIT.procedural.music'+key);
  const hash=text=>I.seed(Array.from({length:text.length},(_,i)=>text.charCodeAt(i)));
  const id=v=>music('Instruments.id')(v);
  function named(raw,max,validate){
    check(record(raw)&&Object.keys(raw).length<=max&&Object.keys(raw).every(id),'Expected a bounded named table');
    return Object.fromEntries(Object.entries(raw).map(([k,value])=>[k,validate(value,k)]));
  }
  function partLocks(definition,pins){
    const input=pins.map(pin=>{
      const b=pin.startsWith('binding:')?definition.score.bindings?.[pin.slice(8)]:null;
      return {direct:pin.startsWith('part:')?pin.slice(5):'',voice:b?.voice??'',from:b?.from??'',pair:b?.pair??[],global:b?.pair==null};
    });
    const held=new Map();
    for(const {part,pin} of I.locks(input,Object.keys(definition.parts))){
      if(!held.has(part))held.set(part,[]);
      held.get(part).push(pins[pin]);
    }
    return held;
  }
  function compose(raw){
    check(fields(raw,['score','motifs','parts','sections','seed','pins'])&&record(raw.score)&&
      raw.score.voices===undefined&&raw.score.duration===undefined&&Array.isArray(raw.sections)&&
      integer(raw.sections.length,1,64)&&Number.isSafeInteger(raw.seed??0),
      'An arrangement needs a score template and bounded sections');
    const seed=raw.seed??0,score=clone(raw.score);
    const motifs=named(raw.motifs,128,x=>music('Motif.motif')(x));
    function material(x){
      if(x==null)return null;
      if(typeof x==='string')x={motif:x};
      check(fields(x,['motif','sustain','operations','seed'])&&
        (x.sustain===true?x.motif===undefined&&x.operations===undefined:Object.hasOwn(motifs,x.motif))&&
        (x.seed===undefined||Number.isSafeInteger(x.seed)),'Unknown or invalid part material');
      return clone(x);
    }
    const parts=named(raw.parts,8,(part,key)=>{
      check(fields(part,['role','material','mode','register','pitch','voice'])&&Object.hasOwn(roles,part.role),
        'A part needs a named bass, percussion, pad, lead or visual role');
      const preset=roles[part.role],{register=preset.register,pitch='chord',voice={}}=part;
      check(integer(register,-48,48)&&['chord','key'].includes(pitch)&&record(voice)&&
        !['id','sequence','rhythm'].some(k=>Object.hasOwn(voice,k)),'Invalid arrangement part voice or pitch mapping');
      const mode=music('Harmony.scaleSteps')(part.mode??score.key?.mode);
      return {role:part.role,material:material(part.material),mode,register,pitch,voiceSpec:{...preset.voice,...clone(voice),id:key}};
    });
    check(Object.keys(parts).length,'An arrangement needs at least one part');
    const clock=music('Timing.compile')(score.tempoMap),names=new Set();
    const override=(x,key)=>{
      check(Object.hasOwn(parts,key),'Section overrides must name a part');
      return material(x);
    };
    const sections=Array.from(raw.sections,s=>{
      check(fields(s,['id','bars','harmony','parts','localParts'])&&id(s.id)&&!names.has(s.id)&&
        integer(s.bars,1,64)&&(s.harmony===undefined||id(s.harmony)),'A section needs a unique ID and bounded bar count');
      names.add(s.id);
      return {id:s.id,bars:s.bars,harmony:s.harmony,overrides:named(s.parts??{},8,override),local:named(s.localParts??{},8,override)};
    });
    const grid=I.grid(sections.map(s=>s.bars),score.tempoMap?.beatsPerBar??4);
    const pins=Array.from(new Set(raw.pins??[]));
    check(Array.isArray(raw.pins??[])&&pins.length<=136,'Expected a bounded pin list');
    for(const pin of pins){
      const [kind,key,extra]=typeof pin==='string'?pin.split(':'):[];
      check(!extra&&(kind==='part'&&Object.hasOwn(parts,key)||kind==='binding'&&Object.hasOwn(score.bindings??{},key)),
        'Pin must name a part or score binding');
    }
    const changed=sections.flatMap(({harmony},i)=>harmony?[{id:'section-'+i,time:{bar:grid.sections[i].bar},harmony}]:[]);
    const cues=[],written={},materials={};
    for(const [key,part] of Object.entries(parts)){
      const slots=sections.map(s=>({replace:Object.hasOwn(s.overrides,key),local:Object.hasOwn(s.local,key)}));
      const route=I.route(slots,grid.sections);
      const sources=sections.flatMap((s,i)=>{
        function resolve(slot){
          const name=slot?.motif;
          const motif=name?music('Motif.vary')(motifs[name],slot.operations,hash(JSON.stringify([seed,key,s.id,slot.seed??0]))):null;
          return {name,motif,slot,section:s.id,origin:grid.sections[i].beat};
        }
        return [slots[i].replace?resolve(s.overrides[key]):i===0?resolve(part.material):null,
          slots[i].local?resolve(s.local[key]):null];
      });
      materials[key]=route.entries.map((index,i)=>{
        const active=sources[index];
        return {section:sections[i].id,sourceSection:active.section,
          ...(active.motif&&{motif:active.name,value:active.motif,traits:music('Motif.inspect')(active.motif)}),
          sustain:Boolean(active.slot?.sustain)};
      });
      const sequence=[];
      for(const span of route.spans){
        const {name,motif,slot,origin}=sources[span.source];
        if(!motif){
          if(slot?.sustain)sequence.push({beat:span.start,duration:I.width(span.start,span.end)});
          continue;
        }
        const events=motif.events.map(e=>({beat:e.beat,duration:e.duration,degree:e.degree,midi:e.midi??-1}));
        const pattern=I.expand(span,origin,motif.length,events,sequence.length);
        check(pattern.valid,'Part exceeds its note expansion budget');
        const clips=I.clip(span,pattern.attacks.map(a=>({...a,at:fixed(a.at)})),events);
        const drums=part.role==='percussion';
        const root=drums||!clips.length?0:music('Harmony.midi')(score.key?.root??'C4');
        const output=I.write_notes(clips.map(c=>({...c,duration:fixed(c.duration)})),events,grid.sections,
          part.mode,part.register,part.pitch==='key',drums,root);
        for(const row of output){
          const e=motif.events[row.event],{beat,duration}=row;
          sequence.push({beat,duration,level:e.velocity,[row.fixed?'midi':'offset']:row.value});
          cues.push({id:key+'-'+sequence.length,part:key,role:part.role,section:sections[row.section].id,
            motif:name,event:e.id,beat,time:clock.timeAt({beat}),duration,endTime:clock.timeAt({beat:fixed(row.end)}),
            degree:e.degree,velocity:e.velocity,...(e.midi!==undefined&&{midi:e.midi}),...(e.play&&{play:e.play})});
        }
      }
      check(sequence.length<=4096,'Part exceeds its score note budget');
      written[key]={role:part.role,voice:{...part.voiceSpec,sequence},notes:sequence.length};
    }
    const native={...score,duration:{bar:grid.bars},voices:Object.values(written).map(p=>p.voice),changes:[...(score.changes??[]),...changed]};
    const program=music('Score.compile')(native);
    const table=grid.sections.map(({bar,bars,beat,end},i)=>({id:sections[i].id,bar,bars,beat,end,
      time:clock.timeAt({beat}),endTime:clock.timeAt({beat:end})}));
    const keys=Object.keys(written).sort((a,b)=>a.localeCompare(b));
    const order=I.order(cues.map(({time,part})=>({time,serial:keys.indexOf(part)})));
    return load('KIT.procedural.data.freeze')({format,version:1,definition:clone(raw),score:native,sections:table,
      parts:written,materials,pins,cues:order.map(i=>cues[i]),report:{bars:grid.bars,duration:program.duration,
        sectionCount:table.length,noteCount:cues.length,counts:Object.fromEntries(Object.entries(written).map(([k,p])=>[k,p.notes]))}});
  }
  function unpack(source){
    if(source?.format!==format)return compose(source);
    check(source.version===1&&record(source.definition),'Unsupported arrangement version');
    return compose(source.definition);
  }
  function locks(source,unpin=[]){
    const plan=unpack(source);
    return Object.fromEntries(partLocks(plan.definition,plan.pins.filter(pin=>!unpin.includes(pin))));
  }
  function reference(source,{part,section}={}){
    const plan=unpack(source);
    check(Object.hasOwn(plan.materials,part),'Reference must name an arrangement part');
    const item=plan.materials[part].find(row=>row.section===section);
    check(item?.value,'Reference section has no motif for this part');
    return {motif:item.value,traits:item.traits,part,section,sourceSection:item.sourceSection,sourceMotif:item.motif,
      seed:plan.definition.seed??0,cues:I.select(plan.cues,part,section).map(i=>plan.cues[i-1])};
  }
  function revise(source,{edits=[],pin=[],unpin=[]}={}){
    const plan=unpack(source),next=clone(plan.definition),active=new Set(plan.pins);
    check(Array.isArray(edits)&&edits.length<=128&&Array.isArray(pin)&&pin.length<=136&&Array.isArray(unpin)&&
      unpin.length<=136,'Invalid arrangement edit or pin list');
    for(const k of unpin)active.delete(k);
    for(const k of pin)active.add(k);
    next.pins=[...active];
    const held=partLocks(next,next.pins.filter(k=>typeof k==='string')),report=[];
    function register(prefix,motif){
      const json=JSON.stringify(motif),base=prefix+'-'+hash(json).toString(36);
      let name=base,index=1;
      while(Object.hasOwn(next.motifs,name)&&JSON.stringify(next.motifs[name])!==json)name=base+'-'+index++;
      next.motifs[name]=clone(motif);
      return name;
    }
    for(const e of Array.from(edits)){
      if(e?.harmony!==undefined){
        check(fields(e,['harmony','voicing','notes','inversion'])&&Object.hasOwn(next.score.harmonies??{},e.harmony)&&
          (e.voicing!==undefined||e.notes!==undefined||e.inversion!==undefined)&&!(e.voicing!==undefined&&e.notes!==undefined),
          'Unknown harmony or invalid voicing edit');
        const h=next.score.harmonies[e.harmony];
        if(e.voicing!==undefined){delete h.notes;h.voicing=clone(e.voicing);}
        if(e.notes!==undefined){delete h.voicing;h.notes=clone(e.notes);}
        if(e.inversion!==undefined)h.inversion=e.inversion;
        report.push(clone(e));
        continue;
      }
      if(e?.binding!==undefined){
        check(fields(e,['binding','value'])&&id(e.binding)&&Object.hasOwn(next.score.bindings??{},e.binding)&&
          !active.has('binding:'+e.binding)&&record(e.value),'Unknown or pinned score binding');
        next.score.bindings[e.binding]=clone(e.value);
        report.push(clone(e));
        continue;
      }
      check(fields(e,['part','section','scope','material','adopt','operations','seed'])&&Object.hasOwn(next.parts,e.part)&&
        !held.has(e.part),'Unknown or pinned arrangement part');
      const section=e.section===undefined?undefined:next.sections.find(row=>row.id===e.section);
      check(e.section===undefined||section,'Unknown section in arrangement edit');
      check(e.scope===undefined||e.scope==='section'&&section,'Section scope needs a named section');
      check(e.adopt===undefined||e.material===undefined,'Adopt a motif or set a part material');
      const action=I.revision(!!section,e.scope==='section',e.material!==undefined,e.adopt!==undefined,
        e.operations!==undefined,e.seed!==undefined);
      let value=e.material;
      if(e.adopt!==undefined)value={motif:register('adopt',music('Motif.motif')(e.adopt.motif??e.adopt))};
      if(action.variation){
        const base=compose(next);
        if(section){
          const row=base.materials[e.part].find(row=>row.section===section.id);
          check(row?.value,'Variation needs an active motif in this section');
          value={motif:register('variant',row.value)};
        }else value=next.parts[e.part].material;
      }
      if(action.update){
        if(typeof value==='string')value={motif:value};
        check(record(value)&&typeof value.motif==='string','Variation needs an active motif');
        value={...value,...(e.operations!==undefined&&{operations:[...(value.operations??[]),...e.operations]}),
          ...(e.seed!==undefined&&{seed:e.seed})};
      }
      check(value!==undefined,'Arrangement edit needs part material');
      if(action.target===2)(section.localParts??={})[e.part]=clone(value);
      else if(action.target===1){
        (section.parts??={})[e.part]=clone(value);
        if(section.localParts)delete section.localParts[e.part];
      }else next.parts[e.part].material=clone(value);
      report.push({part:e.part,...(section&&{section:section.id}),...(e.scope&&{scope:e.scope}),
        ...(e.seed!==undefined&&{seed:e.seed}),...(e.operations!==undefined&&{operations:clone(e.operations)}),
        ...(e.material!==undefined&&{material:clone(e.material)}),...(e.adopt!==undefined&&{adopt:{motif:value.motif,
          sourcePart:e.adopt.part??null,sourceSection:e.adopt.section??null,sourceMotif:e.adopt.sourceMotif??null}})});
    }
    const value=compose(next);
    if(held.size&&report.some(row=>row.harmony)){
      const before=music('Score.compile')(plan.score).events,after=music('Score.compile')(value.score).events;
      for(const key of held.keys()){
        if(!value.parts[key]?.voice.sequence.some(n=>n.offset===undefined&&n.midi===undefined))continue;
        const select=events=>JSON.stringify(events.map(e=>e.voices.find(v=>v.id===key)));
        check(select(before)===select(after),'Voicing edit changes a pinned part: '+key);
      }
    }
    return {value,report};
  }
  function audition(source,variants,options={}){
    check(Array.isArray(variants)&&integer(variants.length,1,8)&&fields(options,['start','end','sampleRate','audio']),
      'An audition needs one to eight variants and named options');
    const base=unpack(source),used=new Set();
    const {start=0,end=I.preview(+start,base.report.duration),sampleRate=24000,audio=true}=options;
    check(Number.isFinite(start)&&start>=0&&Number.isFinite(end)&&end<=base.report.duration&&end>start&&
      I.width(start,end)<=30&&integer(sampleRate,8000,48000)&&typeof audio==='boolean',
      'An audition range must be within the arrangement, up to thirty seconds');
    const takes=Array.from(variants,spec=>{
      check(fields(spec,['id','edits','pin','unpin'])&&id(spec.id)&&!used.has(spec.id),'Audition IDs must be unique');
      used.add(spec.id);
      const {value,report}=revise(base,spec);
      const program=audio?music('Score.compile')(value.score).audio({start,end,sampleRate}):undefined;
      const keys=Object.keys(value.parts);
      const diff=I.deltas(keys.map(k=>base.parts[k].notes),keys.map(k=>value.parts[k].notes));
      const delta=Object.fromEntries(keys.map((k,i)=>[k,diff[i]]));
      return {id:spec.id,arrangement:value,range:{start,end},edits:report,
        report:{...value.report,delta,...(program&&{audio:program.report})},...(program&&{audio:program.value})};
    });
    return {takes,report:{start,end,sampleRate,variants:takes.map(t=>({id:t.id,edits:t.edits,delta:t.report.delta}))}};
  }
  for(const base of ['KIT.music.composer','KIT.procedural.musicComposer'])
    for(const [key,fn] of Object.entries({compose,locks,reference,revise,audition}))provide(base+'.'+key,fn,{partial:true});
  return {compose,unpack,partLocks,revise};
}
