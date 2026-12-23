const integer=(x,min,max)=>Number.isSafeInteger(x)&&x>=min&&x<=max;
const valid=p=>Array.isArray(p)&&p.length===2&&p.every(x=>Number.isFinite(x)&&Math.abs(x)<=1e6);
const pair=({a,b})=>[a,b];
const invalid=()=>Error('Delaunay needs finite planar points, valid constraint indices and work limits');

export function triangulation(I,data){
  function solve(points,{maxChecks=16000000,maxFlips=30000},links,sizes){
    if(!integer(maxChecks,1,60000000)||!integer(maxFlips,1,200000))throw invalid();
    const domain={points,maxChecks,maxFlips};
    const result=sizes?I.polygon(domain,sizes):I.delaunay(domain,links);
    const {checks,flips,error}=result.work;
    if(error)throw Error(error);
    const triangles=result.triangles.map(({a,b,c})=>[a,b,c]);
    return data.freeze({points,triangles,...(!sizes&&{edges:result.edges.map(pair)}),
      constraints:result.fixed.map(pair),work:{checks,flips}});
  }
  function delaunay(input,{constraints=[],maxChecks,maxFlips}={}){
    if(!Array.isArray(input)||!integer(input.length,1,6000)||!input.every(valid)||
      !Array.isArray(constraints)||constraints.length>14000||
      !constraints.every(e=>Array.isArray(e)&&e.length===2&&e[0]!==e[1]&&
        e.every(i=>integer(i,0,input.length-1))))throw invalid();
    const links=constraints.map(([a,b])=>({a,b}));
    return solve(input.map(p=>p.slice()),{maxChecks,maxFlips},links);
  }
  function triangulatePolygon(rings,options={}){
    if(!Array.isArray(rings)||!rings.length||rings.length>1024)throw Error('Polygon triangulation needs boundary rings');
    const points=[],sizes=[];
    for(const ring of rings){
      if(!Array.isArray(ring)||ring.length<3||ring.length>6001||!ring.every(valid))
        throw Error('Polygon rings need at least three finite planar points');
      const closed=ring[0].every((v,i)=>v===ring.at(-1)[i]);
      const n=ring.length-(closed?1:0);
      if(n<3||points.length+n>6000)throw Error('Polygon exceeds its point budget');
      for(let i=0;i<n;i++)points.push(ring[i].slice());
      sizes.push(n);
    }
    return solve(points,options??{},[],sizes);
  }
  return {delaunay,triangulatePolygon};
}
