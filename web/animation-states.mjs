import {numberValue} from './numeric-values.mjs';

const record=v=>v&&typeof v==='object'&&!Array.isArray(v);
const comparisons=new Set(['eq','ne','gt','gte','lt','lte']);
function graphStates(E,states,load){
  const create=load('KIT.anim.keyframeTrack.create');
  return Object.fromEntries(Object.entries(states).map(([id,state])=>{
    if(!record(state)||!record(state.schema)||!Array.isArray(state.keys)||!state.keys.length||
      (state.loop!==undefined&&typeof state.loop!=='boolean'))
      throw new TypeError('State must declare keyframe channels and frames: '+id);
    const track=create(state.schema,state.keys);
    const cues=Array.from(state.cues||[],cue=>{
      if(!Number.isFinite(cue.time)||cue.time<0||cue.time>track.duration||typeof cue.name!=='string')
        throw new TypeError('State cue must have a name and a valid time');
      return cue;
    });
    const ordered=E.order(cues.map(row=>row.time)).map(i=>cues[i]);
    const clip={loop:!!state.loop,duration:track.duration,times:ordered.map(row=>row.time)};
    return [id,{track,schema:state.schema,clip,cues:ordered}];
  }));
}
function sample(I,animation,frame,previous){
  const raw=animation.track.sample(frame.time);
  if(!frame.mix||!previous)return raw;
  const keys=Object.keys(raw);
  const channels=keys.map(key=>{
    const from=previous[key],to=raw[key];
    if(Array.isArray(to))return {mode:'vector',from:Array.isArray(from)?from:[],to};
    const active=Number.isFinite(from)&&Number.isFinite(to);
    return {mode:animation.schema[key],from:active?[from]:[],to:[to]};
  });
  const result=I.blend(channels,frame.amount);
  return Object.fromEntries(keys.map((key,i)=>
    [key,Array.isArray(raw[key])?result[i].map(numberValue):numberValue(result[i][0])]));
}
function emit(out,rows,state,animation){
  for(const {id,time} of rows)out.push({...animation.cues[id],time,state});
}
export function stateGraph(I,E,load){
  return function create(spec){
    const config=load('KIT.procedural.data.clone')(spec);
    const {input={},triggers=[],states,initial,transitions=[]}=config;
    if(!record(input)||!record(states)||!Object.hasOwn(states,initial)||!Array.isArray(triggers)||
      !triggers.every(v=>typeof v==='string')||!Array.isArray(transitions))
      throw new TypeError('Animation state graph needs a valid starting state and properties');
    const slots=new Map(),defaults=Object.entries(input).map(([name,value],id)=>{
      if(typeof value!=='boolean'&&!Number.isFinite(value))throw new TypeError('State input must be numeric or boolean: '+name);
      slots.set(name,id);
      return Number(value);
    });
    // Zero is the unconditional trigger, so an empty string remains a usable name.
    const pulses=new Map(triggers.map((key,i)=>[key,i+1]));
    const animations=graphStates(E,states,load),tags=[],ids=new Map();
    function token(key){
      if(!ids.has(key)){ids.set(key,tags.length);tags.push(key);}
      return ids.get(key);
    }
    const start=token(initial);
    const rules=transitions.map(({from,to,trigger,after=0,blend=0,when=[]})=>{
      if((from!=='*'&&!Object.hasOwn(animations,from))||!Object.hasOwn(animations,to)||
        (trigger!==undefined&&!pulses.has(trigger))||!Number.isFinite(after)||after<0||
        !Number.isFinite(blend)||blend<0||!Array.isArray(when))throw new RangeError('Invalid animation transition');
      const guards=when.map(({property,op='eq',value})=>{
        if(!Object.hasOwn(input,property)||!comparisons.has(String(op))||typeof input[property]!==typeof value)
          throw new TypeError('Invalid state transition condition');
        return {op:String(op),slot:slots.get(String(property)),value:Number(value)};
      });
      return {from:token(from),to:token(to),wild:from==='*',trigger:pulses.get(trigger)??0,after,blend,guards};
    });
    function instantiate(){
      let cursor=I.initial(start),properties=defaults,previous=null;
      const raised=[true,...triggers.map(()=>false)];
      function trigger(name){
        if(!pulses.has(name))throw new RangeError('Unknown state trigger '+name);
        raised[pulses.get(name)]=true;
      }
      function advance(time,changes={}){
        if(!Number.isFinite(time)||time<cursor.now||!record(changes))throw new RangeError('State graph needs nondecreasing time');
        const next=properties.slice();
        for(const [key,value] of Object.entries(changes)){
          if(!slots.has(key)||typeof input[key]!==typeof value||(typeof value==='number'&&!Number.isFinite(value)))
            throw new TypeError('Invalid state property '+key);
          next[slots.get(key)]=Number(value);
        }
        const from=tags[cursor.state],old=animations[from];
        const step=I.advance(cursor,time,old.clip,rules,next,raised);
        if(!step.valid)throw new RangeError('State cue step exceeds its cycle budget');
        const events=[];
        emit(events,step.hits,from,old);
        const state=tags[step.cursor.state],target=animations[state];
        let frame=step.source,transition=null;
        if(step.changed){
          const {blend}=step.cursor;
          previous=blend?sample(I,old,frame,previous):null;
          transition={from,to:state,blend};
          emit(events,I.entry(target.clip,step.cursor),state,target);
          frame=I.frame(step.cursor,target.clip.duration,target.clip.loop);
        }
        cursor=step.cursor;
        properties=next;
        raised.fill(false,1);
        return {state,age:frame.age,values:sample(I,target,frame,previous),events,transition};
      }
      return {advance,trigger,get state(){return tags[cursor.state];}};
    }
    return Object.freeze({spec:load('KIT.procedural.data.freeze')(config),instantiate});
  };
}
