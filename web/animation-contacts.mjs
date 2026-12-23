import {point,xyz,axes,rows} from './geometry-values.mjs';

const zero=[0,0,0];
const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const label=id=>typeof id==='string'&&!!id.trim()&&!(id in Object.prototype);
const finite=Number.isFinite;
const timing=({reachStart,time,settleEnd})=>({reachStart,time,settleEnd});

// Preserve the editor's live pose and frame-array identities even when a
// user-supplied sampling callback throws during a read-only inspection.
export function inspectPoses(puppet,read){
  const pose=puppet.pose,parts=Object.values(puppet.parts).map(part=>[part,part.frame]);
  try{
    for(const [part] of parts)part.frame=[];
    return read(snapshot=>{
      puppet.pose=snapshot;
      puppet.solve();
      return puppet;
    });
  }finally{
    puppet.pose=pose;
    for(const [part,frame] of parts)part.frame=frame;
    puppet.solve();
  }
}

export function authoredContacts(I,raised,S,D,{V,M},load){
  const unit=v=>typeof v==='number'&&raised.contact_weight(v);
  const basis=linear=>rows(I.basis(axes(linear)));
  const mount=({position=zero,rotation=zero}={})=>{
    if(!vector(position)||!vector(rotation))throw TypeError('A prop mount needs XYZ position and Euler degrees');
    return I.mount(point(position),point(rotation));
  };
  return function create({duration,puppet,sample,sockets={},contacts=[],prop,height=1}={}){
    if(!finite(duration)||duration<=0||!finite(height)||height<=0||typeof sample!=='function'||
       typeof puppet?.solve!=='function'||typeof puppet.point!=='function'||!sockets||typeof sockets!=='object'||
       !Array.isArray(contacts))throw TypeError('Authored contacts need a puppet, pose sampler, duration and sockets');
    const {parts}=puppet;
    const freeze=value=>load('KIT.procedural.data').freeze(value);
    function basePose(time){
      const pose=sample(time);
      if(!pose||typeof pose!=='object'||Array.isArray(pose))throw TypeError('A pose sampler must return a pose object');
      return Object.fromEntries(Object.entries(pose).map(([id,channels])=>[id,Object.fromEntries(
        Object.entries(channels).map(([ch,v])=>[ch,Array.isArray(v)?v.slice():v]))]));
    }
    function part(id){
      if(!label(id)||!Object.hasOwn(parts,id))throw Error('Unknown puppet part: '+id);
      return parts[id];
    }
    function under(id,root){
      while(id!=null){
        if(id===root)return true;
        id=parts[id].parent;
      }
      return false;
    }
    if(prop&&part(prop.part).parent)throw Error('An animated prop must be a top-level puppet part');
    const slots=new Map(Object.entries(sockets).map(([id,value])=>{
      const {part:owner,rotation,normal,dir,tangent}=value||{},p=value?.point??value?.p;
      if(!label(id)||!vector(p)||rotation!==undefined&&!vector(rotation))
        throw TypeError('A socket needs an ID, point and valid axes: '+id);
      if(owner!=null){
        part(owner);
        if(prop&&under(owner,prop.part))throw Error('A prop cannot own an attachment socket in its track');
      }
      const direction=normal??dir??[0,1,0];
      if(!vector(direction)||V.len(direction)<1e-8||tangent!==undefined&&!vector(tangent))
        throw TypeError('Invalid socket axes: '+id);
      const frame=I.socket(point(direction),point(tangent??zero),tangent!==undefined);
      if(!frame.valid)throw TypeError('Socket axes must span a frame: '+id);
      return [id,{part:owner??null,point:p.slice(),rotation:rotation?axes(D.euler(rotation)):frame.rotation}];
    }));
    function socket(id){
      if(!slots.has(id))throw Error('Unknown attachment socket: '+id);
      return slots.get(id);
    }
    const socketPoint=slot=>slot.part?puppet.point(slot.part,slot.point):slot.point.slice();
    function socketFrame(id){
      const slot=socket(id),position=point(socketPoint(slot));
      if(!slot.part)return {position,rotation:slot.rotation};
      const owner=part(slot.part),linear=owner.D?M.mul(owner.A,D.jac(owner.D,slot.point)):owner.A;
      return I.socket_frame(position,axes(linear),slot.rotation);
    }
    function chain(upper,lower,end){
      if(part(lower).parent!==part(upper).name)throw Error('An IK contact needs a connected two-part chain');
      if(end!==lower&&part(end).parent!==lower)throw Error('A separate contact effector must be a child of the lower part');
    }
    function supports(list,upper){
      if(list===undefined)return [];
      if(!upper||!Array.isArray(list)||list.length>8)throw TypeError('Reach assistance needs a chain and up to eight supports');
      const seen=new Set();
      return Array.from(list,entry=>{
        const {part:id,maxDegrees=12,weight=1}=entry??{};
        part(id);
        if(id===upper||!under(upper,id)||seen.has(id)||!finite(maxDegrees)||maxDegrees<=0||maxDegrees>90||!unit(weight))
          throw TypeError('A reach support must be a unique ancestor above the upper limb with a bounded turn: '+id);
        seen.add(id);
        return {part:id,limit:I.limit(maxDegrees),weight};
      }).sort((a,b)=>under(b.part,a.part)?-1:+under(a.part,b.part));
    }
    const seen=new Set();
    const holds=Array.from(contacts,contact=>{
      const {id,upper,part:endPart,lower=endPart,point:p,target,align,assist,start,end,fadeIn=0,fadeOut=0,
        weight=1,pole,enabled=true}=contact||{};
      const span={enabled,start,end,fadeIn,fadeOut,weight};
      if(!label(id)||seen.has(id)||!vector(p)||![start,end,fadeIn,fadeOut,weight].every(finite)||
         typeof enabled!=='boolean'||!I.valid_range(span,duration)||pole!==undefined&&!vector(pole))
        throw TypeError('Invalid contact range, fade or point: '+id);
      part(endPart);
      if(upper!==undefined)chain(upper,lower,endPart);
      else if(lower!==endPart)throw Error('A lower part requires an upper IK part');
      if(prop&&under(endPart,prop.part))throw Error('Author contacts on the puppet, or attach the prop at a socket');
      const surface=target?.kind==='surface';
      if(surface){
        if(typeof target.hit!=='boolean'||target.hit&&(!vector(target.point)||!S.direction(target.normal)))
          throw TypeError('Invalid captured surface on '+id);
      }else if(!vector(target)&&under(socket(target).part,upper??endPart))
        throw Error('A contact cannot target its own moving chain');
      let alignment;
      if(align!==undefined&&align!==false){
        const {normal=[0,1,0],weight=1}=align===true?{}:align??{};
        if(align!==true&&(!align||typeof align!=='object'||Array.isArray(align))||
           vector(target)||!S.direction(normal)||!unit(weight))
          throw TypeError('Normal alignment needs a surface or socket and a valid rest normal: '+id);
        alignment={normal:V.norm(normal),weight};
      }
      seen.add(id);
      return {id,upper,lower,part:endPart,point:p.slice(),span,
        target:surface?freeze(structuredClone(target)):vector(target)?target.slice():target,
        align:alignment,assist:supports(assist,upper),pole:pole?.slice()};
    });
    function locked(other,extra){
      const protectedParts=extra.filter(Boolean);
      for(const hold of other){
        protectedParts.push(hold.part);
        if(typeof hold.target==='string')protectedParts.push(socket(hold.target).part);
      }
      return id=>protectedParts.some(owner=>under(owner,id));
    }
    function solve(request,target,strength,budget,protectedPart,normal){
      const {part,point:p,upper,lower,pole,align}=request;
      const goal=xyz(I.goal(point(puppet.point(part,p)),point(target),strength));
      const assist=S.assist(puppet,request,target,strength,budget,protectedPart);
      if(align?.weight&&normal)S.seat(puppet,request,goal,normal,strength,basis);
      else if(upper!==undefined)puppet.reach(upper,lower,p,goal,{pole,effector:part});
      else puppet.pin(part,p,goal);
      return {goal,assist,normal,align};
    }
    function applyContacts(time,budget,selected){
      puppet.solve();
      const engaged=holds.filter(h=>(!selected||selected.has(h.id))&&I.strength(time,h.span)>0);
      return engaged.map(h=>{
        const strength=I.strength(time,h.span),spec=h.target;
        const record={id:h.id,part:h.part,strength,point:h.point};
        const surface=spec?.kind==='surface'?spec:undefined;
        if(surface&&!surface.hit)return {...record,surface,target:null};
        const slot=typeof spec==='string'?socket(spec):null;
        const target=surface?surface.point.slice():slot?socketPoint(slot):spec.slice();
        const normal=surface?V.norm(surface.normal):slot&&h.align?xyz(I.socket_normal(socketFrame(spec))):undefined;
        const protect=h.assist.length?locked(engaged.filter(o=>o!==h&&o.target?.hit!==false),[slot?.part]):undefined;
        return {...record,target,...(surface&&{surface}),...solve(h,target,strength,budget,protect,normal)};
      });
    }
    const keys=[],times=[],initial=prop?{socket:prop.socket,mount:mount(prop.mount)}:null;
    function before(time,limit=keys.length){
      const index=I.before(time,times,limit);
      return index?keys[index-1]:initial;
    }
    function propFrame(time,limit=keys.length){
      const key=before(time,limit),parent=socketFrame(key.socket);
      return key===initial?I.compose(parent,key.mount):I.attachment(time,timing(key),parent,key.mount,key.offset,key.delta);
    }
    function solveReach(key,target,strength,budget,outgoing,time){
      const protect=key.reach.assist.length?
        locked(holds.filter(h=>I.strength(time,h.span)>0&&h.target?.hit!==false),[outgoing.part]):undefined;
      return solve(key.reach,target,strength,budget,protect);
    }
    if(prop){
      if(!Array.isArray(prop.keys))throw TypeError('An animated prop needs an array of transfer keys');
      socket(initial.socket);
      const ids=new Set();
      const drafts=Array.from(prop.keys,draft=>{
        const {id,time,to,reach,settle}=draft||{};
        if(!label(id)||ids.has(id)||!finite(time)||time<0||time>duration||settle!==undefined&&(!finite(settle)||settle<=0))
          throw TypeError('Invalid prop transfer key: '+id);
        ids.add(id);
        const hand=socket(to),next=draft.mount?mount(draft.mount):initial.mount;
        if(reach!==undefined){
          if(!reach||typeof reach!=='object'||!hand.part||!label(reach.upper)||reach.pole!==undefined&&!vector(reach.pole)||
             reach.lead!==undefined&&(!finite(reach.lead)||reach.lead<0)||!I.centered(next))
            throw TypeError('A reach needs a receiving limb and a grip-centered mount');
          chain(reach.upper,reach.lower??hand.part,hand.part);
        }
        return {id,time,socket:to,mount:next,settle,
          reach:reach&&{upper:reach.upper,lower:reach.lower??hand.part,part:hand.part,point:hand.point,
            pole:reach.pole?.slice(),lead:reach.lead,assist:supports(reach.assist,reach.upper)}};
      }).sort((a,b)=>a.time-b.time);
      inspectPoses(puppet,set=>{
        for(const [index,key] of drafts.entries()){
          const previous=keys.at(-1)??initial,hand=socket(key.socket),outgoing=socket(previous.socket);
          if(previous.socket===key.socket||previous.time===key.time||key.reach&&under(outgoing.part,key.reach.upper))
            throw Error('A transfer needs a new socket, unique time and independent receiving limb');
          set(basePose(key.time));
          const budget=new Map();
          applyContacts(key.time,budget);
          const world=propFrame(key.time),anchor=xyz(world.position);
          const distance=()=>I.distance(point(socketPoint(hand)),world.position);
          const reachDistance=key.reach?distance():0;
          const window=I.schedule(previous.settleEnd??0,key.time,drafts[index+1]?.time??duration,
            !!key.reach,reachDistance,height,key.reach?.lead??NaN,key.settle??NaN);
          const assist=key.reach?solveReach(key,anchor,1,budget,outgoing,key.time).assist:[];
          const reachMiss=key.reach?distance():null,offset=I.relative(socketFrame(key.socket),world);
          keys.push({...key,from:previous.socket,...window,offset,delta:I.delta(offset,key.mount),
            anchor,reachDistance,reachMiss,assist});
          times.push(key.time);
        }
      });
    }
    const handoffs=Object.freeze(keys.map(key=>Object.freeze({id:key.id,from:key.from,to:key.socket,...timing(key),
      reachDistance:key.reachDistance,reachMiss:key.reachMiss,
      ...(key.reach&&{reachStatus:I.status(key.reachMiss,height),assist:freeze(key.assist)})})));
    const ranges=Object.freeze(holds.map(h=>Object.freeze({id:h.id,part:h.part,...h.span,
      ...(h.target?.kind==='surface'&&{surface:h.target}),...(h.align&&{align:freeze(h.align)})})));
    function evidence({point:p,align,normal,...record}){
      const position=puppet.point(record.part,p);
      if(!record.target)return {...record,position,miss:null,status:'no-surface'};
      const stats=I.evidence(point(position),point(record.target),point(record.goal),height);
      const actual=align&&normal&&S.normalAt(puppet,record.part,p,align.normal);
      return {...record,position,...stats,...(normal&&{normal}),
        ...(actual&&{actualNormal:actual,normalMiss:I.normal_error(point(actual),point(normal))})};
    }
    const clamped=time=>{
      if(!finite(time))throw TypeError('Contact time must be finite');
      return I.clamp_time(time,duration);
    };
    function apply(time,{active}={}){
      const t=clamped(time),budget=new Map(),held=applyContacts(t,budget,active),reaches=[];
      for(const [index,key] of keys.entries()){
        if(!key.reach)continue;
        const strength=I.reach(t,timing(key));
        if(!strength)continue;
        const target=t<=key.time?xyz(propFrame(t,index).position):key.anchor;
        const hand=socket(key.socket);
        reaches.push({id:key.id,part:hand.part,strength,target:target.slice(),point:hand.point,
          ...solveReach(key,target,strength,budget,socket(before(t,index).socket),t)});
      }
      let attachment=null;
      if(prop){
        const transform=propFrame(t),owner=before(t).socket,show=puppet.pose[prop.part]?.show;
        const rotation=rows(transform.rotation);
        puppet.pose[prop.part]={pos:xyz(I.offset(transform.position,point(part(prop.part).pivot))),
          turn:rotation.slice(),...(show!==undefined&&{show})};
        puppet.solve();
        attachment={part:prop.part,owner,position:xyz(transform.position),rotation};
      }
      return {time:t,contacts:held.map(evidence),reaches:reaches.map(evidence),attachment};
    }
    function pose(time){
      puppet.pose=basePose(clamped(time));
      return apply(time);
    }
    function focus(id){
      const key=handoffs.find(item=>item.id===id);
      if(!key)throw Error('Unknown prop transfer: '+id);
      const span=timing(key),window=I.focus(span,duration);
      return Object.freeze({...key,...window,phaseAt:time=>raised.transfer_phase(time,span),
        timeAt(elapsed){
          if(!finite(elapsed))throw TypeError('Focus time must be finite');
          return I.focus_time(elapsed,window.start,window.duration);
        }});
    }
    return Object.freeze({duration,handoffs,contacts:ranges,apply,pose,focus,
      inspect:time=>inspectPoses(puppet,()=>pose(time))});
  };
}
