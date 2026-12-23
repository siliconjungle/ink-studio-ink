// Each implementation receives an independent network. Factorization and
// tracer updates are inside the measurement, input construction is outside.
function network(){
  const rooms=Array.from({length:12},(_,i)=>({volume:5+i*.5}));
  const openings=Array.from({length:18},(_,i)=>({from:i%12,to:i<12?i+1:(i+5)%12,
    conductance:.1+i*.02,mixing:.05+i*.003}));
  const settings=openings.map((_,i)=>({open:i%4 ? .8 : .5,drive:(i%5-2)*.025}));
  return {rooms,openings,settings};
}

export function workloads(add){
  add('world/12-room pressure balance',({KIT:{world:{airTransport}}})=>{
    const {rooms,openings,settings}=network();
    return i=>airTransport.airflow(rooms.length,openings,settings).pressure[i%rooms.length];
  });
  add('world/12-room implicit transport with three tracers',({KIT:{world:{airTransport}}})=>{
    const {rooms,openings,settings}=network();
    const {flow}=airTransport.airflow(rooms.length,openings,settings);
    const tracers=[{decay:0},{decay:.01},{decay:.05}],exterior=[[0,.1,.2]];
    const stock=tracers.map((_,j)=>rooms.map((room,i)=>room.volume*(i+j+1)*.025));
    const emissions=tracers.map((_,j)=>rooms.map((_,i)=>i===j ? .1 : 0));
    return i=>airTransport.transport(rooms,exterior,openings,settings,flow,tracers,stock,emissions,.04)[i%3].stock[i%12];
  });
}
