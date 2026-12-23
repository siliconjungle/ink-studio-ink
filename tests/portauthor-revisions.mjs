import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/revisions.mjs';
import {installRevisions} from '../web/portauthor-revisions.mjs';

const {near,report}=suite('authoring asset revisions and glTF locators');
const K=original.KIT,api={},covered=new Set();
installRevisions(I,K,(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.'),ref=K.authoring[domain][name];
  assert.equal(partial,name!=='manifest');
  assert.equal(fn.length,ref.length);
  api[name]=(...args)=>{
    let expected;
    const originalArgs=name==='install'?[{...args[0]},args[1]]:args;
    try{expected=ref(...originalArgs)}
    catch(e){
      assert.throws(()=>fn(...args),err=>{
        assert.equal(err.name,e.name);
        assert.equal(err.message,e.message);
        near(e.report,err.report,name,0);
        return true;
      });
      return;
    }
    const actual=fn(...args);
    if(name==='describe'&&expected){
      near(expected.manifest,actual.manifest,name,0);
      for(const id of ['lamp','missing'])near(expected.part(id),actual.part(id),id,0);
    }else near(expected,actual,name,0);
    covered.add(name);
    return actual;
  };
});
const spec={materials:['copper'],sockets:['top'],bones:['hinge']};
const raw={format:'ink-studio/asset-revision',version:1,asset:'market/lantern',revision:2,parts:{lamp:spec,base:{}}};
const manifest=api.manifest(raw);
assert.ok(Object.isFrozen(manifest.parts.lamp.sockets));
for(const change of [{revision:0},{revision:Infinity},{asset:'prototype'},{asset:'/bad'},{asset:'x'.repeat(129)},
  {asset:'mesh:light-1/cap.3'},{parts:{}},{parts:{lamp:{bones:['a','a']}}},{parts:{lamp:null}},{parts:{lamp:{materials:null}}}])
  api.manifest({...raw,...change});
const world=(x,y,z)=>[1,0,0,0,0,1,0,0,0,0,1,0,x,y,z,1];
const tag=inkStudio=>({extras:{inkStudio}});
const document={...tag({assetRevision:{...raw,parts:{lamp:spec}}}),
  nodes:[tag({partId:'lamp'}),tag({socketId:'top'}),tag({boneId:'hinge'})],
  skins:[{joints:[2]}],meshes:[{primitives:[{material:0},{},{material:0}]}],materials:[tag({materialId:'copper'})]};
const pose=[{id:0,mesh:0,skin:0,world:world(3,2,1)},{id:1,parent:0,world:world(3,5,1)},{id:2,parent:0,world:world(3,4,1)}];
let samples=0;
const current=api.describe(document,()=>{samples++;return pose});
assert.equal(samples,2);
assert.equal(current.part('lamp').frames.socket.top.position[1],3);
api.describe({},()=>{throw Error('no sampling')});
api.describe(document,()=>[...pose,pose[0]]);
api.describe(document,()=>[pose[1],pose[0],pose[2]]);
api.describe(document,()=>pose.map((node,i)=>i===2?{...node,parent:1}:node));
api.describe(document,()=>{throw Error('cancel sampling')});
for(const patch of [{skins:[{joints:[2,2]}]},{skins:[]},{materials:[tag({materialId:'brass'})]},
  {nodes:[...document.nodes.slice(0,2),tag({socketId:'top'})]},{nodes:[]},{meshes:[{primitives:[]}]}])
  api.describe({...document,...patch},()=>pose);
api.affineFrame(world(5,3,2));
api.affineFrame([0,0,0,1]);
api.affineFrame([0,1,0,0,-1,0,0,0,0,0,1,0,2,1,3,1]);
const row={file:'lantern.glb',asset:raw.asset,part:'lamp',revision:2,transform:{position:[1,3,0]},
  bindings:{light:{kind:'socket',target:'top'},paint:{kind:'material',target:'copper'},
    hinge:{kind:'bone',target:'hinge',required:false},extra:{kind:'material',target:'gold',required:false}}};
const scene={id:'square',assetParts:{lamp:row}};
api.placements();api.placements(scene);
api.placements({assetParts:Object.fromEntries(Array.from({length:33},(_,i)=>['lamp'+i,row]))});
for(const change of [{revision:0},{asset:'constructor'},{file:''},{bindings:{x:{kind:'bad'}}},{transform:{bad:1}}])
  api.placements({assetParts:{lamp:{...row,...change}}});
const part=api.resolve('lamp',row,current);
api.resolve('lamp',{...row,revision:7},current);
api.resolve('lamp',{...row,part:'empty'},current);
const next={manifest:{...manifest,revision:3},part:()=>({...current.part('lamp'),materials:['gold','copper'],bones:[],
  frames:{socket:{top:K.sceneGraph.transform({position:[0,3.25,0]})}}})};
const options={instance:'lamp',current,next,file:'lamp.glb',expect:2};
const changed=api.replace(scene,options);
assert.equal(changed.scene.assetParts.lamp.revision,3);
assert.equal(changed.report.bindings[0].frameChanged,true);
assert.equal(scene.assetParts.lamp.revision,2);
api.preview(scene,options);api.preview(scene);api.preview(scene,{...options,expect:1});
for(const target of [undefined,{...next.part(),sockets:[]}]){
  const blocked={...options,next:{...next,part:()=>target}};
  assert.equal(api.preview(scene,blocked).canReplace,false);
  api.replace(scene,blocked);
}
api.checkScene(scene);api.checkScene(scene,{lamp:{part}});
const broken={...part,bindings:{...part.bindings,light:{...part.bindings.light,status:'missing'}}};
api.checkScene(scene,{lamp:{part:broken}});
api.checkScene(scene,{lamp:{part:{...part,bindings:{}}}});
const mesh=K.sceneMeshes.create({id:'panel',objectId:'lamp',partId:'lamp',positions:[0,0,0,1,0,0,0,1,0],
  uvs:[0,0,1,0,0,1],indices:[0,1,2],materials:[{id:'copper'}],faceMaterials:[0]});
const imports={lamp:{part,meshes:[mesh]}},target={};
assert.equal(api.install(target,imports),target);
api.install({renderMetadata:{objects:['lamp']}},imports);
api.install({meshes:[mesh]},imports);
api.install({},{lamp:{part:broken,meshes:[mesh]}});
api.install({},{lamp:{part,meshes:[]}});
api.install({},{});
assert.equal(covered.size,9);
report();
