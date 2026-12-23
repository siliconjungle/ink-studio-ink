import {functions as solids} from '../build/portmesh/solids.mjs';
import {functions as project} from '../build/portmesh/project.mjs';
import {functions as audit} from '../build/portmesh/audit.mjs';
import {functions as patch} from '../build/portmesh/patch.mjs';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmesh/core.mjs';
import {install} from '../web/portmesh.mjs';

const {near,random,report}=suite('Mesh health and repair');
const T=original.KIT.meshTopology,A={};
install({ink:key=>{if(key==='portmesh_solids')return solids;if(key==='portmesh_project')return project;if(key==='portmesh_audit')return audit;if(key==='portmesh_patch')return patch;assert.equal(key,'portmesh_core');return I;},
  original:key=>key.split('.').reduce((v,k)=>v[k],original),
  provide:(key,fn)=>{if(key.startsWith('KIT.meshTopology.'))A[key.slice(17)]=fn;}});
function check(name,...args){
  const expected=T[name](...args),actual=A[name](...args);
  near(expected,actual,name);
  assert(Object.isFrozen(actual));
  return actual;
}
function fails(name,...args){
  assert.throws(()=>T[name](...args),e=>{
    assert.throws(()=>A[name](...args),{name:e.name,message:e.message});
    return true;
  });
}
const mesh=(points,triangles)=>T.fromIndexed({id:'scan',positions:points.flat(),indices:triangles.flat()});
const base=[[0,0,0],[1,0,0],[0,1,0]];
const cases=[
  mesh([],[]),
  mesh(base,[[0,1,2],[0,1,2],[2,1,0]]),
  mesh([...base,[1,1,0]],[[0,1,2],[1,2,3]]),
  mesh([...base,[1,1,0]],[[0,1,2],[2,1,3]]),
  mesh([...base,[0,0,0],[.1,1e-7,0],[.2,1,0]],[[0,1,2],[3,4,5]]),
  mesh([...base,[.2,.2,-1],[.2,.2,1],[.5,.3,0]],[[0,1,2],[3,4,5]]),
  mesh([...base,...base,...base],[[0,1,2],[3,4,5],[6,7,8]])
];
for(const doc of cases){
  check('health',doc);
  check('health',doc,{maxPairs:1,limit:1,duplicateDistance:2,sliverQuality:1});
  for(const domain of ['vertices','faces','edges'])if(doc[domain].length){
    const selection=T.select(doc,{domain,ids:[doc[domain].at(-1).id]});
    check('health',doc,{selection,duplicateDistance:2});
  }
}
for(let n=0;n<12;n++){
  const points=Array.from({length:36},()=>[random(),random(),n%2?random():0]);
  const doc=mesh(points,Array.from({length:12},(_,i)=>[i*3,i*3+1,i*3+2]));
  check('health',doc,{duplicateDistance:.25,sliverQuality:.4});
}
for(const options of [null,{x:1},{maxPairs:0},{duplicateDistance:-1},{limit:2.5},{selection:{}}])
  fails('health',cases[1],options);
const dirty={id:'dirty',positions:new Float64Array([...base,[0,0,0],[1,1,0],[NaN,0,0],[2,0,0],[3,2,1]].flat()),
  indices:[0,1,2, 1,2,4, 3,2,1, 0,0,1, 0,1,5, 0,1,6, 0,100,2, 0,1,4],
  materials:['a','b'],faceMaterials:[0,0,0,0,0,0,0,42]};
for(const options of [undefined,{weld:false},{protected:{vertices:[3,5,7],edges:[[3,6]],faces:[2,3,5]}},
  {protected:{faces:['f/1','f/4'],vertices:['v/0']}}])check('repairImported',dirty,options);
check('repairImported',{...dirty,indices:[0,0,0],faceMaterials:undefined});
check('repairImported',{...dirty,indices:new Uint16Array([0,1,2,0,2,1,0,1,4]),faceMaterials:[0,1,0],
  vertexColors:new Float32Array(24).fill(.5),cornerUVs:Array(3).fill([[0,0],[1,0],[0,1]]),
  uvSets:{1:Array(3).fill([[.1,0],[0,.5],[0,0]])}});
check('repairImported',{...dirty,skin:{joints:['a','b']},weights:[{a:.4,b:.6},undefined,undefined,{b:.6,a:.4},undefined,undefined,undefined,undefined]});
for(const source of [null,{}, {...dirty,faceMaterials:[]},{...dirty,materials:['a','a']}])fails('repairImported',source);
for(const opts of [null,{weld:1},{protected:{edges:[[0,0]]}},{protected:{faces:[9]}}])fails('repairImported',dirty,opts);
for(let k=0;k<15;k++){
  const positions=Array.from({length:18},()=>[random(),random(),random()]).flat();
  const indices=Array.from({length:35},()=>Array.from({length:3},()=>Math.floor(random()*18))).flat();
  check('repairImported',{id:'noisy',positions,indices});
}
// A triangulated strip with a half twist has no consistent orientation.
check('repairImported',{id:'twist',positions:Array.from({length:18},()=>random()),
  indices:[0,1,2,2,1,3,2,3,4,4,3,5,4,5,1,1,5,0]});
