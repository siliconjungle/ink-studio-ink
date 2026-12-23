import {midiDecoder} from './portagents-midi.mjs';
// Adapted from puia, puib and puic. Keep exact BigInt time pairs and
// immutable Studio media objects on the host side of the scalar ABI.
export function input(I,K,load){
  const W=K.world,P=K.procedural,T=P.takeTime,A=P.mediaGraph;
  const {copy}=W.data,{freeze,hash}=P.data;
  const id=name=>typeof name==='string'&&I.id(name);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
  const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
  const fields=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));
  const integer=(n,lo,hi)=>typeof n==='number'&&I.integer(n,lo,hi);
  const finite=Number.isFinite;
  const format='ink-studio/input-score',planFormat='ink-studio/input-compile-plan';
  const maxEvents=48000,maxChannels=1024,maxControls=100000,zero=[0n,1n];
  const channelId=name=>typeof name==='string'&&I.channelId(name);
  const revision=n=>typeof n==='number'&&I.revision(n);

  function point(raw,exact,label){
    const time=T.read(exact??raw), seconds=T.seconds(time);
    check(I.timeValid(seconds,exact===undefined||raw===undefined||raw===seconds),'Invalid '+label+' time');
    return time;
  }
  function stamp(time,key='time',keycode='timecode'){
    const seconds=T.seconds(time);
    check(I.timeValid(seconds,true),'Input event lies outside the portable time range');
    if(T.compare(T.read(seconds),time)===0)return {[key]:seconds};
    const [numerator,denominator]=time.map(T.index);
    return {[key]:seconds,[keycode]:{numerator,denominator}};
  }
  function controls(value={}){
    check(record(value)&&Object.keys(value).length<=64&&Object.entries(value).every(([name,num])=>channelId(name)&&finite(num)),
      'Input controls need finite numbers on named lanes');
    return {...value};
  }
  function lane(raw){
    check(fields(raw,['initial','interpolation'])&&(raw.initial===undefined||finite(raw.initial))&&
      typeof (raw.interpolation??'step')==='string'&&I.interpolation(raw.interpolation??'step'),'Invalid input curve settings');
    return I.lane(raw.initial??0,raw.interpolation??'step');
  }

  function event(row){
    check(fields(row,['id','kind','channel','source','time','timecode','end','endTimecode','value','controls','origin'])&&
      id(row.id)&&id(row.kind)&&channelId(row.channel)&&id(row.source)&&own(row,'value'),'Invalid editable input event');
    const start=point(row.time,row.timecode,'input'), end=row.end===undefined&&row.endTimecode===undefined?null:
      point(row.end,row.endTimecode,'input end');
    check(end===null||T.compare(end,start)>0,'Input event '+row.id+' must end after it starts');
    const values=row.controls===undefined?undefined:controls(row.controls);
    return {start,end,row:{id:row.id,kind:row.kind,channel:row.channel,source:row.source,...stamp(start),
      ...(end&&stamp(end,'end','endTimecode')),value:copy(row.value),...(values&&{controls:values}),...(row.origin!==undefined&&{origin:copy(row.origin)})}};
  }
  function events(rows){
    check(Array.isArray(rows)&&rows.length<=maxEvents,'Input score exceeds its event budget');
    const list=Array.from(rows,event).sort((a,b)=>T.compare(a.start,b.start));
    check(new Set(list.map(({row})=>row.id)).size===list.length,'Duplicate editable input event ID');
    check(new Set(list.map(({row})=>row.channel)).size<=maxChannels,'Input score exceeds its channel budget');
    return list;
  }

  function eventControls(row,end){
    const source=I.source(row.kind,row.controls!==undefined,!!end,finite(row.value?.velocity));
    if(source==='controls')return row.controls;
    if(source==='numeric')return numeric(row.channel,row.value);
    if(source==='velocity')return {[row.channel]:row.value.velocity};
    return {};
  }

  function buildCurves(list,definitions){
    check(record(definitions)&&Object.keys(definitions).length<=maxChannels&&Object.keys(definitions).every(channelId),
      'Invalid input curve table');
    const compiled=new Map(Object.entries(definitions).map(([name,raw])=>[name,{profile:lane(raw),controls:[]}]));
    let work=0;
    for(const {row,start,end} of list)for(const [name,value] of Object.entries(eventControls(row,end))){
      if(!compiled.has(name)){
        check(compiled.size<maxChannels,'Input score exceeds its curve lane budget');
        compiled.set(name,{profile:lane({}),controls:[]});
      }
      work=I.step(work,!!end);
      check(work<=maxControls,'Input score exceeds its curve edge budget');
      compiled.get(name).controls.push({start,end,id:row.id,value});
    }
    return Object.fromEntries([...compiled].map(([name,{profile,controls}])=>{
      // Preserve exact BigInt addresses, including fractions that round to
      // the same binary64 second. Ink orders and combines edges by rank.
      const times=[],rank=new Map();
      const ordered=controls.flatMap(({start,end})=>end?[start,end]:[start]).sort(T.compare);
      for(const time of ordered){
        if(!times.length||T.compare(times.at(-1),time)!==0)times.push(time);
        rank.set(time,times.length-1);
      }
      const result=I.curve(controls.map(({start,end,value})=>({
        start:rank.get(start),end:rank.get(end)??0,span:!!end,value
      })),profile.initial);
      check(result.valid,'Input curve exceeds its overlapping span budget on '+name);
      const keys=result.keys.map(({time,value,event,causes})=>({
        ...stamp(times[time]),value,...(event<controls.length&&{event:controls[event].id}),
        causes:causes.map(index=>controls[index].id)
      }));
      return [name,{...profile,keys}];
    }));
  }

  function assemble({id,revision,initial,lanes,duration,sources,warnings},raw){
    const list=events(raw);
    const baseline=P.mediaGraph.recording({initial,events:[]}).initial;
    check(new Set([...Object.keys(baseline),...list.map(({row})=>row.channel)]).size<=maxChannels,
      'Input score exceeds its combined channel budget');
    const seed=point(duration,undefined,'input duration');
    let stop=seed;
    for(const entry of list)if(T.compare(entry.end??entry.start,stop)>0)stop=entry.end??entry.start;
    return freeze({format,version:1,id,revision,duration:T.seconds(stop),initial:baseline,
      lanes:copy(lanes),sources:copy(sources),warnings:copy(warnings),events:list.map(({row})=>row),curves:buildCurves(list,lanes)});
  }

  function compile(plan){
    check(fields(plan,['format','version','id','revision','sources','lanes','duration'])&&plan.format===planFormat&&
      plan.version===1&&id(plan.id)&&revision(plan.revision??1)&&record(plan.sources)&&
      Object.keys(plan.sources).length>=1&&Object.keys(plan.sources).length<=64,'Expected a version 1 input compile plan');
    const {lanes={},duration=0}=plan;
    check(record(lanes)&&Object.keys(lanes).length<=maxChannels&&Object.keys(lanes).every(channelId),'Invalid input curve settings');
    const definitions=Object.fromEntries(Object.entries(lanes).map(([name,raw])=>[name,lane(raw)]));
    const rows=[],initial={},warnings=[],sources={};
    let stop=point(duration,undefined,'input duration');
    for(const [name,source] of Object.entries(plan.sources)){
      const kind=source?.kind, keying=new Set();
      check(channelId(name)&&name.length<=48&&id(name)&&record(source)&&['text','ipa','midi','controller','cues'].includes(kind),
        'Invalid input source '+name);
      const shift=point(undefined,source.offset??0,'source offset');
      const offset=time=>shift[0]===0n?time:T.add(shift,time);
      function eventId(key){
        const joined=name+'.'+key;
        return id(joined)?joined:name+'.'+hash(key).toString(16);
      }
      const emit={
        name,id:eventId,channelId,atZero:shift[0]===0n,
        add({key,kind,channel,start,end,value,controls,origin}){
          const id=eventId(key);
          check(!keying.has(id)&&rows.length<maxEvents,'Duplicate input event or event budget exceeded on '+name);
          keying.add(id);
          rows.push({id,source:name,kind,channel,...stamp(offset(start)),...(end&&stamp(offset(end),'end','endTimecode')),
            value,...(controls&&{controls}),...(origin!==undefined&&{origin})});
        },
        initial(channel,value,values){
          check(channelId(channel)&&!own(initial,channel)&&Object.keys(initial).length<maxChannels,'Invalid initial input channel '+channel);
          initial[channel]=value;
          for(const [key,num] of Object.entries(controls(values))){
            if(!own(lanes,key))definitions[key]={initial:num,interpolation:'step'};
            else if(lanes[key].initial===undefined)definitions[key].initial=num;
          }
        },
        warn(warning){if(warnings.length<512)warnings.push({source:name,...warning});}
      };
      const adapter=kind==='text'||kind==='ipa'?
        load('KIT.world.inputPhonemes.compile'):adapters[kind];
      const extent=offset(adapter(source,emit));
      if(T.compare(extent,stop)>0)stop=extent;
      sources[name]={kind,...stamp(shift,'offset','offsetTimecode'),importedEvents:keying.size};
    }
    return assemble({id:plan.id,revision:plan.revision??1,duration:T.seconds(stop),initial,lanes:definitions,sources,warnings},rows);
  }

  function header(asset){
    check(typeof asset?.format==='string'&&typeof asset.id==='string'&&typeof asset.version==='number'&&
      typeof asset.revision==='number'&&I.validHeader(asset.format,asset.version,asset.id,asset.revision)&&
      record(asset.initial)&&record(asset.lanes)&&record(asset.sources)&&record(asset.curves)&&
      Array.isArray(asset.warnings),'Expected a version 1 editable input score');
  }

  function edit(asset,patches=[]){
    header(asset);
    check(Array.isArray(patches)&&patches.length<=maxEvents&&revision(I.next(asset.revision)),'Expected a bounded input score edit list');
    const rows=new Map(events(asset.events).map(({row})=>[row.id,row]));
    for(const edit of patches){
      check(record(edit)&&id(edit.id),'Input score edits need a stable event ID');
      const {op,id:target}=edit, previous=rows.get(target);
      if(op==='add'&&!previous&&fields(edit,['op','id','event'])&&record(edit.event)){
        rows.set(target,event({...edit.event,id:target}).row);
      }else if(op==='delete'&&previous&&fields(edit,['op','id'])){
        rows.delete(target);
      }else if(op==='set'&&previous&&fields(edit,['op','id','patch'])&&
        fields(edit.patch,['time','timecode','end','endTimecode','channel','kind','value','controls'])){
        const merged={...previous};
        const {patch}=edit;
        if(own(patch,'time')||own(patch,'timecode')){delete merged.time;delete merged.timecode;}
        if(own(patch,'end')||own(patch,'endTimecode')){delete merged.end;delete merged.endTimecode;}
        Object.assign(merged,patch);
        if(merged.end===null){delete merged.end;delete merged.endTimecode;}
        rows.set(target,event(merged).row);
      }else if(op==='move'&&previous&&fields(edit,['op','id','time','timecode'])){
        const current=event(previous), at=point(edit.time,edit.timecode,'edited input'), delta=T.sub(at,current.start);
        const {time,timecode,end,endTimecode,...payload}=current.row;
        rows.set(target,event({...payload,...stamp(at),...(current.end&&stamp(T.add(current.end,delta),'end','endTimecode'))}).row);
      }else throw RangeError('Invalid input edit '+op+' on '+target);
      check(rows.size<=maxEvents,'Input edits exceed the event budget');
    }
    return assemble({...asset,revision:I.next(asset.revision)},[...rows.values()]);
  }

  const decode=midiDecoder(I);
  function midiClock(division,tempos){
    const denominator=1000000n*BigInt(division);
    const rows=[{tick:0,elapsed:0n,micros:500000}];
    for(const {tick,micros} of tempos.slice().sort((a,b)=>I.order(a.tick,b.tick)||I.order(a.order,b.order))){
      const prior=rows.at(-1), elapsed=prior.elapsed+BigInt(I.order(tick,prior.tick))*BigInt(prior.micros);
      const row={tick,micros,elapsed};
      if(tick===prior.tick)rows[rows.length-1]=row;
      else rows.push(row);
    }
    return tick=>{
      let lo=1,hi=rows.length;
      while(lo<hi){
        const at=I.mid(lo,hi);
        if(rows[at].tick<=tick)lo=at+1;
        else hi=at;
      }
      const row=rows[lo-1];
      return T.div([row.elapsed+BigInt(I.order(tick,row.tick))*BigInt(row.micros),1n],[denominator,1n]);
    };
  }

  function midi(source,emit){
    check(fields(source,['kind','offset','bytes','tracks','channels']),'Invalid MIDI input source');
    const bytes=source.bytes,trackList=source.tracks,channelList=source.channels;
    const select=(list,max,limit,min,label)=>{
      if(list===undefined)return null;
      check(Array.isArray(list)&&integer(list.length,1,limit)&&Array.from(list).every(n=>integer(n,min,max))&&
        new Set(list).size===list.length,'Invalid MIDI '+label+' filter');
      return new Set(list);
    };
    check(bytes instanceof Uint8Array||Array.isArray(bytes)&&bytes.length<=W.midiFiles.maxBytes&&
      Array.from(bytes).every(n=>integer(n,0,255)),'MIDI input needs Standard MIDI File bytes');
    const {ppq,notes,channelEvents,tempos,trackEnds,warnings}=decode(
      bytes instanceof Uint8Array?bytes:Uint8Array.from(bytes),{performance:true});
    const tracks=select(trackList,trackEnds.length-1,256,0,'track'), channels=select(channelList,16,16,1,'channel');
    const accepted=row=>(!tracks||tracks.has(row.track))&&(!channels||channels.has(row.channel));
    const time=midiClock(ppq,tempos);
    const rows=[
      ...notes.filter(accepted).map(row=>({kind:'note',row})),
      ...channelEvents.filter(accepted).map(row=>({kind:'controller',row})),
      ...tempos.map(row=>({kind:'tempo',row}))
    ].sort((a,b)=>I.order(a.row.order,b.row.order));
    let end=zero,unclosed=0;
    for(const {kind,row} of rows){
      const {track,tick,order,channel}=row, start=time(tick), key=String(order);
      const point={key,kind,start};
      const coordinate={track,tick,ppq,...(channel!==undefined&&{channel})};
      if(kind==='tempo'){
        emit.add({...point,channel:emit.name+':tempo',value:{...coordinate,microsPerBeat:row.micros}});
      }else{
        const prefix=emit.name+':t'+track+':ch'+channel+':';
        if(kind==='note'){
          const {pitch,velocity,releaseVelocity}=row, closed=row.endTick!==undefined, last=row.endTick??trackEnds[track];
          if(!closed)unclosed++;
          const span=last>tick?time(last):undefined, lane=prefix+'note'+pitch;
          emit.add({...point,channel:lane,value:{...coordinate,pitch,velocity,endTick:last,closed,
            ...(releaseVelocity!==undefined&&{releaseVelocity})},...(span&&{end:span})});
          if(span&&T.compare(span,end)>0)end=span;
        }else{
          const {type,first,second}=row;
          const label=I.midiLabel(type,String(first));
          const value=I.midiValue(type,first,second??first);
          const lane=prefix+label;
          emit.add({...point,kind:'set',channel:lane,value,origin:{...coordinate,message:label,first,...(second!==undefined&&{second})}});
        }
      }
      if(T.compare(start,end)>0)end=start;
    }
    for(const warning of warnings)if(accepted(warning))emit.warn(warning);
    if(unclosed)emit.warn({code:'unclosed-midi-note',count:unclosed});
    // Keep the trailing silence of selected tracks.
    for(const [track,tick] of trackEnds.entries())if(!tracks||tracks.has(track)){
      const stop=time(tick);
      if(T.compare(stop,end)>0)end=stop;
    }
    return end;
  }

  function numeric(channel,value){
    if(typeof value==='boolean')return {[channel]:I.numeric(value)};
    if(Number.isFinite(value))return {[channel]:value};
    if(Array.isArray(value)&&I.dimensions(value.length)&&value.every(Number.isFinite))
      return Object.fromEntries(value.map((component,i)=>[I.axis(String(channel),i),component]));
    return {};
  }

  function controller(source,emit){
    check(fields(source,['kind','offset','recording','channels']),'Invalid controller input source');
    const {channels}=source;
    check(channels===undefined||Array.isArray(channels)&&channels.length>0&&channels.length<=1024&&
      new Set(channels).size===channels.length&&Array.from(channels).every(emit.channelId),'Invalid controller channel filter');
    const selected=channels===undefined?null:new Set(channels);
    const recording=A.recording(source.recording);
    function use(channel){return !selected||selected.has(channel);}
    for(const [i,[name,value]] of Object.entries(recording.initial).entries()){
      if(!use(name))continue;
      const channel=I.prefix(emit.name,name), controls=numeric(channel,value);
      if(emit.atZero)emit.initial(channel,value,controls);
      else emit.add({key:'initial-'+i,kind:'set',channel,start:zero,value});
    }
    let last=zero;
    for(const [i,row] of recording.events.entries()){
      if(!use(row.channel))continue;
      const {kind,value}=row, channel=I.prefix(emit.name,row.channel), start=T.read(row.timecode??row.time);
      emit.add({key:String(i),kind,channel,start,value,origin:{recordingIndex:i}});
      last=start;
    }
    return last;
  }

  function cues(source,emit){
    check(fields(source,['kind','offset','items','track','tempoMap','channel'])&&
      (source.items===undefined)!==(source.track===undefined),'Cue input needs a cue list or a musical event track');
    const {channel=I.prefix(emit.name,'cue'),tempoMap}=source;
    const timing=tempoMap===undefined?null:P.musicTiming.compile(tempoMap);
    const point=raw=>{
      if(record(raw)&&['beat','bar','phrase'].some(key=>Object.hasOwn(raw,key))){
        check(timing,'Beat-addressed cues need a tempo map');
        return timing.resolve(raw);
      }
      return T.read(raw);
    };
    const rows=source.track===undefined?source.items:A.musicalEventTrack(source.track).events.map(row=>({
      id:row.id,time:row.timecode??row.time,label:row.name,...(row.detected&&{value:row.detected})
    }));
    check(Array.isArray(rows)&&rows.length<=8192,'Invalid or oversized cue list');
    let last=zero;
    for(const row of rows){
      check(fields(row,['id','time','end','label','value','channel','controls'])&&id(row.id)&&
        (row.label===undefined||typeof row.label==='string'&&row.label.length<=256),'Invalid cue event');
      const start=point(row.time), end=row.end===undefined?undefined:point(row.end);
      emit.add({key:row.id,kind:'cue',channel:row.channel??channel,start,end,controls:row.controls,
        value:{...(row.label!==undefined&&{label:row.label}),...(row.value!==undefined&&{data:row.value})}});
      if(T.compare(end??start,last)>0)last=end??start;
    }
    return last;
  }

  const eventsForScore=events;
  function prepare(asset){
    header(asset);
    let duration=point(asset.duration,undefined,'input duration');
    const list=eventsForScore(asset.events);
    function extendTo(at){if(T.compare(at,duration)>0)duration=at;}
    check(Object.keys(asset.curves).length<=maxChannels&&Object.keys(asset.curves).every(channelId),'Invalid editable input curves');
    let count=0;
    const curves=new Map(Object.entries(asset.curves).map(([name,row])=>{
      check(fields(row,['initial','interpolation','keys'])&&finite(row.initial)&&['step','linear'].includes(row.interpolation)&&
        Array.isArray(row.keys)&&(count+=row.keys.length)<=maxControls,'Invalid editable input curve '+name);
      const keys=Array.from(row.keys,key=>{
        check(fields(key,['time','timecode','value','event','causes'])&&finite(key.value),'Invalid input curve key on '+name);
        return {at:point(key.time,key.timecode,'curve key'),value:key.value};
      });
      check(keys.every((row,i)=>!i||T.compare(row.at,keys[i-1].at)>0),'Curve keys need strictly increasing times on '+name);
      if(keys.length)extendTo(keys.at(-1).at);
      return [name,{initial:row.initial,interpolation:row.interpolation,keys}];
    }));
    const initial=P.mediaGraph.recording({initial:asset.initial,events:[]}).initial;
    const clock=(at,label='input sample')=>point(undefined,at,label);
    function upper(rows,at,aligned=false){
      let low=0,high=rows.length;
      while(low<high){
        const mid=I.mid(low,high);
        if(I.advance(T.compare(rows[mid].at,at),aligned&&T.seconds(rows[mid].at)===T.seconds(at)))low=mid+1;
        else high=mid;
      }
      return low;
    }

    function edge(row,at,phase,order){
      const timing=stamp(at), payload={id:row.id,source:row.source,channel:row.channel,kind:row.kind,phase,value:row.value,
        ...(timing.timecode&&{timecode:timing.timecode}),...(row.controls&&{controls:row.controls}),
        ...(row.origin!==undefined&&{origin:row.origin}),
        ...(row.end!==undefined&&{span:{time:row.time,end:row.end,...(row.timecode&&{timecode:row.timecode}),
          ...(row.endTimecode&&{endTimecode:row.endTimecode})}})};
      return {at,phase,order,record:W.timedEvents.at(timing.time,payload)};
    }
    const edges=list.flatMap(({row,start,end},order)=>end?[edge(row,start,'start',order),edge(row,end,'end',order)]:
      [edge(row,start,'point',order)]).sort((a,b)=>T.compare(a.at,b.at)||I.edgeOrder(a.phase==='end',b.phase==='end',a.order,b.order));
    if(edges.length)extendTo(edges.at(-1).at);
    const seconds=T.seconds(duration);

    function level(row,at,aligned){
      const {initial,interpolation,keys}=row, i=upper(keys,at,aligned);
      const left=keys[i-1]??{at:zero,value:initial}, right=keys[i];
      if(interpolation!=='linear'||!right||T.compare(at,left.at)<=0)return left.value;
      return I.lerp(left.value,right.value,T.seconds(T.div(T.sub(at,left.at),T.sub(right.at,left.at))));
    }
    function sample(at=0,names=[...curves.keys()]){
      const time=clock(at);
      check(Array.isArray(names)&&names.length<=maxChannels&&Array.from(names).every(name=>curves.has(name)),
        'Unknown input curve selection');
      return Object.fromEntries(names.map(name=>[name,level(curves.get(name),time,typeof at==='number')]));
    }
    function events({after,through=seconds}={}){
      const stop=clock(through), end=upper(edges,stop,typeof through==='number');
      const start=after===undefined?0:upper(edges,clock(after),typeof after==='number');
      check(after===undefined||T.compare(clock(after),stop)<=0,'Input event window needs ordered times');
      return edges.slice(start,end).map(row=>row.record);
    }
    function recording(){
      return P.mediaGraph.recording({initial,events:edges.map(({record:row,phase,at})=>({
        ...stamp(at),channel:row.channel,
        ...(row.kind==='set'&&phase==='point'?{kind:'set',value:row.value}:{kind:'pulse',value:{
          id:row.id,kind:row.kind,source:row.source,phase,value:row.value
        }})
      }))});
    }

    function gestures(config){
      check(fields(config,['id','revision','rate','until','bindings'])&&record(config.bindings)&&
        Object.keys(config.bindings).length>0&&Object.keys(config.bindings).length<=64&&Object.keys(config.bindings).every(id),
      'Gesture export needs a table of named channel bindings');
      const {rate=240,until,bindings}=config;
      check(Number.isSafeInteger(rate)&&rate>=1&&rate<=192000,'Invalid exported gesture clock');
      const end=until??I.endTime(seconds,rate);
      check(finite(end)&&end>0&&T.compare(clock(end,'gesture end'),duration)>=0,'Gesture export ends before the input score');
      const channels={}, rows=[];
      for(const [name,binding] of Object.entries(bindings)){
        check(fields(binding,['curve','quantity','limits'])&&curves.has(binding.curve),'Unknown gesture curve on '+name);
        const row=curves.get(binding.curve), keys=new Map([[0,row.initial]]);
        for(const key of row.keys){
          const time=T.seconds(key.at);
          check(time<=end,'Gesture export ends before a key on '+name);
          keys.set(I.proportion(time,end),key.value);
        }
        check(keys.size<=512,'Gesture export needs at most 512 keys per channel on '+name);
        const {quantity,limits}=binding;
        channels[name]={type:'number',base:row.initial,...(quantity!==undefined&&{quantity:copy(quantity)}),
          ...(limits!==undefined&&{limits:copy(limits)})};
        rows.push({id:name,channel:name,start:0,end,target:{
          keys:[...keys].map(([at,value])=>({at,value})),interpolation:row.interpolation
        }});
      }
      const score={format:W.gestureScores.format,version:1,id:config.id??asset.id,revision:config.revision??asset.revision,
        rate,channels,gestures:rows};
      W.gestureScores.prepare(score);
      return freeze(score);
    }

    return Object.freeze({sample,events,recording,gestures,has:name=>curves.has(name),
      edgeCount:edges.length, through:at=>upper(edges,clock(at),typeof at==='number'),
      slice:(from,to)=>edges.slice(from,to).map(row=>row.record)});
  }

  const adapters={numeric,midi,controller,cues};
  return {
    inputSourceAdapters:adapters,
    inputScoreData:{channelId,point,stamp,events,header,compile,edit,lane},
    midiFiles:{decode},inputCompilers:{compile,edit,prepare,decodeMIDI:bytes=>decode(bytes,{performance:true})}
  };
}
