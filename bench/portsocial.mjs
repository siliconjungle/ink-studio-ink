// Fixed fixtures exercise world services independently of the
// runtime scheduler. Construct all inputs before entering the measured loop.
export function workloads(add){
  add('world/tridiagonal 64-row solver',({KIT:{world:{solvers}}})=>{
    const matrix={lower:new Float64Array(63).fill(-1),upper:new Float64Array(63).fill(-1),
      diagonal:Float64Array.from({length:64},(_,i)=>i%7===0 ? .25 : 4)};
    const rhs=Float64Array.from({length:64},(_,i)=>Math.sin(i*.25));
    return i=>solvers.tridiagonal(matrix,rhs).solution[i&63];
  });
  add('world/signed vector transfer settlement',({KIT:{world:{transfers}}})=>{
    const account={type:'vec3',resource:'momentum',units:'kg m/s',
      read:balance=>({balance,min:[-10,-10,-10],max:[10,10,10]}),write:(_,value)=>value};
    const plan=transfers.bind({a:{accounts:{v:account}},b:{accounts:{v:account}}});
    const request={from:'a/v',to:'b/v',amount:[1,-4,2]};
    const a=[3,1,-2],b=[0,-8,0],root=value=>value;
    return i=>{
      const states={a,b};
      const receipt=plan.settle(states,request,i,'world',root);
      return receipt.applied[1]+states.a[2]+states.b[0];
    };
  });
  add('world/story eligibility across 48 objectives',({KIT:{world:{storyStages}}})=>{
    const keys=Array.from({length:48},(_,i)=>'task'+i);
    const stage={objectives:Object.fromEntries(keys.map((key,i)=>[key,{optional:i%4===0}]))};
    const progress=Object.fromEntries(keys.slice(0,36).map(key=>[key,{result:'completed'}]));
    const branches=keys.map(key=>({requires:[key]}));
    return i=>storyStages.eligibility(stage,branches[i%48],progress).pending.length;
  });
}
