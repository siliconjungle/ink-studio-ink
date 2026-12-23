import {functions as blocksInk} from '../build/portscene/blocks.mjs';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/core.mjs';
import {install} from '../web/portscene.mjs';
import {pathFields} from '../web/bridge.mjs';
import {testedFields} from './portscene-sdf.mjs';

const {near,report,vec}=suite('scene graph');
const lookup=path=>pathFields(path).reduce((a,k)=>a[k],original);
const prefix='KIT.procedural.sceneGraph.';
const entries=new Map(),tested=new Set(testedFields),standalone=new Set();
const full=new Set(['scrambleIndices','operations.geo%2EscrambleIndices.run','triangulate','operations.geo%2Etriangulate.run','extrudeImage','sliceStack','operations.geo%2EextrudeImage.run','operations.geo%2EsliceStack.run',
  'clip','operations.geo%2Eclip.run','light','lightOptions','operations.scene%2Elight.run','skinSprite','compileSpritePose',
  'spritePose','operations.rig%2Epose.run','operations.rig%2EskinSprite.run','transform','camera','bindSprite','operations.geo%2Etransform.run',
  'operations.geo%2Etransform.specialize','operations.rig%2EbindSprite.run','operations.scene%2Ecamera.run','mesh','box','tube','measure','merge','object','sdfExtent','rasterFrame',
  ...['mesh','box','tube','measure','merge'].map(n=>'operations.geo%2E'+n+'.run'),
  'operations.geo%2Ebox.specialize','operations.geo%2Etube.specialize','operations.scene%2Eobject.run',
  'operations.sdf%2Ebounds.run','sdfOperations.sdf%2Ebounds.run']);
// Supply the linked triangulation, lighting, raster and landmark contracts in this single-module test.
const linked=new Set(['geometry.implicitSurface','geometry.toKitMesh','geometry.triangulatePolygon','AreaLights.prepare','raster.rgba','raster.channel','rasterWarp.mesh','motionDeformation.map2D','motionDeformation.visitBudget']);
function load(path){
  if(['makeBuilder','makeSculpt','KIT.mesh.box','KIT.mesh.look','KIT.mesh.field','KIT.mesh.solid',
      'TargetSelectors.prepare','KIT.procedural.geometry.dualContour','KIT.procedural.geometry.surfaceNets',
      'KIT.surfacePatches.triangle','KIT.voxelSurface.fromMask','KIT.voxelSurface.draw','KIT.voxelSurface.toMesh',
      'KIT.paper.draw','KIT.paper.cut','KIT.textile.draw','KIT.procedural.interlace.weave',
      'KIT.curve.spline','KIT.diorama.build'].includes(path))return lookup(path);
  assert.ok(linked.has(path.replace(/^KIT\.procedural\./,'')),path);
  return lookup(path);
}
install({original:lookup,load,ink(name){if(name==='portscene_blocks')return blocksInk;assert.equal(name,'portscene_core');return I;},
  provide(path,fn,opts){
    if(!path.startsWith(prefix))return; // Covered by portscene-services.
    const name=path.slice(prefix.length);
    assert.ok(!entries.has(name));
    assert.equal(typeof lookup(path),'function');
    const independent=name.startsWith('operations.geo%2E')||name.endsWith('sdf%2Ebounds.run')||
      ['light','lightOptions','operations.scene%2Elight.run','mesh','box','tube','triangulate','measure','transform','merge','clip','scrambleIndices','object',
        'extrudeImage','sliceStack','bindSprite','compileSpritePose','spritePose','camera','sdfExtent','rasterFrame',
        'operations.scene%2Ecamera.run','operations.scene%2Eobject.run','operations.rig%2EbindSprite.run',
        'operations.rig%2Epose.run','skinSprite','operations.rig%2EskinSprite.run'].includes(name);
    assert.equal(!!opts?.partial,!full.has(name),name);
    if(independent)standalone.add(name);
    entries.set(name,fn);
  }});
