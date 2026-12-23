import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/assets.mjs';
import {installConstruction} from '../web/portscene-construction.mjs';

const {near,report}=suite('cutaway, SDF guards and derived assets');
const lookup=path=>path.split('.').reduce((a,k)=>a[k],original);
const {KIT:K}=original,P=K.procedural;
const C={},D={},G={},full=[];
installConstruction({ink(name){assert.equal(name,'portscene_assets');return I;},load:lookup,original:lookup,
  provide(path,fn,{partial}){
    const [,group,key]=path.match(/\.(cutaway|sdfDerivedAssets|sdfProtection)\.(\w+)$/)??[];
    if(!group)return;
    ({cutaway:C,sdfDerivedAssets:D,sdfProtection:G})[group][key]=fn;
    if(!partial)full.push(path);
  }});
assert.equal(full.length,9);
function same(fn){
  const a=fn(K.cutaway,P.sdfDerivedAssets,P.sdfProtection),b=fn(C,D,G);
  assert.deepStrictEqual(b,a);
  near(a,b,'assets',0);
}
function fail(fn){
  same((...args)=>{
    try{fn(...args);}catch(e){return [e.name,e.message,e.code,e.kind,e.feature,e.reason];}
    assert.fail('expected rejection');
  });
}
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const sphere={type:'sphere',center:[.1,.2,.3],radius:.76};
const definition={planes:[{normal:[.2,.3,.4],point:[.1,.2,.3]},{normal:[1,0,0],offset:.3,keep:'negative'}],
  regions:{include:[sphere,{type:'box',...bounds}],exclude:[{...sphere,radius:.1}]},depth:[null,3],edge:{width:.18}};
for(const raw of [undefined,null,false,{},definition,{depth:[.25,null]},{regions:{include:[sphere]}}]){
  same(c=>c.prepare(raw));
  const section=C.prepare(raw);
  if(!section)continue;
  assert.equal(C.prepare(section),section);
  assert.equal(K.cutaway.prepare(section),section);
  same(c=>c.uniforms(section,.23));
  for(const p of [[0,0,0,1],[.1,.2,.3,2],[-1,.22,.13,.1],[.7,.2,.4,2],[2,3,4,9]]){
    same(c=>c.margin(section,...p));
  }
  for(const d of [-1,0,.12,.18,1])same(c=>c.edgeWeight(section.edge,d));
}
fail(c=>c.prepare({depth:[1,0]}));
fail(c=>c.prepare({regions:{include:[{...sphere,radius:-2}]}}));
const guards=['wall','opening','seam','corner'].map(kind=>({id:kind,kind,bounds}));
assert.equal(G.check(guards),guards);
same((c,d,g)=>g.check());
fail((c,d,g)=>g.check([guards[0],guards[0]]));
for(const change of ['add','cut','shift'])same((c,d,g)=>g.blocked(guards,[bounds.min,bounds.max],change));
same((c,d,g)=>g.blocked(guards,[[3,4,5],[4,5,6]],'cut'));
const chunks=[{bounds,triangles:1,positions:[-2,-2,0,2,-2,0,0,2,0],indices:[0,1,2],faceMaterials:[3]}];
for(const materials of [true,false])same((c,d,g)=>g.faceKey(chunks[0],0,materials));
for(const points of [[],[[0]],[[2],[10],[1],[2],[-1],[.2],[.02]],[[1,2],[1,2],[1,2,0],[1]]])
  same((c,d,g)=>g.faceKey(chunks[0],0,false,points));
same((c,d,g)=>g.retainFaces(guards[2],['a'],['a']));
fail((c,d,g)=>g.retainFaces(guards[2],['a'],['b']));
const positive={cell:.2,distance:()=>1};
same((c,d,g)=>g.verify(guards.slice(2),chunks,positive,{chunks,bricks:positive}));
same((c,d,g)=>g.verify([guards[1]],[],positive));
same((c,d,g)=>g.verify(guards,chunks,positive,null,[]));
fail((c,d,g)=>g.verify(guards,chunks,positive));
fail((c,d,g)=>g.verify([guards[1]],chunks,positive));
fail((c,d,g)=>g.verify([guards[2]],chunks,positive,{chunks,bricks:{distance:()=>-1}}));
fail((c,d,g)=>g.verify([guards[3]],[],positive));
for(const spec of [undefined,{splats:true},{shadow:true,splats:{maxSplats:10}}])same((c,d)=>d.settings(spec));
fail((c,d)=>d.settings({splats:{maxSplats:0}}));
const materials=[{id:'red',color:0xff3355}];
same((c,d)=>d.paint(undefined,chunks[0],materials));
same((c,d)=>d.paint(()=>({uvs:[0,1],materials}),chunks[0],materials));
fail((c,d)=>d.paint(()=>({uvs:[],materials:[]}),chunks[0],materials));
const pigment=alpha=>()=>({uvs:[0,0],materials:[{id:'red',texture:{pixels:Uint8Array.of(33,1,2,alpha)}}]});
same((c,d)=>d.paint(pigment(255),chunks[0],materials));
fail((c,d)=>d.paint(pigment(254),chunks[0],materials));
const bricks=P.sparseBricks.create({cell:.25,brickSize:4,base:(x,y,z)=>Math.hypot(x,y,z)-.55});
const revision=P.brickMeshes.create({objectId:'orb',bricks,bounds,materials,derived:{splats:true}}).current();
const {mesh,positions,indices}=revision.chunks.find(row=>row.mesh);
const coreGuard={...guards[0],bounds:{min:[-.05,-.05,-.05],max:[.05,.05,.05]}};
same((c,d,g)=>g.verify([coreGuard],revision.chunks,bricks));
same((c,d,g)=>g.verify(guards.slice(2),revision.chunks,bricks,revision));
fail((c,d,g)=>g.verify([coreGuard],[],bricks));
same((c,d)=>{
  const result=d.splats(mesh,positions,indices,30000);
  return [result.count,result.data];
});
fail((c,d)=>d.splats(mesh,positions,indices,0));
same((c,d)=>{
  const {assets,shape}=d.assemble(revision.chunks,revision.trace,{shadow:true,maxSplats:5000});
  assert.equal(d.assemble([],revision.trace,{},shape).shape,shape);
  return [assets.meshes.length,assets.splats.length,assets.collision.distance([0,0,0]),assets.shadow.distance(2,3,1),
    assets.pick({origin:[0,0,2],direction:[.1,0,-1]})];
});
same((c,d)=>{
  const w=d.splatWorld(revision,{seed:99});
  assert.equal(w.brickSnapshot,revision);
  return [w.count,w.radius,w.seed,w.data];
});
fail((c,d)=>d.splatWorld({}));
report();
