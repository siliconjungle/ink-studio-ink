import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/prefabs.mjs';
import {installPrefabs} from '../web/portauthor.mjs';

const K=original.KIT, {near,vec,report,number}=suite('prefab placements, billboards and instance edits');
const api={},covered=new Set();
const camera={eye:[5,6,-2],right:[1,0,0],up:[0,1,0],back:[0,0,1]};
function compareFrame(a,b){
  if(!a){assert.equal(a,b);return;}
  for(const field of ['basis','scale','mesh'])near(a[field],b[field],field,0);
  for(const v of [[0,0,0],[1,-1,3],vec()]){
    near(a.point(v),b.point(v),'point',0);
    near(a.direction(v),b.direction(v),'direction',0);
  }
}
installPrefabs(I,K,(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.'),ref=K.authoring[domain][name];
  assert.equal(ref.length,fn.length,path);
  assert.equal(partial,!['origin','placements','checkProvenance','read','orient','assetSocket','tilesetRequirements'].includes(name));
  (api[domain]??={})[name]=(...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),actual=>{
        assert.deepEqual(actual.problems,error.problems);
        return actual.message===error.message && actual.constructor===error.constructor;
      },path);
      return;
    }
    const actual=fn(...args);
    if(name==='placements'){
      assert.deepEqual([...actual.keys()],[...expected.keys()]);
      for(const [key,frame] of expected)compareFrame(frame,actual.get(key));
    }else if(name==='orient')compareFrame(expected,actual);
    else{
      near(expected,actual,path,0);
      assert.equal(Object.isFrozen(expected),Object.isFrozen(actual));
    }
    covered.add(path);
    return actual;
  };
});
const {scenePrefabs:P,prefabBillboards:B,sceneInstances:S}=api;
const plane={origin:[2,1,0],normal:[3,-1,1]};
const instances={
  child:{parent:'tower',prefab:'roof',origin:[0,1,0]},
  mirror:{mirror:{source:'child',plane}},
  tower:{prefab:'roof',transform:{translation:[2,1,3],scale:2,pivot:[.1,.5,.75],rotation:[.25,-.1,Math.PI/2]}},
  sign:{parent:'child',prefab:'roof',transform:{translation:[0,2,3]},flipX:true,billboard:{mode:'full',facing:'position'}},
  arch:{prefab:'roof'},gate:{parent:'arch',prefab:'roof'}
};
const scene={id:'market',solids:[],prefabs:{roof:{revision:1,solids:{},points:{top:{position:[1,2,0]}}}},
  instances,assetParts:{bench:{transform:{position:[2,4,8]}}},
  sceneLayers:{layers:{east:{},quiet:{parent:'east',visible:false}},members:{tower:'quiet',arch:'east'}}};
P.origin();P.origin(null);P.origin({scale:0});P.origin({pivot:[1,2]});P.origin({unknown:true});
P.placements();P.placements({}, {camera:null});
P.placements(instances,{camera:{...camera,right:[0,0,1]}});
const frames=P.placements(instances);
assert.equal(frames.get('tower'),frames.get('child'));
assert.equal(frames.get('gate'),null);
P.placements(instances,{camera});
for(const entries of [{a:{parent:'a'}},{a:{parent:'b'},b:{parent:'c'},c:{parent:'b'}},
  {a:{parent:'b'}},{a:{parent:'b'},b:{mirror:{source:'a',plane}}},
  {a:{mirror:{source:'b',plane}}},{a:{transform:{scale:21}}},{a:{flipX:false}},
  {a:{origin:[1,2]}},{a:{billboard:{snapDegrees:0}}},{a:{},b:{mirror:{source:'a',plane:{origin:[1,2,3],normal:[0,0,0]}}}},
  {a:{transform:{scale:20}},b:{parent:'a',transform:{translation:[1e308,0,0]}}}])P.placements(entries);
for(const request of [null,{}, {mode:'bad'}, {snapDegrees:0}, {facing:'invalid'}, {snapDegrees:.001},
  {mode:'full',snapDegrees:180},{mode:'upright',facing:'position'}])B.read(request);
for(let i=0;i<18;i++){
  const transform={translation:vec(),pivot:vec(3,4),rotation:vec(3,5),scale:1+Math.abs(number(9))};
  P.origin(transform);
  const rule={mode:i%2?'upright':'full',facing:i%3?'position':'direction',...(i%4?{snapDegrees:7.5}:{})};
  const input={prefab:'roof',origin:vec(),transform,billboard:rule,...(i%2?{flipX:true}:{})};
  const map=P.placements({a:input,b:{parent:'a',transform},c:{mirror:{source:'b',plane}}},{camera});
  B.orient(map.get('b'),input,rule,camera);
}
const vertical={eye:[0,5,0],right:[1,0,0],up:[0,0,-1],back:[0,1,0]};
for(const mode of ['full','upright']){
  B.orient(K.diorama.solidFrames.authored(),{}, {mode,facing:'direction'},vertical);
  B.orient(K.diorama.solidFrames.authored(),{}, {mode,facing:'position'},{...camera,eye:[0,0,0]});
}
const provenance={prefab:'house',instance:'main',revision:3,library:'district'};
P.checkProvenance(provenance);
P.checkProvenance({...provenance,member:'panel',meshRevision:'r2'},true);
P.checkProvenance({...provenance,revision:0});P.checkProvenance(provenance,true);
S.select(scene);
for(const arg of [{kind:'prefab'},{kind:'asset-part'},{kind:'bad'},{ids:['sign','arch','arch','bench']},{layer:'east',includeHidden:false},
  {layer:'quiet'},{ids:['unknown']},{ids:['']},{includeHidden:'no'},{kind:'asset-part',layer:null}])S.select(scene,arg);
