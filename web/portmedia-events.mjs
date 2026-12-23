// Portable input records and musical cues share the exact take clock, but
// have distinct edit identities (original indices versus stable cue IDs).
const inputFormat='ink-studio/input-recording',musicFormat='ink-studio/musical-events';
const freeze=Object.freeze;
const invalid=message=>{throw new TypeError(message);};
const flags=new Map([['time',1],['timecode',2],['name',4],['value',8],['event',16]]);
const mask=row=>Object.keys(row).reduce((bits,key)=>bits|(flags.get(key)??32),0);
const text=value=>typeof value==='string'?value:'';
const bounded=x=>Number.isFinite(x)&&Math.abs(x)<=1e9;
export function eventAPI({I,T,clock,plain,id,fail,original}){
  const points=new WeakMap();
  const only=(row,keys)=>plain(row)&&Object.keys(row).every(k=>keys.includes(k));
  const ordered=rows=>freeze(rows.sort((a,b)=>T.compare(points.get(a),points.get(b))));
  function control(x,depth=0){
    if(x===null||typeof x==='boolean'||Number.isFinite(x)||typeof x==='string'&&x.length<=4096)return x;
    if(depth<8&&Array.isArray(x)&&x.length<=64)return freeze(Array.from(x,v=>control(v,depth+1)));
    if(depth<8&&plain(x)&&Object.keys(x).length<=64&&Object.keys(x).every(id))return copy(x,depth+1);
    invalid('Input values need bounded finite JSON data');
  }
  function copy(row,depth){
    return freeze(Object.fromEntries(Object.entries(row).map(([k,v])=>[k,control(v,depth)])));
  }
  function initialState(row){
    if(!plain(row)||!I.within(0,0,Object.keys(row).length,0)||!Object.keys(row).every(id))
      fail('A recording needs bounded named input channels');
    return copy(row,0);
  }
  function event({time,timecode=time,channel,kind='set',value=kind==='pulse'?true:undefined}={}){
    const point=T.read(timecode),seconds=T.seconds(point),exact=typeof timecode!=='number';
    if(!id(channel)||!I.valid_event(seconds,exact,time===timecode,time===seconds,text(kind)))
      fail('An input event needs seconds, a named channel and a set or pulse kind');
    const row=freeze({time:seconds,channel,kind,value:control(value),...(exact&&{timecode:freeze({...timecode})})});
    points.set(row,point);
    return row;
  }
  function recording({events,initial={},format,version}={}){
    if(format!==undefined&&(format!==inputFormat||version!==1)||version!==undefined&&version!==1||
        !Array.isArray(events)||!I.within(events.length,0,0,0))invalid('Invalid version 1 input recording');
    const state=initialState(initial),rows=ordered(Array.from(events,event));
    const channels=new Set([...Object.keys(state),...rows.map(row=>row.channel)]);
    if(!I.within(0,0,channels.size,0))fail('Input recording exceeds its channel budget');
    return freeze({format:inputFormat,version:1,initial:state,events:rows});
  }
  function recorder(initial={}){
    const state=initialState(initial),channels=new Set(Object.keys(state)),events=[];
    function appendBatch(values){
      if(!Array.isArray(values)||!I.within(events.length,values.length,0,0))fail('Input recording exceeds its event budget');
      const rows=Array.from(values,event),added=new Set(rows.map(row=>row.channel).filter(c=>!channels.has(c)));
      if(!I.within(events.length,rows.length,channels.size,added.size))fail('Input recording exceeds its channel budget');
      for(const c of added)channels.add(c);
      for(const row of rows)events.push(row);
      return rows;
    }
    return freeze({append:value=>appendBatch([value])[0],appendBatch,snapshot:()=>recording({initial:state,events})});
  }
  function editRecording(source,edits=[]){
    if(!Array.isArray(edits)||!I.within(0,edits.length,0,0))fail('Expected a bounded input edit list');
    const baseline=recording(source),rows=baseline.events.slice(),added=[];
    for(const edit of edits){
      if(!plain(edit))invalid('Input edits need named operation records');
      const {op,index,...changes}=edit;
      const current=Number.isSafeInteger(index)&&index>=0&&index<rows.length?rows[index]:null;
      const code=I.edit(text(op),!!current,mask(changes),false);
      if(code===1&&index===undefined&&plain(changes.event))added.push(event(changes.event));
      else if(code===2){
        const {time,timecode,...keep}=current;
        const at=changes.time===undefined&&changes.timecode!==undefined?T.seconds(T.read(changes.timecode)):changes.time;
        rows[index]=event({...keep,...changes,time:at});
      }else if(code===3)rows[index]=event({...current,value:changes.value});
      else if(code===4)rows[index]=null;
      else fail('Invalid input recording edit or row index');
    }
    return recording({initial:baseline.initial,events:rows.filter(Boolean).concat(added)});
  }
  function inputReplay(input){
    const source=recording(input),tracks=new Map();
    for(const row of source.events)if(row.kind==='set'){
      if(!tracks.has(row.channel))tracks.set(row.channel,[]);
      tracks.get(row.channel).push(row);
    }
    function sample(options={}){
      const {time=0,offset=0,from,take}=options,frame=clock(time,options);
      const timing=take===undefined?null:T.requireFrame(take),shift=timing?T.read(offset):offset;
      const local=t=>timing?T.sub(T.read(t),shift):t-shift;
      const aligned=options.frame!==undefined;
      const at=timing?T.sub(timing.start,shift):local(aligned?frame.start:time);
      const start=timing?at:local(frame.start),end=timing?T.sub(timing.end,shift):local(frame.end);
      if(!bounded(timing?T.seconds(shift):offset)||from!==undefined&&
          (timing?T.compare(local(from),at)>0:!bounded(from)||from>at+offset))fail('Invalid input replay offset or interval');
      function seek(rows,t,inclusive,align){
        let a=0,b=rows.length;
        while(a<b){
          const mid=(a+b)>>1,row=rows[mid];
          const before=timing?T.compare(points.get(row),t)<(inclusive?1:0):I.before(row.time,t,align,inclusive);
          if(before)a=mid+1;
          else b=mid;
        }
        return a;
      }
      const value={...source.initial};
      for(const [channel,rows] of tracks){
        const i=seek(rows,at,true,aligned);
        if(i)value[channel]=rows[i-1].value;
      }
      const interval=from!==undefined;
      const events=source.events.slice(seek(source.events,interval?local(from):start,interval,!interval),
        seek(source.events,interval?at:end,interval,!interval));
      return {value,events,pulses:events.filter(e=>e.kind==='pulse'),report:{...frame,sampleTime:timing?T.seconds(at):at}};
    }
    return freeze({source,sample});
  }
  function actions(state,contexts,context){
    const rows=Object.entries(contexts||{}),controls=new Map(),values=new Map();
    const name=k=>typeof k==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(k);
    if(!rows.length||rows.length>16)throw Error('Input needs 1..16 contexts');
    for(const [key,bindings] of rows){
      const list=Object.entries(bindings||{}),seen=new Set();
      if(!name(key)||!list.length||list.length>128)throw Error('Invalid input context');
      for(const [action,inputs] of list){
        if(!name(action)||!Array.isArray(inputs)||inputs.length>16)throw Error('Invalid input action');
        if(key===context)values.set(action,0);
        for(const row of inputs){
          const {input,deadZone=0,scale=1,modifiers=[]}=typeof row==='string'?{input:row}:row||{};
          if(typeof input!=='string'||!/^[a-z][a-z0-9_-]{0,47}:[a-z0-9][a-z0-9_-]{0,47}$/i.test(input)||
              !Number.isFinite(deadZone)||!Number.isFinite(scale)||!I.binding(deadZone,scale))throw Error('Invalid action binding');
          if(!Array.isArray(modifiers)||modifiers.length>8||!Array.from(modifiers).every(name)||
              new Set(modifiers).size!==modifiers.length)throw Error('Invalid input modifiers');
          const chord=modifiers.slice().sort().join('+'),code=input+(chord?' + '+chord:'');
          if(seen.has(code))throw Error('A control already has an action in '+key+': '+code);
          seen.add(code);
          if(key===context&&!chord)controls.set(input,{action,deadZone,scale});
        }
      }
    }
    const entries=Object.entries(state).filter(([,v])=>Number.isFinite(v)||typeof v==='boolean');
    if(!values.size)throw Error('Unknown input context: '+context);
    for(const [input,raw] of entries){
      const match=controls.get(input);
      if(!match)continue;
      if(Math.abs(raw)>1)throw Error('Input values must be in [-1, 1]');
      const {action,deadZone,scale}=match;
      values.set(action,I.action(Number(raw),deadZone,scale,values.get(action)));
    }
    return freeze(Object.fromEntries(values));
  }

  function cue(raw){
    if(!only(raw,['id','name','time','timecode','detected']))invalid('Musical cues need named fields');
    const {id:key,name,time,timecode,detected}=raw,point=T.read(timecode??time);
    const seconds=timecode===undefined?time:T.seconds(point);
    if(!id(key)||key.includes(':')||!text(name).trim()||/[\u0000-\u001f]/.test(name)||
        !Number.isFinite(seconds)||!I.valid_cue(seconds,time===undefined||time===seconds,name.length)||
        timecode!==undefined&&!plain(timecode))fail('Musical cues need a unique ID, name, and nonnegative time');
    if(detected!==undefined){
      if(!only(detected,['sample','sampleRate','strength','channel']))fail('Invalid transient detection metadata');
      const {sample,sampleRate,strength,channel}=detected,c=channel==='mix'?0:channel;
      if(![sample,sampleRate,strength,c].every(Number.isFinite)||!I.detected(sample,sampleRate,strength,c))
        fail('Invalid transient detection metadata');
    }
    const row=freeze({id:key,name,time:seconds,...(timecode!==undefined&&{timecode:freeze({...timecode})}),
      ...(detected&&{detected:freeze({...detected})})});
    points.set(row,point);
    return row;
  }
  function musicalEventTrack(source){
    if(!only(source,['format','version','events'])||source.format!==musicFormat||source.version!==1||
        !Array.isArray(source.events)||source.events.length>4096)invalid('Expected a bounded version 1 musical event track');
    const events=ordered(Array.from(source.events,cue));
    if(new Set(events.map(e=>e.id)).size!==events.length)fail('Duplicate musical cue ID');
    return freeze({format:musicFormat,version:1,events});
  }
  function makeMusicalEvents(events){return musicalEventTrack({format:musicFormat,version:1,events});}
  function editMusicalEvents(source,edits=[],{exact=false}={}){
    if(!Array.isArray(edits)||edits.length>4096||typeof exact!=='boolean')
      invalid('Expected a bounded musical edit list and a boolean exact-timeline option');
    const baseline=musicalEventTrack(source),rows=new Map(baseline.events.map(e=>[e.id,e]));
    for(const edit of edits){
      if(!plain(edit))invalid('Musical edits need named operation records');
      const {op,id,...changes}=edit,current=rows.get(id);
      switch(I.edit(text(op),!!current,mask(changes),true)){
        case 1:rows.set(id,cue({id,...changes}));break;
        case 2:{
          const {time,timecode,...keep}=current;
          rows.set(id,cue({...keep,...changes}));
          break;
        }
        case 3:rows.set(id,cue({...current,name:changes.name}));break;
        case 4:rows.delete(id);break;
        default:fail('Invalid musical cue edit or ID for '+String(op));
      }
      if(rows.size>4096)fail('Musical edits exceed the event budget');
    }
    const value=edits.length?makeMusicalEvents([...rows.values()]):baseline,{events}=value;
    const payload=({id,name,detected})=>({id,name,...(detected&&{detected})});
    const when=e=>exact?e.timecode??e.time:e.time;
    const timeline=original('KIT.procedural.data.freeze')({
      markers:events.map(e=>({id:e.id,time:when(e),label:e.name})),
      events:events.map(e=>({id:e.id,time:when(e),kind:'music-cue',detail:payload(e)}))
    });
    const tape=recording({events:events.map(e=>({time:e.time,...(e.timecode&&{timecode:e.timecode}),
      channel:'music:cue',kind:'pulse',value:payload(e)}))});
    return {value,events,timeline,recording:tape};
  }
  function cueTrackCompiler(limit){
    const zero=T.read(0);
    let scanned=0,imported=0;
    return function cueTrackEvents(tracks){
      if(!plain(tracks)||Object.keys(tracks).length>32)invalid('Expected up to 32 named timeline cue tracks');
      const events=[];
      for(const name of Object.keys(tracks).sort()){
        const track=tracks[name];
        if(!/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$/.test(name)||['__proto__','prototype','constructor'].includes(name)||!only(track,['source','channels','offset']))invalid('Invalid timeline cue track '+name);
        const {source,channels,offset=0}=track,shift=T.read(offset),musical=source?.format===musicFormat;
        if(!bounded(T.seconds(shift))||!plain(source)||source.version!==1||!Array.isArray(source.events)||
            !musical&&source.format!==inputFormat)
          invalid('Cue tracks need a portable musical-events or input-recording source and a finite offset');
        if(channels!==undefined&&(musical||!Array.isArray(channels)||!channels.length||channels.length>256||
            !Array.from(channels).every(id)||new Set(channels).size!==channels.length))
          fail('Cue track channels need unique input recording channel names');
        scanned+=source.events.length;
        if(!I.cue_budget(scanned,0,0,0))fail('Timeline cue tracks exceed their source event budget');
        const selected=channels&&new Set(channels);
        const rows=(musical?musicalEventTrack(source):recording(source)).events;
        for(const [index,row] of rows.entries()){
          if(!musical&&(row.kind!=='pulse'||selected&&!selected.has(row.channel)))continue;
          const time=T.add(points.get(row),shift);
          if(T.compare(time,zero)<0)continue;
          const seconds=T.seconds(time);
          if(seconds>1e9||!I.cue_budget(scanned,++imported,Number(limit),seconds))
            fail('Timeline cue tracks exceed the time or event budget');
          const origin={cueTrack:name,sourceTime:row.time,...(row.timecode&&{sourceTimecode:row.timecode})};
          const detail=musical?{...origin,cueId:row.id,name:row.name,...(row.detected&&{detected:row.detected})}:
            {...origin,channel:row.channel,value:row.value};
          events.push({id:musical?row.id:'pulse-'+index,type:'event',cueTrack:name,time,
            kind:musical?'music-cue':'audio-trigger',detail});
        }
      }
      return events;
    };
  }
  return {recording,recorder,editRecording,inputReplay,actions,musicalEventTrack,makeMusicalEvents,editMusicalEvents,cueTrackCompiler};
}
