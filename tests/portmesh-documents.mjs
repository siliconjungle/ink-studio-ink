import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmesh/core.mjs';
import {install} from '../web/portmesh.mjs';

const {near,report,random}=suite('Mesh documents, state and morph drivers');
const lookup=path=>path.split('.').reduce((v,k)=>v[k],original);
const T=original.KIT.meshTopology,api=new Map();
function build(target,original){
  install({ink:key=>{assert.equal(key,'portmesh_core');return I;},original,provide:(path,fn)=>target.set(path,fn)});
}
build(api,lookup);
function check(path,...args){
  const expected=lookup(path)(...args),actual=api.get(path)(...args);
  near(expected,actual,path);
  return actual;
}
function fails(path,...args){
  assert.throws(()=>lookup(path)(...args),error=>{
    assert.throws(()=>api.get(path)(...args),{name:error.name,message:error.message});
    return true;
  });
}
const path='KIT.meshTopology.',shape=path+'shapeKeys.';
const vertices=[[0,0,0],[2,0,0],[2,2,0],[1,1.5,0],[0,2,0]].map((position,i)=>({id:'v'+i,position}));
const face={id:'face',corners:vertices.map(({id},i)=>({id:'c'+i,vertex:id,uv:[i/4,i%2]}))};
const raw={id:'paint',vertices,faces:[face]};
const doc=check(path+'create',raw);
assert(Object.isFrozen(doc)&&Object.isFrozen(doc.faces[0].corners[0].uv));
assert.equal(api.get(path+'create')(doc),doc);
assert.equal(T.create(doc),doc);
const quad={...raw,faces:[{...face,corners:[0,1,2,4].map(i=>face.corners[i]),diagonal:['c1','c4']}]};
for(const input of [quad,{...raw,faces:[]},{...raw,faces:[{...face,corners:face.corners.toReversed()}]},
  {...raw,skin:{joints:['A','B'],mirrors:[['A','B']]},uvPivots:{1:[0,1]},shading:{weighting:'area'}},
  {...raw,faces:[{...face,corners:face.corners.map(c=>({...c,normal:[3,1,2],attributes:{'uv/1':c.uv},uvPins:{1:true}}))}],uvBindings:{bake:1}}]){
  check(path+'create',input);
  check(path+'inspect',input);
  check(path+'triangulate',input);
  check(path+'revision',input);
}
for(const input of [undefined,null,{}, {...raw,id:''},{...raw,skin:{joints:['a','a']}},
  {...raw,vertices:[...vertices,vertices[0]]},{...raw,uvBindings:{pigment:1}},
  {...raw,edges:[{id:'unused',vertices:['v0','v2']}]},{...raw,faces:[{...face,diagonal:['c0','c1']}]},
  {...raw,faces:[{...face,corners:[0,2,1,4].map(i=>face.corners[i])}]},
  {...raw,vertices:vertices.map(v=>({...v,position:[0,0,0]}))},
  {...raw,faces:[{...face,corners:face.corners.map(c=>({...c,normal:[0,0,0]}))}]}]){
  for(const key of ['create','inspect','revision'])fails(path+key,input);
}
// Read-only queries should not accidentally enter retained Studio services.
const strict=new Map();
build(strict,k=>k==='KIT.meshTopology'?new Proxy({...T},{get(target,prop){
  if(['create','select','inspect','revision','triangulate'].includes(prop))return ()=>{throw Error('Unexpected host '+prop);};
  return target[prop];
}}):lookup(k));
for(const [key,args] of [['inspect',[]],['revision',[]],['triangulate',[]],['select',[{domain:'edges',traverse:'boundary'}]]]){
  near(T[key](raw,...args),strict.get(path+key)(raw,...args));
}

const base={id:'sample',positions:[0,0,0,1,0,0,0,1,0,1,1,0],uvs:[0,0,1,0,0,1,1,1],indices:[0,1,2,1,3,2],
  materials:[{id:'b'},{id:'a'}],faceMaterials:[1,0]};
