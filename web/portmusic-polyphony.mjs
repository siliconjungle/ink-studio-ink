import {mediaTimecode} from './portmedia-time.mjs';
import {numberValue as num} from './numeric-values.mjs';

const block=1024;
const silent={time:0,onset:0,phase:0,frequency:0,fade:0,hit:0,level:0};
export function installPolyphony(I,provide){
  const T=mediaTimecode(I);
  function render(score,options={}){
    if(!options||![Object.prototype,null].includes(Object.getPrototypeOf(options))||
        Object.keys(options).some(k=>!['start','end','sampleRate','gain','stems'].includes(k)))
      throw new TypeError('Expected named score audio options');
    const {start=0,end=score.end,sampleRate=48000,gain=1,stems=false}=options;
    if(!Number.isSafeInteger(sampleRate)||sampleRate<8000||sampleRate>192000||
       !Number.isFinite(gain)||gain<0||gain>1||typeof stems!=='boolean')
      throw new RangeError('Invalid score audio rate, gain, or stem flag');
    const {voices,tracks,voiceAt,fadeEnd,windows,hitLevel}=score;
    const sampleOf=t=>T.index(T.roundDown(T.mul(T.read(t),[BigInt(sampleRate),1n])));
    const firstSample=sampleOf(start),endSample=sampleOf(end);
    const bank=voices.map(v=>({gain:+v.gain,pan:+v.pan,kind:String(v.instrument),shape:String(v.shape),duty:+v.duty,
      harmonics:v.harmonics.map(([order,level])=>({order,level}))}));
    const plan=I.plan(bank,firstSample,endSample,+score.end,sampleRate,gain,stems);
    if(!plan.allowed)throw new RangeError('Score audio exceeds its sample or synthesis budget');
    const samples=new Float32Array(plan.count*2),buffers={},stop=num(plan.stop);
    for(const [index,voice] of voices.entries()){
      const {id}=voice,track=tracks[index],scratch={};
      const hits=stop>firstSample?windows(voice,firstSample/sampleRate,stop/sampleRate):[];
      const dry=stems?new Float32Array(samples.length):null;
      if(dry)buffers[id]={sampleRate,channels:2,samples:dry};
      const key=I.salt(id.split('').map(c=>c.charCodeAt(0)));
      let segment=0,hit=0;
      // Consume stateful score callbacks in their original voice-major order.
      // Each block rounds back to Float32 before mixing the next voice.
      for(let at=firstSample;at<stop;at+=block){
        const times=I.times(at,Math.min(block,stop-at),sampleRate);
        const frames=times.map(time=>{
          while(segment+1<track.length&&track[segment+1].time<=time)segment++;
          const fade=fadeEnd(time);
          let onset=track[segment].onset,amount=1;
          if(hits){
            while(hit<hits.length&&hits[hit].end<=time)hit++;
            const window=hits[hit];
            if(!window||time<window.start)return silent;
            amount=hitLevel(window,time);
            onset=window.start;
          }
          const {phase,frequency,level}=voiceAt(track[segment],time,scratch);
          return {time,onset:+onset,phase:+phase,frequency:+frequency,fade:+fade,hit:+amount,level:+level};
        });
        const offset=(at-firstSample)*2;
        const out=I.mix(bank[index],key,at,sampleRate,plan.headroom,frames,
          Array.from(samples.subarray(offset,offset+frames.length*2)));
        samples.set(out.wet.map(num),offset);
        if(dry)dry.set(out.dry.map(num),offset);
      }
    }
    let peak=0;
    for(let i=0;i<samples.length;i+=block)peak=num(I.peak(Array.from(samples.subarray(i,i+block)),peak));
    return {value:{sampleRate,channels:2,samples},stems:buffers,report:{sampleRate,channels:2,firstSample,endSample,peak}};
  }
  provide('KIT.procedural.musicScoreSynth.render',render,{partial:true});
}