S.select({...scene,assetParts:{tower:{}}},{ids:['tower']});
S.prefabSelection(scene,{instances:['arch','sign']});
S.prefabSelection(scene,{instances:['arch','arch']});
S.prefabSelection(scene,{selection:{format:'ink-studio/tileset-component-selection',version:1,domain:'instances',
  instances:[{instanceKind:'prefab',instance:'tower'}]}});
const socket={kind:'socket',status:'bound',resolved:{position:[2,5,8]}};
const env={assetPartImports:{bench:{part:{bindings:{seat:socket}}}}};
assert.equal(S.assetSocket(scene,env,'bench','seat'),socket.resolved.position);
S.assetSocket(scene,env,'tower','seat');
S.assetSocket(scene,env,'bench','other');
for(const request of [{instance:'bench',anchor:'seat'},{instance:'bench',anchor:'other'},{instance:'arch',anchor:'top'},{instance:'tower'}])
  S.anchor(scene,env,request);
const editScene={...scene,instances:{tower:instances.tower,child:instances.child,arch:instances.arch}};
for(const request of [{instance:'tower',parent:'child'},{instance:'child',parent:null},{instance:'tower',parent:'arch'},
  {instance:'tower',parent:'missing'}, {instance:'missing',parent:null},{}])P.planReparent(editScene,{},request);
const link=P.planMirror(editScene,{}, {source:'tower',instance:'west',plane});
assert.equal(link.report.canCommit,true);
const mirrored={...editScene,...link.patch};
P.planMirror(mirrored,{}, {action:'commit',instance:'west'});
P.planMirror(mirrored,{}, {action:'commit',instance:'tower'});
P.planMirror(editScene,{}, {source:'tower',instance:'tower'});
P.planMirror(editScene,{}, {source:'tower',instance:'new'});
P.planReparent(mirrored,{}, {instance:'west',parent:null});
for(const request of [{instances:['tower'],billboard:{}},{instances:['west'],billboard:{mode:'full'}},
  {instances:['tower','child'],billboard:null},{instances:['tower'],billboard:{mode:'bad'}}])B.plan(mirrored,{},request);
P.tilesetRequirements({});
for(const count of [1,2,3,4,5,7,8,9,17,33,65,129,256,513]){
  const usesTilesets=Array.from({length:count},(_,i)=>'sheet-'+(i*97%523));
  P.tilesetRequirements({usesTilesets});
}
P.tilesetRequirements({usesTilesets:['😀','\ue000','a','a','aa',undefined,1,'1','\ud800','']});
const tile=name=>({domain:'faces',data:{format:'ink-studio/tileset-face-source',version:1,selection:{tileset:name}}});
P.tilesetRequirements({usesTilesets:['night','brick']},{tower:{directionalUV:{tileset:'wood'},
  materials:[{texture:{tileset:'brick'}},{}],bindings:[tile('mortar'),{...tile('bad'),review:true},{...tile('other'),domain:'edges'}],
  bakes:[{maps:{texture:{tileset:'day'}}}]},roof:{bindings:[tile('brick')]}});
const links=names=>({instances:new Map([['house',{resolved:{solids:Object.fromEntries(names.map(key=>[key,{}])),
  motion:{swing:{}},effects:{}}}]])});
const controls={t:1};
const bindings=['/motion/0/value','/solids/1/value','/solids/0/value','/solids/01/value','/other/1'].map(path=>({path,parameter:'t'}));
const inputs={parameterBindings:{controls,bindings}};
P.indexedTargets({},links([]),links([]));
P.indexedTargets(inputs,links(['roof','door']),links(['window','door']));
const calls=[];
const rename=(id,table,key)=>{calls.push([id,table,key]);return [id,key==='roof'?'window':key]};
assert.deepEqual(P.indexedTargets(inputs,links(['roof','door']),links(['window','door']),rename),[]);
assert.deepEqual(calls,[...Array(2)].flatMap(()=>[['house','motion','swing'],['house','solids','roof'],['house','solids','door']]));
P.indexedTargets(inputs,links(['roof']),links(['window']),()=>{throw new Error('edit cancelled')});
const definition=(revision,solids)=>({revision,generation:{version:1,model:'town',sections:{solids}},
  solids:Object.fromEntries(Object.keys(solids).map(key=>[key,{}]))});
const previous={cabin:definition(1,{roof:null,door:null})},next={cabin:definition(2,{left:'roof',right:'roof',door:null})};
const model={instances:{house:{prefab:'cabin',overrides:[{path:'/solids/roof'},{path:['solids','door']},{path:'/solids/floor'}]},
  west:{mirror:{source:'house',plane}}}};
assert.equal(P.review(model,previous,next)[0].overrides[0].status,'split');
P.review(model,next,next);
P.review({},previous,next);
assert.equal(covered.size,15);
report();
