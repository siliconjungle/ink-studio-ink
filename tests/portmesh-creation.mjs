import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmesh/core.mjs';
import {install} from '../web/portmesh.mjs';

const {near,report}=suite('Mesh construction and atlas');
const lookup=path=>path.split('.').reduce((v,k)=>v[k],original);
const entries=new Map();
install({ink:key=>{assert.equal(key,'portmesh_core');return I;},original:lookup,provide:(path,fn)=>entries.set(path,fn)});
const positions=[1,0,0,0,1,0,0,0,0,1,1,0],indices=[0,1,2,1,0,3],uvs=[1,0,0,1,0,0,1,1];
const base={id:'page',positions,indices,uvs,materials:[{id:'red',color:0xaa3311}]};
const pixels=Uint8Array.from([255,30,44,255,33,44,55,0,100,110,120,128,22,33,44,255]);
const texture={width:2,height:2,pixels};
const bake={width:2,height:2,cells:[1,2,3,4],points:positions,uvs,triangles:indices,rgba:pixels,
  normal:pixels,roughness:.7,emission:new Uint8Array(12)};
const state=Symbol.for('ink-studio.sceneMesh');
for(const prefix of ['SceneMeshes','KIT.sceneMeshes']){
  const ref=lookup(prefix);
  const fn=name=>entries.get(prefix+'.'+name);
  function fails(name,...args){
    assert.throws(()=>ref[name](...args),error=>{
      assert.throws(()=>fn(name)(...args),{name:error.name,message:error.message});
      return true;
    });
  }
  function build(name,...args){
    const expected=ref[name](...args),mesh=fn(name)(...args);
    assert(Object.isFrozen(mesh)&&Object.isFrozen(mesh.materials)&&ref.valid(mesh));
    near(expected,mesh);
    const a=expected[state],b=mesh[state];
    for(const key of ['positions','indices','regions','bounds','drawIndices','drawTriangles','bindings','sourceToDraw','authoredNormals','cornerTints'])near(a[key],b[key],key);
    assert.deepEqual(b.layouts,a.layouts);
    for(const key of ['vertices','width','height','pixels','normalPixels','cornerNormals','cornerTints','semanticMipmaps','surfaceCharts','tilesetMaterials'])
      near(a.layer[key],b.layer[key],key);
    for(let i=0;i<mesh.triangles;i++)near(ref.trianglePigment(expected,i),ref.trianglePigment(mesh,i));
    return mesh;
  }
  const mesh=build('create',base);
  build('create',{...base,uvSets:{2:uvs.toReversed()},uvBindings:{pigment:2},normals:[1,1,1,0,0,0,0,1,1,2,0,1],
    materials:[{id:'r',texture,color:0xfa7744},{id:'b',texture:{width:1,height:2,pixels:pixels.slice(0,8)}},{id:'unused'}],faceMaterials:[1,0],
    cornerTints:Float32Array.from({length:24},(_,i)=>i/24),tintBlend:'replace'});
  build('create',{...base,materials:[{id:'mip',texture,mipmaps:true,color:0x73563a}]});
  build('create',{...base,materials:[{id:'tile',texture,tilesetMaterial:{alphaMode:'blend'}}]});
  for(const patch of [{id:''},{positions:[]},{uvs:[]},{indices:[1,4,2]},{materials:[]},{uvBindings:{pigment:2}},{normals:[1,2,3]},{materials:[{id:'x',texture:{width:0,height:1,pixels}}]}])
    fails('create',{...base,...patch});
  fails('create');
  const proxy=build('depthProxy',{id:'proxy',positions,indices});
  fails('depthProxy',{positions:[]});
  const scene={meshes:[mesh]};
  assert.equal(fn('list')(scene),scene.meshes);
  for(const args of [[scene,false],[scene,true,[proxy]],[{}]])near(ref.list(...args),fn('list')(...args));
  fails('list',scene,true,[mesh]);
  fails('list',{meshes:[null]});
  fails('list',{meshes:Array(33).fill(mesh)});
  for(const args of [[{}],[{splatDepthProxies:scene}],[{},true,.2,[mesh,proxy,mesh]],[{brickSnapshot:{assets:{depthProxies:[proxy]}}}],[scene,false]]){
    const expected=ref.proxyPlan(...args),actual=fn('proxyPlan')(...args);
    assert.equal(actual?.tolerance,expected?.tolerance);
    assert.equal(actual?.meshes.length,expected?.meshes.length);
    if(expected)expected.meshes.forEach((row,i)=>assert.equal(actual.meshes[i],row));
    else assert.equal(actual,null);
  }
  fails('proxyPlan',{splatDepthProxies:scene},true,-1);
  fails('proxyPlan',{splatDepthProxies:true});
  for(const args of [[],[false,.7],[true,1]])near(ref.scanFrame(...args),fn('scanFrame')(...args));
  fails('scanFrame',false,-1);
  fails('scanFrame',1);
  const scanInput={...base,materials:[{id:'scan',texture,color:0xbf99d2,scan:{pixels,sourceView:[0,0,1,0]}}]};
  const painted=build('create',scanInput);
  const info=fn('scanMaterial')(painted,'scan');
  assert(Object.isFrozen(info));
  assert.equal(info,fn('scanMaterial')(painted,'scan'));
  near(ref.scanMaterial(ref.create(scanInput),'scan'),info);
  fails('scanMaterial',painted,'unknown');
  const edit={mesh:painted.id,material:'scan',registration:info.registration,
    texels:[{at:[0,0],pigment:0x458fa3,roughness:.6,normal:[1,-1,.5]},{at:[1,1],pigment:0x2e52f0}]};
  const asset={format:'ink-studio/scan-paint',version:1,edits:[edit]};
  const meshes=[painted,proxy];
  assert.equal(fn('paintMeshes')(meshes,false),meshes);
  fails('paintMeshes',meshes,{});
  fails('paintMeshes',meshes,{...asset,edits:[{...edit,registration:'changed'}]});
  fails('paintMeshes',meshes,{...asset,edits:[{...edit,texels:[edit.texels[0],edit.texels[0]]}]});
  let previous;
  for(let i=0;i<2;i++){
    if(i)ref.pose(painted,positions.map(v=>v+.5));
    const expected=ref.paintMeshes(meshes,asset),actual=fn('paintMeshes')(meshes,asset);
    assert.equal(actual[1],proxy);
    assert.notEqual(actual[0],previous);
    assert.equal(fn('paintMeshes')(meshes,asset)[0],actual[0]);
    previous=actual[0];
    const world={meshes,look:{scanPaint:asset}};
    const layers=fn('layers')(world);
    assert.equal(layers[0],ref.layer(actual[0]));
    assert.equal(layers[1],ref.layer(proxy));
    assert.deepEqual(fn('layers')(world,false),[]);
    for(const key of ['vertices','pixels','normalPixels','semanticMipmaps'])
      near(ref.layer(expected[0])[key],layers[0][key],key);
  }
  fails('layers',{meshes:[]},true,[],{});
  for(const u of ['repeat','mirror','clamp']){
    const a=ref.create(scanInput),b=fn('create')(scanInput);
    ref.layer(a).featureFaces=ref.layer(b).featureFaces=['front','front'];
    const rule=original.SpriteSurface.tileWrap({u,v:'mirror',repeats:[2,3],offset:[-.5,1.25]});
    const mapping=new Map([['front',{rect:{x:0,y:0,width:2,height:2},rule}]]);
    ref.bindTileWraps(a,mapping);
    fn('bindTileWraps')(b,mapping);
    assert(ref.layer(b).tileWraps?.length);
    near(ref.layer(a).tileWraps,ref.layer(b).tileWraps);
    for(const t of [0,1])near(ref.trianglePigment(a,t),fn('trianglePigment')(b,t));
  }
  fails('bindTileWraps',null,new Map());
  fails('fromObjectTexels',{});
  fails('objectTexelFrame',mesh,{});
  for(const triangleCells of [undefined,[0,3]]){
    const source={...bake,triangleCells};
    const bound=build('fromObjectTexels',source,{id:'baked'});
    const frame={w:5,h:1,passes:{sourceSurface:[0,1,0,0,0],sourceTriangle:[0,0,1,-1,4],
      surfaceSources:[{kind:'mesh',asset:'baked',object:'baked',primitive:0}]}};
    near(ref.objectTexelFrame(bound,frame,source),fn('objectTexelFrame')(bound,frame,source));
    fails('objectTexelFrame',bound,frame,{});
    fails('objectTexelFrame',bound,{});
  }
}
assert.equal(I.atlasWidth([{x:900,y:1800},{x:900,y:600}]),1800);
report();
