import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/edits.mjs';
import {installEdits} from '../web/portauthor.mjs';

const {near,report}=suite('authoring tile edits and scene layers');
const K=original.KIT, A=K.authoring, api={}, successful=new Set();
installEdits(I,K,(path,fn,{partial})=>{
  const [,,part,name]=path.split('.'), ref=A[part][name];
  assert.equal(ref.length,fn.length,path);
  assert.equal(partial,name==='planWrap'||name==='plan'||part==='sceneLayerFrames'||part==='tilesetComponentSelection');
  (api[part]??={})[name]=(...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},path);
      return;
    }
    const actual=fn(...args);
    successful.add(path);
    if(part==='sceneLayers'&&name==='prepare'){
      assert.deepEqual(actual.branches,expected.branches);
      assert.equal(actual.insertion,expected.insertion);
      return [expected,actual];
    }
    assert.deepEqual(actual,expected,path);
    near(expected,actual,path,0);
    assert.equal(Object.isFrozen(actual),Object.isFrozen(expected));
    return actual;
  };
});
const {tilesetFaces:faces,tilesetEyedrop:drop,sceneLayers:layers,sceneLayerFrames:frames,tilesetComponentSelection:selection}=api;
const pick={format:'ink-studio/tileset-selection',version:1,tileset:'roof',x:2,y:0,width:3,height:4};
const data={format:'ink-studio/tileset-face-source',version:1,selection:pick,atlasSize:[8,8]};
const tile={id:'tileset/ridge',domain:'faces',element:'ridge',data};
const row={bindings:[{...tile,id:'spare'},tile,{...tile,id:'missing',data:{}},
  {...tile,id:'wrong-sheet',data:{...data,selection:{...pick,tileset:'floor'}}},
  {...tile,id:'bad',data:{...data,selection:{...pick,x:.1}}},{...tile,id:'vertex',domain:'vertices'}]};
for(const binding of row.bindings)faces.isSourceBinding(binding);
assert.equal(drop.sourceBinding(row,'ridge'),tile);
drop.sourceBinding({bindings:[{...tile,id:'one'},{...tile,id:'two'}]},'ridge');
drop.sourceBinding({},'unknown');
const log=[];
const update=(before,binding)=>{
  assert.equal(before,binding.data);
  log.push(binding.id);
  return binding===tile?{...before,paint:{rotation:90}}:before;
};
const edited=faces.sourceBindings(row,'roof',update);
assert.deepEqual(log,['spare','tileset/ridge','spare','tileset/ridge']);
assert.equal(edited.bindings[0],row.bindings[0]);
assert.equal(edited.changes[0].after,edited.bindings[1].data);
assert.equal(edited.changes[0].before,data);
faces.sourceBindings({},'roof',update);
faces.sourceBindings(row,'roof',()=>null);
faces.sourceBindings(row,'roof',()=>{throw new Error('review required')});
faces.extrusionUpdates(row);
faces.extrusionUpdates(row,{mode:'brush',source:data,material:'clay',createsMaterial:true,faces:[{face:'ridge'},{face:'ridge'},{face:'hip'}]});
const unitUV=[[0,1],[1,1],[1,0],[0,0]];
const brush={source:data,material:'clay',frame:{axes:[[0,1,0],[0,0,1],[1,0,0]]},size:[2.5,4],
  unitUV,pigmentUV:[[.25,.5],[.5,.5],[.5,0],[.25,0]],uvSet:2,activeSets:[1,2],
  faceIds:new Set(),bindingIds:new Set(),vertexIds:new Set(),cornerIds:new Set()};
