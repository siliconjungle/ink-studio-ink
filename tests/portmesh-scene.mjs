import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmesh/core.mjs';
import {install} from '../web/portmesh.mjs';

const {near,calls,report,random,vec}=suite('Retained mesh operations');
const lookup=path=>path.split('.').reduce((v,k)=>v[k],original);
const entries=new Map(),partialPaths=new Set();
install({ink(name){assert.equal(name,'portmesh_core');return I;},original:lookup,provide(path,fn,{partial=false}={}){
  if(partial)partialPaths.add(path);
  assert.equal(typeof lookup(path),'function');
  assert(!entries.has(path));
  entries.set(path,fn);
}});
assert.equal(entries.size,145);
const geometryInspect='KIT.procedural.geometry.inspectUV';
assert.strictEqual(entries.get(geometryInspect),entries.get('MeshUV.inspect'));
for(const path of ['MeshUV.inspect',geometryInspect]){
  assert(!partialPaths.has(path));
  const inspect=entries.get(path),reference=lookup(path);
  const input={points:[[0,0,0],[1,0,0],[0,1,0]],triangles:[[0,1,2]],uvs:[[[0,0],[1,0],[0,1]]]};
  for(const options of [undefined,{size:[17,9],padding:0,maxChecks:1}])
    near(reference(input,options),inspect(input,options),path);
  assert.throws(()=>reference(input,{size:[1]}),err=>{
    assert.throws(()=>inspect(input,{size:[1]}),{name:err.name,message:err.message});
    return true;
  });
}
assert.equal(partialPaths.size,75);
const branch=name=>Object.fromEntries([...entries].filter(([key])=>key.startsWith(name+'.')).map(([key,fn])=>[key.slice(name.length+1),fn]));
const K=original.KIT,T=K.meshTopology,A=branch('KIT.meshTopology');
const indexed={id:'sheet',positions:[0,0,0,1,0,0,0,1,0,1,1,0],indices:[0,1,2,1,3,2],uvs:[0,0,1,0,0,1,1,1]};
const compare=calls(T,A);
function fails(ref,api,name,...args){
  assert.throws(()=>ref[name](...args),err=>{
    assert.throws(()=>api[name](...args),{name:err.name,message:err.message});
    return true;
  });
}
for(const arg of [undefined,{}, {...indexed,indices:[0,1,4]}, {...indexed,normals:null},{...indexed,faceMaterials:[1,0]}])fails(T,A,'fromIndexed',arg);
compare('fromIndexed',{...indexed,positions:Float32Array.from(indexed.positions),indices:Uint16Array.from(indexed.indices),materials:['a','b'],faceMaterials:[1,0]});
const doc=compare('fromIndexed',indexed);
const inspected=compare('inspect',doc);
assert(Object.isFrozen(inspected.edges[0].uses[0]));
inspected.edges[0].uses.pop();
compare('inspect',doc);
compare('inspect',{...doc,edges:[],faces:[{id:'quad',material:'q',corners:[0,1,3,2].map(i=>({vertex:'v/'+i,id:'α/'+i,uv:indexed.uvs.slice(2*i,2*i+2)}))}]});
for(const arg of [null,{from:'#abc'},{to:'#123456'},{from:[0,0,0],tolerance:2}])fails(T,A,'tintRemapSettings',arg);
compare('tintRemapSettings',{});
const settings=compare('tintRemapSettings',{from:'#12ff80',to:[1,0,0],tolerance:.01});
const painted=compare('planTint',doc,{tool:'paint',face:'f/0',color:'#12FF80',opacity:.5}).document;
compare('planTint',painted,{tool:'eyedropper',vertex:'v/1'});
compare('planTint',painted,{tool:'erase',corner:'c/1'});
compare('planTint',painted,{tool:'blend',mode:'midpoint'});
fails(T,A,'planTint',doc,{tool:'paint',color:[1,2,3],vertex:'v/0'});
for(const config of [settings,{from:settings.from,tolerance:0},{from:[1,0,0],tolerance:0}])compare('remapTint',painted,config);
fails(T,A,'remapTint',null,settings);
fails(T,A,'inspect',null);

const source={...indexed,objectId:'book',partId:'page',materials:[{id:'a',color:0x224466},{id:'b',color:0xee1100}],
  faceMaterials:[1,0],uvSets:{2:indexed.uvs.toReversed()},uvBindings:{normal:2},
  normals:[0,0,1,1,1,1,0,0,-1,0,1,1]};
