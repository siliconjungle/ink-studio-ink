import {numberValue} from './numeric-values.mjs';

const record=v=>v&&typeof v==='object'&&!Array.isArray(v);
const named=v=>typeof v==='string'&&v.trim()&&!(v in Object.prototype);
const arrays=(object,fn)=>Object.fromEntries(Object.entries(object).map(([key,v])=>[key,fn(v,key)]));
const copy=pose=>arrays(pose,channels=>arrays(channels,v=>Array.isArray(v)?v.slice():v));
const value=v=>v===undefined?{kind:0,values:[]}:Array.isArray(v)?{kind:2,values:v}:{kind:1,values:[v]};
const unpack=(values,vector)=>vector?values.map(numberValue):numberValue(values[0]);
function eachChannel(poses,visit){
  for(const part of new Set(poses.flatMap(Object.keys))){
    for(const channel of new Set(poses.flatMap(p=>Object.keys(p[part]||{}))))
      visit(part,channel,poses.map(p=>value(p[part]?.[channel])));
  }
}
function consistent(result,key){
  if(!result.valid)throw new TypeError('Inconsistent pose channel: '+key);
}

export function blocking(I,R,A,load){
  const unit=v=>Number.isFinite(v)&&R.blocking_weight(v);
  function freeze(pose){
    if(!record(pose))throw new TypeError('A pose must contain named parts');
    return Object.freeze(arrays(pose,(channels,part)=>{
      if(!named(part)||!record(channels))throw new TypeError('Invalid pose part: '+part);
      return Object.freeze(arrays(channels,(v,key)=>{
        const array=Array.isArray(v);
        if(!named(key)||!I.valid(key,array?v.length:1,array)||!(array?Array.from(v).every(Number.isFinite):Number.isFinite(v)))
          throw new TypeError('Invalid pose channel: '+part+'.'+key);
        return array?Object.freeze(v.slice()):v;
      }));
    }));
  }
  function between(a,b,w){
    const result={};
    eachChannel([a,b],(part,key,[from,to])=>{
      const mixed=I.between(key,from,to,w);
      consistent(mixed,key);
      A.put(result,part,key,unpack(mixed.values,mixed.vector));
    });
    return result;
  }
  function shelf({poses=[],pairs=[]}={}){
    const opposite=new Map(),assets=new Map();
    for(const pair of pairs){
      if(!Array.isArray(pair)||pair.length!==2||!pair.every(named)||pair[0]===pair[1]||pair.some(key=>opposite.has(key)))
        throw new TypeError('Mirror pairs must contain two distinct parts used once');
      opposite.set(pair[0],pair[1]);
      opposite.set(pair[1],pair[0]);
    }
    function save(id,pose,{name=id}={}){
      if(!named(id)||typeof name!=='string'||!name.trim())throw new TypeError('A saved pose needs an ID and name');
      const asset=Object.freeze({id,name,pose:freeze(pose)});
      assets.set(id,asset);
      return asset;
    }
    for(const asset of poses){
      if(assets.has(asset.id))throw new Error('Duplicate saved pose: '+asset.id);
      save(asset.id,asset.pose,asset);
    }
    function get(id){
      if(!assets.has(id))throw new Error('Unknown saved pose: '+id);
      return assets.get(id);
    }
    function reflect(saved){
      return Object.fromEntries(Object.entries(saved).map(([part,channels])=>[opposite.get(part)??part,
        arrays(channels,(v,key)=>unpack(I.mirror(key,value(v).values),Array.isArray(v)))]));
    }
    function apply(id,{base={},parts,weight=1,mirror=false}={}){
      if(!unit(weight))throw new RangeError('Pose weight must be between zero and one');
      base=freeze(base);
      const saved=get(id).pose,target=mirror?reflect(saved):saved;
      if(parts!==undefined&&(!Array.isArray(parts)||!parts.length||
          parts.some(key=>!named(key)||!Object.hasOwn(base,key)&&!Object.hasOwn(target,key))))
        throw new TypeError('Pose scope must name one or more destination parts');
      if(weight===0)return copy(base);
      if(!parts)return weight===1?copy(target):between(base,target,weight);
      const scope=pose=>Object.fromEntries(parts.filter(p=>Object.hasOwn(pose,p)).map(p=>[p,pose[p]]));
      const result=copy(base);
      for(const p of parts)delete result[p];
      return Object.assign(result,weight===1?copy(scope(target)):between(scope(base),scope(target),weight));
    }
    return Object.freeze({save,get,apply,list:()=>[...assets.values()],remove:id=>assets.delete(id)});
  }
  function create(store,{keys,duration,fps=30}={}){
    if(!Array.isArray(keys)||!keys.length||!Number.isFinite(fps)||fps<=0)
      throw new TypeError('Pose blocking needs keys and a valid playback rate');
    const input=Array.from(keys,key=>{
      if(!record(key)||!Number.isFinite(key.time)||key.time<0||
        (key.name!==undefined&&(typeof key.name!=='string'||!key.name.trim()))||
        (key.ease!==undefined&&!load('KIT.anim.EASES').includes(key.ease)))throw new TypeError('Invalid pose landmark');
      const {time,name,ease='smooth'}=key;
      if(key.pose!==undefined){
        if(key.bias!==undefined)throw new TypeError('Only a breakdown can have a pose bias');
        const asset=store.get(key.pose);
        return {time,name:name??asset.name,kind:'pose',id:asset.id,pose:asset.pose,ease};
      }
      if(!unit(key.bias))throw new RangeError('Breakdown bias must be between zero and one');
      return {time,name:name??'Breakdown',kind:'breakdown',bias:key.bias,ease};
    });
    const plan=I.plan(input.map(row=>({time:row.time,pose:!!row.pose})));
    if(!plan.valid)throw new Error('Pose landmarks need unique times and breakdowns must be between story poses');
    const frames=plan.markers.map(row=>input[row.id]),end=frames.at(-1).time,dur=duration??(end||1);
    if(!Number.isFinite(dur)||dur<=0||dur<end)throw new RangeError('Duration must include every pose landmark');
    for(const [i,{left,right}] of plan.markers.entries()){
      const frame=frames[i];
      if(frame.kind==='breakdown')frame.pose=between(frames[left].pose,frames[right].pose,frame.bias);
    }
    const tracks=[];
    eachChannel(frames.map(frame=>frame.pose),(part,ch,values)=>{
      const track=I.track(ch,values);
      consistent(track,ch);
      const keys=frames.map(({time,ease},i)=>[time,unpack(track.values[i],track.vector),ease]);
      tracks.push({part,ch,keys});
    });
    const clip=A.clip({dur,fps,tracks});
    const held=A.clip({dur,fps,tracks:tracks.map(t=>({...t,keys:t.keys.map(([time,v])=>[time,v,'step'])}))});
    const markers=frames.map(({time,name,kind,id,bias})=>Object.freeze({time,name,kind,...(kind==='pose'?{id}:{bias})}));
    return Object.freeze({clip,held,markers:Object.freeze(markers)});
  }
  function heldClip(clip){
    const times=I.times((clip.tracks??[]).flatMap(t=>(t.keys??[]).map(k=>k.t??k.time)));
    return Object.freeze({sample(time,out){return clip.sample(I.held(times,+time),out,{sourceTime:true});}});
  }
  return {shelf,create,heldClip};
}
