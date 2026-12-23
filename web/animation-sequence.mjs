import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {inspectPoses} from './animation-contacts.mjs';

const zero=[0,0,0],alignments=['source','root','foot'];
const named=s=>typeof s==='string'&&!!s.trim()&&!(s in Object.prototype);
const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const timing=s=>({first:s.in,last:s.out,duration:s.duration,ease:s.ease,start:s.start??0,end:s.end??0});
const equal=(a,b)=>!!a&&!!b&&['id','clip','in','out','duration','ease'].every(k=>a[k]===b[k]);
const samplePose=(clip,t)=>clip.sample(t,{},{sourceTime:true});

function channels(left,right,root){
  const rows=[],poses=[left.pose,left.near,right.pose,right.near];
  for(const part of new Set([...Object.keys(left.pose),...Object.keys(right.pose)])){
    for(const name of ['pos','rot','scale','stretch']){
      const input=poses.map(pose=>pose[part]?.[name]);
      if(input.every(v=>v===undefined))continue;
      const width=input.find(Array.isArray)?.length??1;
      if(input.some(v=>v!=null&&(Array.isArray(v)?v.length!==width||!v.every(Number.isFinite):!Number.isFinite(v))))continue;
      rows.push({name,root:part===root,width,values:input.map(v=>v==null?[]:Array.isArray(v)?v:[v])});
    }
  }
  return rows;
}
function metadata(I,step,source,clip,known,markers,keys,cues){
  const table=timing(step),common={step:step.id,clip:step.clip};
  // Preserve exact key identity at the inverse of a nonlinear timing curve.
  // Transferring a bounded page also avoids a second full copy of long tracks.
  function map(rows,kind,copy){
    for(let start=0;start<rows.length;start+=256){
      const input=rows.slice(start,start+256).map(raw=>{
        const event=kind==='cue'&&Array.isArray(raw)?{time:raw[0],id:raw[1]}:raw;
        const time=kind==='key'?event.t??event.time:event?.time;
        const span=kind==='cue'&&Number.isFinite(event?.duration)&&event.duration>=0?event.duration:-1;
        return {event,time,span};
      });
      const times=I.map_times(table,input.map(row=>({time:+row.time,span:row.span})));
      for(const [i,{event,time:sourceTime}] of input.entries()){
        const {inside,time,duration}=times[i];
        if(!inside||kind==='cue'&&event.enabled===false)continue;
        if(kind!=='cue')known.set(time,sourceTime);
        copy(event,{...common,sourceTime,time},duration);
      }
    }
  }
  map(source.markers??[],'marker',(event,info)=>markers.push(Object.freeze({...event,...info})));
  for(const t of clip.tracks)map(t.keys??[],'key',(_,info)=>keys.push(Object.freeze({...info,part:t.part,channel:t.ch})));
  const append=(event,info,duration)=>cues.push(Object.freeze({...event,...(duration>=0&&{duration}),...info}));
  map(clip.cues,'cue',append);
  map(clip.animationEvents??[],'cue',append);
}
function changedRange(I,start,end,duration,focus,previous=duration){
  const range=I.section(start,end,duration,previous);
  return Object.freeze({...range,focus,timeAt(elapsed){
    if(!Number.isFinite(elapsed))throw new TypeError('Changed-section time must be finite');
    return numberValue(I.loop_time(range.start,range.duration,elapsed));
  }});
}
function cutSuggestion(I,instances,handoffs,placement,index,radius,fps,getClip,trim,edge,handoff){
  if(!Number.isInteger(index)||!handoffs[index]||!Number.isInteger(radius)||radius<1||radius>12)
    throw new RangeError('A cut suggestion needs a valid handoff and frame radius');
  const left=instances[index],right=instances[index+1],current=handoffs[index];
  const prior=placement==='foot'&&index>0?instances[index-1]:null;
  const priorEdge=prior?edge(prior,true,true):null;
  function options(step,outgoing){
    const clip=getClip(step.clip),rate=clip.fps>0&&Number.isFinite(clip.fps)?clip.fps:fps;
    return I.candidates(timing(step),clip.dur,rate,radius,outgoing).map(({time,frames})=>{
      const candidate=trim(step,{[outgoing?'out':'in']:time});
      const offset=prior&&outgoing?handoff(priorEdge,edge(candidate,false,true),prior.offset,placement).offset:step.offset;
      return {frames,offset,step:candidate,edge:edge(candidate,outgoing,placement==='foot')};
    });
  }
  const from=options(left,true),to=options(right,false);
  let best;
  for(const a of from)for(const b of to){
    if(!a.frames&&!b.frames)continue;
    const {score}=handoff(a.edge,b.edge,a.offset,placement);
    const {valid,cost,gain,improvement}=I.choice(a.frames,b.frames,score,current.score,best?.gain??0,best?.cost??0);
    if(valid)best={index,from:left.id,to:right.id,out:a.step.out,in:b.step.in,sourceFrames:a.frames,targetFrames:b.frames,
      score,currentScore:current.score,improvement,cost,gain};
  }
  return best?Object.freeze(best):null;
}