// Exercise independent implementations with no Studio functions in original().
const descriptors=Object.fromEntries(['geo.box','geo.tube','geo.transform'].map(key=>
  [key,{inputs:original.KIT.procedural.sceneGraph.operations[key].inputs}]));
install({ink:()=>I,load:path=>{
    assert.ok(linked.has(path.replace(/^KIT\.procedural\./,'')),path);
    return load(path);
  },original:path=>path==='KIT'?{procedural:{sceneGraph:{operations:descriptors}}}:{},
  provide(path,fn){
    if(!path.startsWith(prefix))return;
    const name=path.slice(prefix.length);
    if(standalone.has(name))entries.set(name,fn);
  }});
const op=(key,method='run')=>'operations.'+key.replace('.','%2E')+'.'+method;
function pair(name){
  assert.ok(entries.has(name),name);
  return [lookup(prefix+name),entries.get(name)];
}
function check(name,...args){
  const [ref,fn]=pair(name);
  const expected=ref(...args),actual=fn(...args);
  assert.deepStrictEqual(actual,expected,name);
  near(expected,actual,name,0);
  tested.add(name);
  return actual;
}
function invalid(name,...args){
  const [ref,fn]=pair(name);
  let error;
  try {ref(...args);} catch(e){error=e;}
  assert.ok(error,'expected rejection '+name);
  assert.throws(()=>fn(...args),{name:error.name,message:error.message},name);
}
function both(name,args,input,ctx,group='geo'){
  const result=check(name,...args);
  check(op(group+'.'+name),input,ctx);
  return result;
}
const box=both('box',[],{options:{}});
const tube=both('tube',[[1,0,0],[0,2,3],{radius:.1,sides:7}],{start:[1,0,0],end:[0,2,3],options:{radius:1},radius:.1,sides:7});
const rings=[[[0,0],[1,0],[1,1],[0,1]]];
const flat=both('triangulate',[rings,{z:-2}],{rings,options:{color:[.1,.2,.7]}});
for(const boundary of [
  [[[0,0],[4,0],[4,4],[0,4],[0,0]],[[1,1],[1,3],[3,3],[3,1]]],
  [[[0,0],[2,0],[2,2],[1,.2],[0,2]]],
  [[[0,0],[1,1e-14],[2,0],[2,1],[0,1]]]
])check('triangulate',boundary);
invalid('triangulate',[[[0,0],[1,1],[1,0],[0,1]]]);
invalid('triangulate',[[[0,0],[1,0],[2,0]]]);
const source={...flat,uvs:new Float32Array(8),normals:Float32Array.from([0,1,0,1,0,0,0,0,0,1,-1,.2])};
both('mesh',[source],{source});
both('measure',[source],{source});
both('merge',[[box,flat,source]],{sources:[tube,box]});
const options={position:[2,3,4],rotation:[.2,.7,-.1],scale:[-2,.3,1]};
both('transform',[source,options],{source,options,rotation:.2});
check('transform',source,{rotation:[1e15,-3e10,1e30],scale:[-.1,-1,.2]});
const packedMesh=entries.get('merge')(Array(16).fill(entries.get('tube')([0,0,0],[1,2,3],{sides:32})));
check('transform',packedMesh,options);
invalid('transform',source,{position:[1e7,0,0]});
for(let i=0;i<12;i++){
  const rotation=vec(3,Math.PI),scale=vec(3,2);
  check('transform',source,{position:vec(3,10),rotation,scale});
  check('tube',vec(),vec(),{radius:.1,sides:3+i});
}
check('measure',{points:[[-0,-2,3],[0,0,1],[0,1,2]],faces:[[0,1,2]],materials:['a',{id:'b'}]});
check('mesh',{...source,vcol:new Float32Array(12)});
invalid('merge',[source,{...source,vcol:new Float32Array(12)}]);
const planes=[{normal:[1,0,0],offset:0}];
both('clip',[box,planes],{source:box,planes,options:{cap:true}});
check('clip',tube,[{normal:[.3,1,.5],offset:2.1},{normal:[1,0,0],offset:.83}],{cap:true});
check('clip',source,[{normal:[1,.2,.1],offset:.3}]);
invalid('clip',box,[{normal:[1,0,0],offset:-3}]);
check('clip',source,[...planes,...planes].map(p=>({...p,offset:.5})),{cap:true});
check('clip',packedMesh,[{normal:[1,-.3,.4],offset:.8}],{cap:true});
invalid('clip',{points:[[0,0,0],[1,0,0],[2,0,0]],faces:[[0,1,2]]},planes);
for(let i=0;i<10;i++){
  const cut=[{normal:[.12+i*.15,.65,-.14],offset:.02},{normal:[.26,-.53,.71],offset:.2}];
  check('clip',box,cut,{cap:i%2===0});
}
invalid('box',{half:[1e-10,1e-10,1e-10]});
invalid('tube',[0,0,0],[0,1e-6,0],{radius:1e-6});
check('measure',{positions:new Float32Array([1,2,3,4,5,6,7,8,9]),indices:[0,1,2]});
invalid('measure',{points:[[0,0,0]],faces:[[0,0,0]]});
for(const [name,input] of [
  ['box',{options:{half:[1,2,3]},half:[3,4,5],center:[1,0,2]}],
  ['tube',{start:[0,0,0],end:[1,0,0],options:{radius:.4},radius:.12,sides:5}],
  ['transform',{source,options,position:[1,0,0],scale:2}]
]){
  const key=op('geo.'+name,'specialize');
  for(const spec of [undefined,{}, {inputs:{half:0,radius:0,position:0},params:{scale:null,sides:null}}]){
    const [a,b]=pair(key).map(fn=>fn(spec));
    const {run,...meta}=a,{run:other,...actual}=b;
    assert.deepStrictEqual(actual,meta);
    assert.deepStrictEqual(other(input,{}),run(input,{}));
    const malformed={...input,options:{half:[-1,0,0],radius:0,scale:0}};
    if(spec && !spec.inputs){
      assert.throws(()=>run(malformed,{}));
      assert.throws(()=>other(malformed,{}));
    }
    tested.add(key);
  }
}
for(const seed of [0,1,85,-7]){
  const opts={seed,amount:.65,maxDisplacement:2};
  const {changes}=both('scrambleIndices',[box,opts],{source:box,options:{...opts,seed:9}},{seed});
  assert.ok(changes.length);
  check('scrambleIndices',box,{...opts,edits:changes.map(({face,corner,to})=>({face,corner,vertex:to}))});
}
check('scrambleIndices',box,{maxDisplacement:.1,faces:new Uint32Array([1,0]),donors:[1],bounds:{min:[0,0,0],max:[2,2,2]}});
invalid('scrambleIndices',box,{maxDisplacement:1,faces:[0,0]});
const denseTube=entries.get('tube')([0,0,0],[0,2,0],{radius:.52,sides:32});
for(const maxDisplacement of [.058,.22,1.01,4]){
  const generated=check('scrambleIndices',denseTube,{amount:1,maxFaces:130,maxDisplacement,seed:-4294967339});
  const edits=generated.changes.map(({face,corner,to})=>({face,corner,vertex:to})).reverse();
  check('scrambleIndices',denseTube,{maxDisplacement,edits,maxFaces:130});
}
check('scrambleIndices',denseTube,{maxDisplacement:1,faces:[3,1,2,8,5],donors:[7,1,6,20,2,3,5],
  seed:Number.MAX_SAFE_INTEGER,amount:1,minDisplacement:.05});