const ray={origin:[.25,.25,2],direction:[0,0,-1],maxDistance:10};
const projection={at:[.5,.5,0],normal:[0,0,1],up:[0,1,0],size:[2,2],depth:2};
const matrix=[1,0,0,0,1,0,0,0,1,0,0,.5];
const deformed=[0,0,0,1,0,.5,0,1,.75,1,1,.5];
for(const prefix of ['SceneMeshes','KIT.sceneMeshes']){
  const ref=lookup(prefix),api=branch(prefix),check=calls(ref,api);
  const mesh=ref.create(source);
  ref.layer(mesh).featureFaces=['left','right'];
  for(const selector of [undefined,0,2,'normal','mask/wet'])check('channelUV',mesh,0,new Float32Array([.1,.3,.6]),selector);
  for(const args of [[1,[1,1,1]],[0,[0,0,1],3],[0,[0,0,1],'other'],[-1,[0,0,1]]])fails(ref,api,'channelUV',mesh,...args);
  check('inspectUV',mesh,{material:'b',uvSet:'normal',size:[30,40]});
  fails(ref,api,'inspectUV',mesh);
  check('inspectUV',ref.create({...indexed,materials:[{id:'only'}]}));
  const rect={min:[.1,.2],max:[.77,.92]};
  for(const args of [{}, {material:'a'},{face:'left'}, {uvSet:2,clip:{min:[0,0],max:[.5,.7]}},{min:[3,4],max:[5,6]}])
    check('clipUV',mesh,{...rect,...args});
  for(let i=0;i<15;i++)check('clipUV',mesh,{min:vec(2,.4),max:[.5+random(),.5+random()]});
  for(const args of [{},{...rect,material:'bad'},{...rect,face:'bad'}])fails(ref,api,'clipUV',mesh,args);
  for(const vertices of [[0,0,0],[0,1,2]])check('sampleProjection',mesh,{vertices,weights:[.5,.2,.3]},K);
  for(const triangle of [0,1])check('trianglePigment',mesh,triangle);
  fails(ref,api,'trianglePigment',mesh,3);
  const frame={V:K.V,rayBox:K.procedural.spatial.rayBox};
  for(const opt of [{},{restSpace:true,pigment:true},{candidates:[1]},{candidates:[]}]){
    for(const origin of [ray.origin,[.5,.5,2],[2,2,2],[.6,.9,2]])check('intersect',mesh,{...ray,origin},{...frame,...opt});
    check('intersect',mesh,ray,{...frame,...opt},()=>false);
  }
  const trace=api.rayQuery(mesh,K);
  assert.equal(trace,api.rayQuery(mesh,K));
  near(ref.rayQuery(mesh,K)(ray),trace(ray));
  near(ref.rayQuery(mesh,K)(ray,()=>false),trace(ray,()=>false));
  for(const spec of [projection,{...projection,face:'right'},{...projection,minFacing:1.5}]){
    const old=ref.projector(mesh,spec,K),live=api.projector(mesh,spec,K);
    for(const p of [[.2,.2,0],[.5,.5,0],[2,2,0]])near(old(p),live(p));
  }
  fails(ref,api,'projector',mesh,{...projection,face:'unknown'},K);
  const snapshot=m=>({id:m.id,objectId:m.objectId,geometry:ref.geometry(m),bounds:ref.bounds(m),revision:ref.revision(m),
    normals:ref.layer(m).cornerNormals,vertices:ref.layer(m).vertices,charts:ref.layer(m).surfaceCharts});
  for(const ids of [undefined,{id:'copy',objectId:'other'}])near(snapshot(ref.withPose(mesh,deformed,ids)),snapshot(api.withPose(mesh,deformed,ids)));
  fails(ref,api,'withPose',mesh,deformed,{id:''});
  fails(ref,api,'pose',mesh,[1,2,3]);
  const chart=api.uvAnchors(mesh,K),old=ref.uvAnchors(mesh,K);
  assert.equal(chart,api.uvAnchors(mesh,K,0));
  assert(Object.isFrozen(chart));
  fails(ref,api,'uvAnchors',mesh,K,4);
  fails(old,chart,'bind',[0,0],5);
  for(const coords of [[0,0],[.5,.5],[.75,.75],[1.1,1],[-1e-8,.5]]){
    for(const index of [undefined,0,1]){
      const expected=old.bind(coords,index),bound=chart.bind(coords,index);
      near(expected,bound);
      if(bound)near(old.sample(expected),chart.sample(bound));
    }
  }
  const anchor=chart.bind([.25,.25]);
  const other=ref.create(source);
  for(const positions of [deformed,Array(12).fill(0),indexed.positions]){
    assert.equal(api.pose(mesh,positions),mesh);
    near(snapshot(ref.pose(other,positions)),snapshot(mesh));
    near(old.sample(anchor),chart.sample(anchor));
    near(old.revision(),chart.revision());
  }
  assert.notEqual(trace,api.rayQuery(mesh,K));
  for(const weights of [[],[0,1,2,[[1,0]]]])fails(ref,api,'skin',mesh,weights);
  const influences=[0,1,[[0,.4],[1,.5]],1],before=ref.skin(other,influences),after=api.skin(mesh,influences);
  assert(Object.isFrozen(after)&&after.mesh===mesh);
  fails(before,after,'pose',matrix);
  for(const shape of [undefined,deformed])near(snapshot(before.pose([...matrix,...matrix],shape)),snapshot(after.pose([...matrix,...matrix],shape)));
}
const imported={points:[[0,0,0],[1,0,0],[0,1,0],[1,1,0],[0,1,0]],triangles:[[0,1,2],[1,3,4]],
  uvs:[[[0,0],[1,0],[0,1]],[[1,0],[1,1],[0,1]]],cutSeams:[[1,2]]};
