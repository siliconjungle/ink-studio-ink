import {installOrchestration} from './portmedia-orchestration.mjs';
const check=(v,msg)=>{if(!v)throw new RangeError(msg);};
const roles=['raw','lead','accent','texture'];
export const auditionPaths=['instrumentFit.audition','sampleMotif.render','sampleMotif.audition','instrumentSession.audition','operations.audio%2EauditionInstrumentSession.run'];
export function installAudition({kernels,media,music,fields,plain,id,int,range,register,bank,audio,T,sum,normalize,stereo,validate}){
  function ready(plan,input,backing){
    const source=bank.input(input),score=audio(backing),rate=score.sampleRate;
    const length=x=>x.samples.length/x.channels;
    check(score.channels<=2&&int(rate,8000,96000)&&length(score)>0,'A motif comparison needs mono or stereo score audio at 8–96 kHz');
    const matches=(x,p)=>fields(p,['sampleRate','channels','frames'])&&x.sampleRate===p.sampleRate&&x.channels===p.channels&&length(x)===p.frames;
    check(fields(plan,['format','version','source','score','firstSample','endSample','map','root','roles','gesture'])&&
      plan.format==='ink-studio/sample-motif'&&plan.version===1&&matches(source,plan.source)&&matches(score,plan.score)&&
      int(plan.firstSample,0,length(score)-1)&&int(plan.endSample,plan.firstSample+32,Math.min(length(score),plan.firstSample+15*rate))&&
      Array.isArray(plan.roles)&&plan.roles.length===4&&roles.every((key,i)=>plan.roles[i]?.id===key),
      'Sample-to-motif plan does not match the source and score');
    const frames=plan.endSample-plan.firstSample;
    const [from,to]=kernels().extent(plan.firstSample,plan.endSample,score.channels);
    return {source,rate,frames,dry:{...score,samples:score.samples.slice(from,to)}};
  }
  function texture(pcm,rate,{frames,range,grains}){
    const I=kernels(),channels=pcm.channels;
    let source=pcm;
    if(range){
      const {fromSample,toSample}=range,n=pcm.samples.length/channels;
      check(fields(range,['fromSample','toSample'])&&int(fromSample,0,n-1)&&int(toSample,fromSample+1,n),
        'Invalid gesture tail coordinates');
      source={...pcm,samples:pcm.samples.slice(...I.extent(fromSample,toSample,channels))};
    }
    const shape=I.grain(frames,rate,source.samples.length/channels,source.sampleRate);
    const mixer={id:'texture',sampleRate:rate,end:{samples:shape.end},tail:'cut',output:'out',
      strips:{out:{clips:[{id:'recording',source:'source'}],inserts:['grains']}},
      processors:{grains:{type:'granular',...grains,scanRate:shape.scan,extendSeconds:shape.extend,wrap:true,wet:1}}};
    const {value}=media('mixer.render')(mixer,{source});
    return {...value,samples:value.samples.subarray(...I.extent(0,frames,value.channels))};
  }
  function take(plan,{source,rate,frames},key){
    check(roles.includes(key),'Choose a raw, lead, accent or texture role');
    const role=plan.roles.find(x=>x.id===key),t=role.transform;
    check(fields(role,['id','kit','performance','transform'])&&plain(role.performance)&&role.performance.options?.sampleRate===rate&&
      T.compare(T.read(role.performance.options.duration),T.read({numerator:frames,denominator:rate}))===0&&
      (t===null||key==='lead'&&fields(t,['kind','settings'])&&t.kind==='shape'||
      key==='texture'&&fields(t,['kind','frames','grains','range'])&&t.kind==='granular'&&int(t.frames,32,frames)&&
      fields(t.grains,['grainMs','density','semitones','sprayMs','spread','reverse','jitterCents','seed'])),
      'Sample motif role uses an invalid performance or transform');
    const material=t===null?source:t.kind==='shape'?media('shapeInstrumentSample')(source,t.settings).value:texture(source,rate,t);
    const {value,report}=media('sampleKit.render')(role.kit,{material},role.performance.events,{...role.performance.options,stems:false});
    return {role,material,stem:value,events:report.events,kitHeadroom:report.gain};
  }
  function render(plan,input,backing,key){
    const context=ready(plan,input,backing),{stem,material,role,events,kitHeadroom}=take(plan,context,key);
    const value=sum(context.dry,stem,0,context.frames),headroom=normalize([value]);
    return {value,stem,material,role,report:{role:key,events,headroom,kitHeadroom,sampleRate:context.rate,
      firstSample:plan.firstSample,endSample:plan.endSample,root:plan.root}};
  }
  function audition(plan,input,backing,settings={}){
    const {roles:chosen=roles,levels={}}=settings,context=ready(plan,input,backing);
    check(fields(settings,['roles','levels'])&&fields(levels,['targetRmsDb','peakDb','gapSeconds','maxGainDb'])&&
      Array.isArray(chosen)&&int(chosen.length,1,5)&&new Set(chosen).size===chosen.length&&
      Array.from(chosen).every(k=>k==='score'||roles.includes(k)),'Audition distinct sample motif roles');
    const events=[];
    const clips=chosen.map(id=>{
      const row=id==='score'?null:take(plan,context,id);
      events.push([id,row?.events??[]]);
      return {id,value:sum(context.dry,row?.stem??stereo(context.rate,context.frames),0,context.frames)};
    });
    const headroom=normalize(clips.map(x=>x.value));
    const {value,report}=media('gestureBank.audition')(clips,{...levels,sampleRate:context.rate,levelMatch:'shared'});
    return {value,report:{...report,headroom,firstSample:plan.firstSample,endSample:plan.endSample,root:plan.root,
      ...(plan.gesture&&{gesture:plan.gesture}),roles:Object.fromEntries(events)}};
  }
  function instrument(value,assets,options={}){
    check(fields(value,['format','version','id','patch','coverage'])&&value.format==='ink-studio/session-instrument'&&value.version===1&&
      id(value.id)&&value.patch?.type==='zoned'&&Array.isArray(value.coverage)&&int(value.coverage.length,1,96)&&
      Array.from(value.coverage).every(x=>plain(x)&&id(x.articulation)&&int(x.key,0,127)&&range(x.velocity,.02,1)&&
        ['recorded','single-take','borrowed','missing'].includes(x.status))&&fields(options,['sampleRate','cases','from','limit'])&&
      int(options.sampleRate??24000,8000,96000)&&int(options.from??0,0,value.coverage.length-1)&&int(options.limit??16,1,24),
      'Use a built session instrument and a bounded audition grid');
    const I=kernels(),{sampleRate=24000,from=0,limit=16}=options,coverage=value.coverage;
    const cases=options.cases??I.default_cases(coverage.length,Number(from),Number(limit)).map(i=>{
      const {key,velocity,articulation}=coverage[i];
      return {id:'case-'+(i+1),key,velocity,articulation,gate:.52};
    });
    check(Array.isArray(cases)&&int(cases.length,1,24)&&Array.from(cases).every(x=>fields(x,['id','key','velocity','articulation','gate','play'])&&
      id(x.id)&&int(x.key,0,127)&&range(x.velocity,.02,1)&&id(x.articulation)&&range(x.gate??.52,.08,2.5)&&
      fields(x.play??{},['pressure','breath','damping','contact','room','curves']))&&new Set(cases.map(x=>x.id)).size===cases.length,
      'Choose named key, velocity and articulation probes');
    check(plain(assets)&&int(Object.keys(assets).length,1,128),'Use the built session instrument assets');
    const {bars,frames,probes}=I.schedule(Object.values(value.patch.instruments).map(x=>x.tail??0),cases.map(x=>x.gate??.52),Number(sampleRate));
    check(bars,'Audition exceeds its render budget');
    const notes=cases.map((x,i)=>({id:x.id,beat:probes[i].beat,duration:probes[i].duration,midi:x.key,velocity:x.velocity,
      play:{...x.play,articulation:x.articulation}}));
    const production={seed:141,arrangement:{score:{tempoMap:{tempo:120},endFade:0,key:{root:'C4'},
      harmonies:{base:{root:'C4',quality:'unison'}}},parts:{lead:{role:'lead'}},motifs:{},sections:[{id:'coverage',bars,harmony:'base'}]},
      patches:{build:value.patch},tracks:{lead:{patch:'build',gain:-4,clips:[{id:'probes',beat:0,length:bars*4,voices:[{id:'probe',notes}]}]}}};
    const result=music('musicProduction.render')(production,assets,{sampleRate}),gain=I.audition_gain(result.report.peak);
    const pcm={...result.value,samples:new Float64Array(frames*2)};
    for(const b of I.blocks(0,frames,2))pcm.samples.set(I.scale(Array.from(result.value.samples.subarray(b.offset,b.stop)),gain),b.offset);
    const names=[undefined,...new Set([...cases,...coverage,...value.patch.zones].map(x=>x.articulation))];
    const cells=(rows,key)=>rows.map(x=>({low:x.low,high:x.high,from:x[key]?.[0],to:x[key]?.[1],art:names.indexOf(x.articulation)}));
    const measure=(a,b)=>I.measure(Array.from(pcm.samples.subarray(...I.extent(a,b,2))));
    const report=cases.map((x,i)=>{
      const p=probes[i],metrics=measure(p.start,p.end),released=measure(p.release,p.until);
      const select=(rows,key,fallback)=>rows[I.find_cell(cells(rows,key),x.key,x.velocity,names.indexOf(x.articulation),fallback)-1];
      const zone=select(value.patch.zones,'velocity',true),cell=select(coverage,'band',false);
      return {...x,gate:x.gate??.52,fromSample:p.start,toSample:p.end,status:cell?.status??(zone?'mapped':'missing'),
        instrument:zone?.instrument??null,peak:metrics.peak,rms:metrics.rms,afterKeyUpRms:released.rms,silent:metrics.silent};
    });
    return {value:pcm,production,report:{sampleRate,from,probes:report,missing:report.filter(x=>x.silent).map(x=>x.id)}};
  }
  function fit(value,assets,settings={},reference){
    check(fields(settings,['cases','candidates','sampleRate','gapSeconds','levelMatch'])&&
      int(settings.sampleRate??32000,8000,96000)&&range(settings.gapSeconds??.14,0,1)&&
      ['candidate','shared'].includes(settings.levelMatch??'candidate'),'Invalid recording instrument audition settings');
    check(plain(assets)&&Object.keys(assets).length<=24,'Expected fitted or edited instrument assets');
    let count=0;
    const library=Object.fromEntries(Object.entries(assets).map(([name,input])=>{
      const pcm=bank.input(input);
      count+=pcm.samples.length;
      check(id(name)&&count<=8e6,'Fitted instrument assets exceed their PCM budget');
      return [name,pcm];
    }));
    check(fields(value,['format','version','root','referenceGate','preferred','patches'])&&
      value.format==='ink-studio/recording-instrument-fit'&&value.version===1&&int(value.root,0,127)&&
      range(value.referenceGate,.02,6)&&fields(value.patches,['synth','modal','hybrid'])&&Object.keys(value.patches).length&&
      Object.hasOwn(value.patches,value.preferred),'Invalid recording instrument fit');
    const players=Object.fromEntries(Object.entries(value.patches).map(([name,patch])=>{
      check(patch?.type==='graph','A fitted candidate must be an instrument graph patch');
      return [name,music('musicInstruments.compile')(patch,library)];
    }));
    const I=kernels();
    const {cases=I.defaults(value.root,value.referenceGate),candidates=Object.keys(players),sampleRate=32000,
      gapSeconds=.14,levelMatch='candidate'}=settings;
    check(Array.isArray(cases)&&int(cases.length,1,16)&&Array.isArray(candidates)&&int(candidates.length,1,3)&&
      new Set(candidates).size===candidates.length&&Array.from(candidates).every(k=>Object.hasOwn(players,k))&&
      cases.length*candidates.length+Number(reference!==undefined)<=32,'Invalid instrument fit audition candidates or cases');
    const keys=new Set();
    for(const x of cases){
      check(fields(x,['id','midi','velocity','gate','play'])&&id(x.id)&&!keys.has(x.id)&&int(x.midi,0,127)&&
        range(x.velocity,.02,1)&&range(x.gate,.02,6)&&fields(x.play??{},['breath','damping','pressure','contact','room','bend','curves','articulation'])&&
        ['breath','damping','pressure','contact','room'].every(k=>range(x.play?.[k]??0,0,1))&&range(x.play?.bend??0,-2400,2400)&&
        (x.play?.articulation===undefined||id(x.play.articulation)),'Invalid instrument fit audition case');
      keys.add(x.id);
    }
    const source=reference===undefined?null:bank.input(reference);
    const plan=I.fit_plan(candidates.map(k=>value.patches[k].tail??.35),cases,Number(sampleRate),Number(gapSeconds),
      source?source.samples.length/source.channels/source.sampleRate:0);
    check(plan.valid,'Recording instrument audition exceeds its render budget');
    const rows=source?[{id:'source',value:source}]:[],detail=source?[{id:'source'}]:[];
    function signal(player,x){
      const {midi,velocity,gate}=x,tag=JSON.stringify(['instrument-fit',x.id]);
      const note={midi,velocity,gate,time:0,frequency:I.frequency(midi),play:x.play??{},salt:I.salt(Array.from(tag,ch=>ch.charCodeAt(0))),roundRobin:0};
      const instrument=player.prepare(note,sampleRate,gate),channels=instrument.stereo?2:1;
      const samples=Float64Array.from({length:I.sample_count(instrument.duration,sampleRate,channels)},(_,i)=>{
        const frame=Math.floor(i/channels);
        return instrument.signal(frame/sampleRate,frame,i%channels);
      });
      return {samples,channels,sampleRate};
    }
    function matching(x,gate){
      const window=I.matching(x.samples.length,x.sampleRate,x.channels,gate);
      let sum=0;
      for(let i=window.first;i<window.end;i+=16384)
        sum=I.power(Array.from(x.samples.slice(i,Math.min(i+16384,window.end))),sum);
      return I.matching_rms(window,sum);
    }
    function transform(data,fn,k){
      const out=new Float64Array(data.length);
      for(let i=0;i<data.length;i+=16384)out.set(fn(Array.from(data.slice(i,i+16384)),k),i);
      return out;
    }
    const target=source?matching(source,value.referenceGate):-1;
    for(const name of candidates){
      const clips=cases.map(x=>signal(players[name],x));
      const active=matching(clips[plan.anchor],cases[plan.anchor].gate);
      const adjustment=I.adjust(active,target,levelMatch==='candidate');
      cases.forEach(({id:key,...note},i)=>{
        const clip=clips[i],id=name+'-'+key;
        const samples=transform(clip.samples,I.scale,adjustment);
        rows.push({id,value:{...clip,samples}});
        detail.push({id,candidate:name,case:key,...note,adjustment});
      });
    }
    let peak=1;
    for(const {value:x} of rows)for(let i=0;i<x.samples.length;i+=16384)
      peak=I.peak(Array.from(x.samples.slice(i,i+16384)),peak);
    const normalized=peak===1?rows:rows.map(({id,value:x})=>({id,value:{...x,samples:transform(x.samples,I.divide,peak)}}));
    const print=media('gestureBank.audition')(normalized,{sampleRate,gapSeconds,levelMatch:'shared'});
    return {value:print.value,report:{...print.report,levelMatch,preGain:I.headroom(peak),
      clips:print.report.clips.map((row,i)=>({...row,...detail[i]}))}};
  }
  installOrchestration({kernels,media,music,fields,plain,id,int,range,register,bank,texture,validate});
  const methods=[fit,render,audition,instrument,({instrument:value,assets,options})=>instrument(value,assets,options)];
  auditionPaths.forEach((path,i)=>register(path,methods[i],true));
}
