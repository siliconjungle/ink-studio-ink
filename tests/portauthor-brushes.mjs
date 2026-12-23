import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/brushes.mjs';
import {installBrushes} from '../web/portauthor-brushes.mjs';

const {near,report}=suite('authoring atlas brush workflows');
const K=original.KIT,A=K.authoring,checked=new Set(),pending=new Set(),api={};
installBrushes(I,K,(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.');
  const ref=A[domain][name];
  assert.equal(fn.length,ref.length,path);
  assert.equal(partial,path!=='KIT.authoring.tilesetPickedSplit.install');
  pending.add(path);
  (api[domain]??={})[name]=(...args)=>{
    let expected;
    try {expected=ref(...args)}catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},path);
      return;
    }
    const actual=fn(...args);
    const sample=value=>{
      if(!value||name!=='atlasFor')return value;
      const {texels,...rest}=value;
      return {...rest,points:[[0,1],[0.2,0.7],[1,0]].map(texels)};
    };
    near(sample(expected),sample(actual),path,0);
    assert.deepEqual(sample(actual),sample(expected),path);
    assert.equal(Object.isFrozen(actual),Object.isFrozen(expected),path);
    checked.add(path);
    pending.delete(path);
    return actual;
  };
});
const scene={id:'market',tilesets:{brick:A.tilesets.blank({width:8,height:8,background:'#ffaa0080'})},solids:[]};
const selection={format:'ink-studio/tileset-selection',version:1,tileset:'brick',x:1,y:2,width:3,height:4};
const request={object:'house',part:'wall',face:'pane',selection,planeAt:[.2,.7],snapGrid:true,
  paint:{rotation:90,flipY:true},uvInset:{left:.15},worldSize:[1,1]};
const F=api.tilesetFaces,P=api.tilesetPickedSplit;
const brush=F.prepare(scene,request);
assert.ok(brush);
const stamp=A.tilesetFaces.stamp(brush,request.face,[0,0,0]);
F.append(brush,[stamp]);
const {row}=F.plan(scene,request);
assert.ok(row);
const built={...scene,topologyMeshes:{house:row}};
F.plan(built,request);
F.plan(built,{...request,face:'door'});
F.plan(scene,{object:'house',selection,face:'door'},{projectTexelsPerUnit:12});
F.prepare(scene,{...request,planeAt:null});
F.prepare(scene,{...request,worldSize:[NaN,2]});
F.prepare(scene,{...request,face:'constructor'});
F.prepare(scene,{...request,materialDefinition:{id:'brick'}});
const collectionChoice={collection:'facade',entry:'hatch',seed:21,key:'panel'};
F.plan(scene,{...request,paint:undefined,selection:{...selection,paint:request.paint,collectionChoice}});
F.plan(scene,{...request,selection:{...selection,paint:request.paint,collectionChoice}});
F.plan({...built,topologyMeshes:{house:{...row,bakes:[{material:row.document.faces[0].material}]}}},request);
F.extrusionBrush(scene,row,{selection,paint:request.paint});
F.extrusionBrush(scene,row,{selection},'wall');
F.extrusionBrush(scene,row,{selection:null});
const parent=row.document.faces[0], child={...parent,id:'child'};
const splitFace=(id,indices)=>({...parent,id,corners:indices.map(i=>parent.corners[i]),
  sourceQuad:{mesh:row.document.id,face:parent.id,corners:parent.corners.map(c=>c.id)}});
const after={...row.document,faces:[splitFace(parent.id,[0,1,2]),splitFace('child',[0,2,3])]};
const remapped=[{...row.bindings[0],review:{reason:'split',candidates:[parent.id,'child']}}];
const split=F.splitSources(row.bindings,remapped,row.document,after);
assert.equal(split.length,2);
F.splitSources(row.bindings,row.bindings,row.document,after);
const changedUV={...after,faces:after.faces.map((face,i)=>i?{...face,
  corners:face.corners.map((corner,j)=>j?corner:{...corner,uv:[0,0]})}:face)};
assert.equal(F.splitSources(row.bindings,remapped,row.document,changedUV).length,1);
F.splitSources(row.bindings,remapped,row.document,{...after,uvBindings:{pigment:2}});
F.splitSources(row.bindings,remapped,row.document,{...after,faces:[parent]});
const correspondence={domains:{faces:{groups:[{status:'merged',from:[parent.id,'child'],to:[parent.id]}]}}};
F.joinSources(split,split,after,row.document,correspondence);
F.joinSources(split,split,changedUV,row.document,correspondence);
F.joinSources(split,split,after,row.document,{domains:{faces:{groups:[]}}});
F.joinSources(split,split,after,{...row.document,faces:[{...parent,corners:[...parent.corners.slice(1),parent.corners[0]]}]},correspondence);
const merge={kind:'merge-tiles',index:2,keep:'pane',removedFace:'child',discarded:[{kind:'shared-uv',set:0}],
  before:[{id:'pane',material:parent.material},{id:'child'}]};