check('scrambleIndices',box,{maxDisplacement:3,amount:-0});
check('scrambleIndices',box,{maxDisplacement:3,donors:[]});
const replayMesh={points:[[0,0,0],[1,0,0],[0,1,0],[0,0,1]],faces:[[0,1,2],[1,2,3]]};
const firstEdit={face:-0,corner:-0,vertex:3};
check('scrambleIndices',replayMesh,{maxDisplacement:2,edits:[firstEdit]});
for(const edits of [[firstEdit,firstEdit],[{...firstEdit,vertex:2}],[undefined],[{...firstEdit,corner:3}]])
  invalid('scrambleIndices',replayMesh,{maxDisplacement:2,edits});
invalid('box',{half:[1,0,1]});
invalid('tube',[0,0,0],[0,0,0]);
invalid('triangulate',rings,{z:Infinity});
invalid('mesh',{...source,uvs:[0]});
invalid('measure',null);
invalid('transform',box,{scale:0});
invalid('merge',[]);
invalid('clip',box,[]);
for(const [name,input] of Object.entries({box:{half:[1,-1,1]},tube:{},triangulate:{rings,options:{z:NaN}},
  mesh:{},measure:{},transform:{source,options:{scale:0}},merge:{sources:[]},clip:{source,planes:[]},scrambleIndices:{source,options:{}}}))
  invalid(op('geo.'+name),input,{seed:2});

