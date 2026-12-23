import {functions as audit} from '../build/portmesh/audit.mjs';
import {functions as patch} from '../build/portmesh/patch.mjs';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmesh/core.mjs';
import {install} from '../web/portmesh.mjs';

const {near,report}=suite('Selection and modifier stacks');
const lookup=path=>path.split('.').reduce((v,k)=>v[k],original);
const T=original.KIT.meshTopology,api={};
install({ink:key=>{if(key==='portmesh_audit')return audit;if(key==='portmesh_patch')return patch;assert.equal(key,'portmesh_core');return I;},original:lookup,provide(path,fn){
  if(path.startsWith('KIT.meshTopology.'))api[path.slice('KIT.meshTopology.'.length)]=fn;
}});
function compare(name,...args){
  const expected=T[name](...args),actual=api[name](...args);
  assert.deepEqual(actual,expected);
  assert.equal(Object.isFrozen(actual),Object.isFrozen(expected));
  near(expected,actual);
  return actual;
}
function fails(name,...args){
  assert.throws(()=>T[name](...args),err=>{
    assert.throws(()=>api[name](...args),{name:err.name,message:err.message});
    return true;
  });
}
const vertices=Array.from({length:9},(_,i)=>({id:'v'+i,position:[i%3,Math.floor(i/3),i===8?.6:0]}));
const faces=[0,1,3,4].map((i,j)=>({id:'f'+j,material:j%2?'red':'blue',smoothingGroup:j%2,
  corners:[i,i+1,i+4,i+3].map((k,l)=>({id:'c'+j+'/'+l,vertex:'v'+k,uv:[l%2,Math.floor(l/2)]}))}));
const doc=T.create({id:'panel',vertices,faces});
const select=(q,opt)=>compare('select',doc,q,opt);
for(const domain of ['faces','edges','vertices']){
  const ids=[doc[domain][0].id],from=select({domain,ids});
  for(const traverse of ['island',undefined])for(const grow of [0,1,2,128])for(const shrink of [0,1,2])
    select({from,traverse,grow,shrink});
  for(const convert of ['faces','edges','vertices'])for(const match of ['any','all'])select({from,convert,match});
  for(const operation of ['replace','add','subtract','invert'])select({from,operation,...(operation==='invert'?{}:{ids:[doc[domain][1].id]})});
  for(const filter of [{materials:['red']},{seam:false},{seam:true},{crease:{max:0}},{crease:{min:10}}])select({domain,filter});
}
for(const traverse of ['open-edges','loop','boundary','ring'])for(const edge of doc.edges)
  select({domain:'edges',ids:[edge.id],traverse});
for(const normalAngle of [0,40,90,180])select({domain:'faces',ids:['f0'],traverse:'normal-patch',normalAngle});
select({domain:'faces',filter:{facing:{direction:'+z',tolerance:1}},convert:'edges'});
select({domain:'faces',filter:{smoothingGroups:[1]}});
select({domain:'faces',traverse:'boundary'});
for(const region of [{type:'marquee',rect:[0,0,10,10]},{type:'brush',points:[[1,1]],radius:1}]){
  const visible={faces:['f0']},participation={through:{faces:['f1','f3']}};
  const visibility={mesh:doc.id,revision:T.revision(doc),format:'ink-studio/mesh-component-visibility',version:1,
    grid:[10,10],visible,regional:{query:region,visible,participation}};
  select({domain:'faces',region},{visibility});
  select({domain:'faces',region,filter:{visibility:'through'}},{visibility});
}
for(const q of [null,{}, {domain:'faces',grow:129},{domain:'edges',ids:['missing']},{domain:'faces',region:{}},
  {domain:'vertices',traverse:'ring'},{domain:'faces',ids:[],traverse:'normal-patch',normalAngle:181},
  {domain:'faces',filter:{visibility:'visible'}},{domain:'faces',filter:{facing:{direction:'z'}}}])fails('select',doc,q);
const array={id:'row',kind:'array',step:[3,0,0],count:2};
const mirror={id:'mirror',kind:'mirror',normal:[1,0,0],flipU:true};
const subdivision={id:'round',kind:'subdivision',levels:1};
const bevel={id:'trim',kind:'bevel',width:.02};
const shell={id:'wall',kind:'shell',thickness:.2};
const project={id:'drop',kind:'projection',target:'ground',direction:[0,0,-1],distance:3};
const stack=[array,mirror,subdivision,bevel,shell,project];
compare('modifierStack',[]);
const stored=compare('modifierStack',stack);
assert(original.KIT.procedural.data.isImmutable(stored));
compare('updateModifier',stored,'row',{count:3,enabled:false});
compare('updateModifier',stored,'mirror',{flipU:null});
for(const invalid of [null,Array(17).fill(array),[array,array],[{...array,count:0}],[{...array,count:1.2}],
  [{...mirror,tolerance:0}],[{...project,direction:[]}],[{...bevel,width:NaN}],[{...shell,extra:0}]])fails('modifierStack',invalid);
