import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portmesh_patch} from '../build/portmesh/patch.mjs';
import {functions as portmesh_core} from '../build/portmesh/core.mjs';
import {functions as portmesh_audit} from '../build/portmesh/audit.mjs';
import {install} from '../web/portmesh.mjs';

const {near,report,random}=suite('Mesh component transforms and independent health');
const modules={portmesh_core,portmesh_patch,portmesh_audit};
const T=original.KIT.meshTopology,A={},partial=new Set();
const lookup=key=>key.split('.').reduce((v,k)=>v[k],original);
function installFor(target,strict){
  install({ink:key=>modules[key],original:key=>{
    if(key==='KIT.meshTopology'){
      const forbidden=()=>assert.fail('unexpected native mesh operation');
      return {...T,reviewOverlaps:forbidden,health:forbidden,planPivot:forbidden,planTransform:forbidden,...(strict&&{create:forbidden})};
    }
    return lookup(key);
  },load:key=>{assert(!strict,'unexpected service '+key);return lookup(key);},
  provide:(key,fn,options)=>{
    if(key.startsWith('KIT.meshTopology.')){
      target[key.slice(17)]=fn;
      if(options?.partial)partial.add(key.slice(17));
    }
  }});
}
installFor(A,false);
const independent={};
installFor(independent,true);
assert(!partial.has('reviewOverlaps')&&!partial.has('health')&&!partial.has('planPivot')&&partial.has('planTransform'));
function check(name,...args){
  const expected=T[name](...args),actual=(partial.has(name)?A:independent)[name](...args);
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
const vertices=Array.from({length:16},(_,i)=>({id:'v'+i,position:[i%4,Math.floor(i/4),.003*i*i]}));
const faces=Array.from({length:9},(_,i)=>({id:'f'+i,corners:[0,1,5,4].map((offset,k)=>({
  id:'c'+i+'/'+k,vertex:'v'+(i+Math.floor(i/3)+offset),normal:[0,0,1]}))}));
const doc=T.create({id:'sheet',vertices,faces});
const all=T.select(doc,{domain:'faces'}),middle=T.select(doc,{domain:'faces',ids:['f4']});
const one=T.select(doc,{domain:'vertices',ids:['v5']});
const edge=T.select(doc,{domain:'edges',ids:[doc.edges[0].id]});
const frame={position:[1.25,2,-3],rotation:[.2,.3,.4,1],scale:[1.5,.7,1.1]};
for(const f of [frame,{matrix:[1,2,0,0,1,0,0,0,2]}, {rotation:new Float64Array([.4,.5,.6,.7])}]){
  check('planPivot',doc,{frame:f,target:{kind:'point',point:[7,-2,1],space:'world'}});
  check('planPivot',doc,{frame:f,target:{kind:'edge',id:edge.ids[0],from:doc.edges[0].vertices[1],at:.3}});
}
for(const bad of [{rotation:[0,0,0,0]},{matrix:Array(9).fill(1)},{scale:1e-7},{rotation:[]},{position:[0,NaN,0]}])
  fails('planPivot',doc,{frame:bad});
for(const selection of [middle,all,one,edge,undefined]){
  check('health',doc,{selection,duplicateDistance:1.75,sliverQuality:.99,maxPairs:8,limit:2});
}
for(let i=0;i<5;i++){
  const ps=Array.from({length:180},()=>random());
  const test=T.fromIndexed({id:'random',positions:ps,indices:Array.from({length:60},(_,i)=>i)});
  check('health',test,{maxPairs:64,limit:7,duplicateDistance:.25,sliverQuality:.5});
}
// A retained document reuses geometry, but every request gets fresh classifications.
let scans=0;
modules.portmesh_audit={...portmesh_audit,analyze(...args){scans++;return portmesh_audit.analyze(...args);}};
const retained=A.create(doc);
const testHealth=(input,config)=>{
  const result=A.health(input,config);
  near(T.health(input,config),result);
  return result;
};
const first=testHealth(retained,{limit:32});
assert.notStrictEqual(first,testHealth(retained,{limit:32}));
testHealth(retained,{limit:1,sliverQuality:.99});
assert.equal(scans,1);
testHealth(retained,{selection:middle});
testHealth(retained,{duplicateDistance:2});
testHealth(retained,{duplicateDistance:2,maxPairs:2});
testHealth(retained,{duplicateDistance:2,maxPairs:2,intersectionTolerance:.001});
assert.equal(scans,5);
const changed=T.edit(doc,{vertices:[{id:'v0',position:[0,0,.1]}]});
testHealth(changed,{});
assert.equal(scans,6);
const grid=A.create({id:'grid',
  vertices:Array.from({length:121},(_,i)=>({id:'v'+i,position:[i%11,Math.floor(i/11),0]})),
  faces:Array.from({length:100},(_,i)=>({id:'f'+i,corners:[0,1,12,11].map((d,j)=>({
    id:'k'+i+'/'+j,vertex:'v'+(i+Math.floor(i/10)+d)}))}))});
testHealth(grid);
testHealth(grid,{limit:1,sliverQuality:1});
testHealth(grid);
assert.equal(scans,7);
modules.portmesh_audit=portmesh_audit;
const review='reviewOverlaps';
for(const selection of [all,one,edge,middle,undefined])check(review,doc,{selection});
for(const settings of [null,{limit:0},{maxPairs:.4},{tolerance:-1},{unknown:1}])fails(review,doc,settings);
const copies=Array.from({length:32},(_,i)=>{
  const ps=[[0,0,0],[1,0,0],[1,1,i%3===1?.25:0],[0,1,0]];
  if(i%3===2)ps.splice(1,0,[.5,0,0]);
  if(i%7===0)ps.reverse();
  ps.push(...ps.splice(0,i%4));
  return ps.map(([x,y,z])=>[x+(i%2)*2,y,z+(i%5)*1e-9]);
});
const stacked=T.create({id:'stacked',
  vertices:copies.flatMap((ps,i)=>ps.map((position,j)=>({id:'v'+i+'-'+j,position}))),
  faces:copies.map((ps,i)=>({id:'poly'+i,material:'m'+i,
    corners:ps.map((_,j)=>({id:'c'+i+'-'+j,vertex:'v'+i+'-'+j}))}))});
assert(check(review,stacked).counts.duplicates>12);
for(const tolerance of [0,1e-9,1e-7,4])for(const maxPairs of [1,7,41,Number.MAX_SAFE_INTEGER])
  check(review,stacked,{tolerance,maxPairs,limit:3});
check(review,stacked,{selection:T.select(stacked,{domain:'faces',ids:['poly3','poly5','poly9']})});
const key='planTransform',move={kind:'move',offset:[.01,.03,-.05]};
const compare=(selection,operation,opts={},context)=>check(key,doc,{selection,operation,...opts},context);
const camera={right:[1,0,0],up:[0,1,0],back:[0,0,1]};
for(const space of ['local','world','normal','camera']){
  for(const operation of [move,{kind:'rotate',axis:[1,.5,0],degrees:15},{kind:'scale',factors:[1.05,.98,1]}]){
    compare(middle,operation,{frame,space,...(space==='camera'&&{camera})});
  }
}
const constructionPlane={origin:[1,-2,0],right:[1,1,0],up:[0,0,2],grid:[.25,.125]};
compare(middle,move,{space:'plane',planePivot:[2,3],constructionPlane,frame});
compare(all,{kind:'rotate',degrees:-7,axis:[1,0,0]},{space:'plane',frame},{constructionPlane});
for(const curve of ['linear','smooth','sharp']){
  for(const selection of [one,edge,middle])compare(selection,move,{falloff:{radius:3.6,curve},pins:{vertices:['v1']}});
}
for(const selection of [edge,one,middle])for(const boundary of ['mesh','selection','both'])
  compare(selection,move,{pins:{boundary}});
for(const winding of ['reverse','preserve'])
  compare(all,{kind:'mirror',normal:[1,.3,.2],winding,viewFrom:[0,0,1]},{frame,space:'world'});
const plane={origin:[0,0,.01],normal:[0,0,1]};
for(const side of ['near','far','center'])compare(all,{kind:'align',side,plane},{frame});
compare(all,{kind:'flatten',plane});
compare(all,{kind:'collapse',removeCollapsed:true});
for(const snap of [{kind:'vertex',id:'v5'},{kind:'face',id:'f4'},{kind:'edge',id:edge.ids[0],at:.45},
  {kind:'edge',id:edge.ids[0]},{kind:'plane',...plane},{kind:'socket',instance:'part',binding:'join'},
  {kind:'object-point',id:'slot'},{kind:'sdf',object:'floor',maxDistance:5}]){
  compare(all,move,{snap},{socket:()=>[1,2,3],point:()=>({target:[1,2,3]}),sdf:()=>((x,y,z)=>z)});
}
compare(all,move,{snap:{kind:'edge',anchor:{edge:edge.ids[0]},id:edge.ids[0],match:'endpoints'}});
for(const options of [{falloff:{}},{pins:{vertices:['bad']}},{operation:{kind:'scale',factors:0}},
  {space:'invalid'},{snap:{kind:'vertex',id:'unknown'}},{operation:{kind:'collapse'}},
  {space:'normal',normal:[0,0,1],tangent:[0,0,1]}])fails(key,doc,{selection:all,operation:move,...options});
const seeded={kind:'randomize',seed:4294967295,
  translation:{x:{min:-.03,max:.09,step:.03},y:{min:.01,max:.02}},
  rotation:{x:{min:-7,max:7},z:{min:0,max:2,step:.2,rounding:'floor'}},
  scale:{y:{min:.97,max:1.03,step:.01,rounding:'ceiling'}}};
for(const mode of ['assembly','individual'])for(const selection of [middle,all,edge,one]){
  const result=compare(selection,{...seeded,mode},{space:'world',frame,pins:{vertices:['v6']}});
  check(key,doc,result.report.operation.replay);
}
compare(middle,seeded,{falloff:{radius:2.5}});
compare(T.select(doc,{domain:'vertices',ids:['v1','v7','v11']}),{...seeded,mode:'individual'});
for(const operation of [{...seeded,seed:-1},{...seeded,translation:{x:{min:.1,max:.13,step:1}}},
  {kind:'replay-randomize'},{kind:'randomize',seed:0}])fails(key,doc,{operation,selection:all});
const triangle=T.triangulate(doc).triangleSources[0];
const anchor={face:triangle.face,corners:triangle.corners.toReversed(),weights:[.3,.5,.2]};
const mounts=[{id:'root',kind:'curve-root',anchor,tangent:[0,1,0],offset:[.1,.02,-.4]},
  {id:'link',kind:'socket',anchor,node:'arm',socket:'tip'}];
const manifest=T.attachments.create(doc,mounts);
near(manifest,A['attachments.create'](doc,mounts));
const rendered=T.toSceneMesh(doc,{frame});
function evaluateMounts(api){
  const live=api(rendered,manifest),events=[];
  const graph={frame:()=>({position:[0,0,0],matrix:[1,0,0,0,1,0,0,0,1]}),node:()=>({}),
    setSocket:(...args)=>events.push(args)};
  return {frame:live.frame('root'),root:live.root('root'),none:live.frame('bad'),wrong:live.root('link'),
    revision:live.revision(),count:live.poseSockets(graph),events};
}
near(evaluateMounts(T.attachments.bind),evaluateMounts(A['attachments.bind']));
for(const [key,args] of [['create',[doc,[...mounts,...mounts]]],['bind',[{},manifest]],
  ['bind',[rendered,{...manifest,revision:'bad'}]],['create',[doc,[{...mounts[0],anchor:{...anchor,weights:[1,1,1]}}]]]]){
  assert.throws(()=>T.attachments[key](...args),e=>{
    assert.throws(()=>A['attachments.'+key](...args),{message:e.message});
    return true;
  });
}
report();
