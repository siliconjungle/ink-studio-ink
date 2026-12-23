// Use deterministic, independent inputs for each implementation. Only the
// processing calls contribute to the timed result.
export function workloads(add){
  add('music/voice leading with rests',({KIT:{music:{score:{harmony}}}})=>{
    const chords=Array.from({length:12},(_,i)=>[...harmony.chord(48+i,'minor7',i%4),null]);
    return i=>{
      const notes=harmony.lead(chords[i%12],chords[(i+7)%12]);
      return notes[0]+2*notes[1]+3*notes[2]+4*notes[3];
    };
  });
  add('music/tempo changes and swung beat round trip',({KIT:{procedural:{musicTiming}}})=>{
    const clock=musicTiming.compile({tempo:127,swing:.6,changes:[{beat:16,tempo:105},{beat:28,swing:.4}]});
    const positions=Array.from({length:128},(_,i)=>({beat:i*.25}));
    return i=>clock.sample(clock.timeAt(positions[i&127])).beat;
  });
  add('music/three voice stereo render over 1024 frames',({KIT:{procedural:{musicScoreSynth}}})=>{
    const voices=['sine','pulse','saw'].map((shape,i)=>({id:'v'+i,instrument:'tone',shape,duty:.46,
      gain:.3,pan:i-1,harmonics:[[2,.1],[3,.04]]}));
    const tracks=voices.map((_,i)=>[{onset:0,frequency:220+i*110}]);
    const score={voices,tracks,end:.128,fadeEnd:()=>1,windows:()=>null,voiceAt(row,t,state){
      state.frequency=row.frequency;
      state.phase=(t*row.frequency)%1;
      state.level=.7;
      return state;
    }};
    const options={sampleRate:8000};
    return ()=>musicScoreSynth.render(score,options).report.peak;
  });
  add('music/stereo levels over 1024 frames',({KIT:{music:{production}}})=>{
    const samples=Float32Array.from({length:2048},(_,i)=>.8*Math.sin(i*.16)+.1*Math.cos(i*.024));
    const audio={sampleRate:48000,channels:2,samples};
    return ()=>{const {peak,rms}=production.meters(audio);return peak+rms;};
  });
}
