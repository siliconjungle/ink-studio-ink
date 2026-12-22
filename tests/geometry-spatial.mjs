import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {spatial,transforms,worldSpatial} from '../web/geometry-spatial.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as I} from '../build/geometry/spatial.mjs';

const K=original.KIT;
const {near,calls,number,random,vec,report}=suite('Spatial trees, moving grid, probes and transforms');
const A=K.procedural.spatial,B=spatial(I);
const WA=K.world.spatial,WB=worldSpatial(I);
const TA=K.procedural.transforms,TB=transforms(I,math(m).M);
for(const [a,b] of [[A,B],[WA,WB],[TA,TB]])assert.deepEqual(Object.keys(a).sort(),Object.keys(b).sort());
const bounds=calls(A,B),transform=calls(TA,TB);
const cube=(center,r=1)=>({min:center.map(c=>c-r),max:center.map(c=>c+r)});
const origin=[0,0,0];
bounds('boxOf',[]);
for(let i=0;i<256;i++){
  const p=vec(3,7),d=vec(),b=cube(vec(3,4),2),c=cube(p);
  bounds('bounds',b);bounds('overlap',b,c);bounds('expand',b,number());
  bounds('contains',b,p);bounds('contains',b,p.slice(0,2));
  bounds('rayBox',b,p,d,15);bounds('rayBox',b,p,origin,Infinity);
  bounds('boxOf',[p,d,...[b.min,c.max]]);
  const pose=transform('local',{position:p,rotation:i%2?vec():number(),scale:[number()+1.3,-2,.4]});
  transform('point',pose,d);transform('normal',pose,d);transform('inversePoint',pose,d);
  transform('bounds',pose,b);transform('distanceScale',pose);
  transform('combine',pose,TA.local({scale:-1.2,rotation:.23}));
}
for(const bad of [null,{min:[1,0,0],max:origin},{min:origin,max:[1,Infinity,1]}])
  assert.throws(()=>B.bounds(bad),/finite ordered spatial bounds/);
assert.throws(()=>TB.local({scale:0}),/nonzero scale/);
assert.throws(()=>TB.distanceScale({R:Array(9).fill(0)}),/invertible matrix/);
for(const n of [0,1,8,9,17,95,641]){
  const records=Array.from({length:n},(_,id)=>({id,bounds:cube(id%5?vec(3,7):origin,1+random()*2)}));
  const indices=[A.pointIndex(records),B.pointIndex(records)];
  if(n)records[0].bounds.min.fill(200);
  for(let i=0;i<40;i++){
    const p=i%3?vec(3,7):origin,d=vec(),q=cube(p,2);
    const runs=indices.map(index=>{
      const points=[],boxes=[],rays=[];
      index(p,record=>{assert.equal(record,records[record.id]);points.push(record.id);return false;});
      const done=index.box(q,record=>{boxes.push(record.id);return boxes.length!==i;});
      index.ray(p,d,Infinity,record=>rays.push(record.id));
      return {done,points,boxes,rays};
    });
    near(...runs,'index');
  }
}
const probes=[A,B].map(api=>api.probeFootprint({cell:1,budget:9}));
let sealed;
for(let i=0;i<40;i++){
  const p=vec(3,2);
  for(const probe of probes)probe.record(p,i*.01);
  if(i===10)sealed=probes.map(index=>index.seal());
}
for(const snapshots of [sealed,probes.map(index=>index.seal())]){
  near(...snapshots.map(x=>x.regions),'sealed regions');
  assert.ok(Object.isFrozen(snapshots[1].regions[0].min));
  for(let i=0;i<40;i++){
    const b=cube(vec(3,4));
    near(...snapshots.map(x=>x.intersects(b)),'intersects');
  }
}
const trees=[WA.create(),WB.create()];
const set=(id,p)=>{
  const item={...cube(p,.9),rank:100-id,value:p};
  for(const tree of trees)tree.set(id,item);
};
for(let i=0;i<111;i++)set(i,i%5?vec(3,10):origin);
for(let i=0;i<320;i++){
  const p=vec(3,10);
  if(i%43===17)for(const tree of trees)tree.remove(i%111);
  if(i%3)set(i%111,vec(3,i<160?10:40));
  if(i%19===5)set((i+10)%111,origin);
  const q=cube(p,i%10===0?100:6);
  const results=trees.map(tree=>{
    const overlap=[],scanned=[],checked=[];
    tree.overlap(q.min,q.max,row=>overlap.push(row.id));
    tree.overlap(q.min,q.max,row=>scanned.push(row.id),true);
    const nearest=tree.nearest(p,(row,at)=>{
      checked.push(row.id);return K.V.dist(row.value,at);
    });
    return {overlap,scanned,nearest,checked,work:tree.work()};
  });
  near(...results,'refit '+i);
}
assert.ok(trees[1].work().refits>100);
const grids=[WA.grid(2.25),WB.grid(2.25)];
const items=Array.from({length:150},(_,i)=>{
  const p=i%53?vec(3,10):[1e25,0,0];
  return grids.map(g=>g.add(p,i));
});
for(let i=0;i<150;i++){
  const v=vec(3,10),q=cube(v,i%11?3:1000);
  const lists=grids.map((g,j)=>{
    const seen=[];
    if(i%3)g.move(items[i][j],v);
    else g.remove(items[i][j]);
    g.overlap(q.min,q.max,id=>seen.push(id));
    return seen;
  });
  near(...lists,'grid');
}
report();