const sun=both('light',['sun'],{kind:'sun',options:{direction:[1,2,3]}},{node:'key'},'scene');
const point=check('light','point',{id:'fill'});
const disk=check('light','disk',{id:'soft',twoSided:true});
const rect=check('light','rectangle',{id:'rect',at:[1,2,3],size:[2,1]});
const line=check('light','line',{id:'line',shape:'point'});
check('lightOptions',[point,sun,disk,rect,line]);
invalid('lightOptions',[sun,{...sun,id:'other'}]);
invalid('light','point',{size:[-1,0]});
check('lightOptions',[sun,point]);
check('lightOptions',[]);
invalid('lightOptions',[sun,sun]);
invalid('light','sun',{direction:[0,0,0]});
invalid(op('scene.light'),{kind:'bad'},{node:'x'});
both('object',[box,{facets:true,color:'#9988aa'}],{source:box,options:{thickness:0,id:'override'}},{node:'cube'},'scene');
invalid('object',box,{cells:7});
invalid(op('scene.object'),{source,options:{facets:1}},{node:'x'});
const objects=[{mesh:box,facets:true,id:'block'}];
const worldOptions={seed:78,lights:[sun],background:'#112233',palette:['#ffeedd','#010203']};
check('world',objects,worldOptions);
check('world',[{mesh:box,resolution:.4,cells:8}],{seed:13});
check('world',[{mesh:{...source,vcol:new Float32Array(12).fill(.3)},facets:true}],{seed:9});
check(op('scene.world'),{objects,meshes:[],options:worldOptions},{seed:3});
invalid('world',objects,{look:{sdfAssist:{steps:1}}});
invalid('world',[{mesh:box,resolution:.0001}]);
invalid('world',objects,{palette:['bad']});
invalid(op('scene.world'),{objects:[]},{seed:7});
const bounds={min:[-1,-2,3],max:[1,5,6]};
for(const field of [{bounds},{lo:bounds.min,hi:bounds.max}]){
  const copy=check('sdfExtent',field);
  assert.notEqual(copy.min,bounds.min);
  for(const group of ['operations','sdfOperations']){
    const key=group+'.sdf%2Ebounds.run';
    check(key,{source:field});
    invalid(key,{source:{}});
  }
}
check('sdfExtent',null,bounds);
invalid('sdfExtent',{bounds:{min:[0,0,0],max:[1,1,0]}});

