import {musicalTime} from './portmusic-time.mjs';

const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const fields=(x,keys)=>x&&[Object.prototype,null].includes(Object.getPrototypeOf(x))&&Object.keys(x).every(k=>keys.includes(k));
const integer=(x,lo,hi)=>Number.isSafeInteger(x)&&x>=lo&&x<=hi;
const round=x=>Number(x.toFixed(6));
const pack=notes=>notes.map(({beat,duration,velocity,degree,midi})=>({beat,duration,velocity,degree,midi:midi??-1}));
const descriptions={
  'call-and-answer':'Quote the hook, leave the start of the last bar open, then answer with a pickup and a longer landing.',
  'held-response':'Keep the earlier hook. Answer with two held notes and let the other parts carry the first half of the last bar.',
  'break-and-fill':'Start the last bar with a single hit, leave a gap, then play a quiet pickup and stronger reply.',
  'bass-anticipation':'Leave space after the bass attack and bring its opening note back just ahead of the next bar.',
  'shape-dynamics':'Keep the pitches and attack positions. Shape the velocities and gates around a late accent.'
};

export function installCriticism(I,provide,load,composer){
  const music=k=>load('KIT.procedural.music'+k);
  const take=musicalTime(load);
  function measure(notes,start,end,x=I.measure(notes,start,end,0)){
    return {onsets:notes.length,occupied:round(x.occupied),longestRest:round(x.longestRest),
      velocity:notes.length?[round(x.low),round(x.high)]:null,gateBeats:notes.length?[round(x.short),round(x.long)]:null};
  }
  function inspect(plan){
    const meter=plan.score.tempoMap?.beatsPerBar??4,{bars,duration}=plan.report;
    const findings=[],parts={},rows=new Map(Object.keys(plan.parts).map(k=>[k,[]]));
    for(const cue of plan.cues)rows.get(cue.part).push(cue);
    for(const [part,cues] of rows){
      const {role,voice}=plan.parts[part],notes=pack(cues);
      const buckets=Array.from({length:bars},()=>[]);
      for(const {bar,at,pitch} of I.signatures(notes,meter,role==='percussion'))buckets[bar].push([round(at),pitch]);
      for(const run of I.repeats(buckets.map(row=>row.length<2?'':JSON.stringify(row)))){
        findings.push({id:part+'-repeat-'+run.first,kind:'repeated-bar',part,role,bars:[run.first,run.last],
          evidence:{barsInRun:run.count,onsetsPerBar:buckets[run.first-1].length},summary:role==='percussion'?
            'Attack pattern repeats on the same beats.':'The same relative scale degrees and attack positions recur each bar.'});
      }
      let carry=0;
      const sections=plan.sections.map((s,i)=>{
        const material=plan.materials[part][i],slice=I.section(notes,s.beat,s.end);
        const measurement=I.measure(slice,s.beat,s.end,carry);
        const stats=measure(slice,s.beat,s.end,measurement);
        carry=measurement.carry;
        const bars=I.bars(s.bar,s.bars);
        if(I.uniform(stats.onsets,stats.velocity??[],stats.gateBeats??[])){
          findings.push({id:part+'-articulation-'+bars[0],kind:'uniform-articulation',part,role,bars,section:s.id,
            evidence:{onsets:stats.onsets,velocity:stats.velocity,gateBeats:stats.gateBeats},
            summary:'Attacks and note lengths stay within a narrow range.'});
        }
        return {id:s.id,bars,material:material.sustain?'sustain':material.value?'motif':'none',
          ...stats,...(material.sustain&&{occupied:1,longestRest:0})};
      });
      parts[part]={role,gain:voice.gain,sections};
    }
    return {meter,bars,duration,parts,findings};
  }
  function audioMetrics(plan,options){
    check(fields(options,['start','end','sampleRate']),'Audio analysis needs named window options');
    const {start=0,end=I.preview(+start,plan.report.duration),sampleRate=16000}=options;
    check(Number.isFinite(start)&&start>=0&&Number.isFinite(end)&&end>start&&end<=plan.report.duration&&end-start<=30&&
      integer(sampleRate,8000,48000),'Choose an audio range within the arrangement, up to thirty seconds at 8–48 kHz');
    const rendered=music('Score.compile')(plan.score).audio({start,end,sampleRate,stems:true});
    const {firstSample,endSample}=rendered.report,clock=music('Timing.compile')(plan.score.tempoMap);
    const T=take(),rate=T.read(sampleRate);
    const at=bar=>I.sample(T.index(T.roundDown(T.mul(clock.resolve({bar}),rate))),firstSample,endSample);
    const low=Math.max(0,clock.sample(start).bar),high=clock.sample(end).bar,bars=[];
    function levels(samples,from,to){
      const offset=2*(from-firstSample),stop=2*(to-firstSample);
      let state={power:0,peak:0};
      for(let i=offset;i<stop;i+=4096)state=I.level(Array.from(samples.subarray(i,Math.min(i+4096,stop))),state);
      return {rms:round(I.rms(state.power,stop-offset)),peak:round(state.peak)};
    }
    for(let i=low;i<=high&&i<plan.report.bars;i++){
      const from=at(i),to=at(i+1);
      if(from<to)bars.push({bar:i+1,start:I.seconds(from,sampleRate),end:I.seconds(to,sampleRate),
        mix:levels(rendered.value.samples,from,to),
        stems:Object.fromEntries(Object.entries(rendered.stems).map(([part,s])=>[part,levels(s.samples,from,to)]))});
    }
    return {sampleRate,firstSample,endSample,mix:levels(rendered.value.samples,firstSample,endSample),bars};
  }
  function analyze(source,options={}){
    check(fields(options,['audio']),'Analysis options accept an audio window');
    const plan=composer.unpack(source),summary=inspect(plan);
    return options.audio===undefined?summary:{...summary,audio:audioMetrics(plan,options.audio)};
  }
  function editable(plan,part,span){
    const rows=plan.cues.filter(row=>row.part===part&&row.section===span.id);
    return I.editable(pack(rows),span.beat,span.end).map(({index,beat,duration})=>{
      const {degree,velocity,midi,play}=rows[index];
      return {beat,duration,degree,velocity,...(midi!==undefined&&{midi}),...(play&&{play})};
    });
  }
  function targets(plan,report,part,section){
    const list=[];
    for(const [name,info] of Object.entries(report.parts)){
      if(part!==undefined&&part!==name)continue;
      const findings=report.findings.filter(f=>f.part===name);
      const input=findings.map(f=>({first:f.bars[0],last:f.bars[1],uniform:f.kind==='uniform-articulation',local:f.section??''}));
      for(const [i,stats] of info.sections.entries()){
        if(stats.material!=='motif'||section!==undefined&&section!==stats.id)continue;
        const span=plan.sections[i];
        const window={first:stats.bars[0],last:stats.bars[1],id:stats.id,beats:span.end-span.beat,onsets:stats.onsets};
        for(const t of I.targets(info.role,info.gain,window,input))list.push({...t,name,span,finding:findings[t.finding]});
      }
    }
    return I.order(list.map(t=>({rank:t.rank,bar:t.span.bar}))).map(i=>list[i]);
  }
  function select(notes,a,b){
    return I.indices(notes.map(e=>e.beat),a,b).map(i=>notes[i]);
  }
  function shape(notes,start,end,kind,seed){
    return I.shape(pack(notes),start,end,kind,seed).map(({index,keep,beat,duration,velocity})=>{
      const row=notes[index];
      if(keep)return {...row,beat,duration,velocity:kind==='shape-dynamics'?round(velocity):velocity};
      const pitch=index===notes.length?{degree:1}:{degree:row.degree,...(row.midi!==undefined&&{midi:row.midi})};
      return {beat,duration,...pitch,velocity};
    });
  }
  function suggest(source,options={}){
    check(fields(options,['part','section','seed','limit','unpin']),'Invalid suggestion options');
    const plan=composer.unpack(source),{part,section,seed=0,limit=6,unpin=[]}=options;
    check((part===undefined||Object.hasOwn(plan.parts,part))&&(section===undefined||plan.sections.some(s=>s.id===section))&&
      Number.isSafeInteger(seed)&&integer(limit,1,8)&&Array.isArray(unpin)&&unpin.length<=136&&Array.from(unpin).every(p=>plan.pins.includes(p)),
      'Choose a known part or section, one to eight alternatives, and existing pins to release');
    const held=composer.partLocks(plan.definition,plan.pins.filter(pin=>!unpin.includes(pin)));
    const report=inspect(plan),filled=new Set(),variants=[],proposals=[],blocked=[];
    for(const [i,t] of targets(plan,report,part,section).entries()){
      const {name,span,kind,first,last}=t,key=name+':'+kind;
      if(filled.has(key))continue;
      const id='revision-'+(i+1);
      const proposal={id,kind,part:name,section:span.id,bars:[first,last],finding:t.finding.id,summary:descriptions[kind]};
      if(held.has(name)){
        filled.add(key);
        blocked.push({...proposal,blockedBy:held.get(name)});
        continue;
      }
      if(variants.length>=limit)continue;
      const notes=editable(plan,name,span);
      const {start,end,answer,size}=I.window(first,last,span.bar,report.meter,kind,span.beat,span.end);
      const within=select(notes,start,end);
      if(within.length<2)continue;
      const before=select(notes,-Infinity,start);
      const question=select(within,start,answer).slice(0,2);
      const rng=music('Instruments.hash')([[name,span.id,kind],seed]);
      const changed=question.concat(shape(select(within,answer,end),answer,end,kind,rng));
      if(before.length){
        const prior=before.at(-1);
        prior.duration=I.trim(prior.duration,changed[0].beat,prior.beat);
      }
      const events=before.concat(changed,select(notes,end,Infinity));
      if(!I.fits(events.length,Object.keys(plan.definition.motifs).length,plan.parts[name].notes,within.length,changed.length))continue;
      const edit={part:name,section:span.id,scope:'section',adopt:music('Motif.motif')({length:size,events})};
      const variant={id,edits:[edit],...(unpin.length&&{unpin:[...new Set(unpin)]})};
      const revised=composer.revise(plan,variant).value,actual=select(editable(revised,name,span),start,end);
      if(JSON.stringify(actual)===JSON.stringify(within))continue;
      filled.add(key);
      variants.push(variant);
      proposals.push({...proposal,before:measure(pack(within),start,end),after:measure(pack(actual),start,end)});
    }
    return {proposals,blocked,variants};
  }
  for(const base of ['KIT.music.composer','KIT.procedural.musicComposer']){
    provide(base+'.analyze',analyze,{partial:true});
    provide(base+'.suggest',suggest,{partial:true});
  }
}
