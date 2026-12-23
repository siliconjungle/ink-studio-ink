// Fixed fixtures exercise a solver and story eligibility independently of the
// runtime scheduler. Construct all inputs before entering the measured loop.
export function workloads(add){
  add('world/tridiagonal 64-row solver',({KIT:{world:{solvers}}})=>{
    const matrix={lower:new Float64Array(63).fill(-1),upper:new Float64Array(63).fill(-1),
      diagonal:Float64Array.from({length:64},(_,i)=>i%7===0 ? .25 : 4)};
    const rhs=Float64Array.from({length:64},(_,i)=>Math.sin(i*.25));
    return i=>solvers.tridiagonal(matrix,rhs).solution[i&63];
  });
  add('world/story eligibility across 48 objectives',({KIT:{world:{storyStages}}})=>{
    const keys=Array.from({length:48},(_,i)=>'task'+i);
    const stage={objectives:Object.fromEntries(keys.map((key,i)=>[key,{optional:i%4===0}]))};
    const progress=Object.fromEntries(keys.slice(0,36).map(key=>[key,{result:'completed'}]));
    const branches=keys.map(key=>({requires:[key]}));
    return i=>storyStages.eligibility(stage,branches[i%48],progress).pending.length;
  });
}
