import {numberValue} from './numeric-values.mjs';

const ops={number:['eq','ne','gt','ge','lt','le'],boolean:['eq','ne'],trigger:['fired']};
const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
const validInput=(type,value)=>type==='boolean'?typeof value==='boolean':Number.isFinite(value);
const failures=['','Animation graph exceeds its event or transition budget','Animation graph exceeds its event budget',
  'Animation graph exceeds its transition budget','Animation event cycle exceeds timing precision'];
const empty={duration:1,speed:1,span:Infinity,loop:false,cues:[]};

// IDs and payloads can be user-owned objects in legacy machines. Only
// integer references cross the boundary. Rule identities persist if the
// editor reorders a transition during a cross-fade.
function catalog(first){
  const values=[first],ids=new Map([[first,0]]);
  function id(value){
    if(ids.has(value))return ids.get(value);
    const key=values.length;
    values.push(value);
    if(!Number.isNaN(value))ids.set(value,key);
    return key;
  }
  return {id,values};
}
function normalize(m){
  for(const layer of m.layers){
    if(layer.enabled===undefined)layer.enabled=true;
    for(const s of layer.states){
      if(s.speed===undefined)s.speed=1;
      if(!s.playback)s.playback='clip';
    }
    if(!layer.transitions)layer.transitions=[];
    layer.transitions.forEach((t,index)=>{
      if(!t.id)t.id=layer.id+'-t'+index;
      if(t.enabled===undefined)t.enabled=true;
      if(t.duration===undefined)t.duration=.15;
      if(!t.easing)t.easing='smooth';
      if(t.exitTime===undefined)t.exitTime=null;
      if(!t.conditions)t.conditions=[];
    });
  }
  return m.eventBindings!==undefined||m.layers.some(l=>
    l.states.some(s=>s.clip?.animationEvents?.length)||l.transitions.some(t=>t.on!==undefined));
}
function validate(m,events,lanes){
  const inputs=new Map((m.inputs??[]).map(i=>[i.id,i]));
  if(inputs.size!==(m.inputs?.length??0)||[...inputs.values()].some(i=>!events.nameOK(i.id)||
    !Object.hasOwn(ops,i.type)||i.type!=='trigger'&&!validInput(i.type,i.value)))
    throw TypeError('Animation graph needs unique, typed inputs');
  function condition(c){
    const i=inputs.get(c?.input);
    return i&&ops[i.type].includes(c.op)&&(i.type==='trigger'||validInput(i.type,c.value));
  }
  if(m.layers.some(l=>!events.nameOK(l.id))||new Set(m.layers.map(l=>l.id)).size!==m.layers.length)
    throw TypeError('Animation graph layers need unique IDs');
  for(const layer of m.layers){
    const names=new Set(layer.states.map(s=>s.id));
    if(!names.has(layer.entry)||names.has('exit')||names.size!==layer.states.length||
       layer.states.some(s=>!events.nameOK(s.id)||!Number.isFinite(s.speed))||
       layer.transitions.some(t=>!(names.has(t.from)||t.from==='any')||!(names.has(t.to)||t.to==='exit')||
         !Number.isFinite(t.duration)||t.duration<0||t.exitTime!==null&&(!Number.isFinite(t.exitTime)||t.exitTime<0)||
         t.on!==undefined&&!events.nameOK(t.on)||!Array.isArray(t.conditions)||Array.from(t.conditions).some(c=>!condition(c))))
      throw TypeError('Invalid animation event state or transition in '+layer.id);
    for(const s of layer.states)if(s.clip)lanes.set(s,events.track(s.clip,s));
  }
}
function runtime(I,layer){
  const states=catalog('exit');
  const run=I.initial(states.id(layer.entry));
  return {states,run,names:catalog(undefined),rules:catalog(null),labels:catalog(null)};
}
function encode(layer,runtime,values,lanes){
  if(!layer.enabled)return {clips:[],rules:[]};
  const {states,names,rules,labels}=runtime;
  const tokens=catalog(false);
  tokens.id(true);
  const test=c=>{
    const value=values.get(c.input),other=c.value;
    const actual=tokens.id(value),expected=tokens.id(other);
    let a=0,b=0;
    if(['gt','ge','lt','le'].includes(c.op)){
      if(typeof value==='string'&&typeof other==='string'){
        // Numeric ranks preserve ECMAScript's UTF-16 lexical ordering.
        const sorted=[value,other].sort();
        a=sorted.indexOf(value);
        b=sorted.indexOf(other);
      }else{
        a=Number(value);
        b=Number(other);
      }
    }
    return {op:typeof c.op==='string'?c.op:'',actual,expected,value:a,threshold:b};
  };
  const transitions=layer.transitions.map(t=>({
    id:rules.id(t),label:labels.id(t.id),origin:states.id(t.from),target:states.id(t.to),wildcard:t.from==='any',
    enabled:!!t.enabled,duration:+t.duration,smooth:t.easing==='smooth',hasGate:t.exitTime!==null,
    exitTime:+t.exitTime,on:names.id(t.on),conditions:t.conditions.map(test)
  }));
  const clips=[];
  for(const s of layer.states){
    const key=states.id(s.id),lane=lanes.get(s);
    if(clips[key])continue;
    clips[key]={duration:s.clip?+s.clip.dur:1,speed:+s.speed,span:lane?.span??Infinity,loop:!!lane?.loop,
      cues:lane?lane.rows.map(({event,at})=>({name:names.id(event.name),at})):[]};
  }
  return {clips:Array.from({length:states.values.length},(_,i)=>clips[i]??empty),rules:transitions};
}
function describe(event,layer,runtime,timed,lanes){
  const id=layer.id,state=runtime.states.values[event.state],time=numberValue(event.time);
  const at=timed?{time}:{};
  if(event.kind===1)return {type:'transition',layer:id,transition:runtime.labels.values[event.transition],
    from:runtime.states.values[event.prior],to:state,...at};
  if(event.kind!==0)return {type:event.kind===3?'exit':'state',layer:id,state,...at};
  const source=layer.states.find(s=>s.id===state);
  const {id:key,name,time:sourceTime,data}=lanes.get(source).rows[event.index].event;
  return {type:'animation',id:key,name,time,sourceTime,cycle:event.cycle,layer:id,state,
    clip:source.clip.id??null,...(data!==undefined&&{data})};
}
function route(E,anim,plan,events,previous,end,load){
  const contacts=new Set(previous.contacts),effects=previous.effects.filter(cue=>E.active(cue.time,cue.duration,end));
  const ordered=[],budget=E.budget();
  for(const index of E.order(events.map(row=>row.time))){
    const event=events[index];
    ordered.push(event);
    if(event.type!=='animation')continue;
    for(const response of plan.routes.get(event.name)??[]){
      const {type,effect,settings,...detail}=response;
      if(type==='contact'){
        if(detail.action==='plant')contacts.add(detail.contact);
        else contacts.delete(detail.contact);
      }
      const cue=type==='effect'?anim.cue(event.id,effect,event.time,settings):null;
      if(cue&&E.active(cue.time,cue.duration,end))effects.push(cue);
      ordered.push({type,...detail,...(cue&&{effect,cue}),event:event.name,time:event.time,
        layer:event.layer,state:event.state,eventId:event.id});
      if(ordered.length>budget||effects.length>budget)throw RangeError('Animation graph exceeds its active response budget');
    }
  }
  return {contacts,effects,events:load('KIT.procedural.data').freeze(ordered),time:end};
}
function layerFrame(I,layer,runtime,timed,lanes){
  const {run,states,labels}=runtime,b=run.blend;
  const [left,right]=I.weights(b).map(numberValue);
  function sample(token,elapsed,weight){
    const state=states.values[token],s=layer.states.find(item=>item.id===state);
    if(!s?.clip)return null;
    const loop=s.playback==='loop'||s.playback==='clip'&&s.clip.loop;
    const time=timed?lanes.get(s).sample(elapsed):numberValue(I.sample_time(elapsed,+s.speed,!!loop,s.clip.dur));
    return {state,clip:s.clip,time,weight};
  }
  const elapsed=numberValue(run.elapsed);
  return {id:layer.id,state:states.values[run.state],elapsed,transition:labels.values[b.id],
    samples:[b.id?sample(b.source,numberValue(b.elapsed),left):null,sample(run.state,elapsed,right)].filter(Boolean)};
}
function pose(I,anim,layers,timed,out){
  for(const key in out)delete out[key];
  for(const layer of layers){
    const samples=layer.samples.map(({clip,time,weight})=>({weight,pose:clip.sample(time,{},timed?{sourceTime:true}:undefined)}));
    const names=new Set(samples.flatMap(s=>Object.keys(s.pose)));
    for(const part of names){
      const dst=out[part]||(out[part]={});
      for(const ch of new Set(samples.flatMap(s=>Object.keys(s.pose[part]||{})))){
        const have=samples.filter(s=>s.pose[part]&&s.pose[part][ch]!==undefined);
        const like=have[0].pose[part][ch],array=Array.isArray(like);
        if(!array&&typeof like!=='number'){
          dst[ch]=have.at(-1).pose[part][ch];
          continue;
        }
        const vector=value=>array?like.map((_,i)=>Number(value[i])):[Number(value)];
        const base=dst[ch]===undefined?new Array(array?like.length:1).fill(anim.multiplies(ch)?1:0):vector(dst[ch]);
        const channels=have.map(s=>({weight:s.weight,values:vector(s.pose[part][ch])}));
        const result=I.combine(channels,base,timed&&ch==='rot'&&array).map(numberValue);
        dst[ch]=array?result:result[0];
      }
    }
  }
  return out;
}

