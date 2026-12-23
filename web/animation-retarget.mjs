import {point,axes,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {inspectPoses} from './animation-contacts.mjs';

const supported=new Set(['pos','rot','turn','scale','show']);
const record=value=>value&&typeof value==='object'&&!Array.isArray(value);
const validName=id=>typeof id==='string'&&!!id.trim()&&!(id in Object.prototype);
const vector=(v,n=3)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(Number.isFinite);
const zero=[0,0,0],identity=[1,0,0,0,1,0,0,0,1];
const values=p=>xyz(p).map(numberValue);
const copies=rows=>rows.map(row=>({...row}));

function profileOf(input,load){
  if(typeof input==='string'){
    const profiles=load('KIT.anim.retarget.profiles');
    if(!Object.hasOwn(profiles,input))throw new TypeError('Unknown retarget profile: '+input);
    return profiles[input];
  }
  const {id='custom',root,roles,scaleChains=[]}=input||{};
  if(!validName(id)||!validName(root)||!record(roles)||!Object.hasOwn(roles,root)||roles[root]?.marker||!Array.isArray(scaleChains))
    throw new TypeError('A retarget profile needs roles and a transform root');
  const rules=Object.fromEntries(Object.entries(roles).map(([key,item])=>{
    const {required=false,marker=false,aim}=item??{};
    if(!validName(key)||!record(item)||typeof required!=='boolean'||typeof marker!=='boolean'||
      (aim!==undefined&&(!validName(aim)||!Object.hasOwn(roles,aim)||aim===key)))
      throw new TypeError('Invalid retarget role: '+key);
    return [key,{required:required||key===root,marker,aim}];
  }));
  const chains=Array.from(scaleChains,chain=>{
    if(!Array.isArray(chain)||chain.length<2||new Set(chain).size!==chain.length||
      Array.from(chain).some(key=>!validName(key)||!Object.hasOwn(rules,key)))
      throw new TypeError('A scale chain needs two or more distinct profile roles');
    return chain.slice();
  });
  return {id,root,roles:rules,scaleChains:chains};
}
function readRig(I,spec,profile,slots){
  const {puppet,roles,forward=[0,0,1],up=[0,1,0],unit}=spec??{};
  const basis=vector(forward)&&vector(up)&&I.basis(point(forward),point(up));
  if(!record(puppet?.parts)||(roles!==undefined&&!record(roles))||!basis.valid||
    (unit!==undefined&&(!Number.isFinite(unit)||unit<=0)))
    throw new TypeError('A retarget rig needs puppet parts, independent forward/up axes, and an optional positive unit');
  for(const key of Object.keys(roles??{}))
    if(!slots.has(key))throw new TypeError('Unknown role in '+profile.id+': '+key);
  const missing=[],bindings=new Map(),claimed=new Set();
  const extent=v=>vector(v)&&I.extent(point(v));
  for(const [role,rule] of Object.entries(profile.roles)){
    const entry=roles===undefined?(Object.hasOwn(puppet.parts,role)?role:null):roles[role];
    if(entry==null){missing.push({role,required:rule.required,reason:'unmapped'});continue;}
    const {part,point:p,axis,up,marker=rule.marker}=typeof entry==='string'?{part:entry}:entry;
    if(!validName(part)||(p!==undefined&&!vector(p))||(axis!==undefined&&!extent(axis))||
      (up!==undefined&&!extent(up))||typeof marker!=='boolean'||(rule.required&&marker!==rule.marker))
      throw new TypeError('Invalid retarget binding for '+role);
    const rest=Object.hasOwn(puppet.parts,part)&&puppet.parts[part];
    if(!rest){missing.push({role,part,required:rule.required,reason:'unknown-part'});continue;}
    if(!vector(rest.pivot))throw new TypeError('Invalid puppet rest pivot for '+part);
    if(!marker&&claimed.has(part))throw new TypeError('Two transform roles bind the same part: '+part);
    if(!marker)claimed.add(part);
    bindings.set(role,{part,point:(p??rest.pivot).slice(),axis:axis?.slice(),up:up?.slice(),marker});
  }
  const rows=Array.from(slots.keys(),role=>{
    const b=bindings.get(role);
    return {present:!!b,marker:!!b?.marker,point:point(b?.point??zero),aim:slots.get(profile.roles[role].aim)??slots.size,
      axis:point(b?.axis??zero),authored:!!b?.axis,up:point(b?.up??zero),hint:!!b?.up};
  });
  return {puppet,unit,missing,bindings,rig:I.rig(basis.matrix,rows,slots.get(profile.root))};
}
function connect(I,profile,source,target,clip,travel){
  const names=Object.keys(profile.roles),slots=new Map(names.map((role,index)=>[role,index]));
  const from=readRig(I,source,profile,slots),to=readRig(I,target,profile,slots);
  if((from.unit===undefined)!==(to.unit===undefined))throw new TypeError('Supply a unit for both retarget rigs');
  const chains=profile.scaleChains.map(chain=>chain.map(name=>slots.get(name)));
  const units={source:from.unit??0,target:to.unit??0};
  const alignment=I.align(from.rig,to.rig,chains,units,slots.get(profile.root));
  if(!Number.isFinite(alignment.scale)||alignment.scale<=0)throw new RangeError('Invalid retarget rig scale');
  const roles=[],pairs=[],mapped=new Set(),conflicts=[];
  for(const [index,match] of alignment.matches.entries()){
    if(!match.shared)continue;
    const role=names[index],source=from.bindings.get(role).part,target=to.bindings.get(role).part;
    if(match.conflict)conflicts.push({role,reason:'marker-transform-mismatch'});
    roles.push({role,source,target,driven:match.driven,...(match.driven&&{scale:match.pair.scale})});
    if(match.driven){pairs.push({source,target,pair:match.pair});mapped.add(source);}
  }
  const accepts=track=>mapped.has(track.part)&&supported.has(track.ch);
  const skipped=clip.tracks.filter(track=>!accepts(track)).map(({part,ch})=>({
    part,channel:ch,reason:mapped.has(part)?'unsupported-channel':'unmapped-part'}));
  const incomplete=rig=>rig.missing.some(item=>item.required||item.reason==='unknown-part');
  const status=I.status(pairs.some(row=>row.pair.root),incomplete(from)||incomplete(to),skipped.length,conflicts.length);
  const duration=clip.dur;
  const report=()=>({profile:profile.id,status,duration,travel,travelScale:travel==='unscaled'?1:alignment.scale,
    source:{missing:copies(from.missing)},target:{missing:copies(to.missing)},roles:copies(roles),
    skippedTracks:copies(skipped),conflicts:copies(conflicts)});
  return {from,to,pairs,accepts,status,report,duration,matrix:alignment.matrix,up:alignment.up};
}
function readChannel(I,{source,target,pair},value,near){
  const {pos,rot,turn,scale,show}=value;
  if(pos!==undefined&&!vector(pos))throw new TypeError('Invalid position on '+source);
  if((rot!==undefined&&!vector(rot))||(turn!==undefined&&(!vector(turn,9)||!I.valid_turn(axes(turn)))))
    throw new TypeError('Invalid local rotation on '+source);
  if(scale!==undefined&&!Number.isFinite(scale)&&!vector(scale))throw new TypeError('Invalid scale on '+source);
  if(show!==undefined&&!Number.isFinite(show))throw new TypeError('Invalid visibility on '+source);
  const reference=near?.[target],scaled=Array.isArray(scale);
  return {target,show,scale,channel:{pair,position:point(pos??zero),moved:pos!==undefined,
    rotation:point(rot??zero),rotated:!!rot,turn:axes(turn??identity),turned:!!turn,
    scale:point(scaled?scale:zero),scaled,near:point(reference??zero),prior:!!reference}};
}
function remap(I,link,mode,pose,near){
  const rows=[];
  for(const row of link.pairs){
    const value=pose[row.source];
    if(value)rows.push(readChannel(I,row,value,near));
  }
  const aligned=I.pose(rows.map(row=>row.channel),link.matrix,link.up,mode),result={};
  for(const [index,{target,channel,scale,show}] of rows.entries()){
    const row=aligned[index],out={};
    if(channel.moved)out.pos=values(row.position);
    if(channel.rotated||channel.turned)out.rot=values(row.rotation);
    if(scale!==undefined)out.scale=channel.scaled?values(row.scale):scale;
    if(show!==undefined)out.show=show;
    if(Object.keys(out).length)result[target]=out;
  }
  return result;
}
function measure(rig,pose){
  if(typeof rig.puppet.solve!=='function'||typeof rig.puppet.point!=='function')
    throw new TypeError('Landmark measurement needs native puppets');
  return inspectPoses(rig.puppet,solve=>{
    const actor=solve(pose);
    return Object.fromEntries(Array.from(rig.bindings,([role,b])=>[role,actor.point(b.part,b.point)]));
  });
}
function schedule(I,E,link,clip,fps){
  const clock=typeof fps==='number'&&I.clock(link.duration,fps);
  if(!clock.valid)throw new RangeError('Retarget bake needs 1–240 fps and at most 7200 frame intervals');
  const times=new Set(clock.times),jumps=new Set();
  for(const track of clip.tracks){
    if(!link.accepts(track))continue;
    for(const [index,key] of (track.keys??[]).entries()){
      const t=key.t??key.time,previous=track.keys[index-1];
      if(!Number.isFinite(t)||t<0||t>link.duration)continue;
      times.add(t);
      if(!previous)continue;
      const from=previous.t??previous.time,step=(previous.ease??previous.easing)==='step';
      const start=previous.v??previous.value,end=key.v??key.value;
      const rotation=track.ch==='rot'&&vector(start)&&vector(end);
      if(step||rotation){
        const edge=I.edge(+from,t,step,rotation,point(rotation?start:zero),point(rotation?end:zero));
        if(!edge.valid)throw new RangeError('Retarget bake exceeds the rotation sample budget');
        for(const at of edge.times){times.add(at);if(edge.jump)jumps.add(at);}
      }
      if(times.size>8192)throw new RangeError('Retarget bake exceeds the frame budget');
    }
  }
  if(!I.key_budget(times.size,link.pairs.length))throw new RangeError('Retarget bake exceeds the key budget');
  const rows=Array.from(times);
  return {frames:E.order(rows).map(i=>rows[i]),jumps};
}
function compress(I,keys){
  const vector=Array.isArray(keys[0][1]),first=vector?keys[0][1]:[keys[0][1]];
  for(let start=1;start<keys.length;start+=256){
    const page=keys.slice(start,start+256);
    if(page.some(([,value])=>Array.isArray(value)!==vector))return keys;
    if(!I.constant(first,page.map(([,value])=>vector?value:[value])))return keys;
  }
  return [keys[0]];
}
function tracks(I,sample,frames,jumps){
  const prior={},channels=new Map(),out=[];
  for(const time of frames){
    const pose=sample(time,prior);
    for(const [part,values] of Object.entries(pose)){
      if(values.rot)prior[part]=values.rot;
      if(!channels.has(part))channels.set(part,new Map());
      const byChannel=channels.get(part);
      for(const [ch,value] of Object.entries(values)){
        if(!byChannel.has(ch))byChannel.set(ch,[]);
        byChannel.get(ch).push([time,value,ch==='show'||jumps.has(time)?'step':'linear']);
      }
    }
  }
  for(const [part,entries] of channels)for(const [ch,keys] of entries)
    out.push({part,ch,keys:compress(I,keys)});
  return out;
}
export function retarget(I,E,A,load){
  return function create({clip,source,target,profile:definition='biped',travel='scaled'}={}){
    const profile=profileOf(definition,load);
    if(typeof clip?.sample!=='function'||!Array.isArray(clip.tracks)||!Number.isFinite(clip.dur)||clip.dur<=0||
      !['scaled','unscaled','in-place'].includes(travel))throw new TypeError('Retargeting needs a native Ink clip and a valid travel mode');
    const link=connect(I,profile,source,target,clip,travel),{duration,status,report}=link;
    function sample(time,near){
      if(status==='unsupported')throw new Error('Retargeting needs a mapped root on both puppets');
      if(!Number.isFinite(time))throw new TypeError('Retarget sample time must be finite');
      const pose=clip.sample(I.time(time,duration),{},{sourceTime:true});
      return remap(I,link,travel,pose,near);
    }
    function landmarks(time){
      const targetPose=sample(time),t=I.time(time,duration);
      return {time:t,source:measure(link.from,clip.sample(t,{},{sourceTime:true})),target:measure(link.to,targetPose)};
    }
    function bake({fps=clip.fps??30,id=clip.id,name=clip.name}={}){
      const {frames,jumps}=schedule(I,E,link,clip,fps);
      const definition={...(id!==undefined&&{id}),...(name!==undefined&&{name}),dur:duration,fps,loop:!!clip.loop,
        tracks:tracks(I,sample,frames,jumps),cues:structuredClone(clip.cues??[]),
        ...(clip.animationEvents?.length&&{events:structuredClone(clip.animationEvents)})};
      return {definition,clip:A.clip(definition),frames:frames.length};
    }
    return Object.freeze({duration,status,report,sample:time=>sample(time),landmarks,bake});
  };
}
