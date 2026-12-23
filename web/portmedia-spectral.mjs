import {numberValue} from './numeric-values.mjs';
import {spectralOperations} from './portmedia-spectral-ops.mjs';

const errors=[
  '',
  'Warp endpoints must agree with the requested output duration',
  'Warp pins must increase in both source and target time',
  'Each pinned interval must play between one-eighth and eight times its original speed',
  'Expected a bounded version 1 musical event track',
  'Varispeed exceeds its filter budget',
  'Speech warp exceeds its waveform search budget',
  'Tonal warp exceeds its transform budget',
  'Audio warp produced a nonfinite sample',
  'Formant shaping exceeds its FFT budget',
  'Invalid audio warp length, tempo, speed or marker count',
  'Instrument shaping produced nonfinite audio',
  'Instrument range audition exceeds its PCM budget'
];
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
function checked(row){
  if(row.error===4)throw new TypeError(errors[4]);
  check(!row.error,errors[row.error]);
  return row;
}
const recording=({sampleRate,channels,samples})=>({rate:sampleRate,channels,frames:samples.length/channels,samples:Array.from(samples)});
const pcm=(r,data)=>({sampleRate:r.rate,channels:r.channels,samples:Float64Array.from(data)});
const number=n=>[BigInt(n),1n];

export function installSpectral({instrumentSession,kernels,bank,register,op,plain,int,range,audio,T}){
  const fields=(o,keys)=>plain(o)&&Object.keys(o).every(k=>keys.includes(k));
  function separation(input,settings={}){
    const source=audio(input),{sampleRate,channels,samples}=source,frames=samples.length/channels;
    check(fields(settings,['size','hop','timeMedian','frequencyMedian','sharpness','balance'])&&
      int(sampleRate,8000,96000)&&channels<=2&&frames>0,
      'Harmonic/percussive separation needs nonempty mono or stereo PCM at 8–96 kHz');
    const I=kernels();
    const {size=I.default_size(sampleRate),hop=size/4,timeMedian=I.median_size(sampleRate,Number(hop)),
      frequencyMedian=13,sharpness=2,balance=1}=settings;
    check(int(size,128,8192)&&!(size&(size-1))&&int(hop,size/8,size/2)&&
      [timeMedian,frequencyMedian].every(n=>int(n,3,63)&&(n&1))&&range(sharpness,.5,4)&&range(balance,.25,4),
      'Invalid harmonic/percussive FFT, median windows or mask settings');
    const o={size,hop,timeMedian,frequencyMedian,sharpness,balance};
    check(I.separation_budget(frames,channels,o),
      'Harmonic/percussive separation exceeds its spectral budget. Shorten the recording or lower FFT overlap and median sizes');
    return {source,r:recording(source),o};
  }
  function layers(r,o,{harmonic,percussive,...levels}){
    return {harmonic:pcm(r,harmonic),percussive:pcm(r,percussive),
      report:{sampleRate:r.rate,channels:r.channels,frames:r.frames,...o,...levels}};
  }
  function split(input,settings){
    const {r,o}=separation(input,settings);
    return layers(r,o,kernels().separate(r,o));
  }
  function session(input,options={}){
    check(fields(options,['id','separation','detect','tail'])&&(options.detect===false||options.detect===undefined||
      fields(options.detect,['size','hop','minGap','minStrength','sensitivity','channel'])),'Invalid separated session settings');
    const {id='separated-audio',detect={},tail=0}=options;
    check(bank.takeId(id)&&range(tail,0,8),'Invalid separated session ID or tail');
    const {source,r,o}=separation(input,options.separation);
    const detection=detect===false?{size:0,hop:0,count:0,minGap:0,minStrength:0,sensitivity:0,take:[]}:
      bank.detection(source,{minGap:.068,minStrength:.022,...detect});
    const result=kernels().session(r,o,detect!==false,detection,tail);
    const {restoreGain,shots,count}=result;
    bank.checkAttacks(count);
    check(count<=510,'Too many detected hits for one session. Increase the gap or turn detection off');
    const {report,...assets}=layers(r,o,result.split);
    const hits=[];
    const clip=(id,track,sample,fromSample,toSample,fades)=>({id,track,spot:{samples:sample},take:'main',
      takes:{main:{asset:track,sync:{sample},fromSample,toSample}},...(restoreGain!==1&&{gain:restoreGain}),...(fades&&{fades})});
    const clips=[clip('harmonic','harmonic',0,0,r.frames)];
    for(const {sample,strength,fromSample,toSample,fadeIn,fadeOut} of result.clips){
      const key=strength<0?'percussion-lead':'hit-'+sample;
      if(strength>=0)hits.push({id:key,sample,strength});
      clips.push(clip(key,'percussive',sample,fromSample,toSample,
        fadeIn||fadeOut?{inSamples:fadeIn,outSamples:fadeOut,curve:'linear'}:undefined));
    }
    const value={format:'ink-studio/audio-editorial',version:1,id,sampleRate:r.rate,
      picture:{fps:30,shots:[{id:'recording',frames:shots}]},map:{tempo:120},clips};
    return {value,assets,report:{...report,hits,restoreGain}};
  }

  // Rational sample clocks retain their exact numerator through rounding.
  const floor=x=>T.index(T.roundDown(x));
  const nearest=([n,d])=>floor([2n*n+d,2n*d]);
  function warpAudio(input,settings={}){
    const source=audio(input),{sampleRate,channels,samples}=source,frames=samples.length/channels;
    const mode=settings?.mode??'beats';
    check(fields(settings,['mode','targetFrames','tempo','speed','fps','markers','detect'])&&
      ['beats','tones','speech','repitch'].includes(mode)&&
      ['targetFrames','tempo','speed'].filter(k=>settings[k]!==undefined).length<=1&&
      (settings.detect===undefined||mode==='beats'&&(settings.detect===false||plain(settings.detect))),
      'Choose a warp mode and at most one duration control');
    const {targetFrames,tempo,speed,fps,markers=[],detect}=settings,max=Math.floor(16e6/channels);
    check(int(frames,1,max)&&Array.isArray(markers)&&markers.length<=4096&&
      (tempo===undefined||fields(tempo,['from','to'])&&range(tempo.from,1,1000)&&range(tempo.to,1,1000))&&
      (speed===undefined||range(speed,.125,8))&&(targetFrames===undefined||int(targetFrames,1,max)),errors[10]);
    const rate=fps===undefined?undefined:T.read(fps);
    check(!rate||range(T.seconds(rate),1,1000),'Invalid picture frame rate');
    const ids=new Set(),metadata=[];
    const pins=Array.from(markers,(marker,i)=>{
      check(fields(marker,['id','sourceSample','targetSample','targetTime','targetFrame'])&&int(marker.sourceSample,0,frames)&&
        (marker.id===undefined||bank.takeId(marker.id)&&!ids.has(marker.id))&&
        ['targetSample','targetTime','targetFrame'].filter(k=>marker[k]!==undefined).length===1,
        'Warp markers need one source sample and one target position');
      const {id,targetTime,targetFrame,sourceSample}=marker;
      if(id!==undefined)ids.add(id);
      let targetSample=marker.targetSample;
      if(targetTime!==undefined){
        const time=T.read(targetTime);
        check(range(T.seconds(time),0,max/sampleRate),'Warp marker time is outside the output');
        targetSample=floor(T.mul(time,number(sampleRate)));
      }
      if(targetFrame!==undefined){
        check(rate&&int(targetFrame,0,1e9),'Picture markers need a frame index and fps');
        targetSample=floor(T.div(number(targetFrame*sampleRate),rate));
      }
      check(int(targetSample,0,max),'Warp marker target is outside the output');
      metadata.push({kind:'pin',...(id!==undefined&&{id}),...(targetFrame!==undefined&&{targetFrame})});
      return {sourceSample,targetSample,index:i+1,strength:-1};
    });
    const requested=targetFrames??(tempo?nearest(T.mul(number(frames),T.div(T.read(tempo.from),T.read(tempo.to)))):
      speed===undefined?-1:nearest(T.div(number(frames),T.read(speed))));
    const I=kernels(),plan=checked(I.pin_map(pins,frames,requested,max)),r=recording(source);
    const map=mode==='beats'&&detect!==false?checked(I.with_hits(r,plan,bank.detection(source,detect))):plan;
    const {data,gain}=checked(I.warp(r,map,mode));
    const output=map.neutral?samples.slice():Float64Array.from(data);
    const resolved=map.pins.map(({sourceSample,targetSample,index,strength})=>({sourceSample,targetSample,
      ...(index?metadata[index-1]:strength<0?{kind:'boundary'}:{kind:'transient',strength})}));
    return {value:{sampleRate,channels,samples:output},report:{mode,sampleRate,sourceFrames:frames,targetFrames:map.target,
      gain,markers:resolved,...(tempo!==undefined&&{tempo:{...tempo}}),...(fps!==undefined&&{fps})}};
  }
  function warpTones(source,out,pieces){
    const r=recording(source);
    if(!pieces.length)throw new TypeError("Cannot destructure property 'from' of 'pieces[cursor]' as it is undefined.");
    const spans=Array.from(pieces,({from,to=0,start,end=Infinity,rate})=>({from,to,start,end,rate}));
    const {data}=checked(kernels().tones(r,out.length/r.channels,spans,Array.from(out,Number),out instanceof Float32Array));
    for(let i=0;i<data.length;i++)out[i]=numberValue(data[i]);
  }
  function shapeInstrumentSample(source,settings={}){
    const r=recording(bank.input(source));
    check(fields(settings,['pitchCents','duration','formantCents','attackFrames','joinFrames','mode','fundamentalHz']),
      'Unknown instrument shaping setting');
    const {pitchCents=0,duration=1,formantCents=0,attackFrames=0,fundamentalHz=180,mode='tones'}=settings;
    check(range(pitchCents,-2400,2400)&&range(duration,.5,2)&&range(formantCents,-1200,1200)&&range(fundamentalHz,25,3000)&&
      int(attackFrames,0,r.frames)&&['tones','speech'].includes(mode),
      'Invalid instrument pitch, duration, formant, attack or quality mode');
    const I=kernels(),s=I.shape_plan(r,duration,attackFrames,pitchCents,formantCents);
    const {joinFrames=s.join}=settings;
    check(int(joinFrames,0,s.maximum)&&(s.neutral||s.tail>0&&s.body>0),'Attack and join must fit inside both source and target');
    const row=checked(I.shape(r,s,joinFrames,pitchCents,formantCents,fundamentalHz,mode));
    return {value:pcm(r,row.data),report:{sampleRate:r.rate,sourceFrames:r.frames,targetFrames:s.target,pitchCents,
      duration,formantCents,attackFrames,joinFrames,mode,bodyGain:row.gain}};
  }
  function audition(assets,settings={}){
    check(fields(settings,['analysis','offsets','gap','sampleRate','shape'])&&Array.isArray(settings.offsets??[])&&
      int((settings.offsets??[0]).length,1,17)&&(settings.offsets??[]).every(x=>range(x,-24,24))&&
      range(settings.gap??.17,0,1)&&int(settings.sampleRate??32000,8000,96000)&&plain(settings.shape??{}),
      'Invalid instrument audition settings');
    const {offsets=[-7,-3,0,3,7],gap=.17,sampleRate=32000,shape}=settings;
    const {takes}=bank.analyze(assets,settings.analysis),rows=[],sounds=[],names=Object.keys(takes),I=kernels();
    const inputs=Object.values(takes).map(({frames,protectedFrames,root})=>({frames,protectedFrames,
      hz:root?.hz??0,note:root?.suggestedNote??0}));
    const cents=shape?.pitchCents??0;
    const keys=I.keys(inputs,Array.from(offsets,Number),typeof cents==='number'?cents:NaN);
    let cursor=0;
    for(const {take,offset,attack,hz,mode,pitch,note} of keys){
      const name=names[take];
      const {value,report:processing}=shapeInstrumentSample(assets[name],{attackFrames:attack,fundamentalHz:hz,mode,
        ...shape,pitchCents:typeof cents==='number'?pitch:NaN});
      const sound=checked(I.sound(recording(value),Number(sampleRate),Number(gap),cursor));
      sounds.push(sound);
      rows.push({take:name,offset,note:takes[name].root?note:null,firstSample:cursor,endSample:sound.end,gain:sound.gain,processing});
      cursor=sound.next;
    }
    const result=I.audition(sounds);
    check(!result.error,'Invalid instrument audition PCM');
    return {value:pcm({rate:sampleRate,channels:2},result.data),report:{sampleRate,takes,rows,headroom:result.gain}};
  }
  const api={instrumentSession,harmonicPercussive:{split,session},warpAudio,warpTones,shapeInstrumentSample,sampleInstrument:{audition}};
  register('harmonicPercussive.split',split,false);
  register('harmonicPercussive.session',session,false);
  register('sampleInstrument.audition',audition,false);
  for(const [name,fn] of Object.entries(api))if(typeof fn==='function')register(name,fn,false);
  spectralOperations(op,api);
}