for(const prefix of ['KIT.sceneMeshes.','SceneMeshes.']){
  const mesh=api.get(prefix+'create')(base);
  for(const invalid of [null,{},undefined])check(prefix+'valid',invalid);
  check(prefix+'valid',mesh);
  assert.equal(api.get(prefix+'layer')(mesh),lookup(prefix+'layer')(mesh));
  for(const key of ['bounds','geometry','layer','revision','sourceTriangle'])fails(prefix+key,null);
  for(const triangle of [-1,0,1,2,1.5,NaN,'1',undefined])check(prefix+'sourceTriangle',mesh,triangle);
  for(let i=0;i<4;i++){
    check(prefix+'revision',mesh);
    const box=check(prefix+'bounds',mesh),geometry=check(prefix+'geometry',mesh);
    box.min[0]=100;
    geometry.positions[0]=100;
    geometry.indices[0]=99;
    assert.notEqual(api.get(prefix+'bounds')(mesh).min[0],100);
    assert.notEqual(api.get(prefix+'geometry')(mesh).positions[0],100);
    assert.notEqual(api.get(prefix+'geometry')(mesh).indices[0],99);
    api.get(prefix+'pose')(mesh,base.positions.map(x=>x+random()));
  }
}
const identity=[1,0,0,0,1,0,0,0,1];
const request={destination:'pose',id:'smile',pose:{id:'happy',rotations:{cheek:identity}},
  drivers:[{part:'cheek',radius:90}],moves:[{vertex:'v1',move:[0,.25,0],keys:[{at:.3,move:[0,.12,0]}]}]};
const asset=check(shape+'plan',doc,request).shapeKeys;
const other=check(shape+'plan',doc,{...request,id:'wide',moves:[{vertex:'v1',move:[.12,0,0]}]},{shapeKeys:asset}).shapeKeys;
for(const keys of [undefined,asset,other,{...asset,restRevision:'stale'}]){
  check(shape+'status',doc,keys);
  check(shape+'inspect',doc,keys);
}
check(shape+'plan',doc,{destination:'pose',id:'smile',remove:true},{shapeKeys:asset});
check(shape+'plan',doc,{destination:'rest',strokes:[{at:[0,0,0],move:[.1,0,.1],radius:1.3}]},{shapeKeys:asset});
fails(shape+'status',doc,{});
fails(shape+'inspect',doc,{...asset,keys:[null]});
fails(shape+'plan',doc,{...request,pose:{id:'rest'}});
fails(shape+'bind',null,other);
for(const frame of [undefined,{matrix:identity,position:[1,.3,0]}]){
  const a=T.toSceneMesh(doc),b=T.toSceneMesh(doc);
  const old=T.shapeKeys.bind(a,other,frame),next=api.get(shape+'bind')(b,other,frame);
  assert.equal(next.mesh,b);
  assert(Object.isFrozen(next));
  near(old.drivers,next.drivers);
  near(old.joints,next.joints);
  const S=original.SceneMeshes;
  for(const [method,args] of [['morph',[{smile:.3,wide:.85}]],['morph',[{smile:1}]],
    ['pose',[null,{rotations:{cheek:identity}}]],['pose',[null,{rotations:{cheek:original.KIT.M.rot([0,0,1],.57)}}]],['rest',[]]]){
    old[method](...args);
    next[method](...args);
    near(S.geometry(a),S.geometry(b));
    near(old.state(),next.state());
  }
  assert.throws(()=>next.morph({unknown:1}),RangeError);
  assert.throws(()=>next.pose(null),RangeError);
}
const uv=path+'uv.',sheet=T.fromIndexed({...base,materials:['p','q']});
const joined=T.fromIndexed({...base,materials:['p'],faceMaterials:[0,0]});
const native=T.toSceneMesh(sheet,{objectId:'book'});
const passes={sourceSurface:Int32Array.of(0,0,-1,0,0),sourceTriangle:Int32Array.of(0,1,0,8,1),
  sourceCoordinates:Float32Array.from([.3,.3,.4,.1,.8,.1,0,0,0,0,0,0,.5,.5,0]),
  surfaceSources:[{kind:'mesh',object:'book',asset:sheet.id,primitive:0}]};
const frame={w:5,h:1,passes};
check(uv+'modelFaces',native,frame);
fails(uv+'modelFaces',native,{w:1,h:1,passes});
fails(uv+'pickModel',native,frame,[-1,0]);
for(const domain of ['islands','faces','edges','corners']){
  for(let i=0;i<5;i++)check(uv+'pickModel',native,frame,[i,0],domain);
}
for(const mesh of [sheet,joined,T.create({...joined,faces:joined.faces.toReversed()}),doc,
  T.edit(joined,{edges:[{id:joined.edges.find(e=>e.vertices.every(v=>['v/1','v/2'].includes(v))).id,uvSeam:true}]})]){
  const layout=check(uv+'inspect',mesh);
  check(uv+'inspect',mesh,0,{atlas:[12,8]});
  check(uv+'inspect',mesh,0,{atlasFor:material=>({size:material==='q'?[1,6]:[32,16]})});
  for(const domain of ['islands','faces','edges','corners']){
    const ids=layout[domain].map(row=>row.id);
    const saved=check(uv+'select',mesh,{domain,ids:ids.slice(0,2)});
    check(uv+'select',mesh,{domain,from:saved});
    check(uv+'select',mesh,{domain,ids:[]});
    for(const atlas of [{at:[.5,.5]},{at:[1,0]},{texel:[0,0],size:[1,4]},{texel:[2,3],size:[4,5],radius:.2}]){
      check(uv+'select',mesh,{domain,atlas});
    }
    const selection=check(uv+'toTopologySelection',mesh,saved);
    check(uv+'select',mesh,{domain,topology:{selection}});
    check(uv+'toTopologySelection',mesh,saved,'vertices');
  }
}
const alternate=T.create({...joined,uvBindings:{normal:2},faces:joined.faces.map(f=>({...f,
  corners:f.corners.map(c=>({...c,attributes:{'uv/2':c.uv.toReversed(),tint:[1,.2,.3]},uvPins:{2:true}}))}))});
