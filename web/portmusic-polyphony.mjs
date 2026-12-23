import {musicalTime,sampleIndex} from './portmusic-time.mjs';
import {numberValue as num} from './numeric-values.mjs';

const block=1024;
const silent={time:0,onset:0,phase:0,frequency:0,fade:0,hit:0,level:0};
export function installPolyphony(I,provide,load){
  const take=musicalTime(load);
  function render(score,options={}){
    if(!options||![Object.prototype,null].includes(Object.getPrototypeOf(options))||
        Object.keys(options).some(k=>!['start','end','sampleRate','gain','stems'].includes(k)))
      throw new TypeError('Expected named score audio options');
    const {start=0,end=score.end,sampleRate=48000,gain=1,stems=false}=options;
    if(!Number.isSafeInteger(sampleRate)||sampleRate<8000||sampleRate>192000||
       !Number.isFinite(gain)||gain<0||gain>1||typeof stems!=='boolean')
      throw new RangeError('Invalid score audio rate, gain, or stem flag');
    const {voices,tracks,voiceAt,fadeEnd,windows,hitLevel}=score;
    const sampleOf=sampleIndex(take(),sampleRate);
    const firstSample=sampleOf(start),endSample=sampleOf(end);
    const bank=voices.map(v=>({gain:+v.gain,pan:+v.pan,kind:String(v.instrument),shape:String(v.shape),duty:+v.duty,
      harmonics:v.harmonics.map(([order,level])=>({order,level}))}));
    const plan=I.plan(bank,firstSample,endSample,+score.end,sampleRate,gain,stems);
    if(!plan.allowed)throw new RangeError('Score audio exceeds its sample or synthesis budget');
    const samples=new Float32Array(plan.count*2),buffers={},stop=num(plan.stop);
    // Keep callback order even on the small-buffer path. Bound the extra
    // storage to five doubles per frame per voice, at most 640 KiB.
    const size=stop-firstSample;
    const batch=!stems&&size>0&&size<=4096&&size*bank.length<=16384&&bank.every(v=>v.kind==='tone');
    const shared=batch?I.times(firstSample,size,sampleRate):null,columns=[];
    for(const [index,voice] of voices.entries()){
      const {id}=voice,track=tracks[index],scratch={};
      const hits=stop>firstSample?windows(voice,firstSample/sampleRate,stop/sampleRate):[];
      const dry=stems?new Float32Array(samples.length):null;
      if(dry)buffers[id]={sampleRate,channels:2,samples:dry};
      const key=batch?0:I.salt(id.split('').map(c=>c.charCodeAt(0)));
      let segment=0,hit=0;
      // Consume stateful score callbacks in their original voice-major order.
      // Each block rounds back to Float32 before mixing the next voice.
      for(let at=firstSample;at<stop;at+=batch?size:block){
        const times=shared??I.times(at,Math.min(block,stop-at),sampleRate);
        const frames=batch?new Float64Array(5*size):new Array(times.length);
        for(let i=0;i<times.length;i++){
          const time=times[i];
          while(segment+1<track.length&&track[segment+1].time<=time)segment++;
          const fade=fadeEnd(time);
          let onset=track[segment].onset,amount=1;
          if(hits){
            while(hit<hits.length&&hits[hit].end<=time)hit++;
            const window=hits[hit];
            if(!window||time<window.start){
              if(!batch)frames[i]=silent;
              continue;
            }
            amount=hitLevel(window,time);
            onset=window.start;
          }
          const {phase,frequency,level}=voiceAt(track[segment],time,scratch);
          if(batch){
            const p=i*5;
            frames[p]=frequency;
            frames[p+1]=level;
            frames[p+2]=phase;
            frames[p+3]=fade;
            frames[p+4]=amount;
          }else frames[i]={time,onset:+onset,phase:+phase,frequency:+frequency,fade:+fade,hit:+amount,level:+level};
        }
        if(batch){
          columns.push({voice:bank[index],frames});
          continue;
        }
        const offset=(at-firstSample)*2;
        const out=I.mix(bank[index],key,at,sampleRate,plan.headroom,frames,
          samples.subarray(offset,offset+frames.length*2));
        samples.set(out.wet.map(num),offset);
        if(dry)dry.set(out.dry.map(num),offset);
      }
    }
    let peak=0;
    if(batch){
      const out=I.batch(columns,size,sampleRate,plan.headroom);
      peak=num(out.peak);
      samples.set(Number.isFinite(peak)?out.samples:out.samples.map(num));
    }else{
      for(let i=0;i<samples.length;i+=block)peak=num(I.peak(samples.subarray(i,i+block),peak));
    }
    return {value:{sampleRate,channels:2,samples},stems:buffers,report:{sampleRate,channels:2,firstSample,endSample,peak}};
  }
  provide('KIT.procedural.musicScoreSynth.render',render,{partial:true});
}
