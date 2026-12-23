// A loop with two possible routes and a battery that can absorb spare supply.
export function workloads(add){
  add('world/power dispatch with switched lines',({KIT:{world:{powerDispatch}}})=>{
    const layout={buses:[0,1,2,3],lines:[{from:0,to:1},{from:2,to:1},{from:2,to:3},{from:0,to:3}],
      generators:[{bus:0},{bus:2}],loads:[{bus:1},{bus:3}],loadOrder:[1,0],
      batteries:[{bus:3,capacity:20,chargeWatts:4,dischargeWatts:6,chargeEfficiency:.8,dischargeEfficiency:.9}]};
    const state={energy:[9]},commands={supply:[5,6],demand:[8,6]};
    const switches=[[true,true,true,true],[true,true,true,false],[true,false,false,true],[false,true,false,false]];
    return i=>{
      const result=powerDispatch.dispatch(layout,state,commands,switches[i&3],.25);
      return result.delivered[0]+result.flows[2]+result.discharge[0];
    };
  });
}
