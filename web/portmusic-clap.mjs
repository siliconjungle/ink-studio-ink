import {musicalTime} from './portmusic-time.mjs';
import {numberValue as num} from './numeric-values.mjs';

const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
function curve(points){
  if(!points)return [];
  if(points.length===0)throw new TypeError("Cannot read properties of undefined (reading '1')");
  return points.map(([at,value])=>({at:+at,value:+value}));
}
export function installClap(I,provide,load){
  const take=musicalTime(load);
  function patch(raw){
    const {type,plugin,identity,state,parameters={}}=raw;
    const fields=load('KIT.procedural.musicInstruments.fields');
    const id=load('KIT.procedural.musicInstruments.id');
    const record=load('KIT.procedural.musicInstruments.record');
    check(fields(raw,['type','plugin','identity','state','parameters'])&&id(plugin)&&
      (identity===undefined||typeof identity==='string')&&(state===undefined||typeof state==='string')&&
      record(parameters)&&I.patch(identity?.length??0,state?.length??0,Object.keys(parameters).length),
      'Invalid CLAP instrument patch or parameter table');
    return {type,adapter:'clap',plugin,state,identity,parameters};
  }
  function controls(note,first,stop,rate,step,checkOnly){
    const play=note.play??{},curves=play.curves??{},fade=note.renderFade;
    const source={onset:+(note.start??note.time),time:+note.time,gate:+note.gate,hz:+note.frequency,midi:+note.midi,
      bend:+(play.bend??0),glide:+play.glide,fromHz:+note.fromFrequency,placement:+(note.renderGain??1),
      fade:!!fade,at:+fade?.at,duration:+fade?.duration};
    const lanes=[{kind:2,base:0,a:curve(curves.pitchCents),b:[]},
      {kind:0,base:1,a:curve(curves.gainDb),b:curve(curves.amplitude)}];
    if(play.vibrato)lanes.push({kind:3,base:+play.vibrato,a:[],b:[]});
    for(const [key,kind] of [['breath',4],['brightness',5],['pressure',6]])
      if(curves[key]||play[key]!==undefined)lanes.push({kind,base:+play[key],a:curve(curves[key]),b:[]});
    return I.controls(source,lanes,+first,+stop,+rate,+step,checkOnly);
  }
  function expressionEvents(note,first,stop,rate,step,add){
    for(const e of controls(note,first,stop,rate,step,false))add(num(e.sample),e.kind,num(e.value));
  }
  function events(notes,{sampleRate:rate,end,gateEnd,stop,tails,tail,dialect}){
    const result=[],active=new Map();
    function add(sample,id,key,type,value){
      if(sample>=stop)return;
      check(result.length<2000000,'CLAP instrument exceeds its note event budget');
      result.push({sample,id,key,type,value});
    }
    for(const [id,note] of notes.entries()){
      const choke=note.choke??Infinity;
      const t=I.timing(+(note.start??note.time),+note.time,+note.gate,+note.velocity,+rate,+end,+gateEnd,+stop,+tail,+choke);
      if(!t.active)continue;
      const short=tails?.length?load('KIT.procedural.musicCueMap.tailLimit')(tails,num(t.release),num(t.natural)):null;
      const limit=I.limit(t,choke,short?.stop??Infinity,+rate,+stop);
      const first=num(t.first),key=note.midi;
      if(dialect==='midi'){
        check(!controls(note,first,limit.stop,rate,.005,true).length,
          'Native CLAP note expression requires a plugin with a CLAP note input');
        check((active.get(key)??0)<=first,'Overlapping unisons require a CLAP note input with note IDs');
        active.set(key,num(limit.offAt));
      }
      add(first,id,key,-3,note.velocity);
      if(limit.release)add(num(t.off),id,key,-2,0);
      if(limit.cut)add(num(limit.choke),id,key,-1,0);
      if(dialect==='clap')expressionEvents(note,first,num(limit.stop),rate,.005,(sample,type,value)=>add(sample,id,key,type,value));
    }
    const order=I.order(result.map(({sample,id,type})=>({sample,id,kind:type})));
    return order.map(i=>result[i]);
  }
  function open(raw,rate,map,host){
    const clock=load('KIT.procedural.musicTiming.compile')(map);
    const T=take(),sampleRate=T.read(rate),zero=T.read(0);
    const fields=load('KIT.procedural.musicInstruments.fields');
    const id=load('KIT.procedural.musicInstruments.id');
    const record=load('KIT.procedural.musicInstruments.record');
    const finite=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
    const integer=(x,a,b)=>Number.isSafeInteger(x)&&finite(x,a,b);
    check(fields(raw,['type','adapter','plugin','state','identity','parameters'])&&id(raw.adapter)&&id(raw.plugin)&&
      (raw.state===undefined||typeof raw.state==='string'&&raw.state.length<=6e6)&&
      (raw.identity===undefined||typeof raw.identity==='string'&&raw.identity.length<=256),
      'External audio device needs an adapter, a plugin alias and optional serialized state');
    const adapter=host?.adapters&&Object.hasOwn(host.adapters,raw.adapter)&&host.adapters[raw.adapter];
    check(adapter&&typeof adapter.describe==='function'&&typeof adapter.render==='function','No registered audio adapter '+raw.adapter);
    const values=raw.parameters??{};
    check(record(values)&&Object.keys(values).length<=64&&Object.keys(values).every(k=>id(k)||/^(0|[1-9][0-9]{0,9})$/.test(k)),
      'Invalid external parameter table');
    function lane(input,label){
      if(input===undefined||finite(input,-1e9,1e9)){
        const value=input??0;
        return {curve:'hold',...I.lane([{sample:0,value}],true)};
      }
      check(fields(input,['unit','curve','points'])&&['beats','seconds','samples'].includes(input.unit)&&
        ['linear','hold'].includes(input.curve??'linear')&&Array.isArray(input.points)&&integer(input.points.length,1,2048),
        'Invalid '+label+' value or automation lane');
      const rows=[];
      let prior;
      for(const point of input.points){
        check(fields(point,['at','value'])&&finite(point.value,-1e9,1e9),'Invalid '+label+' automation point');
        const at=T.read(point.at);
        check(T.compare(at,zero)>=0&&(!prior||T.compare(prior,at)<0),'Automation points need increasing nonnegative positions');
        let absolute=at;
        if(input.unit==='beats')absolute=clock.resolve({beat:point.at});
        else if(input.unit==='samples'){
          check(integer(point.at,0,rate*3600),'Mixer position needs an integer sample address');
          absolute=T.div(at,sampleRate);
        }else check(finite(T.seconds(at),0,3600),'Mixer position is outside the seconds range');
        const sample=T.index(T.roundDown(T.mul(absolute,sampleRate)));
        check(integer(sample,-rate*3600,rate*3600),'Automation sample position exceeds the mixer range');
        rows.push({sample,value:point.value});
        prior=at;
      }
      return {curve:input.curve??'linear',...I.lane(rows,input.curve==='hold')};
    }
    const lanes=Object.entries(values).map(([k,v])=>[k,lane(v,'external parameter '+k)]);
    const initial=Object.fromEntries(lanes.map(([k,row])=>[k,row.initial]));
    const request={plugin:raw.plugin,sampleRate:rate,state:raw.state,initial,kind:'instrument'};
    const info=adapter.describe(request);
    check(fields(info,['latency','tail','sidechain','parameters','identity','notes'])&&integer(info.latency,0,rate*2)&&
      integer(info.tail,0,rate*60)&&typeof info.sidechain==='boolean'&&['clap','midi'].includes(info.notes)&&
      record(info.parameters)&&typeof info.identity==='string'&&integer(info.identity.length,1,256),
      'Adapter must declare bounded latency, tail, parameters and identity');
    check(raw.identity===undefined||raw.identity===info.identity,'External processor identity differs from the recalled version');
    const parameters=Object.fromEntries(lanes.map(([k,row])=>{
      const p=Object.hasOwn(info.parameters,k)&&info.parameters[k];
      check(fields(p,['min','max','automatable','stepped'])&&finite(row.min,p.min,p.max)&&finite(row.max,p.min,p.max)&&
        (row.points.length===1||p.automatable===true)&&(!p.stepped||row.curve==='hold'&&row.points.every(x=>Number.isInteger(x.value))),
        'Unsupported external parameter or automation '+k);
      return [k,{points:row.points,curve:row.curve}];
    }));
    return {...info,render({frames,notes,transport}){
      const pcm=adapter.render({...request,identity:info.identity,input:undefined,key:undefined,frames,parameters,notes,transport,
        latency:info.latency,tail:info.tail});
      check(pcm instanceof Float64Array&&pcm.length===frames*2&&pcm.every(Number.isFinite),
        'External adapter returned a malformed or misaligned stereo buffer');
      return pcm;
    }};
  }
  function render(music,patch,notes,options){
    const {sampleRate,stop}=options,map=music.arrangement.score.tempoMap??{};
    const device=open(patch,sampleRate,map,music.host);
    const scheduled=events(notes,{...options,tail:device.tail,dialect:device.notes});
    const {clock}=music,start=clock.sample(0);
    const rows=(map.changes??[]).map(({beat})=>{
      const row=clock.forPosition({beat});
      return {beat,sample:row.time,tempo:row.tempo};
    });
    const changes=I.changes(I.performed(start.beat,start.swing),start.tempo,rows,sampleRate,stop);
    const transport={meter:map.beatsPerBar??4,changes};
    const pcm=device.render({frames:stop,notes:scheduled,transport});
    return {pcm,info:{plugin:patch.plugin,identity:device.identity,noteDialect:device.notes,
      latencySamples:device.latency,tailFrames:device.tail,noteEvents:scheduled.length}};
  }
  for(const [name,fn] of Object.entries({patch,expressionEvents,events,render}))
    provide('KIT.procedural.musicClap.'+name,fn,{partial:name==='events'||name==='render'});
}
