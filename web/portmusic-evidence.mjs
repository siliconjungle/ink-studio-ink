import {mediaTimecode} from './portmedia-time.mjs';
import {numberValue as num} from './numeric-values.mjs';

const round=(value,digits=3)=>Number(num(value).toFixed(digits));
const db=value=>num(value)===-Infinity?null:round(value);
const chunk=4096;
const slice=(values,start,end)=>Array.from(values.subarray?values.subarray(start,end):values.slice(start,end));

export function installEvidence(I,provide,load){
  const time=mediaTimecode(I);
  function address(score,rate,fromBeat,toBeat){
    function samples(beat){
      const exact=time.read(score.clock.timeAt({beat}));
      return time.index(time.roundDown(time.mul(exact,[BigInt(rate),1n])));
    }
    const firstSample=samples(fromBeat),endSample=samples(toBeat);
    const {start,end}=I.seconds(firstSample,endSample,rate);
    return {fromBeat,toBeat,firstSample,endSample,start:num(start),end:num(end)};
  }
  function segment(audio,first,end){
    const offsets=I.indices(first,end,audio.channels);
    return {...audio,samples:audio.samples.slice(num(offsets.from),num(offsets.to))};
  }
  let phases;
  function peak({samples,channels}){
    if(!samples.length)return 0;
    phases??=I.phases();
    let best=0;
    const stop=samples.length+16*channels;
    for(let at=-16*channels;at<stop;at+=chunk){
      const count=Math.min(chunk,stop-at),from=at-15*channels;
      const block=slice(samples,Math.max(0,from),at+count+16*channels);
      if(from<0)block.unshift(...Array(-from).fill(0));
      best=num(I.peak(block,channels,count,phases,best));
    }
    return best;
  }
  function stats(audio){
    const {samples,channels}=audio,frames=samples.length/channels;
    const size=channels*Math.max(1,Math.floor(chunk/channels));
    let totals={left:0,right:0,cross:0,peak:0,clipped:0,offset:0};
    for(let at=0;at<samples.length;at+=size)
      totals=I.accumulate(slice(samples,at,at+size),channels,at/channels,totals);
    const s=I.summary(totals,peak(audio),frames);
    const loudness=load('KIT.procedural.musicProduction.loudness')(audio);
    return {samplePeakDbFS:db(s.samplePeakDbFS),truePeakDbTP:db(s.truePeakDbTP),clippedFrames:s.clippedFrames,
      peakOffset:s.hasPeak?s.peakOffset:null,integratedLufs:loudness===null?null:round(loudness),
      rmsDbFS:db(s.rmsDbFS),correlation:s.correlated?round(s.correlation,4):null,
      monoLossDb:db(s.monoLossDb),monoNull:s.monoNull};
  }
  function spectra(audio,bounds,centers){
    const {samples,channels,sampleRate}=audio;
    const stride=Math.max(1,Math.floor(chunk/channels))*channels;
    return centers.map(hz=>{
      const coeff=I.tune(hz,sampleRate),values=[];
      let state=I.initial();
      for(let j=1;j<bounds.length;j++){
        const stop=bounds[j]*channels;
        state.power=0;
        for(let at=bounds[j-1]*channels;at<stop;at+=stride){
          const block=slice(samples,at,Math.min(stop,at+stride));
          state=I.filter(block,channels,coeff,state);
        }
        values.push(num(I.mean(state.power,bounds[j]-bounds[j-1])));
      }
      return values;
    });
  }
  function repeats(rows){
    const windows=rows.map(({range,signature})=>({start:range.fromBeat,end:range.toBeat,values:signature}));
    const found=[];
    for(const beats of [4,2,1]){
      if(rows.length<beats*2)continue;
      const extend=i=>{
        const {toBeat,endSample,end}=rows[i+beats-1].range;
        return {...rows[i].range,toBeat,endSample,end};
      };
      const pairs=I.pairs(windows,beats).map(p=>({...p,similarity:round(p.similarity,4)}))
        .sort((a,b)=>b.similarity-a.similarity);
      for(const {a,b,similarity} of pairs){
        const first=extend(a),second=extend(b);
        if(found.some(r=>r.first.fromBeat<=first.fromBeat&&r.first.toBeat>=first.toBeat&&
          r.second.fromBeat<=second.fromBeat&&r.second.toBeat>=second.toBeat))continue;
        found.push({beats,similarity,first,second});
        if(found.length===6)return found;
      }
    }
    return found;
  }
  function measure(score,range,focus,lead,layers,sampleRate,rendered){
    const start=score.clock.timeAt({beat:range.fromBeat}),end=score.clock.timeAt({beat:range.toBeat});
    const {value,stems,report}=rendered??load('KIT.procedural.musicProduction.renderCompiled')(score,{start,end,sampleRate,stems:true});
    const context=rendered?range:address(score,sampleRate,range.fromBeat,range.toBeat);
    const anchors=new Map([context,focus].flatMap(row=>[[row.fromBeat,row.firstSample],[row.toBeat,row.endSample]]));
    function at(a,b){
      const exact=address(score,sampleRate,a,b);
      const firstSample=anchors.get(a)??exact.firstSample,endSample=anchors.get(b)??exact.endSample;
      return {...exact,firstSample,endSample,...I.seconds(firstSample,endSample,sampleRate)};
    }
    const whole=stats(value),centers=I.centers(sampleRate);
    const points=[...new Set([range.fromBeat,focus.fromBeat,focus.toBeat,range.toBeat])].sort((a,b)=>a-b);
    const rows=[];
    for(let i=1;i<points.length;i++)for(let beat=points[i-1];beat<points[i]-1e-8;beat++){
      const stop=Math.min(beat+1,points[i]),window=at(beat,stop);
      const first=window.firstSample-report.firstSample,last=window.endSample-report.firstSample;
      if(last-first<8)continue;
      const bounds=I.divisions(beat,stop).map(t=>at(beat,t).endSample-window.firstSample);
      const mix=segment(value,first,last);
      const signature=I.signature(spectra(mix,bounds,centers)),masking=[];
      if(lead){
        const power=spectra(segment(stems[lead],first,last),bounds,centers);
        for(const track of layers){
          const other=spectra(segment(stems[track],first,last),bounds,centers);
          const mask=I.masking(power,other,centers);
          if(!mask.bands.length)continue;
          const bands=mask.bands.map(b=>({centerHz:b.centerHz,leadDbFS:db(b.leadDbFS),
            otherDbFS:db(b.otherDbFS),otherOverLeadDb:db(b.otherOverLeadDb)}));
          masking.push({track,coverage:round(mask.coverage,4),overlap:round(mask.overlap,4),bands});
        }
        masking.sort((a,b)=>b.overlap-a.overlap);
      }
      const levels=stats(mix);
      rows.push({range:window,mix:{...levels,peakSample:levels.peakOffset===null?null:window.firstSample+levels.peakOffset},
        masking,signature});
    }
    return {value,stems,report:{sampleRate,context,focus:rendered?focus:address(score,sampleRate,focus.fromBeat,focus.toBeat),
      mix:whole,windows:rows.map(({signature,...window})=>window),repeats:repeats(rows)}};
  }
  function snippets(measurement,lead,layer,bass){
    const {value,stems,report}=measurement,{context,focus,sampleRate}=report;
    const audio={},ranges={};
    function add(id,input,range){
      audio[id]=segment(input,range.firstSample-context.firstSample,range.endSample-context.firstSample);
      ranges[id]=range;
    }
    add('focus',value,focus);
    if(context.firstSample<focus.firstSample)add('lead-in',value,{...context,toBeat:focus.fromBeat,
      endSample:focus.firstSample,end:focus.start});
    const hot=I.hot(report.windows.map(w=>({start:w.range.fromBeat,end:w.range.toBeat,
      overlap:w.masking.find(row=>row.track===layer)?.overlap??0})),focus.fromBeat,focus.toBeat);
    if(hot)add('overlap',value,report.windows[hot-1].range);
    if(report.repeats.length){
      add('repeat-a',value,report.repeats[0].first);
      add('repeat-b',value,report.repeats[0].second);
    }
    for(const [role,track] of Object.entries({lead,layer,bass}))if(track)add(role,stems[track],focus);
    const gain=num(I.gain(Object.values(audio).map(peak)));
    if(gain<1)for(const strip of Object.values(audio)){
      const samples=strip.samples;
      for(let i=0;i<samples.length;i+=chunk){
        const block=I.scale(slice(samples,i,i+chunk),gain);
        for(let j=0;j<block.length;j++)samples[i+j]=num(block[j]);
      }
    }
    const stereo=audio.focus.samples,mono=new Float32Array(stereo.length/2);
    for(let i=0;i<stereo.length;i+=chunk)mono.set(I.mono(slice(stereo,i,i+chunk)).map(num),i/2);
    audio.mono={sampleRate,channels:1,samples:mono};
    ranges.mono=focus;
    return {audio,ranges,gain};
  }

  function playVoice(score,part,note,rate,ms){
    const voice=load('KIT.procedural.musicProduction.prepareVoice')(score.tracks[part],note,score.end,rate,score.cue?.perTrack[part].tail);
    const frames=num(I.frames(voice.first,voice.last,rate,ms));
    if(frames<1)return null;
    const samples=new Float32Array(frames*2);
    voice.write(samples,voice.first,voice.first+frames);
    return {sampleRate:rate,channels:2,samples,firstSample:voice.first,endSample:voice.first+frames};
  }
  function onset(pcm){
    if(!pcm)return null;
    const {samples,sampleRate,firstSample}=pcm,block=I.block_size(sampleRate),levels=[];
    for(let at=0;at<samples.length;at+=2*block)
      levels.push(I.energy(slice(samples,at,at+2*block)));
    const {found,sample,peak}=I.onset(levels,firstSample,block);
    return found?{sample,peak}:null;
  }
  function describeAttack(score,part,note,rate,searchMs){
    const time=score.clock.timeAt({beat:note.beat});
    const pcm=score.tracks[part].external?null:playVoice(score,part,note,rate,searchMs),hit=onset(pcm);
    const t=I.timing(note.start??note.time,time,rate,hit?.sample??0);
    return {info:{part,...(note.clip&&{clip:note.clip,voice:note.voice,note:note.note}),beat:note.beat,velocity:note.velocity,
      gridSample:num(t.grid),triggerSample:num(t.trigger),audibleSample:hit?.sample??null,gridToTriggerMs:round(t.delay),
      triggerToAudioMs:hit?round(t.latency):null},pcm,hit};
  }
  function trimAttack(score,part,note,rate,searchMs,measured,keepMs=3){
    const {info,hit}=measured;
    if(!hit)return null;
    const base=note.play.offset??0;
    let best=null;
    for(const candidate of I.offsets(base,info.triggerToAudioMs,keepMs)){
      const offset=round(candidate,9);
      if(offset<=base)break;
      const trial=describeAttack(score,part,{...note,play:{...note.play,offset}},rate,searchMs);
      if(!trial.hit)continue;
      const latency=trial.info.triggerToAudioMs;
      const action=I.trial(trial.hit.peak,hit.peak,latency,info.triggerToAudioMs,best?.latency??Infinity,keepMs);
      if(action.take)best={offset,latency};
      if(action.done)break;
    }
    return best;
  }
  for(const [name,fn] of Object.entries({address,segment,stats,measure,snippets}))
    provide('KIT.procedural.musicCritiqueEvidence.'+name,fn,{partial:name!=='segment'});
  for(const [name,fn] of Object.entries({describeAttack,trimAttack}))
    provide('KIT.procedural.musicCritiqueDiagnosis.'+name,fn,{partial:true});
}
