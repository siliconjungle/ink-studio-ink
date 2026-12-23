import {numberValue as num} from './numeric-values.mjs';

const units=text=>Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
const finite=(x,lo,hi)=>Number.isFinite(x)&&x>=lo&&x<=hi;
const integer=(x,lo,hi)=>Number.isSafeInteger(x)&&finite(x,lo,hi);
const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const numeric=x=>typeof x==='number'?x:NaN;
function instrumentOptions(I){
  function record(x){
    if(!x)return x;
    const p=Object.getPrototypeOf(x);
    return I.plain(p===Object.prototype,p===null);
  }
  function fields(x,keys){
    const valid=record(x);
    if(!valid)return valid;
    const names=Object.keys(x);
    if(!Array.isArray(keys))return names.every(k=>keys.includes(k));
    return I.fields(names,keys.filter(k=>typeof k==='string'));
  }
  const id=x=>typeof x==='string'&&x.length<=48&&I.id(units(x),x);
  function options(raw,schema){
    check(fields(raw,Object.keys(schema)),'Unknown instrument parameter');
    const rows=Object.entries(schema);
    const result=I.options(rows.map(([key,[fallback,lo,hi]])=>{
      const value=raw[key];
      return {missing:value==null,value:numeric(value),fallback:numeric(fallback),lo:+lo,hi:+hi};
    }));
    if(result.bad)throw new RangeError('Invalid instrument parameter '+rows[result.bad-1][0]);
    return Object.fromEntries(rows.map(([key],i)=>[key,num(result.values[i])]));
  }
  function envelope(raw={}){
    return options(raw,{attack:[.008,.001,4],decay:[.22,.001,8],sustain:[.65,0,1],release:[.14,.001,8]});
  }
  return {record,fields,id,options,envelope};
}

