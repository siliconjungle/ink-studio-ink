const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const finite=(x,lo,hi)=>Number.isFinite(x)&&x>=lo&&x<=hi;
const limits={pressure:[0,1],breath:[0,1],damping:[0,1],contact:[0,1],room:[0,1],
  pitchCents:[-1200,1200],roughness:[0,1],gainDb:[-60,12],amplitude:[0,1],cutoffHz:[40,24000]};
const noteKey=({clip,voice,note})=>JSON.stringify([clip,voice,note]);
const authored=track=>new Map([...(track.clips?.notes??[]),...(track.clips?.extra??[])].map(n=>[noteKey(n),n]));
const ordered=x=>Object.entries(x).sort(([a],[b])=>a.localeCompare(b));
const pack=(points,amount=1)=>({times:points.map(p=>p[0]),values:points.map(p=>p[1]),amount});
const pairs=points=>points.map(p=>[p.time,p.value]);

export function installPerformance(I,provide,load){
  const get=k=>load('KIT.procedural.musicInstruments.'+k);
  function validateSource(raw){
    const id=get('id');
    check(get('fields')(raw,['lane','take','from','to','reference','grid'])&&id(raw.lane)&&id(raw.take)&&
      [raw.from,raw.to].every(Number.isFinite)&&(raw.reference===undefined||id(raw.reference)&&raw.reference!==raw.take)&&
      (raw.grid===undefined||raw.reference===undefined&&Number.isFinite(raw.grid))&&I.source(raw.from,raw.to,raw.grid??1),
      'Choose a played donor range and a written reference or a beat grid');
  }
  function validateSources(rows,span){
    const id=get('id'),fields=get('fields');
    check(Array.isArray(rows)&&finite(rows.length,2,16)&&Array.from(rows,(row,i)=>
      fields(row,['take','from','to','blend'])&&id(row.take)&&[row.from,row.to,row.blend??0].every(Number.isFinite)&&
      row.from===(i?rows[i-1]?.to:span.from)&&I.section(row.from,row.to,span.to,row.blend??0)&&(i||!row.blend))
      .every(Boolean)&&rows.at(-1).to===span.to,'Phrase comp sections must be contiguous with an optional short blend into each take');
  }
  function parse(raw,total,clock,notes){
    const fields=get('fields'),id=get('id'),record=get('record');
    check(fields(raw,['id','from','to','drivers','mapping','notes','sources','borrowed'])&&id(raw.id)&&
      finite(raw.from,0,total)&&finite(raw.to,raw.from+1e-5,total)&&record(raw.drivers)&&
      finite(Object.keys(raw.drivers).length,1,8)&&Object.keys(raw.drivers).every(id)&&
      fields(raw.mapping,Object.keys(limits))&&Object.keys(raw.mapping).length>0&&
      Array.isArray(raw.notes??[])&&(raw.notes?.length??0)<=64,'Invalid phrase performance or score range');
    const drivers=Object.fromEntries(ordered(raw.drivers).map(([name,rows])=>{
      const ids=new Set();
      check(Array.isArray(rows)&&finite(rows.length,1,192),'A phrase driver needs up to 192 addressed knots');
      return [name,Array.from(rows,(row,i)=>{
        check(fields(row,['id','beat','value'])&&id(row.id)&&!ids.has(row.id)&&finite(row.beat,raw.from,raw.to)&&
          (!i||I.ordered(row.beat,rows[i-1].beat))&&finite(row.value,0,1),
          'A phrase driver needs distinct, ordered knots with values between zero and one');
        ids.add(row.id);
        return [clock.timeAt({beat:row.beat}),row.value];
      })];
    }));
    const from=clock.timeAt({beat:raw.from}),to=clock.timeAt({beat:raw.to});
    const mapping=Object.fromEntries(ordered(raw.mapping).map(([name,row])=>{
      check(fields(row,['base','from'])&&finite(row.base,...limits[name])&&record(row.from)&&Object.keys(row.from).length>0&&
        Object.entries(row.from).every(([driver,x])=>Object.hasOwn(drivers,driver)&&finite(x,-24000,24000)),
        'Invalid gesture mapping for '+name);
      return [name,{base:row.base,from:Object.fromEntries(ordered(row.from))}];
    }));
    const lanes=Object.fromEntries(Object.entries(mapping).map(([name,row])=>{
      const routes=Object.entries(row.from).map(([k,v])=>pack(drivers[k],v));
      const points=pairs(I.lane(routes,row.base,from,to));
      check(points.every(p=>finite(p[1],...limits[name])),'Mapped phrase values exceed the range for '+name);
      return [name,points];
    }));
    const overrides=new Map();
    for(const row of raw.notes??[]){
      const key=noteKey(row??{}),event=notes.get(key);
      check(fields(row,['clip','voice','note','delay','accent','gate','articulation','fit'])&&event&&
        I.inside(event.beat,raw.from,raw.to)&&!overrides.has(key)&&finite(row.delay??0,-.125,.125)&&
        finite(row.accent??1,.02,2)&&finite(row.gate??1,.1,3)&&(row.articulation===undefined||id(row.articulation))&&
        (!event.ties||row.gate===undefined)&&(row.fit===undefined||row.fit===true),
        'Phrase note edits need a distinct written attack and valid performance settings');
      overrides.set(key,row);
    }
    if(raw.sources!==undefined)validateSources(raw.sources,raw);
    if(raw.borrowed!==undefined)validateSource(raw.borrowed);
    return {raw,from,to,drivers,mapping,lanes,overrides,fit:[...overrides.values()].some(row=>row.fit)};
  }
  function compile(raw,total,clock,track){
    if(raw===undefined)return [];
    check(Array.isArray(raw)&&raw.length<=32&&!track.external&&new Set(raw.map(row=>row?.id)).size===raw.length,
      'Use distinct phrase performances on a native instrument lane');
    const notes=authored(track),parsed=Array.from(raw,row=>parse(row,total,clock,notes));
    const all=I.order(parsed.map(p=>p.raw.from)).map(i=>parsed[i]);
    check(all.every((row,i)=>!i||row.raw.from>=all[i-1].raw.to-1e-8),'Phrase performance ranges must be disjoint');
    return all;
  }
  function bind(note,phrase,release){
    const end=I.stop(note.choke??Infinity,note.time,note.gate,release);
    const entries=Object.entries(phrase.lanes);
    const result=I.bind(entries.map(([,p])=>pack(p)),note.start??note.time,end);
    note.phrase={id:phrase.raw.id,lanes:Object.fromEntries(entries.map(([name],i)=>[name,pairs(result.lanes[i])]))};
    return result.size;
  }
  function comp(id,sections,phrases,track,clock){
    const first=phrases[0],span={from:first.raw.from,to:first.raw.to};
    validateSources(sections,span);
    const keys=Object.keys(first.drivers);
    check(phrases.every(row=>row.raw.from===span.from&&row.raw.to===span.to&&
      JSON.stringify(Object.keys(row.drivers))===JSON.stringify(keys)&&JSON.stringify(row.mapping)===JSON.stringify(first.mapping)),
      'Comp takes must share phrase bounds, gesture inputs and their mapping');
    const drivers=Object.fromEntries(keys.map(name=>{
      const points=[];
      function add(beat,value){
        const key=points.at(-1)?.beat===beat?points.pop().id:'p-'+points.length;
        points.push({id:key,beat,value});
      }
      const read=(i,beat)=>I.read(pack(phrases[i].drivers[name]),clock.timeAt({beat}));
      for(const [i,{from,to,blend}] of sections.entries()){
        const {cross,fade}=I.transition(i,from,to,blend??-1);
        if(cross)add(from,read(i-1,from));
        if(i&&!cross&&points.at(-1).value!==read(i,from)){
          const prior=I.prior(from,points.at(-2)?.beat??-Infinity);
          if(prior!==from){points.pop();add(prior,read(i-1,prior));}
        }
        add(fade,read(i,fade));
        const rows=phrases[i].raw.drivers[name];
        for(const j of I.interior(rows.map(k=>k.beat),fade,to))add(rows[j].beat,I.rounded(rows[j].value));
        add(to,read(i,to));
      }
      check(points.length<=192,'Comp exceeds its driver knot budget');
      return [name,points];
    }));
    const starts=sections.map(s=>s.from),notes=[];
    for(const [key,n] of authored(track)){
      if(!I.inside(n.beat,span.from,span.to))continue;
      const entry=phrases[I.region(starts,n.beat,false)].overrides.get(key);
      const exit=phrases[I.region(starts,clock.sample(n.end).beat,true)].overrides.get(key);
      const {delay,accent,articulation,fit}=entry??{},gate=exit?.gate;
      if([delay,accent,articulation,gate].every(v=>v===undefined))continue;
      notes.push({clip:n.clip,voice:n.voice,note:n.note,...(delay!==undefined&&{delay}),...(accent!==undefined&&{accent}),
        ...(articulation!==undefined&&{articulation}),...(gate!==undefined&&{gate}),...(fit&&{fit})});
    }
    return {id,...span,drivers,mapping:first.mapping,notes,sources:sections};
  }
  provide('KIT.procedural.musicPhraseContour.validateSource',validateSource);
  for(const [name,fn] of Object.entries({compile,bind,comp}))
    provide('KIT.procedural.musicPhrasePerformance.'+name,fn,{partial:name!=='bind'});
}
