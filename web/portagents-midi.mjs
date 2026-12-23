// Adapt the Uint8Array view (including its byte offset) to compact Ink words.
// The decoder owns the file and track cursors, event ordering and note queues.
export function midiDecoder(I){
  return function decode(data,{performance=false}={}){
    if(!(data instanceof Uint8Array)||data.length<14||data.length>8*1024*1024)
      throw new RangeError('Expected a bounded Standard MIDI File');
    const view=new DataView(data.buffer,data.byteOffset,data.byteLength);
    const words=new Array(Math.ceil(data.length/4));
    for(let i=0;i<words.length;i++){
      const pos=i*4;
      if(pos+4<=data.length)words[i]=view.getUint32(pos);
      else{
        const tail=new Uint8Array(4);
        tail.set(data.subarray(pos));
        words[i]=new DataView(tail.buffer).getUint32(0);
      }
    }
    const result=I.decodeMidi(words,data.length,!!performance);
    if(result.error)throw new RangeError(result.error);
    const {ppq,format,tracks}=result;
    const notes=result.notes.map(({event,beat,velocity,closed,endTick,duration,release})=>{
      const {track,channel,first:pitch,tick,order}=event;
      return {track,channel,pitch,beat,velocity,...(performance&&{tick,order}),
        ...(duration>0&&{durationBeats:duration}),...(performance&&closed&&{endTick,releaseVelocity:release})};
    });
    if(!performance)return {notes,ppq,format,tracks};
    const channelEvents=result.controls.map(({track,tick,channel,kind:type,first,second,order})=>({
      track,tick,channel,type,first,...(type!==12&&type!==13&&{second}),order
    }));
    const tempos=result.tempos.map(({track,tick,first:micros,order})=>({track,tick,micros,order}));
    const warnings=result.warnings.map(({track,channel,first:pitch,tick})=>({
      code:'unmatched-midi-release',track,channel,pitch,tick
    }));
    return {notes,ppq,format,tracks,channelEvents,tempos,trackEnds:result.ends,warnings};
  };
}