for(const patch of [null,{id:'no'},{kind:'mirror'},{count:33}])fails('updateModifier',stored,'row',patch);
fails('updateModifier',stored,'none',{});
for(const options of [undefined,{levels:0},{levels:1},{levels:2}])compare('subdivide',doc,options);
for(const options of [null,{levels:-1},{levels:4},{levels:1.2},{bad:true}])fails('subdivide',doc,options);
const attributed=T.create({...doc,vertices:vertices.map((v,i)=>({...v,weights:{a:i/10,b:1-i/10}})),
  edges:doc.edges.map((e,i)=>({...e,crease:i%3*.4,uvSeam:i%2===1})),
  faces:faces.map((f,i)=>({...f,corners:f.corners.map((c,j)=>({...c,normal:[0,0,1],attributes:{
    tint:[.25,.5,1,.7],tintCoverage:(j+1)/4,depth:i+j,'uv/1':c.uv}}))}))});
for(const tintBlend of ['multiply','replace','midpoint','alpha-blend'])compare('subdivide',T.edit(attributed,{tintBlend}));
const target=T.create({id:'ground',vertices:vertices.map(v=>({...v,position:[...v.position.slice(0,2),-1]})),faces});
for(const ops of [[],[array],[mirror],[{...mirror,winding:'preserve',viewFrom:[1,2,3]}],
  [{...mirror,origin:[1,0,0]}],[{...mirror,normal:[0,0,0]}],[{...mirror,weld:false,normal:[1,2,3]}],
  [{...array,step:[0,0,0]},mirror],[{...array,count:1}],[{...mirror,enabled:false},array,subdivision],
  [subdivision],[bevel],[shell],[project],[{...project,bidirectional:true,offset:.1}],[{...project,miss:'error',distance:.01}]])
  compare('evaluateModifiers',doc,ops,{target:()=>target});
compare('evaluateModifiers',doc,stack,{through:'row'});
compare('evaluateModifiers',doc,[project]);
fails('evaluateModifiers',doc,stack,{through:'bad'});
function diagnostics(api){
  const result=api.evaluateModifiers(doc,[array,mirror],{diagnostics:true});
  return {...result,report:{...result.report,stages:result.report.stages.map(({elapsedMs,...stage})=>{
    assert(elapsedMs>=0);
    return stage;
  })}};
}
assert.deepEqual(diagnostics(api),diagnostics(T));
const revision=compare('revision',doc);
compare('revision',attributed);
compare('revision',{...attributed,id:'曲面🟠/α'.repeat(250)});
assert.equal(compare('revision',{...doc,uvPivots:{0:[.3,.7]}}),revision);
fails('revision',{});
for(const patch of [undefined,{removeFaces:['f0']},{removeFaces:['f1','f2'],removeVertices:['v2','v6']},
  {edges:[{id:doc.edges[0].id,smooth:true,uvSeams:{1:true},crease:.25}]},
  {vertices:[{id:'v0',position:[0,0,.25]}]},{shading:{weighting:'uniform'},uvPivots:{1:[.1,.3]}}]){
  const result=compare('edit',attributed,patch);
  assert.equal(T.create(result),result);
}
const added={id:'extra',corners:['v0','v1','v4'].map((vertex,i)=>({vertex,id:'new'+i}))};
compare('edit',doc,{faces:[added],edges:[{id:'edge/["v0","v4"]',smooth:true}]});
for(const patch of [{edges:[{id:'unknown'}]},{edges:[{id:doc.edges[0].id,crease:4}]},
  {edges:[{id:doc.edges[0].id,uvSeams:{0:true}}]},{removeVertices:['v1']},{removeFaces:['bad']},{vertices:null}])
  fails('edit',doc,patch);
const request={id:'light',revision};
for(const changes of [{},{edges:[{id:doc.edges[1].id,smooth:true}]},{corners:[{id:'c0/1',normal:[2,0,0]}]},
  {settings:{smooth:true,weighting:'area-angle'}},{groups:[{group:'custom',faces:['f0']},{group:null,faces:['f1']}]}])
  compare('planShading',doc,{...request,...changes});
for(const invalid of [{},{...request,revision:'stale'},{...request,groups:[{group:-1,faces:['f0']}]},
  {...request,corners:[{id:'no',normal:null}]}])fails('planShading',doc,invalid);
report();
