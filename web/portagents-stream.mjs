// Object presence, opaque payloads and graph origin tags stay in the host.
// An empty stream marks the absence of a cursor inside Ink.
export function stream(I,K){
  const W=K.world,{copy}=W.data,{freeze}=K.procedural.data;
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const text=x=>typeof x==='string'?x:'';
  const number=x=>typeof x==='number'?x:NaN;
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  function event(row){
    return {world:text(row?.world),branch:text(row?.branch),id:text(row?.id),version:row?.version===1,
      supplied:row?.beatId!==undefined,beat:text(row?.beatId),kind:text(row?.kind),tick:number(row?.tick)};
  }
  function parse(value){
    if(typeof value!=='string')return;
    const ref=I.parse(value);
    if(ref.id)return ref;
  }
  function make(row,publicView=false){
    const beat=I.make(text(row?.world),text(row?.branch),text(row?.id),!!publicView);
    check(beat,'Inspection link needs a world, branch and event ID');
    return beat;
  }
  const mismatch='Beat ID differs from its event identity';
  function identify(row,publicView=false){
    const beat=I.identify(event(row),!!publicView);
    check(beat!=='!',mismatch);
    return beat||undefined;
  }
  const isPublic=value=>I.isPublic(text(value?.visibility?.kind));
  function references(value){
    const rows=value?.format==='ink-studio/event-log'&&Array.isArray(value.entries)?value.entries:
      value?.format==='ink-studio/world-graph-frame'&&Array.isArray(value.events)?value.events.map(event=>({event})):[];
    const links=I.references(Array.from(rows,row=>event(row?.event)),isPublic(value));
    check(links.valid,mismatch);
    return links.rows.map(({index,beatId,tick,kind})=>{
      const {event,at}=rows[index];
      return {beatId,...(tick&&{tick:event.tick}),...(kind&&{kind:event.kind}),...(at!==undefined&&{at})};
    });
  }
  const format='ink-studio/live-snapshot',empty={stream:'',revision:0,tick:0};
  const cursor=row=>row?{stream:text(row.stream),revision:number(row.revision),tick:number(row.tick)}:empty;
  const validCursor=row=>record(row)&&Object.keys(row).length===3&&I.validCursor(cursor(row));
  // The public comparator also accepts arbitrary JS values, including shared
  // object references and absent properties. Preserve strict field equality.
  const equal=(a,b)=>I.equivalent(a===b,!!(a&&b),a?.stream===b?.stream,a?.revision===b?.revision,a?.tick===b?.tick);
  function frame(row){
    if(row?.format!=='ink-studio/world-graph-frame'||row.version!==1||!record(row.samples)||!Array.isArray(row.events))return;
    return {world:text(row.world),branch:text(row.branch),seed:number(row.seed),tick:number(row.tick),
      dt:number(row.dt),eventFrom:number(row.eventFrom),events:row.events.length};
  }
  function effectsOK(rows,state){
    if(rows.length>10000||!rows.every(row=>record(row)&&row.version===1&&record(row.payload)))return false;
    return I.effects(Array.from(rows,row=>({id:text(row.id),kind:text(row.kind),system:text(row.system),
      tick:number(row.tick),world:text(row.world),branch:text(row.branch)})),state);
  }
  function validPacket(packet){
    if(!record(packet)||packet.format!==format||packet.version!==1||!validCursor(packet.cursor)||
      packet.base!==null&&!validCursor(packet.base))return false;
    const {kind,base,cursor:target,state,effects,reason}=packet;
    if(kind==='idle')return I.equal(cursor(base),cursor(target))&&state===undefined&&effects===undefined&&reason===undefined;
    const info=frame(state);
    if(!info||!Array.isArray(effects)||reason!==undefined&&!text(reason))return false;
    // The source's short-circuit expression yields null for a live packet
    // without a baseline after the frame checks have succeeded.
    const decision=I.packet(text(kind),cursor(base),cursor(target),info,effects.length,reason??'');
    if(decision==='no-base')return null;
    return decision==='snapshot'||decision==='live'&&effectsOK(effects,info);
  }
  function create({stream}={}){
    check(I.validCursor({stream:text(stream),revision:0,tick:0}),'Live snapshots need a stream ID');
    let head,previous;
    function publish(value){
      const info=frame(value),result=info&&I.publish(stream,cursor(head?.cursor),info);
      check(result?.valid,'Live snapshots need increasing committed ticks');
      const {events,...rest}=value;
      const state=freeze({...copy(rest),eventFrom:result.eventFrom,events:[]});
      const effects=freeze(copy(events));
      check(effectsOK(effects,info),'Invalid committed live effects');
      previous=head?.cursor;
      head=freeze({format,version:1,kind:'live',base:previous??null,cursor:result.cursor,state,effects});
      return head.cursor;
    }
    function pull(after=null){
      check(after===null||validCursor(after),'Invalid live cursor');
      check(head,'Live stream has no committed snapshot');
      const {cursor:target,state}=head,action=I.pull(cursor(previous),cursor(target),cursor(after));
      if(action==='idle')return freeze({format,version:1,kind:'idle',base:target,cursor:target});
      if(action==='live')return head;
      return freeze({format,version:1,kind:'snapshot',base:after===null?null:copy(after),cursor:target,state,effects:[],reason:action});
    }
    return Object.freeze({publish,pull,cursor:()=>head?.cursor??null});
  }
  function receiver(){
    let current=null,state=null,origin;
    function apply(packet){
      check(packet===null||validPacket(packet),'Invalid live snapshot packet');
      const action=I.receive(cursor(current),cursor(packet?.base),cursor(packet?.cursor),packet?.kind??'',
        packet?.state?.branch??'',state?.branch??'',packet?.reason??'');
      let value=state;
      if(action.apply){
        if(action.reset)origin={};
        state=freeze(copy(packet.state));
        current=freeze(copy(packet.cursor));
        value=packet.effects.length?freeze({...state,eventFrom:state.tick,events:copy(packet.effects)}):state;
        W.graphPorts.tagFrame(state,origin);
        if(value!==state)W.graphPorts.tagFrame(value,origin);
      }
      return {value,report:{status:action.status,cursor:current,...(action.reason&&{reason:action.reason}),
        effects:action.apply?packet.effects.length:0}};
    }
    return Object.freeze({apply,cursor:()=>current,clear(){current=state=null;origin=undefined;}});
  }
  return {inspectionLinks:{parse,make,identify,isPublic,references},liveSnapshots:{validCursor,equal,validPacket,create,receiver}};
}
