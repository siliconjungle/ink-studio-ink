import {buildABI} from './portmedia-builder-abi.mjs';

export const builderPaths=['instrumentSession.build','operations.audio%2EbuildInstrumentSession.run'];
export function installBuilder({kernels,session,register,load,audio}){
  function reshape(samples,transform){
    const output=new Float64Array(samples.length);
    for(let i=0;i<samples.length;i+=16384)
      output.set(transform(Array.from(samples.slice(i,i+16384)),i),i);
    return output;
  }
  function normalize(rendered){
    const K=kernels(),buffers=Object.values(rendered);
    let peak=0;
    for(const {samples} of buffers)for(let i=0;i<samples.length;i+=16384)
      peak=K.peak(Array.from(samples.subarray(i,i+16384)),peak);
    const gain=K.shared(peak);
    if(gain<1)for(const item of buffers)item.samples=reshape(item.samples,data=>K.scale(data,gain));
    return gain;
  }
  function build(source,assets,options={}){
    const K=kernels();
    let cells;
    const proposals=(raw,assets)=>{
      const analysis=session.analyze(raw,assets);
      cells=analysis.report.cells.map(({takes,...cell})=>cell);
      return analysis;
    };
    function clock(raw,assets){
      session.validate(raw,assets);
      const mics=Object.fromEntries(Object.entries(raw.perspectives).map(([name,row])=>
        [name,{pcm:audio(assets[row.asset]),offset:row.offsetSamples??0,polarity:row.polarity??1}]));
      function slice(name,first,last){
        const {pcm,offset,polarity}=mics[name];
        const {start,stop}=K.extent(first,last,offset,pcm.channels);
        const data=ArrayBuffer.isView(pcm.samples)?pcm.samples.subarray(start,stop):pcm.samples.slice(start,stop);
        return {...pcm,samples:polarity===1?data:reshape(data,x=>K.scale(x,polarity))};
      }
      return {cells,mics,slice,rate:raw.sampleRate,perspective:raw.analyze??Object.keys(mics)[0]};
    }
    const P={musicInstruments:load('KIT.procedural.musicInstruments'),musicGestures:load('KIT.procedural.musicGestures')};
    const A={instrumentFit:{fit:(...args)=>load('KIT.procedural.mediaGraph.instrumentFit.fit')(...args)}};
    return buildABI({P,A,S:{alignInstrumentSession:session.align},K,reshape,normalize,clock,proposals})(source,assets,options);
  }
  register(builderPaths[0],build,true);
  register(builderPaths[1],({source,assets,options})=>build(source,assets,options),true);
}
