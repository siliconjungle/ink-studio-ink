import {numberValue} from './numeric-values.mjs';

export function gesture(I,K){
  const P=K.procedural,{copy,equal}=K.world.data;
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const fields=(x,allowed)=>record(x)&&Object.keys(x).every(k=>allowed.includes(k));
  const own=Object.hasOwn,finite=Number.isFinite;
  const id=x=>typeof x==='string'&&I.id(x);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const tapes=new WeakMap();
  const format='ink-studio/gesture-score', traceFormat='ink-studio/gesture-score-trace';
  const maxTick=1e12;
  const integer=(x,lo,hi)=>finite(x)&&I.integer(x,lo,hi);
  const shapes={number:1,vec3:3};
  function pack(track,values,at=0){
    if(I.packScalar(track.size))return values[at];
    return I.pack(values.length,Number(at),Number(at+track.size)).map(i=>values[i]);
  }
  function workspace(){
    const buffer=()=>Float64Array.from(I.workspace());
    return {value:buffer(),mean:buffer(),offset:buffer(),key:buffer()};
  }
  const envelope=({start,end,leadIn,release,priority,weight,blend,curve})=>
    ({start,end,leadIn,release,priority,weight,blend,curve});

  function vector(value,size,label,scalar=false){
    if(size===1||scalar&&finite(value)){
      check(finite(value),'Expected a finite '+label);
      return Array(size).fill(value);
    }
    check(Array.isArray(value)&&value.length===size&&Array.from(value).every(finite),'Invalid '+label+' vector');
    return value.slice();
  }

  function channel(name,entry,rate){
    check(fields(entry,['type','base','quantity','limits'])&&own(shapes,entry.type),'Invalid gesture channel '+name);
    const {type,quantity,limits={}}=entry, size=shapes[type];
    const base=vector(entry.base,size,name+' base');
    check(fields(limits,['min','max','maxSpeed','maxAcceleration']),'Invalid gesture limits on '+name);
    const optional=key=>limits[key]===undefined?null:vector(limits[key],size,name+' '+key,true);
    const min=optional('min'), max=optional('max'), speed=optional('maxSpeed'), acceleration=optional('maxAcceleration');
    const limitsByAxis=base.map((n,i)=>I.limits(n,min?.[i]??-Infinity,max?.[i]??Infinity,
      speed?.[i]??0,acceleration?.[i]??0,rate,!!speed,!!acceleration));
    check(limitsByAxis.every(axis=>axis.valid),'Invalid range or motion limits on '+name);
    const step=speed?.length&&limitsByAxis.map(axis=>axis.step);
    const alpha=speed?.length&&limitsByAxis.map(axis=>axis.alpha);
    check(!alpha||alpha.every(n=>finite(n)&&n>0),'Gesture acceleration is below numeric resolution on '+name);
    const units=K.quantities.normalize(quantity,'Gesture channel '+name);
    if(units?.sampleRate!==undefined)check(K.quantities.equalRate(units.sampleRate,rate),
      'Gesture quantity sample rate must match the score clock on '+name);
    return {name,type,size,base,min,max,speed,acceleration,step,alpha,quantity:units,items:[]};
  }

  function compileTarget(track,target){
    if(finite(target)||Array.isArray(target)){
      const value=vector(target,track.size,track.name+' target');
      const read=()=>value;
      tapes.set(read,value.map(n=>({times:[0],values:[n],linear:false})));
      return read;
    }
    check(fields(target,['keys','interpolation'])&&Array.isArray(target.keys)&&
      integer(target.keys.length,1,512),'Invalid keyframed gesture target on '+track.name);
    const rows=Array.from(target.keys,row=>{
      check(fields(row,['at','value'])&&finite(row.at)&&row.at>=0&&row.at<=1,'Gesture target keys use a fraction from zero to one');
      return {time:row.at,value:vector(row.value,track.size,track.name+' target key')};
    });
    const mode=target.interpolation??'linear';
    check(['linear','step'].includes(mode),'Invalid boundary signal keys');
    const components=Array.from({length:track.size},(_,i)=>{
      const tape={times:rows.map(row=>row.time),values:rows.map(row=>row.value[i]),linear:mode==='linear'};
      const error=I.validTape(tape);
      check(error!=='order','Boundary signal keys must be finite and strictly increasing');
      check(error!=='overflow','Boundary signal integral exceeded numeric range');
      return tape;
    });
    function read(u,buffer){
      for(const [i,tape] of components.entries())buffer[i]=I.read(tape,u);
      return buffer;
    }
    tapes.set(read,components);
    return read;
  }

  function windows(items){
    const result=I.windows(items.map(({id,priority,first,last})=>({id,priority,first,last})));
    check(result.overlap<=64,'A gesture channel exceeds 64 overlapping envelopes');
    const rows=result.rows.map(({time,active})=>({time,active:active.map(i=>items[i])}));
    return {rows,overlap:result.overlap};
  }

  function evaluate(track,time,work,contributors){
    const {value,mean,offset,key}=work,{size,base,rows}=track;
    value.set(base);
    const active=rows[I.upper(rows.map(row=>row.time),time)-1]?.active;
    if(!active?.length)return value;
    mean.fill(0);offset.fill(0);
    const states=Array.from(base,n=>I.start(n));
    for(const row of active){
      const spec=envelope(row),gain=I.envelope(spec,time);
      // A read callback can observe the previous priority's committed mix.
      if(states[0].priority!==row.priority){
        for(let i=0;i<size;i++){
          states[i]=I.enter(states[i],row.priority);
          value[i]=numberValue(states[i].value);
        }
        mean.fill(0);offset.fill(0);
      }
      const target=gain.weight===0?null:row.read(gain.u,key);
      for(let i=0;i<size;i++){
        const next=I.blend(states[i],spec,gain.weight,target?.[i]??0);
        states[i]=next;
        mean[i]=numberValue(next.mean);
        offset[i]=numberValue(next.offset);
      }
      if(contributors&&target)contributors.push({id:row.id,priority:row.priority,blend:row.blend,weight:gain.weight,
        phase:gain.phase,target:pack(track,target)});
    }
    for(let i=0;i<size;i++)value[i]=I.apply(states[i]);
    for(let i=0;i<size;i++)check(finite(value[i]),'Gesture mix exceeded numeric range on '+track.name);
    return value;
  }

  function compile(asset){
    check(fields(asset,['format','version','id','revision','rate','channels','gestures'])&&asset.format===format&&
      asset.version===1&&id(asset.id)&&integer(asset.revision,1,Number.MAX_SAFE_INTEGER)&&integer(asset.rate,1,192000)&&
      record(asset.channels)&&integer(Object.keys(asset.channels).length,1,64)&&Object.keys(asset.channels).every(id)&&
      Array.isArray(asset.gestures)&&asset.gestures.length<=1024,'Expected a version 1 gesture score');
    const {rate,channels,gestures}=asset, tracks=Object.entries(channels).map(([name,entry])=>channel(name,entry,rate));
    const names=new Map(tracks.map(track=>[track.name,track])), used=new Set();
    let end=0, keyCount=0, targetCount=0;
    for(const row of gestures){
      const {id:name,channel:lane,start,end:stop,leadIn=0,release=0,priority=0,weight=1,blend='replace',
        curve='smooth',target,targets}=row??{};
      const interval=[start,stop,leadIn,release,priority,weight].every(finite)&&typeof blend==='string'&&typeof curve==='string'&&
        I.interval({start,end:stop,leadIn,release,priority,weight,blend,curve},rate);
      check(fields(row,['id','channel','start','end','leadIn','release','priority','weight','blend','curve','target','targets'])&&
        id(name)&&!used.has(name)&&interval?.valid,'Invalid or repeated gesture '+name);
      const {first,last}=interval;
      check(targets===undefined?names.has(lane)&&target!==undefined:
        lane===undefined&&target===undefined&&record(targets)&&integer(Object.keys(targets).length,1,tracks.length)&&
        Object.keys(targets).every(channel=>names.has(channel)), 'Gesture '+name+' needs named targets on declared channels');
      used.add(name);
      for(const [channel,definition] of targets===undefined?[[lane,target]]:Object.entries(targets)){
        check(++targetCount<=4096,'Gesture score exceeds its channel target budget');
        const track=names.get(channel);
        if(Array.isArray(definition?.keys))keyCount+=definition.keys.length;
        check(keyCount<=16384,'Gesture score exceeds its total target key budget');
        const read=compileTarget(track,definition);
        if(weight>0)track.items.push({id:name,first,last,start,end:stop,leadIn,release,priority,weight,blend,curve,read});
      }
      end=Math.max(end,last);
    }
    let size=0, work=0, sampleWork=0;
    const limited=[];
    for(const track of tracks){
      const {rows,overlap}=windows(track.items);
      track.rows=rows;
      const [width,units,cost]=I.accounting(track.size,overlap,!!track.speed);
      sampleWork+=cost;
      delete track.items;
      if(track.speed){
        track.state=size;
        size+=width;
        work+=units;
        limited.push(track);
      }
    }
    const identity=P.data.freeze({id:asset.id,revision:asset.revision,rate,signature:P.data.hash(JSON.stringify(asset))});
    const info=P.data.freeze({identity,duration:end,channels:Object.fromEntries(tracks.map(track=>{
      const {name,type,base,quantity,min,max,speed,acceleration}=track;
      const limits=Object.fromEntries(Object.entries({min,max,maxSpeed:speed,maxAcceleration:acceleration})
        .filter(([,values])=>values!==null).map(([key,values])=>[key,pack(track,values)]));
      return [name,{type,base:pack(track,base),limits,...(quantity&&{quantity:copy(quantity)})}];
    }))});
    return {tracks,limited,size,work,sampleWork,info};
  }

  const clock=K.procedural.takeTime;
  const checkpointFormat='ink-studio/gesture-score-checkpoint';
  const bounded=(track,i,value)=>I.bound(value,track.min?.[i]??-Infinity,track.max?.[i]??Infinity);
  // Public tracks retain shared read callbacks. A prepared player consumes
  // typed tape descriptions for whole spans without re-entering JS per tick.
  function axesFor(track){
    const items=[...new Set(track.rows.flatMap(row=>row.active))];
    const index=new Map(items.map((item,i)=>[item,i]));
    const times=track.rows.map(row=>row.time),active=track.rows.map(row=>row.active.map(item=>index.get(item)));
    return track.base.map((base,i)=>({
      limits:{base,lo:track.min?.[i]??-Infinity,hi:track.max?.[i]??Infinity,
        step:track.step[i],speed:track.speed[i],alpha:track.alpha[i]},
      times,active,items:items.map(item=>({row:envelope(item),tape:tapes.get(item.read)[i]}))
    }));
  }

  function prepare(asset){
    const spec=compile(asset), {tracks,limited,size,work,sampleWork,info}=spec;
    const {identity}=info, rate=identity.rate;
    const axes=limited.flatMap(axesFor),names=limited.flatMap(track=>track.base.map(()=>track.name));

    function tickAt(time,take){
      let index;
      if(take!==undefined){
        index=clock.index(clock.roundDown(clock.mul(clock.requireFrame(take).start,[BigInt(rate),1n])));
      }else{
        check(finite(time)&&time>=0,'Gesture time must be nonnegative seconds');
        index=I.tickAt(time,rate);
      }
      check(integer(index,0,maxTick),'Gesture time lies outside the score clock');
      return index;
    }

    function requested(time){
      check(finite(time)&&time>=0&&time<=I.seconds(maxTick,rate),'Gesture time lies outside the score clock');
      const work=workspace();
      return Object.fromEntries(tracks.map(track=>{
        const contributors=[], raw=evaluate(track,time,work,contributors), requested=pack(track,raw);
        for(let i=0;i<track.size;i++)raw[i]=bounded(track,i,raw[i]);
        return [track.name,{requested,target:pack(track,raw),contributors}];
      }));
    }

    function open(saved){
      let tick=0;
      const position=new Float64Array(size), waypoint=new Float64Array(size), velocity=new Float64Array(size);
      const scratch=workspace();
      for(const {state,base} of limited){position.set(base,state);waypoint.set(base,state);}

      function advance(end){
        check(integer(end,tick,maxTick),'Gesture player needs a forward score tick');
        check(I.budget(end,tick,work),'Gesture advance exceeds its motion work budget; split it into shorter spans');
        if(end===tick)return tick;
        if(work){
          const state=axes.map((_,i)=>({position:position[i],waypoint:waypoint[i],velocity:velocity[i]}));
          const result=I.advance(axes,state,tick,end,rate);
          if(result.error)throw Error('Gesture '+result.error+' exceeded numeric range on '+names[result.axis]);
          for(const [i,next] of result.state.entries()){
            position[i]=next.position;waypoint[i]=next.waypoint;velocity[i]=next.velocity;
          }
        }
        tick=end;
        return tick;
      }

      function values(){
        const time=I.seconds(tick,rate);
        return Object.fromEntries(tracks.map(track=>{
          if(track.state!==undefined)return [track.name,pack(track,position,track.state)];
          const raw=evaluate(track,time,scratch);
          for(let i=0;i<track.size;i++)raw[i]=bounded(track,i,raw[i]);
          return [track.name,pack(track,raw)];
        }));
      }

      function view(){
        const time=I.seconds(tick,rate), channels=requested(time);
        for(const track of tracks){
          const {name,state,alpha}=track, row=channels[name];
          const target=track.size===1?[row.target]:row.target, unconstrained=track.size===1?[row.requested]:row.requested;
          const flags=target.map((value,i)=>I.flags(value,unconstrained[i],state!==undefined,
            alpha?.[i]??1,position[state+i]??0,waypoint[state+i]??0));
          row.value=state===undefined?row.target:pack(track,position,state);
          if(state!==undefined)row.velocity=pack(track,velocity,state);
          row.limits=track.size===1?flags[0]:flags;
        }
        return {tick,time,channels};
      }

      function snapshot(){
        return {format:checkpointFormat,version:1,score:identity,tick,
          position:Array.from(position),waypoint:Array.from(waypoint),velocity:Array.from(velocity)};
      }

      function restore(saved){
        const isField=row=>Array.isArray(row)&&row.length===size&&Array.from(row).every(finite);
        check(saved?.format===checkpointFormat&&saved.version===1&&equal(saved.score,identity)&&
          integer(saved.tick,0,maxTick)&&[saved.position,saved.waypoint,saved.velocity].every(isField),
          'Incompatible gesture score checkpoint');
        for(const [i,axis] of axes.entries()){
          const state={position:saved.position[i],waypoint:saved.waypoint[i],velocity:saved.velocity[i]};
          check(I.checkpoint(axis.limits,state,saved.tick,rate),'Invalid gesture motion checkpoint on '+names[i]);
        }
        position.set(saved.position);waypoint.set(saved.waypoint);velocity.set(saved.velocity);tick=saved.tick;
      }
      if(saved!==undefined)restore(saved);
      return Object.freeze({advance,values,view,snapshot,restore,position:()=>tick});
    }

    function trace({fromTick,toTick=fromTick,every=1,checkpoint}={}){
      const player=open(checkpoint), from=fromTick??player.position(), to=toTick??from;
      check(integer(from,player.position(),maxTick)&&integer(to,from,maxTick)&&integer(every,1,maxTick),
        'Gesture trace needs ordered ticks and a positive sample stride');
      const ticks=I.trace(from,to,every,sampleWork);
      check(ticks.length&&I.budget(to,player.position(),work),'Gesture trace exceeds its sample, evidence, or motion work budget');
      const frames=ticks.map(tick=>{player.advance(tick);return player.view();});
      return {format:traceFormat,version:1,score:info,frames,checkpoint:player.snapshot()};
    }

    return Object.freeze({info,tickAt,requested,open,trace});
  }

  return {gestureScoreData:{compile,pack,workspace,evaluate},gestureScores:{prepare}};
}
