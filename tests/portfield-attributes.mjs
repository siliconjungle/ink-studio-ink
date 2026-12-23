import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portfield/attributes.mjs';
import {functions as search} from '../build/portfield/search.mjs';
import {functions as remap} from '../build/portfield/remap.mjs';
import {functions as topo} from '../build/portfield/topology.mjs';
import {functions as bvh} from '../build/portfield/bvh.mjs';
import {functions as lineageInk} from '../build/portfield/lineage.mjs';
import {installAttributes} from '../web/portfield-attributes.mjs';
const {near,report,vec}=suite('portfield-attributes');
const ref=original.KIT.procedural.attributes,api={};
installAttributes({ink:key=>key==='portfield_lineage'?lineageInk:key==='portfield_bvh'?bvh:key==='portfield_topology'?topo:key==='portfield_search'?search:key==='portfield_remap'?remap:I,provide:(name,fn,{partial})=>{
  const key=name.split('.').at(-1);
  assert.equal(partial,['mesh','entities','meshLineage'].includes(key));
  api[key]=fn;
},load:path=>path.split('.').reduce((o,k)=>o[k],original)});
assert.equal(Object.keys(api).length,16);
const points=[[0,0,0],[1,0,0],[0,1,0]],rows=points.map((point,i)=>({point,id:'p'+i,attributes:{key:i}}));
const specs={t:{type:'number',values:[0,.1,.9]},v:{type:'vec2',values:[0,1,1,2,1,3]},name:{values:['A','B','A']},
  c:{type:'label',values:[true,true,null],interpolation:'constant'},m:{values:[0,1,2],missing:[1]}};
const a=ref.table('point',rows,specs),b=api.table('point',rows,specs);
for(let i=0;i<3;i++)near(a.read(i),b.read(i));
for(const [key,channel] of a.channels)for(const weights of [[0,0,0],[.5,.5,0],[.2,.3,.5],[1,0,1e-11]]){
  near(ref.blend(channel,[0,1,2],weights),api.blend(b.channels.get(key),[0,1,2],weights),key);
}
const asset=ref.asset('point',rows,{...specs,key:{type:'number'}});
near(asset,api.asset('point',rows,{...specs,key:{type:'number'}}));near(ref.open(asset).read(1),api.open(asset).read(1));
const left=ref.nearest(a),right=api.nearest(b);
for(let i=0;i<20;i++){
  const p=vec(3,2);near(left.sample(p),right.sample(p));near(left.sample(p,j=>j!==0),right.sample(p,j=>j!==0));
}
for(const count of [0,1,2,8,31,64,127]){
  const data=Array.from({length:count},(_,i)=>({id:i,point:[i%3,(i%4)-2,i%5]}));
  const queries=[ref,api].map(system=>system.nearest(system.table('point',data,{})));
  for(const p of [[0,0,0],[1,1,1],vec(3,7)])for(const mod of [0,1,5,99]){
    const calls=[[],[]];
    const [x,y]=queries.map((q,k)=>q.sample(p,mod?i=>{calls[k].push(i);return i%mod===1}:undefined));
    assert.deepEqual(calls[0],calls[1]);near(x,y);
  }
}
for(const source of [left,right]){
  const options={maxDistance:.5,fallback:{t:-1}};
  near(ref.transfer(source,'vertex',rows,options),api.transfer(source,'vertex',rows,options));
  near(ref.paths(source,[points,{id:'curve',points}],options),api.paths(source,[points,{id:'curve',points}],options));
  const world={count:2,data:new Float32Array(32)};
  near(ref.splats(world,source,options),api.splats(world,source,options));
}
for(const field of [x=>x-.2,{sdf:(x,y,z)=>Math.hypot(x,y,z)-1},()=>0]){
  const channel=(p,n)=>({p,n});
  for(const p of points)near(ref.sdf(field,channel).sample(p),api.sdf(field,channel).sample(p));
}
const carrier={id:'hit',closest:p=>({p:[p[0],0,0],n:[0,1,0]})};
for(const p of points)near(ref.carrier(carrier).sample(p),api.carrier(carrier).sample(p));
const mesh={points,faces:[[0,1,2]]};
for(const domain of ['vertex','face','edge','corner'])near(ref.entities(domain,mesh),api.entities(domain,mesh));
const opt={vertex:specs,edge:{e:{values:['x','y','z']}},corner:{color:{values:[1,2,3]}}};
const ma=ref.mesh(mesh,opt),mb=api.mesh(mesh,opt);
for(const p of [[.1,.2,.3],[0,0,0],[-1,2,3]])for(const address of [{},{domain:'edge'},{face:9}]){
  near(ma.sampleAddress(p,address),mb.sampleAddress(p,address));
}
const lineage=[{id:'p0',from:[{id:'p0',weight:.2},{id:'p1',weight:.8}]},{id:'p2',from:[{id:'missing',weight:1}]}];
near(ref.remap(asset,'point',rows,lineage),api.remap(asset,'point',rows,lineage));
for(const retain of [true,false]){
  const extra=[{id:'p0',reason:'skipped',from:[]},{id:'p1',from:[{id:'p2',weight:1},{id:'p0',weight:1}]},
    {id:42,from:[]},{id:'p3',from:[{id:'bad',weight:1},{id:'p1',weight:2}]}];
  for(const domain of ['point','vertex']){
    const args=[asset,domain,[...rows,{id:'p3',point:[2,1,1]}],extra,{retain}];
    near(ref.remap(...args),api.remap(...args));
  }
}
const controls=[{id:'x',from:[{id:'a',weight:1},{id:'b',weight:2}]},{id:'y',from:[{id:'x',weight:2},{id:'a',weight:1}]}];
const curve={operations:[{controls}]};
near(ref.curveLineage(curve),api.curveLineage(curve));
const nested={operations:[{controls:[...controls,{id:3,from:[{id:'x',weight:1},{id:'y',weight:4},{id:9,weight:2}]},
  {id:'empty',from:[]},{id:'after',from:[{id:'empty',weight:3}]}]}]};
