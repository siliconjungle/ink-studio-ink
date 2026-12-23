import {beginFactory} from './portworld-decisions.mjs';

export function causality(I,{original,check,record,id,fields,data,branchAt}){
  const freeze=value=>original('KIT.procedural.data.freeze')(value);
  const own=(o,key)=>o!=null&&Object.hasOwn(o,key);
  const buffered=edge=>I.buffered(typeof edge.sample==='string'?edge.sample:'');
  function policy(value){
    if(value===undefined||value===false)return null;
    check(value===true||fields(value,['limit','inspection'])&&(value.inspection===undefined||typeof value.inspection==='boolean'),
      'Causality needs true or a retention policy');
    const limit=value.limit??2048;
    check(typeof limit==='number'&&I.retention_limit(limit),'Causality limit must be 1–20000');
    return {limit,inspection:value.inspection===true};
  }
  const savedReference=(value,tick)=>typeof value==='string'&&I.saved(value,+tick);
  function validate(state,tick,ports,incoming,systems,{limit}){
    check(record(state)&&Array.isArray(state.nodes)&&state.nodes.length<=limit&&
      Number.isSafeInteger(state.dropped)&&state.dropped>=0,'Malformed causal checkpoint');
    const reference=value=>savedReference(value,tick);
    const references=list=>Array.isArray(list)&&list.length<=64&&list.every(reference);
    let previous='';
    for(const row of state.nodes){
      check(record(row)&&typeof row.id==='string'&&typeof row.tick==='number'&&id(row.system)&&id(row.kind)&&record(row.data)&&
        Array.isArray(row.parents)&&row.parents.every(p=>typeof p==='string')&&
        I.valid_node(row.id,row.tick,tick,previous,row.parents),'Invalid saved causal node');
      previous=row.id;
    }
    for(const [bag,keys,match,complete] of [
      [state.outputs,ports.outputs,reference,true],[state.inputs,ports.inputs,reference,true],
      [state.manual,ports.inputs,references,false],[state.buffers,ports.inputs,references,false],
      [state.actions,systems,references,false]
    ])check(record(bag)&&(!complete||Object.keys(bag).length===Object.keys(keys).length)&&
      Object.entries(bag).every(([key,value])=>own(keys,key)&&match(value)),'Invalid saved causal references');
    const delayed=[...incoming.values()].filter(edge=>edge.delay&&!edge.crossing);
    check(record(state.delays)&&Object.keys(state.delays).length===delayed.length&&delayed.every(edge=>
      Array.isArray(state.delays[edge.to])&&state.delays[edge.to].length===edge.delay&&
      state.delays[edge.to].every(references)),'Invalid saved delayed causal references');
  }
  function initial(ports,incoming,values,{limit}){
    const nodes=[],outputs={},inputs={},manual={},delays={},defaults={};
    function root(type,port,value){
      const ref='c.0.'+nodes.length;
      nodes.push({id:ref,tick:0,type,system:port.split('/')[0],kind:'initial-signal',port,data:{value},parents:[]});
      return ref;
    }
    for(const [port,descriptor] of Object.entries(ports.inputs)){
      inputs[port]=root('input',port,descriptor.default);
      if(!incoming.has(port))manual[port]=[inputs[port]];
    }
    for(const port of Object.keys(ports.outputs))outputs[port]=root('output',port,values[port]);
    for(const edge of incoming.values())if(edge.delay&&!edge.crossing){
      const value=ports.outputs[edge.from].default;
      const mode=I.delay_refs(buffered(edge),data.equal(value,values[edge.from]));
      const parents=mode==='buffered'?[]:[mode==='output'?outputs[edge.from]:defaults[edge.from]??=root('default',edge.from,value)];
      delays[edge.to]=Array(edge.delay).fill(parents);
    }
    const {dropped}=I.retention(limit,0,nodes.length,0);
    return freeze({nodes:nodes.slice(-limit),dropped,outputs,inputs,manual,delays,buffers:{},actions:{}});
  }
  function beat(world,branch,event){
    check([world,branch,event].every(id),'Inspection link needs a world, branch and event ID');
    return 'ink:beat:'+world+'/'+branch+'/'+event;
  }
  function walk(state,roots,maxDepth,limit,{world,stream}={}){
    const byId=new Map(state.nodes.map(row=>[row.id,row])),keys=[],index=new Map();
    function intern(key){
      if(!index.has(key)){index.set(key,keys.length);keys.push(key)}
      return index.get(key);
    }
    const start=roots.map(intern),graph=[];
    // Assign one numeric graph index per string, including missing parents.
    for(const key of keys){
      const row=byId.get(key);
      graph.push({present:!!row,omitted:key==='omitted',parents:row?row.parents.map(intern):[]});
    }
    const result=I.walk(graph,start,+maxDepth,+limit);
    const nodes=result.nodes.map(slot=>{
      const row=byId.get(keys[slot]);
      return world&&id(row.event)?{...row,beatId:beat(world,branchAt(stream,row.tick),row.event)}:row;
    });
    const edges=result.edges.map(({effect,cause})=>({effect:keys[effect],cause:keys[cause]}));
    const gaps=[...new Map(result.gaps.map(({key,reason})=>[key,{id:keys[key],reason}])).values()];
    return {status:gaps.length?'partial':'complete',nodes,edges,gaps,dropped:state.dropped};
  }
  function trace(state,world,tick,args,entity,stream){
    const {id:ref,event,beatId,port,kind,system,direction,atTick=tick,maxDepth=32,limit=256}=args;
    const parts=typeof beatId==='string'&&beatId.startsWith('ink:beat:')?beatId.slice(9).split('/'):[];
    const key=port===undefined?null:data.portOf(world,port);
    const type=direction??(key!==null&&own(state.outputs,key)?'output':'input');
    check([ref,event,beatId,port,kind].filter(v=>v!==undefined).length===1&&
      [ref,event,port,kind,system,entity].every(v=>v===undefined||typeof v==='string')&&
      (direction===undefined||key!==null&&['input','output'].includes(direction))&&
      [atTick,maxDepth,limit].every(Number.isSafeInteger)&&I.trace_limits(atTick,tick,maxDepth,limit),
      'Causal trace needs one of id, event, beatId, port or kind and a bounded tick or traversal limit');
    check(beatId===undefined||parts.length===3&&parts.every(id),'Causal trace needs a native beat ID');
    const matches=state.nodes.map(row=>{
      const selected=ref!==undefined?row.id===ref:beatId!==undefined?
        parts[0]===world.id&&row.event===parts[2]&&branchAt(stream,row.tick)===parts[1]:
        event!==undefined?row.event===event:key!==null?row.port===key&&row.type===type:row.kind===kind;
      return I.trace_match(row.tick,atTick,system===undefined||row.system===system,
        entity===undefined||[row.data.entity,row.data.body,row.data.place].includes(entity),selected);
    });
    const root=state.nodes[I.trace_root(matches)];
    if(!root)return {status:'missing',reason:state.dropped?'No matching retained cause':'No matching cause'};
    const {status,...graph}=walk(state,[root.id],maxDepth,limit,{world:world.id,stream});
    return {status:'ok',value:{status,root:root.id,...graph}};
  }
  const begin=beginFactory(I,{check,record,id,own,freeze,buffered,...data});
  return {policy,savedReference,validate,initial,begin,walk,trace};
}