F.previewMerges(row,[merge]);
F.previewMerges(row,[{kind:'split-quad',faces:[{sourceFace:'pane',triangles:[parent,child].map(({id:face})=>({face}))}]},
  {...merge,kind:'join-triangles',uvSets:[{set:0,discontinuous:true}]},{...merge,discarded:[]}]);
for(const brushSize of [true,false,null])api.tilesetEyedrop.inspect(scene,row,{object:'house',face:'pane',brushSize});
api.tilesetEyedrop.inspect(scene,row);
api.tilesetEyedrop.inspect(scene,{...row,bakes:[{material:parent.material}]},{face:'pane'});
api.tilesetEyedrop.inspect(scene,{...row,materials:[]},{face:'pane'});
for(const mode of ['match','inside','touch','unknown'])for(const pick of [selection,{...selection,x:0,y:0,width:8,height:8},
  {...selection,x:4,y:1,width:1,height:1},{...selection,x:7,y:7,width:1,height:1}])
  api.tilesetAtlasSelection.select(built,{object:'house',selection:pick,mode});
api.tilesetAtlasSelection.select(built,{object:'house',selection});
api.tilesetAtlasSelection.select(built,{object:'house',part:'wrong',selection});
const source=P.atlasFor(scene,row,parent);
P.atlasFor(scene,{...row,materials:[]},parent);
const plan={report:{detail:{face:'pane',children:['pane','child']},canCommit:true},document:{faces:[parent,child]}};
const result=P.decorate(scene,row,plan,source);
assert.ok(result.sourceSplit);
P.decorate(scene,row,{...plan,document:{faces:[child]}});
P.install(row.bindings);
P.install([...row.bindings,...['child','child/2','child/4'].map(key=>({id:'tileset/'+key}))],result.sourceSplit);
const extra={id:'unrelated',domain:'vertices',data:{layer:1}};
const repeat=P.install([extra,...row.bindings],{prior:result.sourceSplit.prior,
  children:[...result.sourceSplit.children,result.sourceSplit.children[1]]});
assert.equal(repeat[0],extra);
assert.equal(repeat.at(-1).id,'tileset/child/2');
assert.equal(P.install(row.bindings,null),row.bindings);
P.install([extra],result.sourceSplit);
P.install(row.bindings,{prior:result.sourceSplit.prior,children:[]});
const link={file:'images/brick.PNG',refresh:'manual',sha256:'a'.repeat(64)};
api.tilesetSources.prepare(scene);
for(const changes of [{},{file:'a.jpg'},{refresh:'on-load'},{refresh:'no'},{sha256:'g'.repeat(64)},{sha256:'0'}])
  api.tilesetSources.prepare({...scene,tilesetSources:{brick:{...link,...changes}}});
const saved={format:'ink-studio/tileset-brush',version:1,tileset:'brick',x:0,y:0,width:6,height:4,
  tileWidth:2,tileHeight:2,columns:3,rows:2,uvInset:{right:.05}};
const run={id:'span',object:'house',brush:saved,at:[0,0]};
const runs=api.tilesetBrushRuns;
assert.ok(runs.plan(scene,run).row);
for(const direction of ['left','right','up','down'])for(const rotation of [0,90,180,270]){
  const placed=runs.plan(scene,{...run,count:3,direction,spacing:'overlap',overlapTiles:1,
    align:'anchor',anchor:[1,2],paint:{rotation,flipY:true},snapGrid:true});
  assert.ok(placed.row);
}
for(const changes of [{overlapTiles:1},{count:9999},{align:'anchor',anchor:[2,-1]},{brush:{...saved,rows:1}}])
  runs.plan(scene,{...run,...changes});
const primitives=api.tilesetPrimitives;
const part={object:'house',id:'doorstep'},revise={...part,mode:'revise'};
for(const kind of ['box','wedge','cylinder','sphere','cone']){
  const round=!['box','wedge'].includes(kind);
  const req={...part,kind,size:[1,.5,2],at:[.3,.9,-.4],snapGrid:true,paint:request.paint,
    ...(round?{segments:{radial:5,axial:3},selection:saved,cell:{row:1,column:2}}:{selection})};
  const placed=primitives.plan(scene,req);
  assert.ok(placed.row);
  const next={...scene,topologyMeshes:{house:placed.row}};
  primitives.plan(next,req);
  primitives.plan(next,revise);
  const changed=primitives.plan(next,{...revise,segments:round?{radial:6}:{subdivisions:2}});
  assert.ok(changed.row,kind);
  primitives.plan(next,{...revise,size:[2,2,1]});
  primitives.plan(next,{...revise,segments:round?{radial:2}:{subdivisions:25}});
}
primitives.plan(scene,revise);
assert.deepEqual([...pending],[]);
assert.equal(checked.size,15);
report();