const stamp=faces.stamp(brush,'ridge',[1,0,-2]);
assert.equal(stamp.binding.data,data);
const ids=stamp.vertices.map(v=>v.id);
assert.equal(faces.cornersFor(brush,'ridge',ids)[0].attributes['uv/2'],brush.pigmentUV[0]);
faces.cornersFor({...brush,uvSet:0,activeSets:[]},'triangle',ids.slice(0,3),[0,2,3]);
faces.polygonStamp(brush,'triangle',ids.slice(0,3),stamp.vertices.slice(0,3),[0,1,2]);
faces.stamp(brush,'hip',[1,0,-2],stamp.vertices.slice(0,2).map(v=>({...v,weights:[1]})));
brush.faceIds.add('ridge');brush.bindingIds.add('tileset/ridge');
brush.vertexIds.add(ids[2]);brush.cornerIds.add('ridge/c1');
assert.equal(faces.stamp(brush,'ridge',[1,0,-2]).conflicts.length,4);
const document={id:'house',vertices:stamp.vertices,faces:[stamp.polygon]};
const mesh={document,bindings:[tile],part:'roof'};
const scene={id:'town',topologyMeshes:{house:mesh},solids:[],prefabs:{shed:{revision:1,solids:{},points:{door:{position:[0,1,0]}}}},
  instances:{north:{prefab:'shed',transform:{translation:[1,2,3]}},door:{prefab:'shed',parent:'north'},west:{prefab:'shed'}},
  sceneLayers:{layers:{street:{label:'High Street'},front:{parent:'street',visible:false},back:{parent:'street'}},members:{north:'front'},insertion:'back'}};
for(const edit of [undefined,'inspect','snap-origin','tilt-plane','mesh-transform','move-vertex','eyedrop','stamp','primitive','unknown'])
  selection.selectionDomains(edit);
selection.selectionDomains('inspect',['instances','tiles','tiles']);
selection.selectionDomains('grow',['tiles']);
selection.select(scene);
for(const request of [{domain:'tiles',object:'house'},{domain:'tiles',object:'house',query:{convert:'edges'}},
  {domain:'tiles',object:'house',query:{ids:['missing']}},{domain:'vertices',object:'house',part:'roof'},
  {domain:'instances'},{domain:'edges',edit:'reskin'},{domain:'tiles',object:'house',query:{convert:'vertices'},enabledDomains:['tiles']}])
  selection.select(scene,request);
assert.deepEqual(selection.select(scene,{domain:'tiles',object:'house'}).ids,['ridge']);
const pair=layers.prepare(scene);
for(const layer of ['street','front','back',null])
  for(const includeHidden of [true,false])
    assert.deepEqual(pair[1].branch(layer,{includeHidden}),pair[0].branch(layer,{includeHidden}));
for(const instance of ['north','door','west','unknown']){
  assert.equal(pair[0].isVisible(instance),pair[1].isVisible(instance));
  assert.equal(pair[0].layerOf(instance),pair[1].layerOf(instance));
}
layers.prepare({});
const mixedLayers={...scene,sceneLayers:{layers:{inner:{parent:'outer'},outer:{visible:false}},
  members:{north:'inner',door:null}}};
const inherited=layers.prepare(mixedLayers);
assert.deepEqual([...inherited[1].branches.keys()],['outer','inner']);
assert.deepEqual(inherited[1].branch(null),['door','west']);
assert.deepEqual(inherited[1].branch('outer',{includeHidden:false}),[]);
layers.reconcile(mixedLayers,{north:{},door:{},east:{}},'door');
layers.reconcile(mixedLayers,{north:{},door:{},east:{}},'north');
layers.reconcile(mixedLayers,mixedLayers.instances);
layers.reconcile(mixedLayers,{});
layers.prepare({sceneLayers:{layers:{a:{parent:'b'},b:{parent:'c'},c:{parent:'b'}}}});
layers.prepare({sceneLayers:{layers:{a:{parent:'a'}}}});
layers.prepare({sceneLayers:{layers:{wrong:{label:'x'.repeat(161)}}}});
layers.reconcile(scene,{north:scene.instances.north,newHouse:{}});
layers.reconcile({},scene.instances);
const links=new Map(Object.keys(scene.instances).map(id=>[id,{solids:[id+'-solid'],meshes:new Map([['roof',{object:id+'-roof'}]]),effectIndices:[id.length]}]));
layers.visibility(scene,links);
layers.visibility({},links);
const authored={groups:[{id:'north',parts:['solid:arch','part:wall']},{id:'door',parts:['solid:hinge']},{id:'other',parts:['misc']}],
  links:[['north','door'],['north','other']]};
