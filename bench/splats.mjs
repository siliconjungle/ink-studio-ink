// Prepare inputs separately so each implementation owns its caches.
export function workloads(add){
  add('splats/projected hatch with ribbon mapping',({SplatEffects})=>{
    const points=Array.from({length:16},(_,i)=>[i*.25,0,Math.sin(i*.5)]);
    const layer=SplatEffects.layer({pattern:'hatch',projection:{type:'ribbon',points},
      scroll:[.1,.2],scale:.2,width:.13,ink:true},{},()=>[.2,.4,.6]);
    const samples=Array.from({length:128},(_,i)=>({position:[i/32,.05,.1],time:i/60,footprint:.016}));
    const base=[1,1,1];
    return i=>layer.sample(samples[i&127],base)[3];
  });
  add('splats/seekable two-channel stamp field',({KIT})=>{
    const field=KIT.splatEffects.field({width:32,height:32,channels:{mist:{decay:.2},heat:{combine:'sum'}},
      stamps:Array.from({length:12},(_,i)=>({at:[.5+i*.15,1.2],radius:.35,speed:.08,
        shape:i%2?'ring':'disk',velocity:[.05,.1],values:{mist:.7,heat:.3}}))});
    return i=>{
      const frame=field.frame((i&127)/60);
      return frame.sample('heat',1.5,1.3)+frame.sample('mist',1.4,1.55);
    };
  });
}
