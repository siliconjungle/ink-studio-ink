const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const finite=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
const bounded=(v,a,b,ints=false)=>v===undefined||Array.isArray(v)&&v.length===2&&finite(v[0],a,b)&&
  finite(v[1],v[0],b)&&(!ints||v.every(Number.isSafeInteger));
const round=n=>Number(n.toFixed(9));
const rules=rows=>rows.map(r=>({kind:r.when,recorded:!!r.recorded,span:!!r.interval,low:r.interval?.[0]??0,high:r.interval?.[1]??0,
  keys:!!r.keys,first:r.keys?.[0]??0,last:r.keys?.[1]??0,velocity:!!r.velocity,soft:r.velocity?.[0]??0,loud:r.velocity?.[1]??0,
  lead:r.attackLead??0,level:r.level??1}));
const packed=n=>({time:+n.time,gate:+n.gate,midi:+n.midi,velocity:+n.velocity,start:+(n.start??n.time),
  launch:n.clipLaunch??0,choke:n.choke??Infinity,played:!!n.played});
const releaseSpec=r=>({articulation:r.articulation,level:r.level??1,...(r.curves&&{curves:r.curves})});

export function installPhrasing(I,provide,load){
  const get=k=>load('KIT.procedural.musicInstruments.'+k);
  function compile(raw,patch){
    if(raw===undefined)return null;
    const fields=get('fields'),id=get('id');
    check(fields(raw,['connect','repeatGap','rules'])&&fields(raw.connect??{},['gap','interval','fade','unmatched'])&&
      Array.isArray(raw.rules??[])&&(raw.rules?.length??0)<=32,'Invalid instrument performance map');
    const {gap=.085,interval=12,fade=.018,unmatched='connect'}=raw.connect??{},{repeatGap=.16}=raw;
    check([gap,interval,fade,repeatGap].every(Number.isFinite)&&I.valid(gap,interval,fade,repeatGap)&&
      ['connect','attack'].includes(unmatched),'Invalid note connection or repeat window');
    const names=get('articulationNames')(patch);
    const rows=Array.from(raw.rules??[],r=>{
      check(fields(r,['when','interval','keys','velocity','articulation','attackLead','glide','level','curves','recorded'])&&
        ['attack','repeat','legato','release'].includes(r.when)&&
        (r.articulation===undefined||id(r.articulation)&&names.has(r.articulation))&&
        (r.interval===undefined||r.when==='legato'&&bounded(r.interval,-127,127,true))&&bounded(r.keys,0,127,true)&&
        (r.recorded===undefined||r.recorded===true&&r.when==='legato'&&r.articulation&&r.interval)&&
        bounded(r.velocity,0,1)&&finite(r.attackLead??0,0,2)&&finite(r.glide??0,0,1)&&finite(r.level??1,0,2),
        'Invalid articulation performance rule');
      if(r.when==='release')check(r.articulation&&r.attackLead===undefined&&r.glide===undefined,
        'A release needs a named articulation and starts at key up');
      return {...r,...(r.curves!==undefined&&{curves:load('KIT.procedural.musicNoteExpression.validate')(r.curves)})};
    });
    check(I.releases(rules(rows))<=1,'Use one release articulation per patch');
    return {gap,interval,fade,unmatched,repeatGap,rules:rows,...(patch.type==='zoned'&&
      patch.zones.some(z=>z.articulation!==undefined)&&{zones:patch.zones,defaultArticulation:patch.defaultArticulation})};
  }
  function select(model,kind,span,note,recorded=false){
    if(typeof kind!=='string')return undefined;
    return model.rules[I.select(rules(model.rules),kind,+span,+note?.midi,+note?.velocity,!!recorded)-1];
  }
  function turn(turns,key){
    const counter=turns.get(key)??0;
    turns.set(key,I.turn(counter));
    return counter;
  }
  function apply(model,notes,silence,percussion){
    const byVoice=new Map(),turns=new Map(),ends=silence.map(s=>s.endTime);
    const config={gap:model.gap,interval:model.interval,fade:model.fade,repeatGap:model.repeatGap,
      rearticulate:model.unmatched==='attack',rules:rules(model.rules)};
    for(const note of notes){
      const voice=note.voice??0,prev=byVoice.get(voice);
      const input=packed(note),prior=prev?packed(prev):input;
      const d=I.decide(config,prior,!!prev,input,ends,!!percussion);
      const rule=model.rules[d.rule-1],release=model.rules[d.release-1];
      byVoice.set(voice,note);
      if(d.skip){
        if(release)note.performance={kind:'attack',interval:null,attackLead:0,requestedLead:0,release:releaseSpec(release)};
        continue;
      }
      const start=round(d.start),link=I.connect(d,input,prior,start,model.fade);
      const articulation=note.play.articulation??rule?.articulation;
      const selected=articulation??model.defaultArticulation;
      const zone=model.zones&&get('zoneFor')(model.zones,note.midi,d.velocity,selected);
      const group=zone?zone.instrument+'/'+(selected??''):null;
      note.roundRobin=turn(turns,group??articulation??'');
      if(link.advance)note.start=start;
      note.performance={kind:d.kind,interval:d.available?d.interval:null,attackLead:round(link.actual),requestedLead:d.lead,
        ...(rule?.recorded&&{recorded:true}),...(link.connected&&model.fade&&{fadeIn:model.fade}),...(group&&{roundRobinGroup:group})};
      if(rule){
        note.velocity=d.velocity;
        note.play={...note.play,...(articulation&&{articulation}),
          ...(note.play.glide===undefined&&rule.glide!==undefined&&{glide:rule.glide}),
          ...(rule.curves&&{curves:{...rule.curves,...note.play.curves}})};
      }
      if(link.connected){
        note.connected=true;note.fromFrequency=prev.frequency;
        if(!prev.played)prev.gate=round(link.gate);
        const end=round(link.cut);
        if(end<(prev.choke??Infinity)){prev.choke=end;prev.chokeFade=model.fade;}
      }
      if(link.remove&&prev.performance)delete prev.performance.release;
      if(release)note.performance.release=releaseSpec(release);
    }
  }
  function releases(notes){
    const turns=new Map();
    for(const note of notes){
      const release=note.performance?.release;
      if(!release)continue;
      if(note.choke!==undefined&&I.drop(+note.time,+note.gate,+note.choke))delete note.performance.release;
      else release.roundRobin=turn(turns,note.performance.roundRobinGroup??'');
    }
  }
  for(const [k,fn] of Object.entries({compile,select,apply,releases}))
    provide('KIT.procedural.musicPhrasing.'+k,fn,{partial:k==='apply'||k==='releases'});
}
