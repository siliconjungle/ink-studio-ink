// The graph uses dense IDs. Keep external pins, lookup Maps and arbitrary
// obstruction records at the query boundary.
export function supplyQuery(I){
  return function create(layout,system){
    const {accounts,processes,routes,resources,processIndex,routeIndex,accountIndex}=layout;
    const pin=i=>system+'/'+accounts[i].key;
    const table=(kind,rows)=>rows.map((row,i)=>({kind,i,row,id:kind+'/'+row.key}));
    const entries=[...table('stock',accounts),...table('process',processes),...table('link',routes)];
    const offset={stock:0,process:accounts.length,link:accounts.length+processes.length};
    const id=i=>entries[i].id;
    function resolve(args,target){
      const key=args.process??args.link??args.account??target?.entity;
      if(args.link!==undefined)return ['link',routeIndex.get(key)];
      if(args.account!==undefined)return ['stock',accountIndex.get(
        typeof key==='string'&&key.startsWith(system+'/')?key.slice(system.length+1):key)];
      if(args.container!==undefined&&args.resource!==undefined){
        const i=accountIndex.get(args.container+'.'+args.resource);
        return ['stock',accounts[i]?.container===args.container&&resources[accounts[i].resource].key===args.resource?i:undefined];
      }
      return ['process',processIndex.get(key)];
    }
    function supply({state,target,args}){
      const [kind,index]=resolve(args,target);
      if(index===undefined)return {status:'missing',reason:'Choose a known process, link or stock account'};
      const limit=args.limit??128;
      if(!Number.isFinite(limit)||!I.validLimit(limit))throw Error('Logistics trace limit must be between 1 and 512');
      const root=offset[kind]+index;
      const rows=entries.map(({kind,i,row})=>{
        const base={kind,src:0,dst:0,inputs:[],outputs:[],stock:0,shipments:[],status:'',reason:'',blocked:[],idle:false};
        if(kind==='stock')return {...base,stock:state.stocks[i]};
        if(kind==='link'){
          const report=state.links?.[i];
          return {...base,src:row.from,dst:row.to,status:report?.status??'',reason:report?.reason??'',
            shipments:state.shipments?.[i]?.map(item=>item.amount)??[]};
        }
        const report=state.process?.[i];
        return {...base,inputs:row.inputs.map(p=>p.account),outputs:row.outputs.map(p=>p.account),
          status:report?.status??'',idle:state.jobs?.[i]===null,
          blocked:report?.blocked?.map(({account,reason})=>({account,reason}))??[]};
      });
      const result=I.trace(rows,accounts.length,root,limit);
      const nodes=result.nodes.map(({id:key,inTransit})=>{
        const {id,kind,i,row}=entries[key];
        if(kind==='stock')return {id,kind,account:pin(i),stock:state.stocks[i],capacity:row.max,units:resources[row.resource].units};
        if(kind==='link')return {id,kind,from:pin(row.from),to:pin(row.to),inTransit,...state.links[i]};
        const report=state.process[i],blocked=report.blocked.map(part=>({...part,account:pin(part.account)}));
        return {id,kind,recipe:row.recipe,remaining:state.jobs[i],completed:state.complete[i],...report,blocked};
      });
      const edges=result.edges.map(({src,dst,relation})=>({from:id(src),to:id(dst),relation}));
      const bottlenecks=result.stops.map(({node,reason,detail,index})=>{
        const stop={node:id(node),reason},i=entries[node].i;
        if(detail==='part'){
          const {account,amount,available}=state.process[i].blocked[index];
          return {...stop,account:pin(account),amount,available};
        }
        if(detail==='balance')return {...stop,account:pin(index),available:state.stocks[index]};
        if(detail==='pin')return {...stop,account:pin(index)};
        if(detail==='obstruction')return {...stop,...state.links[i].obstruction};
        return stop;
      });
      return {status:'ok',value:{root:id(root),time:state.time,nodes,edges,bottlenecks,truncated:result.truncated}};
    }
    return {supply,pin};
  };
}