export function installInstruments(I,provide,load){
  const helpers=instrumentOptions(I);
  const {fields,envelope,id,record,options}=helpers;
  const hash=parts=>I.hash(units(JSON.stringify(parts)));
  function metadata(patch,field){
    const values=[undefined];
    const handle=x=>values.push(x)-1;
    const zone=z=>({handle:handle(z),art:field==='articulations'&&z.articulation?handle(z.articulation):0,
      assets:field==='assets'&&Array.isArray(z?.samples)?z.samples.flatMap(x=>[handle(x)]):[]});
    const zones=x=>Array.isArray(x?.zones)?x.zones.flatMap(z=>[zone(z)]):[];
    function pack(p){
      const kind=typeof p?.type==='string'?p.type:'';
      return {kind,hat:p?.kind==='hat',zones:zones(p),names:Object.keys(p?.articulations??{}).map(handle),
        nodes:[p,...Object.values(p?.articulations??{})].flatMap(r=>Object.values(r?.nodes??{}).map(zones))};
    }
    const info=I.metadata(pack(patch),Object.values(patch?.instruments??{}).map(pack),handle('open'));
    return info[field].map(i=>values[i]);
  }
  const sampleZones=patch=>metadata(patch,'zones');
  const assetNames=patch=>metadata(patch,'assets');
  function articulationNames(patch){
    if(patch.type==='zoned'&&patch.zones!=null&&!Array.isArray(patch.zones))
      throw new TypeError('(patch.zones ?? []).flatMap is not a function');
    return new Set(metadata(patch,'articulations'));
  }
  function sampler(raw,assets){
    check(fields(raw,['type','zones','env'])&&Array.isArray(raw.zones)&&integer(raw.zones.length,1,96),
      'A sampler needs a bounded list of sample zones');
    const env=envelope(raw.env??{attack:.002,decay:.4,sustain:1,release:.08});
    const zones=Array.from(raw.zones,zone=>{
      check(fields(zone,['samples','levels','root','low','high','velocity','articulation','oneShot','tune','gain','loop','loopFade'])&&
        Array.isArray(zone.samples)&&integer(zone.samples.length,1,16)&&
        Array.from(zone.samples).every(name=>id(name)&&Object.hasOwn(assets,name)),'Unknown sampler zone asset');
      const {samples,levels,root,low=0,high=127,velocity=[0,1],articulation,oneShot=true,tune=0,gain=0,loop,loopFade=0}=zone;
      check(integer(low,0,127)&&integer(high,low,127)&&Array.isArray(velocity)&&velocity.length===2&&
        finite(velocity[0],0,1)&&finite(velocity[1],velocity[0],1)&&(articulation===undefined||id(articulation))&&
        typeof oneShot==='boolean'&&finite(gain,-60,18)&&finite(tune,-1200,1200)&&
        (levels===undefined||Array.isArray(levels)&&levels.length===samples.length&&Array.from(levels).every(x=>finite(x,-24,24)))&&
        (loop===undefined||!oneShot&&Array.isArray(loop)&&loop.length===2&&finite(loop[0],0,30)&&finite(loop[1],loop[0]+.005,30))&&
        finite(loopFade,0,loop?(loop[1]-loop[0])*.5:0),'Invalid sampler zone');
      const buffers=samples.map(name=>assets[name]);
      check(!loop||buffers.every(b=>loop[1]*b.sampleRate<=b.samples.length/b.channels),'Sample loop is outside the asset');
      return {bounds:{low,high,soft:velocity[0],loud:velocity[1],art:articulation??''},samples,buffers,levels:levels?.map(x=>I.db(x)),
        root:root===undefined?-1:load('KIT.procedural.musicHarmony.midi')(root),oneShot,tune,gain:I.db(gain),loop,loopFade};
    });
    const ranges=zones.map(z=>z.bounds);
    return {prepare(note,rate,gate){
      const {midi,zoneVelocity:velocity=note.velocity}=note;
      const art=note.play.articulation;
      const zone=zones[I.select(ranges,+midi,+velocity,typeof art==='string'?art:'')-1];
      if(!zone)return {duration:0,signal:()=>0};
      const index=num(I.alternate(zone.buffers.length,+note.roundRobin));
      const {samples,channels,sampleRate}=zone.buffers[index],travel=note.expression?.pitchTime;
      const s=I.prepare(samples.length,channels,sampleRate,zone.root,zone.tune,+(note.play.bend??0),+note.frequency,
        +(note.play.offset??0),zone.gain,zone.levels?.[index]??1,+note.velocity,zone.loop?.[0]??0,zone.loop?.[1]??0,
        zone.loopFade,!!zone.loop,zone.oneShot);
      let span=num(s.span);
      if(travel&&span!==0){
        let state=I.duration_start(span);
        for(let i=0;i<38;i++)state=I.duration_step(state,+travel(num(state.mid)),span);
        span=num(state.mid);
      }
      const length=()=>num(I.duration(s,span,+gate,env.release));
      const duration=length();
      return {duration,asset:zone.samples[index],stereo:channels===2,...(!zone.oneShot&&{extendGate(next){
        if(!zone.loop&&next>span)return null;
        gate=next;
        return length();
      }}),signal(t,frame,ch){
        const r=I.read(s,+(travel?.(t)??t),channels,+ch);
        const {main:p,other:q}=r;
        return num(I.signal(r,p.inside?+samples[p.at]:0,p.inside?+(samples[p.next]??0):0,
          r.cross&&q.inside?+samples[q.at]:0,r.cross&&q.inside?+(samples[q.next]??0):0,s,env,+t,+gate,duration));
      }};
    }};
  }
  function native(raw){
    const {type}=raw;
    let params,env;
    if(type==='drum'){
      const {type,kind,...settings}=raw;
      check(['kick','snare','hat','rim','metal','brush'].includes(kind),'Unknown synthetic drum');
      params=options(settings,{tune:[kind==='kick'?49:184,20,1600],decay:[.19,.02,2],
        click:[kind==='kick'?.12:.61,0,1],color:[.55,0,1],sweep:[80,0,500]});
    }else{
      check(['keys','fm','analog'].includes(type),'Unknown music instrument type');
      const {type:ignored,env:shape,...settings}=raw;
      env=envelope(shape);
      params=options(settings,type==='keys'?{tine:[.5,0,1],bite:[.5,0,1],dust:[.07,0,.25],wear:[.16,0,1],
        color:[.5,0,1],drive:[1.3,.2,6]}:{ratio:[2,.125,12],index:[1.4,0,8],indexDecay:[.18,.001,8],
        body:[.22,0,1],width:[0,0,40],grain:[0,0,.4],color:[.6,0,1],drive:[1,.2,6]});
    }
    return {prepare(note,rate,gate){
      const {bend=0,glide=0,vibrato=0}=note.play;
      const data={frequency:+note.frequency,fromHz:+(note.fromFrequency||0),bend:+bend,glide:+glide,vibrato:+vibrato,
        velocity:+note.velocity,bright:+(note.play.brightness??params.color),pitchMax:+(note.expression?.pitchMax??1),salt:note.salt>>>0};
      const travel=t=>+(note.expression?.pitchTime?.(t)??t);
      if(type==='drum'){
        const duration=I.decay(raw.kind,note.play.articulation==='open',params.decay);
        return {duration,signal(t,frame){return num(I.drum_tick(raw.kind,params,data,+t,frame>>>0,travel(t),duration));}};
      }
      const keys=type==='keys';
      const voice=keys?I.keys_prepare(params,data,+rate):I.synth_prepare(params,data,+rate);
      const length=()=>num(I.sustain(+gate,env.release));
      return {duration:length(),extendGate(next){gate=next;return length();},signal(t,frame){
        return num(keys?I.keys_tick(params,data,voice,env,+t,frame>>>0,travel(t),+gate):
          I.synth_tick(params,type,+rate,data,voice,env,+t,frame>>>0,travel(t),+gate));
      }};
    }};
  }
  function zoned(raw,assets){
    check(fields(raw,['type','instruments','zones','fallback','defaultArticulation'])&&
      (raw.defaultArticulation===undefined||id(raw.defaultArticulation))&&record(raw.instruments)&&
      integer(Object.keys(raw.instruments).length,1,16)&&Array.isArray(raw.zones)&&integer(raw.zones.length,1,96),
      'A zoned patch needs named instruments and key and velocity zones');
    const players=new Map(Object.entries(raw.instruments).map(([name,child])=>{
      check(id(name)&&record(child)&&child.type!=='zoned','A zone needs a native instrument patch');
      return [name,articulated(child,assets)];
    }));
    check(raw.fallback===undefined||players.has(raw.fallback),'Unknown fallback zone instrument');
    const zones=Array.from(raw.zones,row=>{
      check(fields(row,['instrument','low','high','velocity','gainDb','articulation'])&&players.has(row.instrument)&&
        (row.articulation===undefined||id(row.articulation))&&integer(row.low,0,127)&&integer(row.high,row.low,127)&&
        Array.isArray(row.velocity)&&row.velocity.length===2&&row.velocity.every(x=>finite(x,0,1))&&
        row.velocity[0]<row.velocity[1]&&finite(row.gainDb??0,-24,12),'Invalid key or velocity zone');
      return {...row,player:players.get(row.instrument),gain:I.db(row.gainDb??0)};
    });
    const bounds=zones.map(z=>({low:z.low,high:z.high,soft:z.velocity[0],loud:z.velocity[1],art:z.articulation??''}));
    for(let i=0;i<bounds.length;i++)for(let j=i+1;j<bounds.length;j++)
      check(!I.overlap(bounds[i],bounds[j]),'Key and velocity zones cannot overlap');
    const fallback=players.get(raw.fallback),select=load('KIT.procedural.musicInstruments.zoneFor');
    return {prepare(note,rate,gate){
      const {midi,zoneVelocity:velocity=note.velocity}=note;
      const zone=select(zones,midi,velocity,note.zoneArticulation??note.play.articulation??raw.defaultArticulation);
      const player=zone?.player??fallback;
      if(!player)return {duration:0,signal:()=>0};
      const body=player.prepare(note,rate,gate),gain=zone?.gain??1;
      return gain===1?body:{...body,signal:(...args)=>num(I.scale(body.signal(...args),gain))};
    }};
  }
  function instrument(raw,assets){
    if(raw.type==='sample')return sampler(raw,assets);
    if(raw.type==='graph')return load('KIT.procedural.musicInstrumentGraph.compile')(raw,assets);
    if(raw.type==='subtractive')return load('KIT.procedural.musicSubtractive.compile')(raw);
    if(raw.type==='zoned')return zoned(raw,assets);
    return native(raw);
  }
  function articulated(raw,assets){
    check(record(raw),'Expected a music instrument');
    const {articulations,...base}=raw,patch=instrument(base,assets);
    if(articulations===undefined)return patch;
    check(!['sample','zoned'].includes(base.type)&&record(articulations)&&Object.keys(articulations).length<=16&&
      Object.entries(articulations).every(([name,value])=>id(name)&&record(value)&&value.type===undefined),
      'Invalid instrument articulations');
    const variants=new Map(Object.entries(articulations).map(([name,value])=>{
      const child=base.type==='subtractive'?load('KIT.procedural.musicSubtractive.articulate')(base,value):
        base.type==='graph'?load('KIT.procedural.musicInstrumentGraph.articulate')(base,value):
        {...base,...value,...(value.env&&{env:{...base.env,...value.env}})};
      return [name,instrument(child,assets)];
    }));
    return {prepare(note,...args){return (variants.get(String(note.play.articulation))??patch).prepare(note,...args);}};
  }
  function express(player,note,rate,gate,offset=0){
    const delayed=note.start!==undefined;
    const held=I.authored(+gate,+(note.gate??gate),delayed?+note.time:0,delayed?+note.start:0);
    const expression=note.expression??load('KIT.procedural.musicNoteExpression.compile')(note.play.curves,num(held),rate,note.phrase,offset);
    const body=player.prepare(expression?{...note,expression}:note,rate,gate);
    const fade=note.performance?.fadeIn;
    if(!expression?.gain&&!expression?.filter&&!expression?.roughness&&!fade)return body;
    const memory=[0,0];
    return {...body,signal(t,frame,ch=0){
      const x=body.signal(t,frame,ch);
      const next=I.express(x,+memory[ch],+note.frequency,+t,!!expression?.filter,+(expression?.filter?.(t)??0),
        !!expression?.roughness,+(expression?.roughness?.(t)??0),+(fade??0),+(expression?.gain?.(t)??1));
      memory[ch]=num(next.memory);
      return num(next.signal);
    }};
  }
  function compile(raw,assets={}){
    const player=articulated(raw,assets);
    return {prepare(note,rate,gate){
      const body=express(player,note,rate,gate),release=note.performance?.release;
      if(!release||note.suppressRelease||!I.release_allowed(+(note.start??note.time),+gate,+(note.choke??Infinity)))return body;
      const tail=express(player,{...note,performance:null,gate:.075,start:undefined,roundRobin:release.roundRobin,
        zoneArticulation:note.play.articulation??raw.defaultArticulation,zoneVelocity:note.zoneVelocity??note.velocity,
        velocity:num(I.velocity(+note.velocity,+release.level)),play:{articulation:release.articulation,curves:release.curves}},rate,.075,gate);
      if(!tail.duration)return body;
      const timing=I.release(+gate,+rate,body.duration,tail.duration);
      // A mono callback can advance filter memory. Read it once per frame
      // even when the other half of the release pair requests stereo.
      function reader(voice){
        let last=-1,value=0;
        return (t,frame,ch)=>{
          if(voice.stereo)return voice.signal(t,frame,ch);
          if(frame!==last){last=frame;value=voice.signal(t,frame,0);}
          return value;
        };
      }
      const dry=reader(body),off=reader(tail);
      return {stereo:body.stereo||tail.stereo,duration:num(timing.duration),signal(t,frame,ch=0){
        const mix=I.play(+t,+frame,+gate,body.duration,tail.duration,timing.frame);
        const x=mix.body?dry(t,frame,ch):0;
        return mix.tail?num(I.combine(x,off(num(mix.at),num(mix.index),ch))):x;
      }};
    }};
  }
  provide('KIT.procedural.musicInstruments.compile',compile,{partial:true});
  for(const [key,fn] of Object.entries({...helpers,hash,sampleZones,assetNames,articulationNames,sampler}))
    provide('KIT.procedural.musicInstruments.'+key,fn);
}