check(uv+'inspect',alternate,'normal');
check(uv+'select',alternate,{domain:'faces',uvSet:2,tint:{color:[1,.2,.3]}});
fails(uv+'inspect',sheet,7);
fails(uv+'select',sheet,{domain:'edges',ids:['no-such-edge']});
fails(uv+'toTopologySelection',sheet,{});
const limit=path+'queryLimitSurface';
const lattice={
  id:'patch',
  vertices:Array.from({length:16},(_,i)=>({id:'v'+i,position:[i%4,Math.floor(i/4),.01*i*i]})),
  faces:Array.from({length:9},(_,i)=>({id:'f'+i,corners:[0,1,5,4].map((offset,j)=>({
    id:'c'+i+'-'+j,vertex:'v'+(i+Math.floor(i/3)+offset)}))}))
};
const probes=[[0,0],[1,1],[.5,.5],[.25,.75],[.75,.25],[.1,.2],[.67,.86]];
const samples=probes.map(uv=>({face:'f4',uv}));
const smooth=check(limit,lattice,{samples});
assert(smooth.samples.every(v=>v.method==='regular-bicubic'&&v.refinement===0));
assert(Object.isFrozen(smooth.samples[0].position));
for(const crease of [.35,1]){
  const edges=[['v5','v6'],['v5','v9'],['v5','v4']].map((vertices,i)=>({id:'ridge'+i,vertices,crease}));
  check(limit,{...lattice,edges},{samples,levels:1});
}
for(const levels of [0,1,2,3])check(limit,quad,{levels,samples:probes.map(uv=>({face:'face',uv})),
  positionTolerance:0,normalTolerance:0});
check(limit,lattice,{levels:2,samples:[...samples,{face:'f0',uv:[0,1]},{face:'f8',uv:[.3,.1]}]});
for(const bad of [null,{}, {samples,levels:-1},{samples,normalTolerance:181},{samples:[{face:'f0',uv:[-1,0]}]},
  {samples:[{face:'bad',uv:[0,0]}]}])fails(limit,lattice,bad);
fails(limit,raw,{samples:[{face:'face',uv:[0,0]}]});
fails(limit,{...lattice,faces:lattice.faces.map((f,i)=>i?f:{...f,corners:f.corners.toReversed()})},{samples});
const inspection=api.get(path+'inspect')(doc);
const repeated=api.get(path+'inspect')(doc);
assert.notEqual(inspection.edges[0].uses,repeated.edges[0].uses);
assert.equal(inspection.edges[0].uses[0],repeated.edges[0].uses[0]);
const flat={...lattice,vertices:lattice.vertices.map(({id,position:[x,y]})=>({id,position:[x,y,0]}))};
for(const mesh of [lattice,flat])for(const normalAngle of [0,10,145])
  check(path+'select',mesh,{domain:'faces',ids:['f8','f1','f4'],traverse:'normal-patch',normalAngle});
const fan={id:'fan',vertices:[{id:'origin',position:[0,0,0]},...Array.from({length:257},(_,i)=>({
  id:'ring'+i,position:[Math.cos(i*.01),Math.sin(i*.01),0]}))],
  faces:Array.from({length:256},(_,i)=>({id:'face'+i,corners:['origin','ring'+i,'ring'+(i+1)].map((vertex,j)=>({
    id:'corner'+i+'-'+j,vertex}))}))};
check(path+'select',fan,{domain:'vertices',ids:['origin'],convert:'faces'});
check(path+'select',fan,{domain:'faces',ids:fan.faces.slice(0,128).map(f=>f.id),traverse:'normal-patch',normalAngle:0});
report();