layers.visibleBreakables({solids:[{id:'arch'}]},authored);
assert.equal(layers.visibleBreakables({solids:[{id:'arch',part:'wall'},{id:'hinge'}]},authored),authored);
layers.visibleBreakables({solids:[]},{groups:authored.groups.slice(0,2)});
const expanded={spec:scene,meshPlacements:new Map([['house',{position:[1,1,0],matrix:[1,0,0,0,1,0,0,0,1]}]]),
  instances:new Map([['north',{instance:scene.instances.north,origin:[1,2,3],solids:[],meshes:new Map([['house',{object:'house'}]])}]])};
const measurement=frames.measure(scene,{},expanded,['north']);
assert.deepEqual(measurement.center,[2,2.25,0]);
frames.measure(scene,{},expanded,[]);
for(const request of [{action:'center',basis:'origins'},{action:'center',basis:'bad'},
  {action:'set-origins',target:{kind:'point',position:[2,3,4]}},{action:'set-origins',target:{kind:'module-center'}}])
  frames.plan(scene,{},request,expanded,measurement);
for(const request of [undefined,{action:'move',from:'front',layer:'back'},{action:'insertion',layer:null},
  {action:'set',layer:'street',parent:'front'},{action:'inspect',layer:'missing'},
  {action:'center',layer:'street',basis:'origins'},{action:'set-origins',layer:'street',target:{kind:'layer-center'}},
  {action:'set',layer:'back',visible:false},{action:'invalid'}])layers.plan(scene,{},request);
assert.equal(layers.plan(scene,{}, {action:'move',from:'front',layer:'back'}).report.changed,true);
for(const kind of ['box','wedge','sphere','cone','cylinder']){
  for(const subdivisions of [1,3]){
    const frame={origin:[-2.75,3,1.125],axes:[[.6,.8,0],[-.8,.6,0],[0,0,1]]};
    const solid=api.tilesetPrimitiveGeometry.build('post',kind,frame,[.5,.75,2],
      {subdivisions,radial:subdivisions+4,axial:subdivisions+1});
    assert.ok(solid.faces.length>0);
    assert.equal(new Set(solid.vertices.map(row=>row.id)).size,solid.vertices.length);
  }
}
const wrap={u:'repeat',v:'mirror',repeats:[2,3.5],offset:[-.25,1]};
const painted={...scene,tilesets:{roof:A.tilesets.blank({width:8,height:8})},
  topologyMeshes:{house:{...mesh,materials:[{id:'clay',texture:{tileset:'roof'}}]}}};
const ask={object:'house',part:'roof',face:'ridge',wrap};
const result=faces.planWrap(painted,ask);
assert.equal(result.report.canCommit,true);
const wrapped={...painted,topologyMeshes:{house:result.row}};
faces.planWrap(wrapped,ask);
faces.planWrap(wrapped,{...ask,wrap:null});
faces.planWrap(wrapped,{...ask,face:'missing'});
faces.planWrap(wrapped,{...ask,wrap:{offset:[9000,1]}});
faces.planWrap(scene,ask);
const mats=new Map(result.row.materials.map(r=>[r.id,r]));
const sheets=A.tilesets.prepare(painted.tilesets);
const current=faces.activeWraps(result.row.bindings,document.faces,mats,sheets);
assert.deepEqual(current.get('ridge').rule,wrap);
faces.activeWraps([],document.faces,mats,sheets);
faces.activeWraps([...result.row.bindings,...result.row.bindings],document.faces,mats,sheets);
faces.activeWraps(result.row.bindings,document.faces,new Map(),sheets);
faces.sameMaterial({z:2,c:{u:1,v:2},'😆':false},{'😆':false,c:{v:2,u:1},z:2});
faces.sameMaterial({a:[1,2]},{a:[2,1]});
faces.sameMaterial(undefined,null);
faces.sameMaterial(undefined,undefined);
assert.equal(successful.size,20);
report();
