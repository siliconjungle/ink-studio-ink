// The linker copies frozen namespaces separately. A stock operation can
// therefore have different containers at two paths, even when its original
// registry entry is shared. A user-supplied lookalike is never a stock alias.
function table(P,owner){
  if(owner==='sdf')return P.sceneGraph.sdfOperations;
  if(owner==='arrays')return P.graph.arrays.operations;
  return P.graphFunctions.operations;
}
export function sameOperation(K,original,name,template,owner){
  const P=K.procedural;
  if(template===table(P,owner)[name])return true;
  if(template!==P.graph.operations?.[name])return false;
  const before=original('KIT.procedural');
  return table(before,owner)[name]===before.graph.operations[name];
}
export function resolveOperation(K,original,name,operations,groups){
  if(Object.hasOwn(operations,name))return operations[name];
  if(Object.hasOwn(groups,name))return groups[name];
  const kernel=K.world?.kernels?.operation(name);
  const registry=K.procedural.graph.operations;
  const stock=Object.hasOwn(registry??{},name)?registry[name]:null;
  if(kernel==null)return stock;
  // A late kernel registration still takes precedence over the static table.
  return stock&&original('KIT.procedural.graph.operations')[name]===kernel?stock:kernel;
}

export function scheduleWorkers(I,workers,schedule,order,configs){
  const slots=new Map(order.map((name,i)=>[name,i]));
  const nodes=[];
  try{
    for(const name of order){
      const config=configs.get(name),allowed=!!workers.permits(config);
      const deps=allowed?config.bindings.flatMap(([, ,link])=>link.kind==='node'?[slots.get(link.id)]:[]):[];
      nodes.push({allowed,deps});
    }
  }finally{
    // Preserve the admitted prefix if a host policy throws during placement.
    let block;
    const layout=I.layout(nodes);
    for(const [i,{local,start,level}] of layout.entries()){
      const name=order[i];
      if(local){schedule.push(name);continue;}
      if(start){block={nodes:[],waves:[]};schedule.push(block);}
      block.nodes.push(name);
      (block.waves[level]??=[]).push(name);
    }
  }
}

export function invalidation(I,previous,bindings,values,matches,
  {seed,diagnostics,clock,time,take,sequence,sameSystem,trace}){
  const differences={cold:!previous,seed:previous?.seed!==seed,diagnostics:previous?.diagnostics!==diagnostics,
    clock,time:previous?.time!==time,take:previous?.take!==take,sequence:previous?.sequence!==sequence,system:!sameSystem};
  const {reused,reasons,sockets}=I.invalidate(differences,previous?values.map(matches):[],!!trace);
  if(!trace)return {reused};
  const invalidated=reasons.map(kind=>({kind}));
  for(const i of sockets){
    const [socket,,link]=bindings[i];
    invalidated.push({kind:link.kind,socket,...(link.kind==='input'&&{input:link.id}),
      ...(link.kind==='node'&&{node:link.id,port:link.port})});
  }
  return {reused,receipt:{computeMs:0,invalidated}};
}