export function sequences(I,E,A,story,load){
  return function create({clips,steps,root,alignment='source',puppet,feet=[],height=1,fps=24,ground=()=>0}={}){
    if(!clips||typeof clips!=='object'||!alignments.includes(alignment)||!Number.isFinite(height)||height<=0||
      !Number.isInteger(fps)||fps<6||fps>120||!Array.isArray(feet)||feet.length>8||typeof ground!=='function')
      throw new TypeError('A sequence needs native clips, a valid sample rate and reference height');
    if(root!==undefined&&!named(root)||(alignment!=='source'||feet.length)&&!root||
        puppet&&root&&(!Object.hasOwn(puppet.parts,root)||puppet.parts[root].parent))
      throw new TypeError('Root placement needs a top-level position part');
    const library=new Map(Object.entries(clips)),holds=new Map(),soleIds=new Set();
    const soles=Array.from(feet,foot=>{
      let part=puppet?.parts?.[foot?.part];
      while(part?.parent&&part.name!==root)part=puppet.parts[part.parent];
      if(typeof puppet?.solve!=='function'||typeof puppet.point!=='function'||!named(foot?.id)||
          soleIds.has(foot.id)||part?.name!==root||!vector(foot.point))
        throw new TypeError('A sole needs a unique ID, a rest point, and a part under the root');
      soleIds.add(foot.id);
      return {...foot,point:foot.point.slice()};
    });
    function getClip(id){
      const source=library.get(id),clip=source?.clip??source;
      if(typeof clip?.sample!=='function'||!Array.isArray(clip.tracks)||!Array.isArray(clip.cues)||
        !Number.isFinite(clip.dur)||clip.dur<=0||source!==clip&&(typeof source.held?.sample!=='function'||!Array.isArray(source.markers)))
        throw new TypeError('Unknown or invalid clip: '+id);
      return clip;
    }
    function getHeld(id){
      if(!holds.has(id))holds.set(id,library.get(id).held??story.heldClip(getClip(id)));
      return holds.get(id);
    }
    function normalize(spec){
      if(!named(spec?.id)||!named(spec.clip))throw new TypeError('A clip instance needs an ID and source clip');
      const clip=getClip(spec.clip),from=spec.in??0,to=spec.out??clip.dur;
      const duration=spec.duration??I.span(+from,+to);
      const ease=spec.ease??'linear';
      if(![from,to,duration].every(Number.isFinite)||!I.valid(from,to,duration,clip.dur)||
        !load('KIT.anim.sequence.eases').includes(ease))throw new RangeError('Invalid trim, duration, or timing curve for '+spec.id);
      return {id:spec.id,clip:spec.clip,in:from,out:to,duration,ease};
    }
    function trim(step,patch){
      const from=patch.in??step.in,to=patch.out??step.out;
      const duration=patch.duration??I.trimmed(timing(step),+from,+to);
      return normalize({...step,...patch,id:step.id,clip:step.clip,in:from,out:to,duration});
    }
    function rootAt(pose){
      const v=root?pose[root]?.pos:undefined;
      if(v!==undefined&&!vector(v))throw new TypeError('Root position needs a finite XYZ vector');
      return v??zero;
    }
    function edge(step,outgoing,takeFeet){
      const clip=getClip(step.clip),sample=I.edge(timing(step),outgoing,takeFeet&&!!soles.length,fps);
      const pose=samplePose(clip,sample.pose),near=samplePose(clip,sample.near),feet=new Map();
      if(sample.samples.length){
        for(const sole of soles)feet.set(sole.id,[]);
        inspectPoses(puppet,solve=>{
          for(const [i,t] of sample.samples.entries()){
            const rig=solve(i?samplePose(clip,t):pose);
            for(const sole of soles)feet.get(sole.id).push(rig.point(sole.part,sole.point));
          }
        });
      }
      return {pose,near,feet,dt:sample.dt,root:rootAt(pose)};
    }
    function planted(points,offset){
      const anchor=I.translate(point(points[0]),offset);
      for(const p of points){
        const q=I.translate(point(p),offset),floor=ground(q.x,q.z);
        if(!Number.isFinite(floor)||!I.planted(q,anchor,floor,height))return null;
      }
      return anchor;
    }
    function handoff(a,b,offsetA,mode){
      const rootA=I.translate(point(a.root),point(offsetA)),rootB=point(b.root);
      let offset=I.alignment(rootA,rootB,mode==='source'),foot=null;
      if(mode==='foot'&&a.feet.size&&b.feet.size){
        for(const [id,samples] of a.feet){
          const other=b.feet.get(id),first=planted(samples,point(offsetA)),second=planted(other,offset);
          if(!first||!second)continue;
          const match=I.match_foot(first,second,offset,height);
          if(match.valid&&planted(other,match.offset)){offset=match.offset;foot=id;break;}
        }
      }
      const report=I.handoff(channels(a,b,root),a.dt,b.dt,height,rootA,rootB,offset);
      return {...report,offset:xyz(offset),alignment:foot?'foot':mode==='source'?'source':'root',foot};
    }
    const ordered=items=>E.order(items.map(item=>item.time)).map(i=>items[i]);
    function compile(specs,placement,changeSpec){
      if(!Array.isArray(specs)||!specs.length||specs.length>64)throw new RangeError('A sequence needs one to 64 clip instances');
      if(!alignments.includes(placement)||placement!=='source'&&!root)throw new TypeError('Invalid sequence alignment');
      const instances=[],handoffs=[],rawKeys=[],rawCues=[],markers=[],exact=new Map(),index=new Map();
      let duration=0;
      for(const raw of specs){
        const step=normalize(raw);
        if(index.has(step.id))throw new Error('Duplicate clip instance: '+step.id);
        index.set(step.id,instances.length);
        const start=duration;
        duration=numberValue(I.end(start,step.duration));
        if(!Number.isFinite(duration)||duration<=start)throw new RangeError('Sequence duration exceeds timing precision');
        const clip=getClip(step.clip),previous=instances.at(-1);
        let offset=zero;
        if(previous){
          const report=handoff(edge(previous,true,placement==='foot'),edge(step,false,placement==='foot'),previous.offset,placement);
          offset=report.offset;
          handoffs.push(Object.freeze({...report,offset:Object.freeze(offset.slice()),time:start,from:previous.id,to:step.id}));
        }
        const instance=Object.freeze({...step,start,end:duration,offset:Object.freeze(offset.slice())});
        instances.push(instance);
        const known=new Map();
        exact.set(step.id,known);
        metadata(I,instance,library.get(step.clip),clip,known,markers,rawKeys,rawCues);
      }
      const keys=ordered(rawKeys),cues=ordered(rawCues),tables=instances.map(timing),times=cues.map(c=>c.time);
      const first=instances[0],last=instances.at(-1);
      const startRoot=rootAt(samplePose(getClip(first.clip),first.in));
      const endRoot=rootAt(samplePose(getClip(last.clip),last.out));
      const travel=Object.freeze(xyz(I.travel(point(endRoot),point(last.offset),point(startRoot))));
      function indexOf(id){
        if(!index.has(id))throw new Error('Unknown clip instance: '+id);
        return index.get(id);
      }
      function playback(mode){
        if(!load('KIT.anim.sequence.modes').includes(mode)||mode==='travel-loop'&&!root)
          throw new TypeError('Invalid sequence playback mode');
      }
      function at(time,{mode='once'}={}){
        playback(mode);
        if(!Number.isFinite(time))throw new TypeError('Sequence time must be finite');
        const frame=I.playback(tables,duration,time,mode==='once');
        if(!frame.valid)throw new RangeError('Sequence cycle exceeds timing precision');
        const step=instances[frame.index],sourceTime=exact.get(step.id).get(frame.time)??frame.sourceTime;
        return {time:frame.time,cycle:frame.cycle,step,sourceTime,finished:frame.finished};
      }
      function sample(time,out,options){
        const {step,sourceTime,cycle}=at(time,options);
        const clip=options?.held?getHeld(step.clip):getClip(step.clip),pose=samplePose(clip,sourceTime);
        if(root){
          const position=xyz(I.position(point(rootAt(pose)),point(step.offset),point(travel),point(startRoot),options?.mode??'once',cycle));
          if(pose[root]?.pos||position.some(v=>v!==0))A.put(pose,root,'pos',position);
        }
        if(!out)return pose;
        for(const key of Object.keys(out))delete out[key];
        return Object.assign(out,pose);
      }
      function eventsBetween(from,to,{mode='once'}={}){
        playback(mode);
        if(!Number.isFinite(from)||!Number.isFinite(to)||to<from)throw new RangeError('Cue range must be finite and ordered');
        if(!cues.length||to<0)return [];
        const window=I.window(from,to,duration,mode==='once');
        if(!window.valid)throw new RangeError('Cue range spans too many sequence cycles');
        const events=[];
        for(let i=0;i<window.count;i++)for(const {id,time,cycle} of I.events(times,from,to,duration,window.first,i))
          events.push({...cues[id],time,cycle});
        return events;
      }
      const suggestCut=(index,{radiusFrames=8}={})=>
        cutSuggestion(I,instances,handoffs,placement,index,radiusFrames,fps,getClip,trim,edge,handoff);
      let change=null;
      if(changeSpec?.ids){
        const selected=changeSpec.ids.map(id=>instances[indexOf(id)]);
        change=changedRange(I,selected[0].start,selected.at(-1).end,duration,changeSpec.ids[0],changeSpec.previous);
      }else if(changeSpec&&handoffs.length){
        const weak=handoffs[I.weakest(handoffs.map(h=>h.score))];
        change=changedRange(I,weak.time,weak.time,duration,weak.to);
      }
      const plan=Object.freeze({steps:Object.freeze(instances),duration,fps,alignment:placement,travel,markers:Object.freeze(markers),
        handoffs:Object.freeze(handoffs),keys:Object.freeze(keys),cues:Object.freeze(cues),change,at,sample,eventsBetween,suggestCut,
        edit(id,patch){
          const i=indexOf(id),next=trim(instances[i],patch);
          if(equal(next,instances[i]))return plan;
          return compile(instances.map((step,j)=>j===i?next:step),placement,{ids:[id],previous:duration});
        },
        align:mode=>mode===placement?plan:compile(instances,mode,{}),
        arrange(steps){
          if(!Array.isArray(steps)||!steps.length)return compile(steps,placement);
          const next=Array.from(steps,normalize);
          const edit=I.edited(next.map((step,i)=>equal(step,instances[i])),
            next.map((_,i)=>equal(next.at(-i-1),instances.at(-i-1))),instances.length);
          if(edit.same)return plan;
          const ids=next.slice(edit.first,edit.end).map(step=>step.id);
          return compile(next,placement,{ids,previous:duration});
        },
        applyCut(index,options){
          const cut=suggestCut(index,options);
          if(!cut)return plan;
          const next=instances.map((s,i)=>i===index?trim(s,{out:cut.out}):i===index+1?trim(s,{in:cut.in}):s);
          return compile(next,placement,{ids:[cut.from,cut.to],previous:duration});
        }
      });
      return plan;
    }
    return compile(steps,alignment);
  };
}
