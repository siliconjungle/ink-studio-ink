// Measure repeated graph evaluation separately from track construction.
export function workloads(add){
  add('portgraph/keyframe pose with cubic easing',({KIT:{procedural:{graph}}})=>{
    const run=graph.operations['anim.keyframes'].instantiate();
    const channels={p:'vector',angle:'radians',gain:'positive'};
    const keys=Array.from({length:48},(_,i)=>({time:i/12,ease:[.35,0,.6,1],
      value:{p:[i/12,i%4,i%9],angle:i*.32,gain:.1+i/48}}));
    const inputs={channels,keys,options:{}};
    run(inputs,{time:0});
    return i=>{
      const {value}=run(inputs,{time:(i%375)/96});
      return value.p[1]+value.angle+value.gain;
    };
  });
  add('portgraph/seeded tiles over 16x12 cells',({KIT:{procedural:{graph}}})=>{
    const settings={bounds:{min:[-8,-6],max:[8,6]},mask:()=>.7,vector:(x,y)=>[y,-x]};
    const run=graph.operations.tiles.run;
    return i=>{
      const {value}=run({settings},{seed:i,time:i/24});
      return value.length+(value[0]?.rotation??0);
    };
  });
}
