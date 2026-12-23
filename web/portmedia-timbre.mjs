// Only mutable, newly-created profile records reach this boundary.
function publish(value){
  if(value&&typeof value==='object'&&!Object.isFrozen(value)){
    for(const row of Object.values(value))publish(row);
    Object.freeze(value);
  }
  return value;
}
const format='ink-studio/timbre-gesture';
const check=(ok,text)=>{if(!ok)throw new RangeError(text);};
const recording=({sampleRate:rate,channels,samples})=>({rate,channels,frames:samples.length/channels,samples:Array.from(samples)});
export function installTimbre({bank,I,plain,int,range,register,kernels,load}){
  const fields=(x,keys)=>plain(x)&&Object.keys(x).every(k=>keys.includes(k));
  const id=bank.takeId;
  function extract(input,settings={}){
    const pcm=bank.input(input),{sampleRate,channels}=pcm;
    check(fields(settings,['id','pitch','detect','floorDb','confidence','tailSample'])&&id(settings.id??'gesture')&&
      fields(settings.pitch??{},['lowHz','highHz','probeRate','windowMs','hopMs','threshold'])&&
      range(settings.floorDb??-27,-50,-9)&&range(settings.confidence??.72,.5,.99),'Invalid timbre extraction settings');
    const {pitch={},detect={},id:name='gesture',floorDb=-27,confidence=.72,tailSample}=settings;
    const data=recording(pcm),e=I.measured_envelope(data,Number(floorDb));
    check(e.peak>0,'Timbre analysis needs an audible recording');
    check(e.end>e.start,'No audible source range');
    const probeRate=pitch.probeRate??24000;
    const {takes:{source}}=bank.analyze({source:pcm},{lowHz:70,highHz:I.pitch_ceiling(sampleRate,Number(probeRate)),
      probeRate,windowMs:15,hopMs:6,...pitch,detect:{minGap:.041,minStrength:.017,sensitivity:1.45,...detect}});
    check(tailSample==null||int(tailSample,e.start,e.end-1),'Tail sample must sit inside the active recording');
    const result=I.features(e,sampleRate,Number(confidence),source.pitchTrack,source.attacks,tailSample!=null,tailSample??0);
    return publish({format,version:1,id:name,source:{sampleRate,channels,frames:data.frames},
      active:{fromSample:e.start,toSample:e.end},peakRms:e.peak,pitchTrack:result.pitchTrack,
      attacks:result.attacks.map(row=>({id:'hit-'+row.sample,...row})),
      tail:{fromSample:result.tail,toSample:e.end,midi:result.midi<0?null:result.midi},timeline:e.timeline});
  }
  function validate(p){
    const {source:s,active,tail,timeline,attacks,pitchTrack}=p??{};
    check(fields(p,['format','version','id','source','active','peakRms','pitchTrack','attacks','tail','timeline'])&&
      p.format===format&&p.version===1&&id(p.id)&&fields(s,['sampleRate','channels','frames'])&&
      int(s.sampleRate,8000,96000)&&int(s.channels,1,2)&&int(s.frames,1,s.sampleRate*15)&&range(p.peakRms,1e-6,1),
      'Invalid timbre gesture profile');
    const window=(r,extra=[])=>fields(r,['fromSample','toSample',...extra])&&int(r.fromSample,0,s.frames-1)&&int(r.toSample,r.fromSample+1,s.frames);
    const rows=(xs,lo,hi,key,valid)=>Array.isArray(xs)&&int(xs.length,lo,hi)&&Array.from(xs).every((x,i)=>valid(x)&&(!i||x[key]>xs[i-1][key]));
    check(window(active)&&window(tail,['midi'])&&tail.fromSample>=active.fromSample&&tail.toSample===active.toSample&&
      (tail.midi===null||range(tail.midi,0,160))&&
      rows(timeline,1,256,'fromSample',x=>window(x,['rms','brightness'])&&range(x.rms,0,1)&&range(x.brightness,0,1))&&
      rows(attacks,1,25,'sample',x=>fields(x,['id','sample','strength','range'])&&id(x.id)&&int(x.sample,0,active.toSample-1)&&
        range(x.strength,0,1)&&window(x.range)&&x.range.fromSample===x.sample)&&new Set(attacks.map(x=>x.id)).size===attacks.length&&
      rows(pitchTrack,0,224,'sample',x=>fields(x,['sample','midi','confidence'])&&int(x.sample,active.fromSample,active.toSample-1)&&
        range(x.midi,0,160)&&range(x.confidence,0,1)),'Invalid measured timbre envelope, attacks or pitch path');
    return {timeline,start:active.fromSample,end:active.toSample,attack:attacks[0].range.toSample,tail:tail.fromSample,peak:p.peakRms};
  }
  function compare(target,candidates,options={}){
    const source=validate(target);
    check(fields(options,['gain','brightness'])&&range(options.gain??1,0,8)&&range(options.brightness??1,0,8)&&
      (options.gain??1)+(options.brightness??1)>0&&Array.isArray(candidates)&&int(candidates.length,1,32),'Invalid gesture matching options');
    const signatures=Array.from(candidates,validate),ids=candidates.map(x=>x.id);
    check(new Set(ids).size===ids.length,'Candidate profile IDs must be unique');
    // Locale collation is supplied by the host. Ink orders the scored rows.
    const collation=[...ids].sort((a,b)=>a.localeCompare(b));
    return I.match_gestures(source,signatures,ids.map(x=>collation.indexOf(x)),options.gain??1,options.brightness??1)
      .map(({index,distance,attack,body,tail})=>({id:ids[index],distance,phases:{attack,body,tail}}));
  }
  function analyze(source,settings={}){
    const pcm=bank.input(source),gesture=extract(pcm,settings);
    const texture=I.texture(recording(pcm),gesture.active.fromSample,gesture.active.toSample,gesture.pitchTrack);
    check(texture.length,'An evolving gesture needs at least 15 ms of active sound');
    return publish({format:'ink-studio/timbre-evolution',version:1,gesture,texture});
  }
  function project(profile,settings={}){
    const input=validate(profile);
    check(fields(settings,['beats','tonic','scale','grid','pitchStep','minNoteMs','intervalScale','tailBeats','bend'])&&
      range(settings.beats??2,.125,64)&&range(settings.pitchStep??.85,.35,12)&&range(settings.minNoteMs??18,4,500)&&
      range(settings.intervalScale??1,.15,3)&&range(settings.tailBeats??1,.0625,16)&&range(settings.grid??0,0,4)&&
      (settings.bend===undefined||typeof settings.bend==='boolean'),'Invalid timbre-to-score projection settings');
    const {beats=2,tonic='C4',scale,grid=0,pitchStep=.85,minNoteMs=18,intervalScale=1,tailBeats=1,bend=true}=settings;
    const root=load('KIT.procedural.musicHarmony.midi')(tonic);
    const degrees=scale===undefined?[]:load('KIT.procedural.musicHarmony.scaleSteps')(scale);
    const {source,tail,attacks,pitchTrack}=profile;
    const plan=kernels().project(input,pitchTrack,attacks,tail.midi??-1,{start:input.start,end:input.end,
      rate:source.sampleRate,root,grid:Number(grid),beats:Number(beats),step:Number(pitchStep),minimum:Number(minNoteMs),
      interval:Number(intervalScale),tail:Number(tailBeats),scale:degrees,bend});
    check(plan.hits.length,'Attack quantization exceeds the projected phrase');
    const pitches=plan.pitches.map(({sample,beat,duration,midi,velocity,curves,bends})=>({
      id:'pitch-'+sample,beat,duration,midi,velocity,play:{curves:{...curves,...(bends.length&&{pitchCents:bends})}}
    }));
    const hits=plan.hits.map(({index,...row})=>({id:attacks[index].id,...row}));
    const motif=load('KIT.procedural.musicMotif.motif');
    const motifs={contour:pitches.length?motif({length:beats,events:pitches}):null,attacks:motif({length:beats,events:hits}),
      tail:motif({length:plan.total,events:[{id:'tail-'+tail.fromSample,beat:plan.trail,duration:tailBeats,
        midi:plan.tail_note,velocity:.73,play:{curves:plan.curves}}]})};
    return publish({id:profile.id,beats,total:plan.total,root,source,origin:plan.origin<0?null:plan.origin,
      tail:{fromSample:tail.fromSample,toSample:tail.toSample},attacks:plan.hits.map(x=>attacks[x.index]),motifs});
  }
  register('timbreComposition.project',project,true);
  register('timbreComposition.extract',extract,false);
  register('timbreComposition.compare',compare,false);
  register('timbreEvolution.analyze',analyze,false);
  return {validate,local:{extractTimbreGesture:({source,options})=>({value:extract(source,options)}),
    measureTimbreEvolution:({source,options})=>({value:analyze(source,options)}),
    matchTimbreGesture:({source,candidates,options})=>({value:compare(source,candidates,options)})}};
}
