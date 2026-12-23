// Adapted from pu48-hydraulic-flow. Host arrays hold the sparse graph and per-step buffers.
export function hydraulic(I){
  const head=(node,stock)=>I.head(node.elevation,node.precharge,stock,node.area);
  const drop=(nodes,stocks,pipe,boost)=>I.drop(head(nodes[pipe.from],stocks[pipe.from]),boost,head(nodes[pipe.to],stocks[pipe.to]));
  const zero=n=>new Float64Array(n);

  function advance({nodes,pipes,leaks,specificWeight},state,controls,dt){
    const volume=Float64Array.from(state.volume), position=state.position.slice(), size=nodes.length;
    const pipeFlow=zero(pipes.length), leakFlow=zero(leaks.length), outgoing=zero(size), incoming=zero(size), change=zero(size);
    const k=zero(size), heads=zero(size), amounts=zero(pipes.length), vents=zero(leaks.length);
    const conductance=pipes.map((edge,i)=>I.product(edge.conductance,controls.valves[i]));
    const venting=leaks.map((edge,i)=>I.product(edge.conductance,controls.leaks[i]));
    for(let i=0;i<pipes.length;i++){
      const {from,to}=pipes[i];
      k[from]=I.accumulate(k[from],conductance[i]);k[to]=I.accumulate(k[to],conductance[i]);
    }
    for(let i=0;i<leaks.length;i++)k[leaks[i].node]=I.accumulate(k[leaks[i].node],venting[i]);
    const steps=I.steps(dt), h=I.ratio(dt,steps);
    const relax=nodes.map(({area},i)=>I.relax(h,k[i],area));
    let lost=0;
    for(let tick=0;tick<steps;tick++){
      outgoing.fill(0);incoming.fill(0);change.fill(0);
      for(let i=0;i<size;i++)heads[i]=head(nodes[i],volume[i]);
      for(let i=0;i<pipes.length;i++){
        const {from,to,oneWay,maxFlow,piston}=pipes[i];
        let force=I.drop(heads[from],controls.boosts[i],heads[to]);
        if(piston)force=I.loaded(force,controls.loads[i],specificWeight,piston.area);
        let amount=I.request(conductance[i],h,force,relax[from],relax[to],!!oneWay,maxFlow);
        if(piston)amount=I.strokeLimit(amount,position[i],piston.area,piston.stroke);
        amounts[i]=amount;
        const [source,target]=amount>=0?[from,to]:[to,from];
        outgoing[source]=I.accumulate(outgoing[source],I.magnitude(amount));incoming[target]=I.accumulate(incoming[target],I.magnitude(amount));
      }
      for(let i=0;i<leaks.length;i++){
        const {node,outsideHead,maxFlow}=leaks[i];
        const amount=I.vent(maxFlow,h,venting[i],heads[node],outsideHead,relax[node]);
        vents[i]=amount;outgoing[node]=I.accumulate(outgoing[node],amount);
      }
      for(let i=0;i<pipes.length;i++){
        const requested=amounts[i];
        if(!requested)continue;
        const {from,to,piston}=pipes[i], [source,target]=requested>0?[from,to]:[to,from];
        const amount=I.transfer(requested,volume[source],outgoing[source],nodes[target].capacity,volume[target],incoming[target]);
        change[source]=I.difference(change[source],amount);change[target]=I.accumulate(change[target],amount);
        const signed=I.directed(requested,amount);
        pipeFlow[i]=I.accumulate(pipeFlow[i],signed);
        if(piston)position[i]=I.piston(position[i],signed,piston.area,piston.stroke);
      }
      for(let i=0;i<leaks.length;i++){
        if(!vents[i])continue;
        const {node}=leaks[i], amount=I.loss(vents[i],volume[node],outgoing[node]);
        change[node]=I.difference(change[node],amount);leakFlow[i]=I.accumulate(leakFlow[i],amount);lost=I.accumulate(lost,amount);
      }
      for(let i=0;i<size;i++)volume[i]=I.volume(volume[i],change[i],nodes[i].capacity);
    }
    return {volume:Array.from(volume),position,pipeFlow:Array.from(pipeFlow,n=>I.ratio(n,dt)),leakFlow:Array.from(leakFlow,n=>I.ratio(n,dt)),lost};
  }
  return {head,drop,advance};
}
