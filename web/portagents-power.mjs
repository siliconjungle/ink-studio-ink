// Public layouts have named properties and allocation records share a sink
// object across providers. Keep those identities while adapting the Ink ABI.
export function power(I){
  function zeros(rows){
    const values=I.zeros(rows.length);
    return rows.map((_,i)=>values[i]);
  }
  function dispatch(layout,state,commands,closed,dt){
    const grid={
      buses:layout.buses.length,
      lines:layout.lines.map(({from,to},i)=>({from,to,closed:!!closed[i]})),
      generators:layout.generators.map(row=>row.bus),
      loads:layout.loads.map(row=>row.bus),
      batteries:layout.batteries.map((row,i)=>({
        bus:row.bus,capacity:row.capacity,energy:state.energy[i],
        dischargeWatts:row.dischargeWatts,dischargeEfficiency:row.dischargeEfficiency,
        chargeWatts:row.chargeWatts,chargeEfficiency:row.chargeEfficiency
      })),
      order:Array.from(layout.loadOrder)
    };
    const result=I.dispatch(grid,Array.from(commands.supply),Array.from(commands.demand),dt);
    let sink;
    for(const allocation of result.allocations){
      const {to}=allocation;
      if(sink&&sink.kind===to.kind&&sink.index===to.index)allocation.to=sink;
      else sink=to;
    }
    return result;
  }
  return {dispatch,zeros};
}
