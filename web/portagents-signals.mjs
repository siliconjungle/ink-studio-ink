import {numberValue} from './numeric-values.mjs';

// PCM is transferred in bounded blocks. Only the absolute take clock
// needs the host's arbitrary precision timestamps.
export function signals(I,K,load){
  const W=K.world,P=K.procedural,block=2048;
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const own=(x,key)=>x!=null&&Object.hasOwn(x,key);
  const fields=(x,keys)=>record(x)&&Object.keys(x).every(key=>keys.includes(key));
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const id=value=>typeof value==='string'&&I.id(value);
  const slice=(data,start,end)=>Array.from(data.slice(start,end));
  const decode=values=>values.map(numberValue);
  const numeric=value=>typeof value==='number'?value:NaN;
  function scaled(values,factor){
    if(factor===1)return values;
    const samples=new Float64Array(values.length);
    for(let at=0;at<values.length;at+=block)
      samples.set(decode(I.calibrated(slice(values,at,at+block).map(numeric),factor)),at);
    return samples;
  }
  const format='ink-studio/physical-signal', maxFrames=2000000;
  const units=Object.freeze({pressure:'Pa','radiated-pressure':'Pa',displacement:'m',
    velocity:'m/s',acceleration:'m/s^2','volume-flow':'m^3/s'});
  const integer=(value,min,max)=>Number.isFinite(value)&&I.integer(value,min,max);
  const list=value=>Array.isArray(value)||value instanceof Float32Array||value instanceof Float64Array;

  function inspect(track){
    check(fields(track,['format','version','kind','quantity','sampleRate','startSample','samples','previous','beforePrevious'])&&
      track.format===format&&track.version===1&&own(units,track.kind)&&
      list(track.samples)&&I.cadence(numeric(track.sampleRate),numeric(track.startSample),track.samples.length)&&
      (track.previous===undefined||Number.isFinite(track.previous))&&
      (track.beforePrevious===undefined||(track.previous!==undefined&&Number.isFinite(track.beforePrevious))),
    'Expected a bounded version 1 physical signal');
    const quantity=K.quantities.normalize(track.quantity,'Physical signal quantity');
    check(quantity&&(quantity.sampleRate===undefined||K.quantities.equalRate(quantity.sampleRate,track.sampleRate)),
      'Physical quantity cadence does not match the signal');
    const convert=K.quantities.converter(quantity,{...quantity,unit:units[track.kind]});
    return {track,convert};
  }

  function validate(track){
    const {convert}=inspect(track);
    for(const value of track.samples)convert(value);
    if(track.previous!==undefined)convert(track.previous);
    if(track.beforePrevious!==undefined)convert(track.beforePrevious);
    return track;
  }

  function fromTrace(trace,selection){
    check(fields(selection,['name','body','channel','metersPerUnit','previous','beforePrevious'])&&id(selection.name)&&
      (selection.previous===undefined||Number.isFinite(selection.previous))&&
      (selection.beforePrevious===undefined||(selection.previous!==undefined&&Number.isFinite(selection.beforePrevious))),
    'Select a named physical trace channel');
    const {name,channel,metersPerUnit,previous,beforePrevious}=selection;
    const {start,end}=trace??{};
    let kind, quantity, sampleRate, values, scale=1;
    check(trace?.version===1,'Expected a version 1 physical trace');
    check(selection.body===undefined||trace.format===W.resonantModes.coupledTraceFormat,
      'Only a coupled modal pickup needs a body');
    switch(trace.format){
      case W.waveNetworks.traceFormat:
        check((channel===undefined||channel==='pressure'||channel==='flow')&&metersPerUnit===undefined,
          'Wave channels are pressure or flow');
        kind=channel==='flow'?'volume-flow':'pressure';
        sampleRate=trace.info?.sampleRate;
        values=own(trace[channel??'pressure'],name)?trace[channel??'pressure'][name]:undefined;
        break;
      case W.resonantModes.traceFormat:
        check(channel===undefined&&Number.isFinite(metersPerUnit)&&metersPerUnit>0,
          'A modal pickup needs metersPerUnit, the displacement calibration');
        kind='displacement';
        sampleRate=trace.info?.sampleRate;
        values=own(trace.pickups,name)?trace.pickups[name]:undefined;
        scale=metersPerUnit;
        break;
      case W.resonantModes.coupledTraceFormat: {
        check(id(selection.body)&&(channel===undefined||['displacement','velocity'].includes(channel))&&
          Number.isFinite(metersPerUnit)&&metersPerUnit>0,'Choose a coupled body, pickup and metres-per-unit calibration');
        kind=channel??'displacement';
        sampleRate=trace.info?.sampleRate;
        const rows=kind==='velocity'?trace.velocities:trace.pickups;
        const body=own(rows,selection.body)?rows[selection.body]:null;
        values=own(body,name)?body[name]:undefined;
        scale=metersPerUnit;
        break;
      }
      case W.virtualSensors.reportFormat: {
        check(trace.kind==='wave'&&channel===undefined&&metersPerUnit===undefined,
          'Use a sample-rate wave sensor report for physical audio');
        const sensor=own(trace.rig?.sensors,name)?trace.rig.sensors[name]:undefined;
        check(['microphone','pressure-tap','flow-meter'].includes(sensor?.kind),'Select a pressure or flow sensor');
        kind=sensor.kind==='flow-meter'?'volume-flow':'pressure';
        quantity=sensor.quantity;
        check(quantity!==undefined,'Wave sensor report needs quantity metadata');
        sampleRate=trace.sampleRate;
        values=own(trace.readings,name)?trace.readings[name]:undefined;
        break;
      }
      default: throw Error('Use a wave, modal pickup, or wave sensor trace');
    }
    check(list(values)&&integer(values.length,1,maxFrames)&&end===start+values.length,
      'Missing or misaligned physical trace channel '+name);
    return validate({format,version:1,kind,quantity:quantity??{unit:units[kind]},sampleRate,startSample:start,
      samples:scaled(values,scale),
      ...(previous!==undefined&&{previous:I.scale(previous,scale)}),
      ...(beforePrevious!==undefined&&{beforePrevious:I.scale(beforePrevious,scale)})});
  }

  const physicalSignals={inspect,validate,fromTrace};
  const S={...physicalSignals,maxFrames,units};

  function picture(){
    const T=P.takeTime,measurements=W.soundMeasurements;
    const {read}=W.data;
    function selector(path){
      if(typeof path==='string'){
        const parsed=I.pointer(Array.from({length:path.length},(_,i)=>path.charCodeAt(i)));
        check(parsed.valid,'Expected a JSON Pointer or path array');
        path=parsed.parts.map(units=>{
          let text='';
          for(let i=0;i<units.length;i+=8192)text+=String.fromCharCode(...units.slice(i,i+8192));
          return text;
        });
      }
      check(Array.isArray(path)&&path.length>0&&path.length<=64&&path.every(key=>typeof key==='string'?
        I.safe(key):Number.isSafeInteger(key)&&key>=0),'Invalid edit path');
      return path;
    }
    const stats=['mean','peak','rms','first','last','min','max'];
    const range=value=>Array.isArray(value)&&value.length===2&&value.every(Number.isFinite)&&
      Number.isFinite(value[1]-value[0]);
    const index=(time,rate)=>T.index(T.roundDown(T.mul(time,[BigInt(rate),1n])));

    function spans(frame,rate,window){
      const {start,end}=T.requireFrame(frame);
      const a=window==='previous'?T.sub(start,T.sub(end,start)):start;
      return [index(a,rate),index(window==='previous'?start:end,rate)];
    }

    function pcm(raw){
      const {audio, startSample=0}=raw??{};
      const samples=audio?.samples;
      const error='Picture audio needs bounded normalized PCM and an integer sample origin';
      check((Array.isArray(samples)||ArrayBuffer.isView(samples)&&typeof samples.length==='number')&&
        I.pcm(numeric(audio.sampleRate),numeric(startSample),samples.length,numeric(audio.channels)),error);
      for(let at=0;at<samples.length;at+=block)check(I.normalized(slice(samples,at,at+block).map(numeric)),error);
      return {audio,startSample};
    }

    function sampleAudio({audio,startSample},channel){
      check(channel==='all'||channel==='mix'||integer(channel,0,audio.channels-1),'Invalid picture audio channel');
      const {samples,channels,sampleRate}=audio;
      const selection=channel==='all'?channels+1:channel==='mix'?channels:channel;
      return {sampleRate,startSample,frames:samples.length/channels,components:channel==='all'?channels:1,unit:'PCM',
        read:(a,b)=>decode(I.channel(slice(samples,a*channels,b*channels),channels,selection))};
    }

    function samplePhysical(raw){
      const {track,convert}=S.inspect(raw);
      return {sampleRate:track.sampleRate,startSample:track.startSample,frames:track.samples.length,components:1,
        unit:units[track.kind],read:(a,b)=>slice(track.samples,a,b).map(value=>convert(value))};
    }

    function reduce(track,start,end,stat,zeroPad){
      const {startSample,frames,components,read}=track;
      const window=I.window(start,end,startSample,frames,components,stat,zeroPad);
      const {used,first,last}=window;
      check(window.valid,'Picture signal window exceeds its sample budget');
      if(!window.count)return {raw:null,used};
      if(window.single)return {raw:window.outside?0:read(first,last)[0],used};
      let state=I.initial();
      for(let i=first;i<last;i+=block)state=I.accumulate(state,read(i,Math.min(i+block,last)),stat==='rms');
      return {raw:I.statistic(state,window,stat,components),used};
    }

    function sampleTrace(trace,channel){
      const names=Object.keys(trace.channels), name=channel??(names.length===1?names[0]:undefined);
      check(own(trace.channels,name),'Select a known picture trace channel');
      const {samples,unit}=trace.channels[name],{sampleRate,startSample,frames}=trace;
      return {sampleRate,startSample,frames,components:1,unit,read:(a,b)=>slice(samples,a,b)};
    }

    function prepare(bindings,{audio={},signals={},traces={}}={}){
      check(record(bindings)&&Object.keys(bindings).length<=64&&Object.keys(bindings).every(id)&&record(audio)&&record(signals)&&record(traces),
        'Picture signals need named bindings and source tables');
      const validatedAudio=new Map(), physical=new Map(), validatedTraces=new Map();
      const rules=Object.entries(bindings).map(([name,binding])=>{
        check(fields(binding,['source','input','output','shape','exponent','fallback'])&&record(binding.source)&&
          range(binding.input)&&binding.input[0]<binding.input[1]&&range(binding.output),
        'Picture control '+name+' needs a source and finite mapping endpoints');
        const {source,input,output,shape='linear',exponent=2,fallback=output[0]}=binding;
        check(['linear','smoothstep','power'].includes(shape)&&Number.isFinite(exponent)&&exponent>=.05&&
          exponent<=20&&(binding.exponent===undefined||shape==='power')&&Number.isFinite(fallback),'Invalid picture control '+name);
        let measure;
        if(['audio','physical','trace'].includes(source.kind)){
          const audible=source.kind==='audio', sampled=source.kind==='trace';
          check(fields(source,['kind','name','stat','window',...(audible||sampled?['channel']:[])])&&id(source.name),
            'Choose a named audio bus, physical track or native trace for '+name);
          const {stat='rms',window='frame',channel=audible?(['first','last'].includes(stat)?'mix':'all'):undefined}=source;
          check(stats.includes(stat)&&['frame','previous'].includes(window)&&
            (!audible||!['first','last'].includes(stat)||channel!=='all'),
          'Invalid picture signal statistic, window or channel on '+name);
          let track;
          if(audible){
            check(own(audio,source.name),'Unknown picture audio bus '+source.name);
            if(!validatedAudio.has(source.name))validatedAudio.set(source.name,pcm(audio[source.name]));
            track=sampleAudio(validatedAudio.get(source.name),channel);
          }else if(sampled){
            check(own(traces,source.name),'Unknown picture trace '+source.name);
            if(!validatedTraces.has(source.name))
              validatedTraces.set(source.name,W.outputGeometry.validate('trace',traces[source.name]));
            track=sampleTrace(validatedTraces.get(source.name),channel);
          }else{
            check(own(signals,source.name),'Unknown picture physical track '+source.name);
            if(!physical.has(source.name))physical.set(source.name,samplePhysical(signals[source.name]));
            track=physical.get(source.name);
          }
          measure=frame=>{
            const [firstSample,endSample]=spans(frame,track.sampleRate,window);
            const {raw,used}=reduce(track,firstSample,endSample,stat,audible);
            return {raw,unit:track.unit,sampleRate:track.sampleRate,firstSample,endSample,used,stat,window,
              ...(channel!==undefined&&{channel})};
          };
        }else{
          check(fields(source,['kind','signal','field','at','args','path','project'])&&source.kind==='world'&&
            (typeof source.signal==='string')!==(typeof source.field==='string')&&
            (source.signal===undefined||source.at===undefined&&source.args===undefined),'Choose a world port or field for '+name);
          const path=source.path===undefined?null:selector(source.path), pick=measurements.projection(source.project);
          if(source.signal!==undefined)W.data.endpoint(source.signal);
          measure=(frame,sample)=>{
            check(sample?.world&&sample?.query,'Picture world controls need a committed take world');
            let value;
            if(source.signal!==undefined){
              check(own(sample.world.signals,source.signal),'Unknown picture world signal '+source.signal);
              value=sample.world.signals[source.signal];
            }else{
              check(sample.query.field(source.field),'Unknown picture world field '+source.field);
              const probe=sample.query.probe(source.field,source.at,source.args);
              if(probe.status==='ok')value=probe.value;
            }
            const raw=pick(path?read(value,path):value);
            return {raw:Number.isFinite(raw)?raw:null,tick:sample.world.tick};
          };
        }
        return {name,source,input,output,shape,exponent,fallback,measure};
      });
      function sample(frame,world){
        T.requireFrame(frame);
        const entries=rules.map(({name,source,input,output,shape,exponent,fallback,measure})=>{
          const evidence=measure(frame,world);
          check(evidence.raw===null||Number.isFinite(evidence.raw),'Picture measurement exceeds the numeric range on '+name);
          const value=evidence.raw===null?fallback:I.mapRange(evidence.raw,input[0],input[1],output[0],output[1],shape,exponent);
          return [name,{...evidence,value,source}];
        });
        return {values:Object.fromEntries(entries.map(([name,{value}])=>[name,value])),report:Object.fromEntries(entries)};
      }
      return Object.freeze({sample});
    }

    function bind(template,controls,targets){
      check(record(template)&&record(controls)&&Array.isArray(targets)&&targets.length<=128,'Picture bindings need a record and target paths');
      const value=P.data.clone(template), used=new Set();
      for(const row of targets){
        check(fields(row,['control','path'])&&id(row.control)&&own(controls,row.control)&&Number.isFinite(controls[row.control]),
          'Picture target needs a named finite control');
        const path=selector(row.path), key=JSON.stringify(path.map(String));
        check(!used.has(key),'Duplicate picture target '+row.path);
        used.add(key);
        let parent=value;
        for(let i=0;i<path.length-1;i++){
          const name=path[i];
          check(own(parent,name)&&(!Array.isArray(parent)||I.arrayKey(String(name))),
            'Unknown picture target '+row.path);
          parent=parent[name];
        }
        const leaf=path.at(-1);
        check(own(parent,leaf)&&(!Array.isArray(parent)||I.arrayKey(String(leaf)))&&
          (parent[leaf]===null||Number.isFinite(parent[leaf])),'Picture target needs an existing numeric field '+row.path);
        parent[leaf]=controls[row.control];
      }
      return value;
    }

    return {pcm,prepare,bind};
  }

  function audio(){
    const format='ink-studio/physical-audio-plan', reportFormat='ink-studio/physical-audio-report';
    const finite=(value,min,max)=>Number.isFinite(value)&&value>=min&&value<=max;
    const conversions=Object.freeze({
      direct:{pressure:'Pa','radiated-pressure':'Pa',displacement:'m',velocity:'m/s',
        acceleration:'m/s^2','volume-flow':'m^3/s'},
      velocity:{displacement:'m/s',velocity:'m/s'},
      acceleration:{displacement:'m/s^2',velocity:'m/s^2',acceleration:'m/s^2'},
      'flow-derivative':{'volume-flow':'m^3/s^2'}
    });

    function rows(value,label,min,max){
      check(record(value)&&integer(Object.keys(value).length,min,max)&&Object.keys(value).every(id),
        'Invalid physical audio '+label);
      return Object.entries(value);
    }

    function plan(raw){
      check(fields(raw,['format','version','id','sampleRate','startSample','frames','channels','sources','paths','mix','monitorGain'])&&
        raw.format===format&&raw.version===1&&id(raw.id),'Expected a version 1 physical audio plan');
      const {sampleRate,startSample=0,frames,channels=2,monitorGain=1}=raw;
      const endSample=startSample+frames;
      check(integer(sampleRate,1000,192000)&&integer(startSample,0,Number.MAX_SAFE_INTEGER)&&
        integer(endSample,1,Number.MAX_SAFE_INTEGER)&&integer(frames,1,S.maxFrames)&&
        (channels===1||channels===2)&&finite(monitorGain,0,1e9),'Invalid physical audio clock or monitoring gain');
      const sources=rows(raw.sources,'sources',1,32).map(([name,source])=>{
        check(fields(source,['signal','pickup','pcmPerUnit','offsetSamples','pan']),'Invalid physical audio source '+name);
        const {signal,pickup='direct',pcmPerUnit,offsetSamples=0,pan=0}=source;
        check(id(signal)&&own(conversions,pickup)&&finite(pcmPerUnit,-1e9,1e9)&&
          integer(offsetSamples,-Number.MAX_SAFE_INTEGER,Number.MAX_SAFE_INTEGER)&&finite(pan,-1,1),
        'Source '+name+' needs a signal, pickup and explicit PCM calibration');
        return {name,signal,pickup,pcmPerUnit,offsetSamples,pan};
      });
      const byName=Object.fromEntries(sources.map(source=>[source.name,source]));
      const paths=rows(raw.paths??{},'paths',0,64).map(([name,path])=>{
        check(fields(path,['source','gain','delaySamples','delaySeconds','pan','acoustic'])&&own(byName,path.source),
          'Invalid propagation path '+name);
        const {source,gain=1,delaySamples,delaySeconds,pan=byName[source].pan,acoustic}=path;
        check(finite(gain,-16,16)&&finite(pan,-1,1)&&(delaySamples===undefined||delaySeconds===undefined)&&
          (delaySamples===undefined||finite(delaySamples,0,60*sampleRate))&&
          (delaySeconds===undefined||finite(delaySeconds,0,60)), 'Invalid propagation gain, pan or delay '+name);
        if(acoustic!==undefined)check(record(acoustic)&&typeof acoustic.audible==='boolean'&&
          (!acoustic.audible||(finite(acoustic.gain,0,16)&&finite(acoustic.delaySeconds,0,60))),
        'Use an audible or blocked world acoustics result for '+name);
        const reflection=acoustic===undefined?1:acoustic.audible?acoustic.gain:0;
        return {name,source,pan,...I.path(gain,reflection,delaySamples??-1,delaySeconds??0,
          acoustic?.audible?acoustic.delaySeconds:0,sampleRate)};
      });
      const mix=raw.mix??{};
      check(fields(mix,['dry','wet']),'Invalid physical audio mix');
      const {dry=paths.length?0:1,wet=1}=mix;
      check(finite(dry,-16,16)&&finite(wet,-16,16),'Physical audio mix weights must be finite and within [-16, 16]');
      check(frames*channels*(4+sources.length+paths.length)<=16000000,'Physical audio exceeds its stem memory budget');
      return {id:raw.id,sampleRate,startSample,endSample,frames,channels,monitorGain,sources,paths,dry,wet};
    }

    function prepare(settings,signals){
      const {sampleRate,frames,paths,sources}=settings;
      check(record(signals),'Provide physical signals by name');
      const inputs=sources.map(spec=>{
        check(own(signals,spec.signal),'Missing physical signal '+spec.signal);
        const {track,convert}=S.inspect(signals[spec.signal]);
        const unit=conversions[spec.pickup][track.kind];
        check(unit,'Pickup '+spec.pickup+' cannot read '+track.kind+' on '+spec.name);
        const pickup=I.pickup(track.kind,spec.pickup,track.sampleRate,sampleRate);
        check(pickup.step<=16,'Physical audio downsampling ratio exceeds 16:1 on '+spec.name);
        return {spec,track,convert,unit,...pickup};
      });
      const costs=Object.fromEntries(inputs.map(({spec,cost})=>[spec.name,cost]));
      const work=inputs.reduce((sum,{track,cost})=>sum+track.samples.length+frames*cost,0)+
        paths.reduce((sum,path)=>sum+frames*costs[path.source]*(Number.isInteger(path.delaySamples)?1:2),0);
      check(work<=240000000,'Physical audio exceeds its resampling work budget');
      return inputs.map(input=>{
        const {spec,track,convert,step,order}=input, scale=spec.pcmPerUnit;
        let value=convert(track.previous??track.samples[0]);
        let velocity=track.beforePrevious===undefined?0:I.velocity(value,convert(track.beforePrevious),track.sampleRate);
        const pcm=new Float64Array(track.samples.length);
        for(let i=0;i<pcm.length;i+=block){
          const data=slice(track.samples,i,i+block).map(x=>convert(x));
          const result=I.convert(data,value,velocity,track.sampleRate,order,scale);
          check(result.valid,'Physical audio calibration overflow on '+spec.name);
          pcm.set(result.pcm,i);
          value=result.value;velocity=numberValue(result.velocity);
        }
        const {read}=load('KIT.procedural.mediaGraph.pcmReader')({samples:pcm,channels:1},0,pcm.length,step);
        return {...input,read};
      });
    }

    // BigInt positions the read on the take. The hot loop advances a small integer phase.
    function reader(input,settings,delay){
      const {track,spec,read}=input, {sampleRate,startSample}=settings;
      const divisor=BigInt(sampleRate), step=track.sampleRate;
      const numerator=(BigInt(startSample)-BigInt(spec.offsetSamples)-BigInt(delay))*BigInt(step)-
        BigInt(track.startSample)*divisor;
      const remainder=((numerator%divisor)+divisor)%divisor;
      let index=Number((numerator-remainder)/divisor), phase=Number(remainder);
      const output=new Float64Array(2);
      return count=>{
        const batch=I.positions(index,phase,sampleRate,step,track.samples.length,count);
        index=batch.index;phase=batch.phase;
        return batch.positions.map(position=>{
          if(position<0)return 0;
          read(position,output);
          return output[0];
        });
      };
    }

    function stem(input,settings,bus,{delaySamples=0,gain=1,pan=input.spec.pan}={}){
      const {frames,channels}=settings, buffer=new Float64Array(frames*channels);
      if(gain===0)return buffer;
      const p=I.pan(delaySamples,gain,pan,channels);
      const read=reader(input,settings,p.whole),prior=p.fraction&&reader(input,settings,p.prior);
      for(let i=0;i<frames;i+=block){
        const count=Math.min(block,frames-i),start=i*channels;
        const result=I.stem(read(count),prior?prior(count):[],slice(bus,start,start+count*channels),p);
        buffer.set(decode(result.samples),start);
        bus.set(decode(result.bus),start);
      }
      return buffer;
    }

    function render(raw,signals){
      const settings=plan(raw), inputs=prepare(settings,signals);
      const {id,sampleRate,channels,startSample,endSample,frames,monitorGain,dry,wet}=settings;
      const source=new Float64Array(frames*channels), propagation=new Float64Array(source.length);
      const byName=Object.fromEntries(inputs.map(input=>[input.spec.name,input]));
      const sources=Object.fromEntries(inputs.map(input=>[input.spec.name,stem(input,settings,source)]));
      const paths=Object.fromEntries(settings.paths.map(path=>[path.name,stem(byName[path.source],settings,propagation,path)]));
      const mix=new Float64Array(source.length);
      for(let i=0;i<source.length;i+=block)
        mix.set(decode(I.mix(slice(source,i,i+block),slice(propagation,i,i+block),dry,wet)),i);
      function audio(samples,name){
        let peak=0;
        for(let i=0;i<samples.length;i+=block){
          const result=I.monitor(slice(samples,i,i+block),peak,monitorGain);
          if(!result.valid)throw Error('Physical audio stem '+name+' exceeds normalized PCM. Reduce the common monitorGain.');
          samples.set(result.samples,i);
          peak=result.peak;
        }
        return {value:{samples,channels,sampleRate},peak};
      }
      const buses={source:audio(source,'source'),propagation:audio(propagation,'propagation'),mix:audio(mix,'mix')};
      const sourceAudio=Object.fromEntries(inputs.map(({spec,track,unit})=>[spec.name,{
        ...audio(sources[spec.name],'source/'+spec.name),signal:spec.signal,pickup:spec.pickup,inputKind:track.kind,
        pickupUnit:unit,pcmPerUnit:spec.pcmPerUnit,offsetSamples:spec.offsetSamples,pan:spec.pan,
        inputRate:track.sampleRate,inputStartSample:track.startSample,inputEndSample:track.startSample+track.samples.length
      }]));
      const pathAudio=Object.fromEntries(settings.paths.map(({name,...path})=>[name,{
        ...audio(paths[name],'path/'+name),...path
      }]));
      const withoutAudio=record=>Object.fromEntries(Object.entries(record).map(([name,{value,...data}])=>[name,data]));
      const buffers=record=>Object.fromEntries(Object.entries(record).map(([name,{value}])=>[name,value]));
      const report={format:reportFormat,version:1,id,sampleRate,channels,startSample,endSample,frames,monitorGain,
        mix:{dry,wet},peaks:Object.fromEntries(Object.entries(buses).map(([name,{peak}])=>[name,peak])),
        sources:withoutAudio(sourceAudio),paths:withoutAudio(pathAudio)};
      return {...buffers(buses),value:buses.mix.value,sources:buffers(sourceAudio),paths:buffers(pathAudio),report};
    }

    return {render};
  }
  return {physicalSignals,pictureSignals:picture(),physicalAudio:audio()};
}
