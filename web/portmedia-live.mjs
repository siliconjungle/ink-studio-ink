import {numberValue} from './numeric-values.mjs';

const eventTime=e=>e.timeStamp/1000;
const held=(channel,value)=>({channel,value});
const pulse=(channel,value)=>({kind:'pulse',channel,value});
const max=BigInt(Number.MAX_SAFE_INTEGER);
const invalid=message=>{throw new TypeError(message);};

export function installLive({I,T,events,register,plain,id,range,int,fail}){
  function checkPrefix(prefix){
    if(!id(prefix)||prefix.length>48)fail('Modulation sources need a bounded channel prefix');
  }
  function pointerPoint(event,element){
    const {left,top,width,height}=element.getBoundingClientRect();
    if(!(width>0&&height>0))fail('Pointer capture needs a visible element');
    return {x:numberValue(I.coordinate(+event.clientX,+left,+width)),y:numberValue(I.coordinate(+event.clientY,+top,+height)),
      pressure:event.pressure??.5};
  }
  function modulationCapture({now=()=>globalThis.performance.now()/1000,origin,initial}={}){
    if(typeof now!=='function')invalid('Modulation capture needs a host clock');
    const start=T.read(origin??now());
    if(!range(T.seconds(start),-1e12,1e12))fail('Invalid modulation clock origin');
    const storage=events.recorder(initial);
    function write(rows,at=now()){
      if(!Array.isArray(rows)||rows.length>128||!Array.from(rows).every(row=>plain(row)&&
          Object.keys(row).every(key=>['channel','kind','value'].includes(key))))
        invalid('Modulation writes need up to 128 named samples');
      const point=T.sub(T.read(at),start),[n,d]=point,time=T.seconds(point);
      if(n<0n||!range(time,0,1e9))fail('Modulation samples must follow the capture origin');
      const stamp=n<=max&&d<=max?{time,timecode:{numerator:Number(n),denominator:Number(d)}}:{time};
      return storage.appendBatch(rows.map(row=>({...row,...stamp})));
    }
    function midi(bytes,{prefix='midi',at}={}){
      checkPrefix(prefix);
      if(bytes==null)return [];
      if(!(Array.isArray(bytes)||ArrayBuffer.isView(bytes))||!int(bytes.length,1,65536)||!int(bytes[0],128,255))
        invalid('MIDI modulation needs a complete MIDI message');
      const command=bytes[0]>>4;
      if(command===15||command===12)return [];
      if(bytes.length!==(command===13?2:3)||!int(bytes[1],0,127)||bytes.length===3&&!int(bytes[2],0,127))
        fail('Malformed MIDI channel message');
      const param=bytes[1],event=I.decode(bytes[0],param,bytes[2]??0);
      const suffix={8:'note'+param,9:'note'+param,10:'pressure'+param,11:'cc'+param,13:'pressure',14:'bend'};
      const channel=prefix+':ch'+event.channel+':'+suffix[event.command];
      const rows=[held(channel,event.value)];
      if(event.pulse)rows.push(pulse(channel+':on',event.value));
      return write(rows,at);
    }
    function gesture({phase,x,y,pressure=.5}={},{prefix='gesture',at}={}){
      checkPrefix(prefix);
      if(!['start','move','end','cancel'].includes(phase)||!Number.isFinite(x)||!Number.isFinite(y)||!range(pressure,0,1))
        fail('Gestures need a phase, finite coordinates and normalized pressure');
      const sample=I.gesture(phase,pressure);
      const rows=[held(prefix+':x',x),held(prefix+':y',y),held(prefix+':pressure',sample.pressure)];
      if(sample.emit)rows.push(held(prefix+':active',sample.active),pulse(prefix+':'+phase,{x,y}));
      return write(rows,at);
    }
    function microphone(analyser,{prefix='mic',bands={}}={}){
      checkPrefix(prefix);
      const rate=analyser?.context?.sampleRate;
      if(!range(rate,1,768000)||typeof analyser.getFloatTimeDomainData!=='function'||!plain(bands)||Object.keys(bands).length>32)
        invalid('Microphone modulation needs an analyser and bounded named bands');
      const definitions=Object.entries(bands).map(([name,hz])=>{
        if(!id(name)||name.length>32||!Array.isArray(hz)||hz.length!==2||!range(hz[0],0,rate/2)||
            !range(hz[1],0,384000)||hz[1]<=hz[0])fail('Microphone bands need bounded names and increasing Hz endpoints');
        return [name,hz[0],hz[1]];
      });
      if(definitions.length&&typeof analyser.getFloatFrequencyData!=='function')invalid('Microphone bands need frequency data');
      let waveform,spectrum;
      return at=>{
        const size=analyser.fftSize;
        if(!int(size,32,32768)||(size&(size-1))||definitions.length&&analyser.frequencyBinCount!==size/2)
          fail('Invalid microphone analyser dimensions');
        if(waveform?.length!==size){
          waveform=new Float32Array(size);
          if(definitions.length)spectrum=new Float32Array(size/2);
        }
        analyser.getFloatTimeDomainData(waveform);
        const energy=I.accumulate(Array.from(waveform),1,size,0,{sum:0,power:0,peak:0});
        const stats=I.stats(energy,size);
        const rows=[held(prefix+':rms',numberValue(stats.rms)),held(prefix+':peak',numberValue(stats.peak))];
        if(spectrum){
          analyser.getFloatFrequencyData(spectrum);
          const bins=Array.from(spectrum);
          for(const [name,low,high] of definitions)
            rows.push(held(prefix+':band:'+name,numberValue(I.microphone(bins,rate,size,low,high))));
        }
        return write(rows,at);
      };
    }
    function attachMIDI(input,{prefix='midi',time=eventTime}={}){
      checkPrefix(prefix);
      if(typeof input?.addEventListener!=='function'||typeof input.removeEventListener!=='function'||typeof time!=='function')
        invalid('MIDI capture needs a MIDI input and timestamp mapping');
      const handle=event=>midi(event.data,{prefix,at:time(event)});
      input.addEventListener('midimessage',handle);
      return ()=>input.removeEventListener('midimessage',handle);
    }
    function attachPointer(element,{prefix='pointer',time=eventTime,project=pointerPoint}={}){
      checkPrefix(prefix);
      if(typeof element?.addEventListener!=='function'||typeof element.removeEventListener!=='function'||
          typeof time!=='function'||typeof project!=='function')
        invalid('Pointer capture needs an element, projection, and timestamp mapping');
      let pointer=null,last;
      function send(event,phase){
        const point=phase==='cancel'?last:project(event,element);
        gesture({...point,phase},{prefix,at:time(event)});
        last=point;
      }
      function release(key){
        if(element.hasPointerCapture?.(key))element.releasePointerCapture?.(key);
      }
      function end(event,phase){
        if(pointer===null||event.pointerId!==pointer)return;
        send(event,phase);
        pointer=null;
      }
      const handlers={
        pointerdown(event){
          if(pointer!==null||event.button!==0||!Number.isSafeInteger(event.pointerId))return;
          const key=event.pointerId;
          element.setPointerCapture?.(key);
          try{send(event,'start');pointer=key;}
          catch(error){release(key);throw error;}
        },
        pointermove(event){if(pointer!==null&&event.pointerId===pointer)send(event,'move');},
        pointerup:event=>end(event,'end'),
        pointercancel:event=>end(event,'cancel'),
        lostpointercapture:event=>end(event,'cancel')
      };
      for(const [name,fn] of Object.entries(handlers))element.addEventListener(name,fn);
      return ()=>{
        for(const [name,fn] of Object.entries(handlers))element.removeEventListener(name,fn);
        if(pointer===null)return;
        const key=pointer;
        pointer=null;
        try{gesture({...last,phase:'cancel'},{prefix});}
        finally{release(key);}
      };
    }
    return Object.freeze({write,midi,gesture,microphone,attachMIDI,attachPointer,snapshot:storage.snapshot});
  }
  register('modulationCapture',modulationCapture,false);
}