const image={width:2,height:2,channels:4,data:new Uint8ClampedArray([255,0,0,255,0,255,0,0,0,0,255,12,0,0,0,128])};
both('extrudeImage',[image,{depth:.4,edgeColor:'#123456'}],{source:image,options:{}});
for(const axis of ['x','y','z']){
  const slices=[image,image],settings={axis,pixelSize:[.2,.3],center:[2,1,-3]};
  both('sliceStack',[slices,settings],{slices,options:settings});
}
invalid('sliceStack',[]);
// Exhaust every incident-cell mask. Cells touching along an edge or a
// single corner need distinct vertices even at the same world position.
function layer(mask,z){
  const data=new Uint8Array(16);
  for(let i=0;i<4;i++)data.set([i*60,120,z*255,(mask&(1<<(z*4+i)))?255:0],i*4);
  return {width:2,height:2,channels:4,data};
}
const [referenceVolume,inkVolume]=pair('sliceStack');
for(let mask=1;mask<256;mask++){
  const slices=[layer(mask,0),layer(mask,1)];
  const settings={axis:['x','y','z'][mask%3],extrude:true,edgeColor:[.1,.3,.5]};
  assert.deepStrictEqual(inkVolume(slices,settings),referenceVolume(slices,settings),'cell mask '+mask);
}
invalid('sliceStack',[layer(0,0)]);
invalid('sliceStack',[layer(255,0)],{center:[1e6,0,0]});
for(const channel of ['r','alpha','luma',1]){
  check('extrudeImage',{width:2,height:1,data:[255,200,0,50]},{channel,alphaThreshold:110});
}
invalid('extrudeImage',{...image,data:[NaN]});
invalid('extrudeImage',image,{depth:0});
invalid(op('geo.sliceStack'),{slices:[]});
invalid(op('geo.extrudeImage'),{source:image,options:{alphaThreshold:256}});
const bones=[{id:'child',parent:'root',pivot:[1,1]},{id:'root',pivot:[0,0],tip:[1,1]}];
const settings={segments:[2,2],smoothness:.7};
const bind=both('bindSprite',[image,bones,settings],{source:image,bones,options:settings},{},'rig');
const chain=Array.from({length:8},(_,i)=>({id:'b'+i,pivot:[i%3,1],...(i?{parent:'b'+(i-1)}:{})})).reverse();
for(const influences of [1,2,3,4])check('bindSprite',image,chain,{segments:[4,3],influences});
check('bindSprite',image,bones,{segments:[24,24],influences:4});
const weights=Array.from(bind.points,()=>({root:0,child:2}));
check('bindSprite',image,bones,{...settings,weights});
invalid('bindSprite',image,bones,{...settings,weights:[{root:0},...weights.slice(1)]});
invalid('bindSprite',image,[bones[0]]);
invalid('bindSprite',image,[bones[0],{...bones[1],parent:'child'}]);
check('bindSprite',image,bones,{mesh:{points:bind.points,triangles:bind.triangles},weights:bind.weights});
const tracks={root:[{time:0},{time:1,translate:[.1,.2],angle:.2,scale:1.1}]};
const [before,after]=pair('compileSpritePose').map(fn=>fn(tracks));
for(const t of [undefined,-1,0,.4,1,2])assert.deepStrictEqual(after(t),before(t));
tested.add('compileSpritePose');
for(const ease of ['linear','smooth','step','step-start','in-sine','out-sine','in-out-sine',
  [.2,1,.65,.4],[0,0,0,1]]){
  const rows={root:[{time:3,angle:3.2,scale:.2,translate:[3,4]},{time:0,angle:3,scale:2,ease}]};
  const [left,right]=pair('compileSpritePose').map(fn=>fn(rows));
  for(const time of [0,.00001,.031,1.1,2.4,3])assert.deepEqual(right(time),left(time));
}
invalid('compileSpritePose',{root:[{time:1},{time:1}]});
invalid('compileSpritePose',{root:[{time:-0},{time:0}]});
const turns=Array.from({length:4096},(_,i)=>({time:i/8,angle:2.9*i,translate:[i,-i],
  scale:.01+(i%67)/3,ease:i%2?'out-sine':'smooth'})).reverse();
