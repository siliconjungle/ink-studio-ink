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
  add('mediaGraph/stereo sample crossfade',({KIT:{procedural:{mediaGraph}}})=>{
    const source={sampleRate:16000,channels:2,samples:Float32Array.from({length:4096},(_,i)=>.9*Math.cos(i*.037))};
    const edit={format:'ink-studio/sample-edit',version:1,source:{id:'take',sampleRate:16000,channels:2,frames:2048},
      markers:[],clips:[{id:'a',from:120,to:1320},{id:'b',from:1050,to:2048,reverse:true}],
      joins:[{left:'a',right:'b',curve:'equal-power',frames:256}]};
    const windows=Array.from({length:8},(_,i)=>({source,edit,options:{firstSample:850+i,endSample:1330+i}}));
    const render=mediaGraph.operations['audio.renderSampleEdit'];
    return i=>{
      const {value,report}=render.run(windows[i&7]);
      return report.gain+value.samples[481];
    };
  });
  add('mediaGraph/stereo impulse response',({KIT:{procedural:{mediaGraph}}})=>{
    const impulse={sampleRate:16000,channels:1,samples:Float64Array.from({length:71},(_,i)=>Math.cos(i*.47)/(1+i))};
    const processor=mediaGraph.prepareImpulseResponse('short-room',impulse,16000);
    const input=Float32Array.from({length:512},(_,i)=>.35*Math.sin(i*.023));
    const output=new Float64Array(input.length+2*processor.tail);
    return i=>{
      output.fill(0);
      processor.block(input,output);
      return output[i&511]+output[output.length-1];
    };
  });
  add('mediaGraph/route four kit tracks',({KIT:{procedural:{mediaGraph}}})=>{
    const tracks={},routes={};
    for(let i=0;i<4;i++){
      const name='part'+i;
      routes[name]={pad:'pad'+i};
      tracks[name]=Array.from({length:24},(_,j)=>({time:(j*4+i)/12,gate:.08,midi:36+i,velocity:.2+(j%8)/10}));
    }
    const op=mediaGraph.operations['music.routeSampleKit'];
    return i=>{
      const {value}=op.run({tracks,routes});
      return value[i%96].time+value.length;
    };
  });
}
