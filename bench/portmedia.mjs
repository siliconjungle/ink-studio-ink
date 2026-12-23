// Identical, deterministic stereo input for both implementations. Allocate
// PCM and clock settings before timing the real graph operation.
export function workloads(add){
  add('mediaGraph/stereo frame analysis',({KIT:{procedural:{mediaGraph}}})=>{
    const samples=Float32Array.from({length:4096},(_,i)=>Math.sin(i*.073)*.7);
    const source={sampleRate:12000,channels:2,samples};
    const frames=Array.from({length:8},(_,frame)=>({source,options:{fps:50,frame}}));
    const context={time:0};
    const analyze=mediaGraph.operations['audio.analyze'];
    return i=>{
      const result=analyze.run(frames[i&7],context);
      return result.rms+result.peak+result.value.channels[1].mean;
    };
  });
}