const target=T.create({id:'patch',vertices:[],faces:[]});
const reference=mesh([...base,[1,1,0]],[[0,1,2],[2,1,3]]);
const remesh='remeshImported';
assert.equal(check(remesh,reference).report.quads,1);
for(const opts of [{quads:false},{protected:{faces:[0]}},{symmetry:{axis:'x',plane:.5}},
  {symmetry:{axis:'z'},maxChecks:1},{maxEdgeRatio:1}])check(remesh,reference,opts);
check(remesh,{id:'import',positions:[...base,[1,1,0]].flat(),indices:[0,1,2,2,1,3]});
fails(remesh,reference,{symmetry:{axis:'w'}});
fails(remesh,reference,{maxChecks:0});
const request={id:'p',revision:T.revision(target),size:[3,2],material:'stone',
  rails:{bottom:{points:[[0,0,.03],[.6,0,.01],[1,0,.03]]},top:{points:[[0,1,.08],[1,1,.02]]}},
  projection:{maxDistance:.2},surface:{kind:'mesh',document:reference}};
const plan='planRetopology';
assert(check(plan,target,request).report.canCommit);
for(const projection of [{maxDistance:.2,direction:[0,0,-1]},{maxDistance:.2,normal:[0,0,-1]},
    {maxDistance:.2,direction:[0,0,1],normal:[0,0,1]},{maxDistance:.008}]){
  check(plan,target,{...request,projection});
  check(plan,target,{...request,projection,surface:{kind:'sdf',object:'plane'}},{sdf:()=>((x,y,z)=>z)});
}
check(plan,target,{...request,size:[5,6],projection:{maxDistance:.2,maxDeviation:.001},
  surface:{kind:'sdf',object:'curve'}},{sdf:()=>((x,y,z)=>z-.02*Math.sin(x*17))});
const guides=[{id:'g',kind:'seam',axis:'row',index:1,points:[[0,.5,0],[1,.5,0]]},
  {id:'side',kind:'flow',axis:'column',index:1,points:[[.33,0,0],[.33,1,0]]}];
check(plan,target,{...request,guides,pins:[{kind:'silhouette',at:[2,1],position:[.65,.5,.01]}]});
check(plan,target,{...request,surface:{kind:'scan-proxy',object:'scan'}},{mesh:()=>reference});
check(plan,target,{...request,rails:{bottom:request.rails.top,top:request.rails.bottom}});
check(plan,target,{...request,surface:{kind:'sdf',object:'plane'}},{sdf:()=>((x,y,z)=>z)});
check(plan,reference,{...request,revision:T.revision(reference),size:[1,2],rims:{bottom:['v/0','v/1']},
  rails:{top:request.rails.top},surface:{kind:'mesh'}});
for(const change of [{revision:'bad'},{surface:{kind:'bad'}},{projection:{}},{size:[0,1]},{rails:{}},
  {rails:{...request.rails,top:{points:[[0,1,0],[0,1,0]]}}},{rails:{...request.rails,top:{...request.rails.top,sampling:'knots'}}}])
  fails(plan,target,{...request,...change});
function cube(id,offset){
  const vertices=Array.from({length:8},(_,i)=>({id:id+i,position:offset.map((x,j)=>x+((i>>j)&1))}));
  const faces=[[0,2,3,1],[4,5,7,6],[0,1,5,4],[2,6,7,3],[0,4,6,2],[1,3,7,5]].map((ids,i)=>({
    id:id+'f'+i,material:id,corners:ids.map((v,k)=>({id:id+'c'+i+k,vertex:id+v,uv:[k%2,+(k>1)]}))}));
  return T.create({id,vertices,faces});
}
const solid=cube('a',[0,0,0]),tool=cube('b',[.5,.25,.125]),boolean='planBoolean';
const args=(a,b,operation='union')=>({id:'cut',revision:T.revision(a),operation,operand:{document:b,revision:T.revision(b)}});
for(const other of [cube('far',[2,0,0]),tool,cube('same',[0,0,0]),cube('flush',[.5,0,0])])
  for(const operation of ['union','intersection','difference']){
    const q=args(solid,other,operation);
    if(operation==='difference')q.cutMaterial='metal';
    check(boolean,solid,q);
  }
