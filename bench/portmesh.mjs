// Build each implementation's retained document once, outside measurement.
export function workloads(add){
  add('mesh/health over a 10 by 10 quad patch',({KIT:{meshTopology:T}})=>{
    const vertices=Array.from({length:121},(_,i)=>({id:'v'+i,position:[i%11,Math.floor(i/11),0]}));
    const faces=Array.from({length:100},(_,i)=>({
      id:'f'+i,corners:[0,1,12,11].map((offset,k)=>({id:'c'+i+'/'+k,vertex:'v'+(i+Math.floor(i/10)+offset)}))
    }));
    const doc=T.create({id:'patch',vertices,faces});
    return ()=>{const {work,counts}=T.health(doc);return work.trianglePairs+counts.selfIntersections;};
  });
}
