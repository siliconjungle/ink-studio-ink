import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as routing} from '../build/portcurve/routing.mjs';
import {functions as transport} from '../build/portcurve/transport.mjs';
import {installRouting} from '../web/portcurve.mjs';

const {near,report}=suite('terrain, fast marching, adaptive transport, parcels and projected roads');
const ref=original.KIT.procedural.routes,api={projected:{}},registered=new Set();
let installing=true;
const guarded=module=>Object.fromEntries(Object.entries(module).map(([name,fn])=>[name,(...args)=>{
  assert(!installing,'eager Ink call '+name);
  return fn(...args);
}]));
installRouting({ink:k=>guarded(({portcurve_routing:routing,portcurve_transport:transport})[k]),
  load:key=>key.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn,meta){
    const k=path.split('.').pop(),projected=k==='create';
    assert.equal(path,'KIT.procedural.routes.'+(projected?'projected.':'')+k);
    assert(!registered.has(path));
    assert(meta.partial);
    registered.add(path);
    assert.equal(fn.length,(projected?ref.projected:ref)[k].length);
    (projected?api.projected:api)[k]=fn;
  }});
installing=false;
assert.equal(registered.size,8);
const compare=(name,exercise)=>near(exercise(ref),exercise(api),name,0);
const unpack=({route,...row})=>({...row,route:route&&[route.length,route.points]});
const start=[0,0,0],end=[4,.4,3],height=(x,z)=>x*.1,box={min:[-1,-1,-1],max:[5,1,4]};
const common={height,bounds:box,sampleStep:.13,minClearance:0,maxSlope:1,cost:(_,y)=>y*y};
for(const spec of [{},{maxCells:2},{maxVisits:1},{maxSamples:2},{turnCost:.2,slopeCost:.5,keepOut:(x,z)=>x>1&&x<2&&z<2},
  {maxSlope:.02},{clearance:x=>x-1},{lookAhead:0,cell:.7}]){
  compare('terrain',r=>unpack(r.terrain(start,end,{...common,...spec})));
}
compare('terrainSampler',r=>{
  const {edge,pin}=r.terrainSampler(common);
  return [pin(start),pin(end),edge(start,end),edge(end,start),edge(start,start),edge(start,[0,1,0])];
});
const bounds={min:[0,0],max:[5,4]};
for(const speed of [()=>1,(x,z)=>1+x*.1+z*.03,x=>x>=2&&x<=2.5?0:1]){
  compare('travelTime',r=>{
    const g=r.travelTime([[0,0],[1.2,2.1]],{speed,bounds,cell:.45});
    const result=[g.grid,g.values,g.work];
    for(const p of [[0,0],[.1,.1],[5,4],[2.1,2],[4.8,.1],[1,3.2]]){
      result.push(g.time(...p),unpack(g.trace(p,{height})),unpack(g.trace(p,{maxSteps:1})));
    }
    return result;
  });
}
for(const limit of [2,20]){
  compare('travelCosts',r=>{
    const g=r.travelCosts([[0,0],[1,10],[5,0],[4,Infinity]],limit),entries=[];
    const graph=[[[1,2],[2,1]],[[3,1]],[[1,1],[4,3]],[],[[3,2]],[[4,1]]];
    const advance=stop=>g.advance((i,offer)=>graph[i].forEach(edge=>offer(...edge)),stop,e=>entries.push(e));
    return [advance(v=>v>1),g.settled,advance(()=>false),g.settled,entries,graph.map((_,i)=>g.at(i))];
  });
}
const nodes=[{id:'a',pressure:1},{id:'b'},{id:'c'},{id:'d',pressure:0},{id:'e'}];
const edges=['ab','ac','cd','bd','bc'].map(([from,to],i)=>({id:from+to,from,to,resistance:i*.2}));
compare('adaptiveTransport',r=>{
  const g=r.adaptiveTransport({nodes,edges,exponent:1.2});
  const frame=({tick,time,nodes,edges,stats})=>({tick,time,nodes,edges,stats});
  const snap=g.checkpoint();
  return [frame(g.frame()),frame(g.step(4)),frame(g.edit({pressures:{d:.3},integrity:{ac:0,bc:.5}})),
    frame(g.step(2)),frame(g.restore(snap)),frame(g.reset())];
});
const outline=[[0,0],[7,0],[7,4],[0,4]];
for(const p of [outline,outline.slice().reverse(),[[0,0],[5,0],[5,1],[3,1],[3,4],[0,4]]]){
  compare('parcels',r=>r.parcels(p,{gap:.13,pitch:1.4,depth:3}));
  compare('medial',r=>{
    const {nodes,edges}=r.medial([p],{height,spacing:.7});
    return [nodes,edges.map(unpack)];
  });
}
function project(lib){
  const paint={width:2,height:2,data:new Uint8Array([255,0,0,255,0,255,0,255,0,0,255,255,255,0,255,100])};
  const road=lib.projected.create({path:[start,[0,0,4],[1,0,9],[4,.2,14]],width:3,
    strips:[{id:'road',paint,scroll:.4}],props:[{id:'post',distance:4,height:1.2,sizes:[{paint}]}]});
  const data=[road.length,road.sample(-1),road.sample(4.4,{offset:.5}),road.sample(100)];
  for(const camera of [{},{distance:2,lookElevation:.4},{distance:road.length}]){
    const output=road.render({width:45,height:32,camera,time:1.5});
    data.push(Object.fromEntries(Object.entries(output).filter(([,value])=>typeof value!=='function')));
  }
  return data;
}
compare('projected',project);
for(const key of ['terrain','travelTime','adaptiveTransport','medial','parcels'])
  assert.throws(()=>ref[key](),e=>{assert.throws(()=>api[key](),{message:e.message});return true;});
report();
