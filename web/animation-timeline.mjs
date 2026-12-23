import {inspectPoses} from './animation-contacts.mjs';
import {numberValue} from './numeric-values.mjs';

const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
const fields=new Set(['stage','time','part','loop','direction']);
const validStage=(I,v)=>typeof v==='string'&&I.valid_stage(v);
const validTime=(I,time,duration)=>typeof time==='number'&&I.inside(time,duration);
function framing(sprite,source,sequence,cam){
  const {width,height,directions,fps,yaw,pivot}={width:96,height:96,directions:8,fps:sequence?.fps??source?.fps??12,
    yaw:cam?.yaw,pivot:cam?.target,...sprite};
  if(![width,height,directions].every(Number.isSafeInteger)||width<1||width>2048||height<1||height>2048||
    directions<1||directions>64||!Number.isFinite(fps)||fps<=0||fps>240||!Number.isFinite(yaw)||
    !Array.isArray(pivot)||pivot.length!==3||!Array.from(pivot).every(Number.isFinite))
    throw new TypeError('Invalid timeline sprite dimensions, directions, frame rate, or camera');
  return Object.freeze({width,height,directions,fps,yaw,pivot:Object.freeze(pivot.slice())});
}
function editor(I,duration,directions,puppet,review){
  let current=I.initial();
  const names=[null],tags=new Map([[null,0]]);
  function token(name){
    if(!tags.has(name)){tags.set(name,names.length);names.push(name);}
    return tags.get(name);
  }
  function range(loop){
    if(loop===null)return {active:false,start:0,end:0,wraps:false};
    if(!record(loop))throw new TypeError('Timeline loop must be null or a range');
    const {start,end,wraps=false}=loop,w={active:true,start,end,wraps};
    if(!Number.isFinite(start)||!Number.isFinite(end)||typeof wraps!=='boolean'||!I.window(w,duration))
      throw new RangeError('Invalid timeline loop range');
    return w;
  }
  function context({stage,time,part,loop,direction}){
    if(!validStage(I,stage))throw new RangeError('Stage must be block, spline, or polish');
    if(!validTime(I,time,duration))throw new RangeError('Playhead must be within the shot');
    if(part!==null&&(typeof part!=='string'||!Object.hasOwn(puppet.parts,part)))throw new RangeError('Unknown timeline part: '+part);
    if(!Number.isSafeInteger(direction)||direction<0||direction>=directions)
      throw new RangeError('Direction must be a zero-based sprite direction');
    return {stage,direction,at:{time,part:token(part),window:range(loop)}};
  }
  function position({part,time,window:{active,start,end,wraps}}){
    return {part:names[part],time,loop:active?{start,end,wraps}:null};
  }
  function snapshot(){
    const {cursor,focus,previous}=current;
    return {version:1,stage:cursor.stage,...position(cursor.at),direction:cursor.direction,
      focus:focus?{id:names[focus],previous:position(previous)}:null};
  }
  function set(patch){
    if(!record(patch)||Object.keys(patch).some(key=>!fields.has(key)))
      throw new TypeError('Unknown timeline context field');
    current=I.set(current,context({...snapshot(),...patch}));
    return snapshot();
  }
  function restore(state){
    if(!record(state)||state.version!==1)throw new TypeError('Invalid timeline context version');
    const next=context(state);
    let id=0,previous=next.at;
    if(state.focus){
      const {id:key,previous:prior}=state.focus;
      if(!record(prior)||!review()?.findings.some(f=>f.id===key))throw new RangeError('Saved timeline finding no longer exists');
      previous=context({...state,time:prior.time,part:prior.part,loop:prior.loop}).at;
      id=token(key);
    }
    current=I.restore(next,id,previous);
    return snapshot();
  }
  function focus(value){
    const findings=review()?.findings??[];
    let item=findings.find(f=>f.id===value);
    if(!item){
      const byKind=findings.filter(f=>f.kind===value);
      if(byKind.length!==1)throw new RangeError(byKind.length?'Multiple motion findings match '+value+'; use an ID':
        'Unknown motion finding: '+value);
      item=byKind[0];
    }
    const {start,end,wraps}=review().focus(item.id);
    const next=context({...snapshot(),time:item.time,part:item.part,loop:{start,end,wraps}});
    current=I.focus(current,next,token(item.id));
    return snapshot();
  }
  function clearFocus(){
    if(current.focus)context({...snapshot(),...position(current.previous)});
    current=I.clear(current);
    return snapshot();
  }
  function timeAt(elapsed){
    if(!Number.isFinite(elapsed))throw new TypeError('Playback offset must be finite');
    return numberValue(I.time_at(current.cursor,elapsed,duration));
  }
  return {snapshot,set,restore,focus,clearFocus,timeAt};
}
function clothTracks(I,load,cloth,world,puppet,duration){
  if(!Array.isArray(cloth))throw new TypeError('Cloth takes must be an array');
  const groups=new Map(),ids=new Set(),all=[];
  for(const placement of cloth){
    const {id,panel,before}=placement;
    const take=typeof placement.take?.sample==='function'?placement.take:load('KIT.cloth.review.clip')(placement.take);
    const start=placement.start??take.sourceTime;
    if(typeof id!=='string'||!id.trim()||ids.has(id)||!validTime(I,start,duration)||start===duration||
      typeof panel?.drawPose!=='function'||panel.nu!==take.nu||panel.nv!==take.nv||!Number.isInteger(panel.first)||
      panel.first<0||panel.first+panel.count>world.count||!Number.isFinite(take.duration)||take.duration<=0||
      (before!==undefined&&typeof before!=='function'))
      throw new TypeError('A cloth take needs a unique ID, matching allocated panel, and start within the shot');
    ids.add(id);
    const entry={id,take,before,start};
    all.push(entry);
    if(!groups.has(panel))groups.set(panel,{entries:[]});
    groups.get(panel).entries.push(entry);
  }
  const lane=entries=>I.lane(entries.map(e=>({start:e.start,duration:e.take.duration})),duration);
  const ordered=lane(all).takes;
  for(const group of groups.values()){
    const {overlap,takes}=lane(group.entries);
    if(overlap)throw new RangeError('Cloth takes on the same panel overlap');
    group.takes=takes;
  }
  const stage={D:world.data,base:world.data,rows:world.anim.rows};
  function draw(time,polish,override){
    const direction=load('ArtDirection.prepare')(world.look?.artDirection,override),applied=[];
    for(const [panel,{takes,entries}] of groups){
      const query=I.draw(takes,time,polish),entry=entries[query.index];
      const elapsed=query.retime?load('ArtDirection.time')(direction,query.elapsed,'cloth'):query.elapsed;
      const points=query.baked?entry.take.sample(elapsed):entry.before?.(time,puppet)??entry.take.sample(0);
      panel.drawPose(stage,points);
      applied.push({id:entry.id,time:elapsed,baked:query.baked});
    }
    return applied;
  }
  const report=()=>ordered.map(({index,start,end})=>{
    const {id,take}=all[index];
    return {id,start,end,sourceTime:take.sourceTime,duration:take.duration};
  });
  return {draw,report};
}
function copyInto(pose,out){
  if(!out)return pose;
  for(const key of Object.keys(out))delete out[key];
  return Object.assign(out,pose);
}
function authored(I,A,load,source,sequence,blocking,motionLayers,puppet,duration,contacts,review){
  const held=sequence?null:blocking?.held??load('KIT.anim.poseBlocking.heldClip')(source);
  const spec=contacts===undefined?null:structuredClone(contacts);
  const plans=new Map();
  let timing=spec,analysis;
  function base(time,stage){
    const mode=I.evaluate(time,duration,stage,false);
    const pose=sequence?sequence.sample(time,{},{held:mode.held}):(mode.held?held:source).sample(time,{},{sourceTime:true});
    return mode.motion&&motionLayers?motionLayers.apply(pose,time):pose;
  }
  const corrected=(time,stage,layers)=>A.layers(base(time,stage),layers,time,duration,'corrective');
  function plan(stage,layers){
    const key=I.contact_key(stage,layers.length),prior=plans.get(key);
    if(prior&&prior.layers.length===layers.length&&layers.every((layer,i)=>layer.source===prior.layers[i].source))
      return prior.plan;
    const compiled=load('KIT.anim.contacts.create')({...timing,puppet,duration,sample:t=>corrected(t,stage,layers)});
    plans.set(key,{layers,plan:compiled});
    return compiled;
  }
  function evaluate(time,stage,layers=[]){
    if(!spec)return {pose:corrected(time,stage,layers),contacts:null};
    const constraints=plan(stage,layers);
    return inspectPoses(puppet,()=>{
      const contacts=constraints.pose(time);
      return {pose:puppet.pose,contacts};
    });
  }
  let contactPlan;
  if(spec){
    contactPlan=plan('spline',[]);
    if(spec.prop){
      const gates=new Map(contactPlan.handoffs.map(key=>[key.id,key]));
      const keys=spec.prop.keys.map(key=>{
        const {reachStart,settleEnd}=gates.get(key.id);
        const window=I.handoff(key.time,reachStart,settleEnd);
        return {...key,...(key.reach&&{reach:{...key.reach,lead:window.lead}}),...(window.after&&{settle:window.settle})};
      });
      timing={...spec,prop:{...spec.prop,keys}};
    }
  }
  function motionReview(){
    if(review===undefined)return null;
    return analysis??=load('KIT.anim.motionReview.create')({...review,puppet,
      clip:{dur:duration,loop:source?.loop??false,time:t=>numberValue(I.evaluate(t,duration,'spline',false).time),
        sample:(t,out)=>copyInto(evaluate(t,'spline').pose,out)},
      loopSource:t=>base(t,'spline'),applyFixes:(t,layers,out)=>copyInto(evaluate(t,'polish',layers).pose,out)});
  }
  function corrections(mode){
    if(!analysis||!mode.polish)return [];
    const layers=analysis.layers();
    return I.corrections(layers.map(row=>!!row.enabled)).map(index=>layers[index]);
  }
  function lanes(){
    return {contacts:contactPlan?.contacts.slice()??[],
      transfers:contactPlan?.handoffs.map(item=>({...item,part:spec.prop.part}))??[]};
  }
  return {evaluate,corrections,motionReview,lanes};
}
function keyLane(E,source){
  const keys=(source?.tracks??[]).flatMap(track=>(track.keys??[]).map(key=>({
    part:track.part,channel:track.ch,time:key.t??key.time})));
  return E.order(keys.map(k=>+k.time||0)).map(i=>keys[i]);
}
export function timeline(I,E,A,load){
  return function create({world,puppet,clip,blocking,sequence,motionLayers,contacts,fx,cloth=[],review,sprite={}}={}){
    const source=blocking?.clip??clip,duration=sequence?.duration??source?.dur;
    if([clip,blocking,sequence].filter(v=>v!==undefined).length!==1||typeof (sequence??source)?.sample!=='function'||
      !Number.isFinite(duration)||duration<=0||!world?.anim||puppet?.anim!==world.anim||typeof puppet.setPoseSampler!=='function')
      throw new TypeError('Animation timeline needs a world, its puppet, and one native clip, blocking plan, or sequence');
    if(motionLayers!==undefined&&(motionLayers?.duration!==duration||typeof motionLayers.apply!=='function'||
      typeof motionLayers.at!=='function'||!Array.isArray(motionLayers.layers)||
      motionLayers.layers.some(layer=>layer.parts?.some(part=>!Object.hasOwn(puppet.parts,part)))))
      throw new TypeError('Motion layers must use this shot duration and its puppet part names');
    const view=framing(sprite,source,sequence,world.cam);
    const poses=authored(I,A,load,source,sequence,blocking,motionLayers,puppet,duration,contacts,review);
    const edit=editor(I,duration,view.directions,puppet,poses.motionReview);
    const fabric=clothTracks(I,load,cloth,world,puppet,duration);
    let options,current,activeStage='block',activeLayers=[];
    if(fx!==undefined){
      if(fx.duration!==duration||typeof fx.bind!=='function')throw new TypeError('Motion FX must use the timeline duration');
      fx.bind(world,puppet,(time,actor)=>{actor.pose=poses.evaluate(time,activeStage,activeLayers).pose;});
    }
    puppet.setPoseSampler((time,dt,actor)=>{
      const {stage=edit.snapshot().stage,before=false}=options??{};
      const mode=I.evaluate(time,duration,stage,!!before),t=numberValue(mode.time);
      activeStage=stage;
      activeLayers=poses.corrections(mode);
      const {pose,contacts}=poses.evaluate(t,stage,activeLayers);
      actor.pose=pose;
      actor.solve();
      const effects=fx?.apply(t,{before:!mode.polish})??null;
      current={time:t,stage,contacts,effects,cloth:fabric.draw(t,mode.polish,options?.artDirection),
        ...(motionLayers&&{motionLayers:motionLayers.at(t,{enabled:mode.motion})})};
    });
    function sample(time=edit.snapshot().time,out,{stage=edit.snapshot().stage,before=false}={}){
      if(!validTime(I,time,duration)||!validStage(I,stage))throw new RangeError('Invalid timeline sample time or stage');
      const mode=I.evaluate(time,duration,stage,!!before);
      return copyInto(poses.evaluate(time,stage,poses.corrections(mode)).pose,out);
    }
    function frame(time=edit.snapshot().time,{stage=edit.snapshot().stage,before=false,artDirection}={}){
      if(!validTime(I,time,duration)||!validStage(I,stage))throw new RangeError('Invalid timeline frame time or stage');
      current=undefined;
      options={stage,before,artDirection};
      try{world.anim.update(0,time);}
      finally{options=undefined;}
      if(!current)throw new Error('The timeline no longer owns this puppet pose sampler');
      return current;
    }
    const cues=()=>sequence?.cues.slice()??[...(source?.cues??[]),...(source?.animationEvents??[])];
    function report({before=false}={}){
      const motion=poses.motionReview(),state=edit.snapshot(),focus=state.focus;
      const {polish}=I.evaluate(state.time,duration,state.stage,!!before);
      return {duration,state,sprite:view,lanes:{
        poses:sequence?.markers?.slice()??blocking?.markers.slice()??[],clips:sequence?.steps.slice()??[],
        handoffs:sequence?.handoffs.slice()??[],motionLayers:motionLayers?.layers.map((layer,order)=>({...layer,order}))??[],
        keys:sequence?.keys.slice()??keyLane(E,source),cues:cues(),...poses.lanes(),
        fx:fx?.effects().map(item=>({...item,start:item.keys[0][0],end:item.keys.at(-1)[0]}))??[],
        cloth:fabric.report(),findings:motion?.findings.slice()??[],
        corrections:motion?.layers().map(({source,...layer})=>layer)??[]},
        changedSection:sequence?.change??null,
        focus:focus?{...motion.focus(focus.id,{before:!polish}),id:focus.id}:null};
    }
    return Object.freeze({duration,sprite:view,...edit,sample,frame,report,cues,motionReview:poses.motionReview});
  };
}
