export function workloads(add){
  add('curve/helix with 128 segments',({KIT:{curve}})=>{
    const center=[1,2,-3];
    return i=>curve.helix(center,2,4,3,128)[i%129][0];
  });
  add('cellular/reversible block gas 32x32',({KIT:{cellular}})=>{
    const grid=cellular.create({width:32,height:32,boundary:'wrap',rule:cellular.rules.blockGas(),
      initial:({x,y})=>((x*17+y*23)%13)<5?1:0});
    return i=>{
      grid.step();
      const result=grid.get(i&31,(i>>>5)&31);
      grid.back();
      return result;
    };
  });
}