const [oldTurns,newTurns]=pair('compileSpritePose').map(fn=>fn({root:turns}));
for(const t of [0,.01,.125,4.27,11.6,49.43,62.8,301.7,505.3,511.875,1e9]){
  assert.deepStrictEqual(newTurns(t),oldTurns(t),'unwrapped turns at '+t);
}
for(let i=0;i<32;i++){
  const rows=[{time:0,angle:i*30189,scale:.002+i*.1,ease:[.25,1.3,.85,.8]},
    {time:2,angle:-i*19711,scale:99-i*.85}];
  check('spritePose',{arm:rows},i/16);
}
invalid('spritePose',{root:[{time:0,ease:'bad'}]});
const pose=check('spritePose',tracks,.3);
check(op('rig.pose'),{tracks,options:{time:0}},{time:.4});
both('skinSprite',[image,bind,pose],{source:image,bind,pose,motion:{},options:{}},{},'rig');
const motion={from:[[0,0],[2,2]],to:[[.2,.3],[1.5,1.7]]};
check(op('rig.skinSprite'),{source:image,bind,pose,motion,options:{filter:'linear'}});
check('skinSprite',image,bind,{child:{angle:-.7,scale:.9},root:{angle:.4,translate:[.1,-.2]}},{width:3,height:4});
invalid('bindSprite',image,[]);
invalid('skinSprite',image,bind,{unknown:{}});
invalid('compileSpritePose',{root:[{time:0,scale:0}]});
invalid('spritePose',tracks,Infinity);
invalid(op('rig.pose'),{tracks,options:{}},{time:NaN});
invalid(op('rig.bindSprite'),{source:image,bones:[]});
invalid(op('rig.skinSprite'),{source:image,bind,pose:{unknown:{}},motion:{}});
for(const options of [undefined,{projection:'orthographic',composition:[.2,.7],target:[3,1,4]},
  {fov:1.3,focusDistance:.5},{sensorHeight:36},{focalLength:35,sensorHeight:14},
  {fov:.0001},{fov:3.14},{focalLength:50,fov:2*Math.atan(12/50)}]){
  const actual=both('camera',[options],{options},{},'scene');
  assert.deepEqual(Object.keys(actual),Object.keys(lookup(prefix+'camera')(options)));
}
for(const options of [{projection:'bad'},{dist:0},{composition:[2,0]},{fov:4},{sensorHeight:0},{fov:1,focalLength:2},
  {focalLength:Number.MIN_VALUE},{sensorHeight:Number.MIN_VALUE},{fov:Number.MIN_VALUE}]){
  invalid('camera',options);
  invalid(op('scene.camera'),{options});
}
const definition={shots:{main:{dist:4,yaw:.8}}};
const cameraSettings={shot:'main',base:{focalLength:42},time:.3};
both('cameraTrack',[definition,cameraSettings],{definition,options:cameraSettings},{time:.5},'scene');
invalid('cameraTrack',{});
invalid(op('scene.cameraTrack'),{definition:{}},{time:1});
const graph=original.KIT.procedural.sceneGraph;
check('rasterFrame',{w:2,h:1,rgb:[-1.2,257,24,0,15,255],alpha:[0,null]});
check('rasterFrame',{w:2051,h:1,rgb:new Uint8Array(2051*3).fill(37)});
check('rasterFrame',{w:.5,h:1,rgb:[1,2,3]});
check('rasterFrame',{w:0,h:0});
invalid('rasterFrame',{w:1,h:1});
const field=graph.tagSDF(graph.shape('sphere',{center:[.2,0,-.1]}),{objectId:'orb',materialId:'red',color:'#ef4680'});
for(const kind of ['stitch','knit','weave']){
  const {value:source}=check(op('textile.pattern'),{kind,options:{rows:2,columns:2,samples:3}});
  if(kind==='stitch')check(op('textile.world'),{source,options:{appearance:{sides:4}}});
}
check(op('textile.pattern'),{kind:'stitch',options:{rows:2,columns:2,samples:5,
  mask:(x,y)=>x-.51,direction:(x,y)=>[x,y],chart:(u,v)=>[u,v,u*v]}});