const uv=branch('KIT.meshTopology.uv'),convert=calls(T.uv,uv);
convert('fromTriangles',imported,{id:'uv'});
const alternate=convert('fromTriangles',{...imported,uvSets:{2:imported.uvs},uvCuts:{2:[[1,4]]},
  tints:[[[1,0,0],[0,1,0],[0,0,1]],null]},{id:'uv',joinCoincident:true});
fails(T.uv,uv,'fromTriangles',imported);
fails(T.uv,uv,'fromTriangles',{...imported,cutSeams:[[2,4]]},{id:'uv',joinCoincident:true});
const skin=branch('KIT.meshTopology.skin'),named=calls(T.skin,skin);
const joints=['hip','arm','leg','toe','ankle','head'];
const skinned=A.fromIndexed({...indexed,skin:{joints,locked:['hip'],mirrors:[['arm','leg']]},
  weights:[{hip:.5,arm:.1,leg:.3,head:.4,toe:.3},{arm:.5},{hip:1},{}]});
named('inspect',doc);
named('inspect',skinned);
named('inspect',skinned,['v/2']);
fails(T.skin,skin,'normalizer',doc);
fails(T.skin,skin,'bind',null);
fails(T.skin,skin,'plan',doc,{operations:[]});
const resolve=skin.normalizer(skinned),expected=T.skin.normalizer(skinned);
for(let i=0;i<50;i++){
  const raw=Object.fromEntries(joints.map(j=>[j,random()]));
  for(const pin of [undefined,['toe',random()]])near(expected(raw,raw,pin),resolve(raw,raw,pin));
}
for(const locked of [joints,joints.slice(0,4)]){
  const document=A.fromIndexed({...indexed,skin:{joints,locked}});
  const a=skin.normalizer(document),b=T.skin.normalizer(document);
  for(const raw of [{},{arm:.8,hip:.7},{hip:.1,arm:.1,leg:.1,toe:.1}])near(b(raw,raw,['head',.2]),a(raw,raw,['head',.2]));
}
named('plan',doc,{skin:{joints},operations:[{op:'normalize'}]});
for(const falloff of ['linear','smooth','hard'])named('plan',skinned,{operations:[
  {op:'assign',joint:'arm',weight:.8,selection:['v/0']},
  {op:'lock',joint:'leg',locked:true},
  {op:'paint',joint:'head',at:[.2,.1,0],radius:1.2,strength:.8,weight:.45,falloff},
  {op:'mirror',selection:['v/0','v/2'],origin:.5},{op:'normalize'}]});
const native=T.toSceneMesh(skinned),copy=T.toSceneMesh(skinned);
const live=skin.bind(native),base=T.skin.bind(copy);
assert.equal(live.mesh,native);
assert(Object.isFrozen(live));
near(base.joints,live.joints);
fails(base,live,'pose',{});
const matrices=Object.fromEntries(joints.map((j,i)=>[j,matrix.map(x=>x*(i+1))]));
for(const pose of [matrices,Object.values(matrices).flat()]){
  for(const v of skinned.vertices)near(base.linear(pose)(v.id),live.linear(pose)(v.id));
  base.pose(pose);
  live.pose(pose);
  near(K.sceneMeshes.geometry(copy),K.sceneMeshes.geometry(native));
}
for(const input of [doc,painted,skinned,alternate,T.edit(painted,{tintBlend:'alpha-blend'}),T.edit(painted,{tintBlend:'midpoint'})]){
  compare('inspectShading',input);
  compare('triangulate',input);
}
const quad={...doc,edges:[],faces:[{id:'panel',material:'q',corners:[0,1,3,2].map(i=>({vertex:'v/'+i,id:'k/'+i,uv:indexed.uvs.slice(2*i,2*i+2)}))}]};
compare('triangulate',quad);
compare('triangulate',{...quad,faces:[{...quad.faces[0],corners:quad.faces[0].corners.toReversed()}]});
compare('triangulate',{...quad,faces:[{...quad.faces[0],diagonal:['k/1','k/2']}]});
for(const weighting of ['area','angle','area-angle']){
  const input={...doc,vertices:doc.vertices.map((v,i)=>i===3?{...v,position:[1.3,1,2]}:v),
    shading:{smooth:true,weighting}};
  for(const source of [input,{...input,faces:input.faces.map(face=>({...face,smoothingGroup:'panel'}))},
    {...input,faces:input.faces.map((face,i)=>({...face,smoothingGroup:i}))}]){
    assert(Object.isFrozen(compare('inspectShading',source)));
    compare('triangulate',source);
  }
}
const authored=A.fromIndexed({...indexed,normals:[0,0,1,1,0,1,0,0,-1,0,1,1]});
compare('inspectShading',authored);
compare('triangulate',authored);
for(let iteration=0;iteration<15;iteration++){
  const warped={...doc,shading:{smooth:true,weighting:'area-angle'},
    vertices:doc.vertices.map(v=>({...v,position:vec(3,4)}))};
  compare('inspectShading',warped);
  compare('triangulate',warped);
}
fails(T,A,'inspectShading',{});
fails(T,A,'triangulate',null);
report();