check(boolean,solid,{...args(solid,tool),maxWork:1});
check(boolean,solid,args(solid,reference));
for(const change of [{revision:'bad'},{operand:{}},{solver:{kind:'bad'}},{operation:'subtract'},{tolerance:100}])
  fails(boolean,solid,{...args(solid,tool),...change});
const bevel='planBevel';
function requestFor(doc,ids,options={}){
  const selection=T.select(doc,{domain:'edges',ids});
  return {id:'round',revision:T.revision(doc),bevel:{selection,width:.15,...options}};
}
const edge=solid.edges[0].id;
const touching=solid.edges.filter(e=>e.vertices.includes('a0')).map(e=>e.id);
for(const opts of [{},{profile:'chamfer'},{segments:5,material:'trim'},
  {profile:{points:[[1,0],[.3,.3],[0,1]]}},{weights:[{edge,weight:0}]},{weights:[{edge,weight:.6}]}])
  check(bevel,solid,requestFor(solid,[edge],opts));
for(const join of ['miter','patch'])check(bevel,solid,requestFor(solid,touching,{join,segments:2}));
check(bevel,solid,{...requestFor(solid,[edge]),protect:{materials:['a'],
  paint:[{face:'af0',min:[.35,.35],max:[.5,.5]}]}});
for(const opts of [{width:-1},{segments:0},{weights:[{edge:'bad',weight:1}]},{join:'other'}])
  fails(bevel,solid,requestFor(solid,[edge],opts));
fails(bevel,reference,requestFor(reference,[reference.edges[0].id]));
fails(bevel,solid,{...requestFor(solid,[edge]),revision:'stale'});
const repair='planRepair';
const fixing=(doc,...operations)=>check(repair,doc,{revision:T.revision(doc),operations});
fixing(cases[2],{kind:'winding',anchor:'f/0',viewFrom:[0,0,1]});
fixing(solid,{kind:'winding',faces:['af0','af3'],normals:'reverse'});
fixing(solid,{kind:'flip-diagonal',faces:['af0','af1']});
fixing(solid,{kind:'split-quad',faces:['af2']});
fixing(solid,{kind:'flip-diagonal',faces:['af2']},{kind:'split-quad',faces:['af2']});
fixing(solid,{kind:'straighten-quad',faces:['af0'],plane:{origin:[0,0,.1],normal:[0,0,1]}});
fixing(solid,{kind:'straighten-quad',faces:['af0'],neighbor:'af2'});
fails(repair,solid,{revision:T.revision(solid),operations:[{kind:'weld',keep:'a0',remove:['a1','a2'],maxDistance:1.1,removeCollapsed:true,weights:'average'}]});
fixing(cases[6],{kind:'weld',keep:'v/0',remove:['v/3','v/6'],maxDistance:0});
for(const op of [{kind:'bad'},{kind:'winding',viewFrom:[]},{kind:'flip-diagonal',faces:['wrong']},
  {kind:'split-quad',faces:['wrong']},{kind:'weld',remove:[]},{kind:'straighten-quad',faces:['af1'],plane:{}}])
  fails(repair,solid,{revision:T.revision(solid),operations:[op]});
fails(repair,solid,{revision:'stale',operations:[{kind:'winding',anchor:'af0'}]});
const shared=reference.edges.find(e=>e.vertices.join(',')==='v/1,v/2').id;
fixing(reference,{kind:'dissolve',edge:shared});
fixing(reference,{kind:'join-triangles',edge:shared});
const split=fixing(solid,{kind:'split-quad',faces:['af0']});
fixing(split.document,{kind:'join-triangles',faces:['af0','af0/triangle']});
const tiles=T.create({id:'tiles',vertices:Array.from({length:6},(_,i)=>({id:'v'+i,position:[i%3,Math.floor(i/3),0]})),
  faces:[0,1].map(i=>({id:'face'+i,corners:[0,1,4,3].map((k,j)=>({id:'c'+i+j,vertex:'v'+(k+i),
  uv:[((k+i)%3)/2,Math.floor(k/3)],attributes:{tint:[.5,.5,1],scale:1}}))}))});
const merge={kind:'merge-tiles',faces:['face0','face1']};
fixing(tiles,merge);
const painted=T.create({...tiles,skin:{joints:['hand','base']},
  vertices:tiles.vertices.map((v,i)=>({...v,weights:i===2?{hand:1}:{base:1}})),
  faces:tiles.faces.map((f,i)=>({...f,corners:f.corners.map((c,j)=>({...c,
    ...(i&&j===1&&{normal:[0,0,1]}),attributes:{...c.attributes,'uv/1':[i*.2,j*.1],scale:i+1,tint:[.4+i*.2,.3,1]}}))}))});