export function animationMachine(I,E,anim,events,load){
  function machine(definition){
    const timed=normalize(definition),plan=timed?events.responses(definition.eventBindings):null;
    const lanes=new Map(),values=new Map(),runtimes=new Map();
    if(timed)validate(definition,events,lanes);
    let output;
    const api={
      definition,
      reset(){
        values.clear();
        for(const i of definition.inputs||[])values.set(i.id,i.type==='trigger'?false:i.value);
        runtimes.clear();
        output={time:0,contacts:new Set(),effects:[],events:[]};
        for(const layer of definition.layers){
          runtimes.set(layer.id,runtime(I,layer));
          if(layer.enabled)output.events.push({type:'state',layer:layer.id,state:layer.entry,...(timed&&{time:0})});
        }
        return api.frame();
      },
      set(id,value){
        const input=(definition.inputs||[]).find(i=>i.id===id);
        if(!input||input.type==='trigger')throw Error('machine: not a settable input '+id);
        if(timed&&!validInput(input.type,value))throw TypeError('Invalid animation graph input '+id);
        values.set(id,value);
        return api;
      },
      get:id=>values.get(id),
      fire(id){
        if(!(definition.inputs||[]).some(i=>i.id===id&&i.type==='trigger'))throw Error('machine: not a trigger '+id);
        values.set(id,true);
        return api;
      },
      advance(dt=0){
        const start=output.time;
        const interval=timed&&typeof dt==='number'?I.interval(start,dt):null;
        if(timed&&!interval?.valid)throw RangeError('Animation graph needs a finite nonnegative step');
        const end=interval?.end??0,rows=[],staged=[];
        // Each layer returns a complete candidate run. Commit the group
        // only after every transition, event and response budget succeeds.
        for(const layer of definition.layers){
          const state=runtimes.get(layer.id);
          const source=encode(layer,state,values,lanes);
          const next=I.step(source,state.run,timed,!!layer.enabled,dt||0,{start,end,emitted:rows.length});
          if(next.status)throw RangeError(failures[next.status]);
          for(const event of next.events)rows.push(describe(event,layer,state,timed,lanes));
          staged.push([state,next.run]);
        }
        output=timed?route(E,anim,plan,rows,output,end,load):{...output,events:rows};
        for(const [state,run] of staged)state.run=run;
        for(const i of definition.inputs||[])if(i.type==='trigger')values.set(i.id,false);
        return api.frame();
      },
      state(layer){
        const {states,run}=runtimes.get(layer||definition.layers[0].id);
        return states.values[run.state];
      },
      bind(options){
        if(!timed)throw TypeError('Use named events or event bindings to bind an animation machine');
        return events.bind(api,plan.contacts,options);
      },
      frame(){
        const {time,effects,contacts}=output;
        return {inputs:Object.fromEntries(values),events:output.events.slice(),
          ...(timed&&{time,contacts:[...contacts],presentation:anim.present({cues:effects},time)}),
          layers:definition.layers.filter(l=>l.enabled).map(l=>layerFrame(I,l,runtimes.get(l.id),timed,lanes))};
      },
      pose(out){return pose(I,anim,api.frame().layers,timed,out||{});}
    };
    api.reset();
    return api;
  }
  function create(input){
    const config=load('KIT.procedural.data').clone(input);
    if(!record(config)||!record(config.clips)||!Array.isArray(config.layers)||!config.layers.length||
       config.layers.some(l=>!record(l)||!Array.isArray(l.states)||!l.states.length))
      throw TypeError('An animation graph needs a clip catalog and layers with states');
    const clips=new Map(Object.entries(config.clips).map(([id,def])=>{
      if(!events.nameOK(id)||!record(def))throw TypeError('Invalid animation clip '+id);
      return [id,anim.clip({...def,id})];
    }));
    for(const layer of config.layers)for(const state of layer.states){
      if(!record(state))throw TypeError('Invalid animation graph state');
      if(state.clip===undefined)continue;
      if(!clips.has(state.clip))throw Error('Unknown animation clip: '+state.clip);
      state.clip=clips.get(state.clip);
    }
    return machine({...config,eventBindings:config.eventBindings??{}});
  }
  return {machine,create};
}