near(ref.curveLineage(nested),api.curveLineage(nested));
const splat={operations:[{op:'split',id:1,children:[{id:2},{id:3}]},{op:'merge',id:4,from:[2,3],weights:[1,2]}]};
near(ref.splatLineage(splat),api.splatLineage(splat));
const T=original.KIT.meshTopology;
const doc=T.fromIndexed({id:'surface',positions:points.flat(),indices:[0,1,2]});
const quad={points:[...points,[1,1,0]],faces:[[0,1,3],[3,2,0]]};
for(const input of [doc,quad]){
  for(const domain of ['vertex','face','edge','corner'])near(ref.entities(domain,input),api.entities(domain,input));
  const opts={edge:{e:{values:ref.entities('edge',input).map(e=>e.id)}}};
  const x=ref.mesh(input,opts),y=api.mesh(input,opts);
  for(const p of [[.6,.2,.5],[.5,.5,0],[1,0,0]])near(x.sample(p),y.sample(p));
}
const map={format:'ink-studio/topology-correspondence',version:1,before:doc.id,after:doc.id,
  beforeRevision:T.revision(doc),afterRevision:T.revision(doc),domains:{}};
for(const [name,items] of [['edges',doc.edges],['faces',doc.faces],['corners',[]]])
  map.domains[name]={groups:[{links:items.map(({id})=>({from:id,to:id,confidence:1,evidence:{method:'same'}}))}]};
for(const domain of ['corner','edge'])near(ref.meshLineage(domain,doc,doc,map),api.meshLineage(domain,doc,doc,map));
for(const key of ['asset','table','open','mesh','sdf','carrier','nearest','transfer','paths','curveLineage','splatLineage']){
  let err;
  try{ref[key](null);}catch(e){err=e;}
  assert.ok(err,key);assert.throws(()=>api[key](null),{name:err.name,message:err.message});
}
const cloud={points:Array.from({length:90},()=>vec(3,4)),faces:Array.from({length:30},(_,i)=>[i*3,i*3+1,i*3+2])};
const data={face:{id:{values:cloud.faces.map((_,i)=>i)}},edge:{v:{values:cloud.points.map((_,i)=>i)}}};
for(const maxDistance of [.1,Infinity]){
  const before=ref.mesh(cloud,{...data,maxDistance}),after=api.mesh(cloud,{...data,maxDistance});
  for(const address of [{},{edge:'edge/0/1'},{face:12},{domain:'vertex'},{edge:'missing'}]){
    for(let i=0;i<6;i++){
      const p=vec(3,4);
      near(before.sampleAddress(p,address),after.sampleAddress(p,address));
    }
  }
}
const sameCorners=doc.faces[0].corners.map(({id})=>({from:id,to:id,confidence:1,evidence:{method:'same'}}));
for(const links of [[],sameCorners,[...sameCorners,sameCorners[0]],sameCorners.map(link=>({...link,evidence:{method:'projected-edge'}}))]){
  const revised={...map,domains:{...map.domains,corners:{groups:[{links}]}}};
  for(const options of [{maxChecks:1},{maxDistance:0},{}]){
    const args=['corner',doc,doc,revised,options];
    near(ref.meshLineage(...args),api.meshLineage(...args));
  }
}
report();