fixing(painted,merge);
fixing(painted,{...merge,mode:'force'});
const loss=T.edit(tiles,{faces:[{...tiles.faces[0],material:'other'}]});
fixing(loss,merge);
fixing(loss,{...merge,mode:'force'});
for(const kind of ['merge-tiles','join-triangles','dissolve'])fails(repair,solid,{revision:T.revision(solid),operations:[{kind,edge:'invalid'}]});
const mapped=T.create({...solid,faces:solid.faces.map(f=>({...f,corners:f.corners.map((c,i)=>({...c,
  uv:[[0,0],[1,0],[1,1],[0,1]][i],normal:[0,0,-1],attributes:{tint:[.1*i,0,.2,.8],grade:[i,2]}}))})),
  tintBlend:'alpha-blend'});
const protectedAreas={paint:[{face:'af0',min:[.3,.3],max:[.6,.6]},{face:'af0',min:[.01,.01],max:[.05,.05]}],
  gaps:[{id:'through',origin:[.5,.5,2],direction:[0,0,-1],distance:3},
    {id:'open',origin:[2,.5,2],direction:[0,0,-1],distance:3}]};
check(bevel,mapped,{...requestFor(mapped,[edge]),protect:protectedAreas});
check(boolean,mapped,args(mapped,tool,'difference'));
const combined=T.create({id:'combined',vertices:[...solid.vertices,...tool.vertices],faces:[...solid.faces,...tool.faces]});
check(boolean,combined,{id:'same-mesh',revision:T.revision(combined),operation:'union',
  selection:{domain:'faces',ids:solid.faces.map(f=>f.id)},
  operand:{revision:T.revision(combined),selection:{domain:'faces',ids:tool.faces.map(f=>f.id)}}});
fails(boolean,solid,{...args(solid,tool),solver:{kind:'sdf'}});
const weighted=T.create({...cases[6],skin:{joints:['a','b']},vertices:cases[6].vertices.map((v,i)=>({...v,
  weights:i<3?{a:1}:{b:1}}))});
for(const change of [{weights:'match'},{weights:'keep',remove:['v/1']}]){
  fails(repair,weighted,{revision:T.revision(weighted),operations:[{kind:'weld',keep:'v/0',remove:['v/3'],maxDistance:0,...change}]});
}
fixing(weighted,{kind:'weld',keep:'v/0',remove:['v/3','v/6'],maxDistance:0,weights:'average'});
const stamped=T.edit(reference,{faces:[{...reference.faces[0],corners:reference.faces[0].corners.map(c=>({...c,uv:[.3,.4]}))}]});
fixing(stamped,{kind:'join-triangles',edge:shared});
fixing(stamped,{kind:'join-triangles',edge:shared,uvs:'keep'});
fails(repair,stamped,{revision:T.revision(stamped),operations:[{kind:'dissolve',edge:shared}]});
const pivot='planPivot',frame={position:[1,2,3],scale:[2,3,4]};
const selection=T.select(solid,{domain:'faces',ids:['af0','af2']});
check(pivot,solid);
for(const target of [null,{kind:'point',point:[.5,2,-4],space:'world'},{kind:'point',point:[1,2,3]},
  {kind:'edge',id:edge,at:.75,from:solid.edges[0].vertices[1]},{kind:'vertex',id:'a2'},
  {kind:'center',selection},{kind:'center',selection,mode:'bounds'},
  {kind:'vertex',object:'other',id:'b1'},{kind:'instance',instance:'group',anchor:'door'},
  {kind:'object-point',object:'other',id:'pin'}])
  check(pivot,solid,{target,frame},{pivot:[0,0,0],mesh:()=>({document:tool,frame:{scale:-1}}),
    instance:()=>({target:[5,3,1],instanceKind:'prefab'}),point:()=>({target:[0,8,2],id:'point'})});
for(const request of [null,{revision:'bad'},{frame:{scale:0}},{target:{kind:'edge',id:edge,from:'other'}},
  {target:{kind:'vertex',id:'bad'}},{target:{kind:'instance',instance:'missing'}}])fails(pivot,solid,request);
for(const operation of ['union','difference','intersection']){
  const q={...args(solid,tool,operation),solver:{kind:'sdf',cell:.45,maxCells:8000,
    probes:[{id:'through',origin:[-1,.46,.57],direction:[1,0,0],distance:4},
      {id:'inside',origin:[.5,.5,.5],direction:[1,0,0],distance:3}]}};
  if(operation==='difference')q.cutMaterial='brass';
  const result=check(boolean,solid,q);
  assert(result.report.field);
  if(operation==='union')assert(result.report.diagnostics,JSON.stringify(result.report.issues));
}
check(boolean,solid,{...args(solid,tool),solver:{kind:'sdf',cell:.05,maxCells:64}});
report();