invalid(op('textile.pattern'),{kind:'bad'});
invalid(op('textile.pattern'),{kind:'stitch',options:{direction:[0,0]}});
invalid(op('textile.world'),{options:{background:'bad'}});
invalid(op('scene.diorama'),{definition:{id:'invalid name'},parameters:{}},{time:1,seed:2});
{
  const key=op('scene.diorama'),ctx={time:1,seed:2};
  const input={definition:{id:'mini',seed:3,solids:[]},parameters:{time:9}};
  const [a,b]=pair(key).map(fn=>fn(input,ctx).value);
  assert.deepEqual(Object.keys(a),Object.keys(b));
  for(const k of ['data','count','cam','radius','pal','look'])assert.deepEqual(b[k],a[k],k);
  tested.add(key);
}
const sheet=[[0,0],[.15,0],[.15,.2],[0,.2],[0,0]];
const paper=check(op('paper.stack'),{layers:[{profile:sheet}]}).value;
check(op('paper.stack'),{layers:[{rings:[sheet,[[.02,.02],[.1,.02],[.1,.1],[.02,.1]]]},
  {profile:sheet,thickness:0,position:[1,2,3],rotation:[.1,.2,.3]}]});
check(op('paper.relief'),{source:field,options:{levels:[.2,.4],cell:.19}},{time:.2});
check(op('paper.world'),{source:paper,options:{background:'#234567'}});
invalid(op('paper.stack'),{layers:[{profile:[[1,1],[2,2],[3,3]]}]});
invalid(op('paper.relief'),{source:field,options:{slice:NaN}},{time:0});
invalid(op('paper.world'),{source:paper,options:{background:'bad'}});
for(const mode of ['columns','relief','slabs','cubes']){
  const options={size:[.6,.5,.4],mode,orientation:[.1,-.2,.35]};
  const {value:source}=check(op('sdf.voxels'),{source:field,options},{time:.5});
  check(op('voxels.mesh'),{source,options:{grouping:'normal',variation:.25}});
  if(mode==='cubes'){
    check(op('voxels.mesh'),{source,options:{color:(block,face)=>[42,face.block,123]}});
    check(op('voxels.world'),{source,options:{camera:{dist:4}}});
    invalid(op('voxels.mesh'),{source,options:{grouping:'bad'}});
  }
}
invalid(op('sdf.voxels'),{source:field,options:{maxCells:1}},{time:.5});
invalid(op('voxels.world'),{source:{},options:{background:'bad'}});
invalid(op('voxels.mesh'),{source:{}});
function compareField(name,options,operation=false){
  const [left,right]=pair(name).map(fn=>operation?fn({source:field,...options},{}).value:fn(field,options));
  assert.deepEqual(right.bounds,left.bounds);
  assert.deepEqual(graph.sdfTagCatalog([right]),graph.sdfTagCatalog([left]));
  const describe=f=>[graph.sdfSampler(f,.5),graph.sdfTags(f,.5)];
  const [a,b]=[left,right].map(describe);
  for(const p of [[0,0,0],[.25,-.5,1],[-1,1,0],[3,-2,-1]]){
    for(const i of [0,1])assert.deepStrictEqual(b[i](...p),a[i](...p));
  }
  tested.add(name);
}
for(const [direct,key,opts,bad] of [
  ['repeatSDF','repeat',{count:[2,2,2],idPrefix:'copy',spacing:[1,2,3]},{count:[0,1,1]}],
  ['symmetrySDF','symmetry',{axis:'z',plane:.75},{axis:'w'}]
]){
  compareField(direct,opts);
  compareField(direct,{});
  invalid(direct,field,bad);
  for(const group of ['operations','sdfOperations']){
    const path=group+'.sdf%2E'+key+'.run';
    compareField(path,opts,true);
    invalid(path,{source:field,...bad});
  }
}
compareField('repeatSDF',{count:[6,6,1],idPrefix:'wide'});
for(const axis of ['x','y','z']){
  const options={width:7,height:5,count:4,axis,level:.05};
  check('sdfSlices',field,options);
  check(op('sdf.slices'),{source:field,options},{time:.2});
}
const meshSettings={resolution:.35,color:'#456abc'};
// Exercise Ink field plans through downstream extraction and rendering APIs.
const planned=entries.get('transformSDF')(entries.get('tagSDF')(
  entries.get('shape')('box',{half:[.35,.52,.26]}),{materialId:'ink',color:'#ab3021'}),
  {position:[.12,.2,-.13],rotation:[.2,.5,-.15],scale:1.2});
check('sdfSlices',planned,{axis:'z',width:8,height:7,count:4,time:-.5});
const marked=entries.get('tagSDF')(entries.get('shape')('sphere',{radius:.44}),
  {objectId:'front',materialId:'red',color:'#fd1621'});
for(const operation of ['union','intersection','subtract']){
  const layer=entries.get('combineSDF')([planned,marked],{operation});
  for(const axis of ['x','y','z'])check('sdfSlices',layer,{axis,width:35,height:31,count:2,level:.02});
}
check('sdfSlices',entries.get('shape')('sphere'),{count:1,width:33,height:32});
check('sdfSlices',field,{axis:'x',count:2,width:33,height:32});
check('sdfMesh',planned,meshSettings);
const reports=[];
check('sdfMesh',planned,{resolution:null,maxCells:256,onModelingWork:r=>reports.push(r)});
assert.equal(reports.length,2);
assert.deepStrictEqual(reports[0],reports[1]);
check('renderSDF',planned,{width:9,height:8,shadows:false});
for(const method of ['surfaceNets','dualContour']){
  const options={method,size:[.35,.42,.4],orientation:[-.23,.15,.24]};
  check('facetedSDF',planned,options);
  check('facetedSDF',field,options);
  check(op('sdf.facets'),{source:field,options},{time:.2});
}
invalid('facetedSDF',field,{size:0});
invalid(op('sdf.facets'),{source:field,options:{method:'bad'}},{time:1});
check('sdfMesh',field,meshSettings);
const timed={bounds, sample(x,y,z,time){return x+y+z-time;}};
check('sdfSlices',timed,{count:2,width:3,height:2,time:5});
check(op('sdf.mesh'),{source:field,options:meshSettings},{time:.5});
for(const settings of [
  {transparent:true,shades:0},
  {shades:3,lights:[disk],shadows:true},
  {raySolver:'intervals',camera:{ortho:true},shades:2,lights:[point]},
  {shades:7,lights:[sun,point],shadows:false}
]){
  const options={width:12,height:10,...settings};
  const result=check('renderSDF',field,options);
  assert.ok(result.report.hits>0);
  check(op('sdf.render'),{source:field,camera:options.camera,lights:options.lights,options},{time:.1});
}
for(const [name,key,options] of [['sdfSlices','slices',{count:0}],['renderSDF','render',{steps:0}],['sdfMesh','mesh',{color:'bad'}]]){
  invalid(name,field,options);
  invalid(op('sdf.'+key),{source:field,options},{time:0});
}
assert.deepEqual([...entries.keys()].filter(k=>!tested.has(k)),[]);
near(entries.size,tested.size,'paths');
assert.equal(standalone.size,43);
for(const name of full)assert.ok(standalone.has(name),name);
console.log('Strict parity across',tested.size,'scene graph paths,',standalone.size,'independent,',full.size,'fully converted');
report();
