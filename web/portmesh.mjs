import {remeshAPI} from './portmesh-remesh.mjs';
import {attachments} from './portmesh-attachments.mjs';
import {facets} from './portmesh-facets.mjs';
import {shapes as mutableShapes,pieces} from './portmesh-solids.mjs';
import {modelAPI} from './portmesh-model.mjs';
import {turntable} from './portmesh-turntable.mjs';
import {componentEdits} from './portmesh-transform.mjs';
import {pivotAPI} from './portmesh-pivot.mjs';
import {repairAPI} from './portmesh-repair.mjs';
import {bevelAPI} from './portmesh-bevel.mjs';
import {booleanAPI} from './portmesh-boolean.mjs';
import {retopology} from './portmesh-retopology.mjs';
import {importedRepair} from './portmesh-import.mjs';
import {healthAPI,overlapAPI} from './portmesh-health.mjs';
import {shapeKeys} from './portmesh-shapes.mjs';
import {documents} from './portmesh-documents.mjs';
import {edits} from './portmesh-edits.mjs';
import {modifiers,facingChanges} from './portmesh-modifiers.mjs';
import {selection} from './portmesh-selection.mjs';
import {skinWeights} from './portmesh-skin.mjs';
import {surface} from './portmesh-surface.mjs';
import {scene} from './portmesh-scene.mjs';
import {topology} from './portmesh-topology.mjs';

export function install({ink,provide,original,load=original}){
  let fields,solids,faceted;
  for(const key of ['fromMesh','fromSdf','appearance','toMesh','draw'])provide('KIT.facets.'+key,(...args)=>{
    faceted??=facets(ink('portmesh_solids'),load);
    return faceted[key](...args);
  },{partial:!['fromMesh','appearance'].includes(key)});
  for(const key of ['all','sphere','box','capsule','plane','cone'])provide('KIT.shape.'+key,(...args)=>{
    fields??=mutableShapes(ink('portmesh_solids'));
    return fields[key](...args);
  });
  for(const key of ['box','convex','beam','uprightSpan','tube','union'])provide('KIT.procedural.pieces.'+key,(...args)=>{
    solids??=pieces(ink('portmesh_solids'),load,original('KIT.procedural.pieces.boxFaces'));
    return solids[key](...args);
  },{partial:true});
  let volume;
  for(const key of ['fromSdf','camera','perspectiveCamera','observe','silhouette','fit','proxy']){
    provide('KIT.turntableShape.'+key,(...args)=>{
      volume??=turntable(ink('portmesh_voxels'),load);
      return volume[key](...args);
    },{partial:key==='proxy'});
  }
  const I=ink('portmesh_core'),uv=surface(I);
  for(const [key,fn] of Object.entries(uv))provide('MeshUV.'+key,fn);
  provide('KIT.procedural.geometry.inspectUV',uv.inspect);
  // Resolve at call time so peer installers can supply the Ink mipmap kernels.
  const mipmaps=Object.fromEntries(['texture','settings','build'].map(key=>[key,(...args)=>load('SemanticTextureMipmaps.'+key)(...args)]));
  const meshes=scene(I,uv,original('SpriteSurface'),mipmaps,original('SimulationMaterialLayers'));
  for(const [key,fn] of Object.entries(meshes)){
    const partial=!['channelUV','clipUV','inspectUV','list','proxyPlan','objectTexelFrame',
      'revision','valid','layer','geometry','bounds','sourceTriangle','bindTileWraps','trianglePigment','scanFrame','scanMaterial'].includes(key);
    for(const prefix of ['KIT.sceneMeshes','SceneMeshes'])provide(prefix+'.'+key,fn,{partial});
  }
  const retained={...original('KIT.meshTopology')};
  const docs=documents(I,retained.create);
  retained.create=docs.create;
  const skin=skinWeights(I,retained,meshes,original('KIT.procedural.spatial'),docs.read);
  for(const [key,fn] of Object.entries(skin))provide('KIT.meshTopology.skin.'+key,fn,{partial:!['normalizer','inspect'].includes(key)});
  const T=topology(I,retained,original('KIT.procedural.data.freeze'),uv,docs,meshes);
  Object.assign(T,selection(I,retained,docs.read),edits(I,retained,original('KIT.procedural.data'),docs));
  let mounts;
  for(const key of ['create','bind'])provide('KIT.meshTopology.attachments.'+key,(...args)=>{
    mounts??=attachments(ink('portmesh_patch'),docs,retained,meshes,load);
    return mounts[key](...args);
  },{partial:true});
  let models;
  for(const key of ['fromMesh','fromTopology','fromSdf','fromSculpt','fromPuppet','fromCreature','sampleClips','cageSource','mapModelMeshes']){
    provide('KIT.model.'+key,(...args)=>{
      models??=modelAPI(ink('portmesh_model'),load,{create:docs.read,triangulate:T.triangulate,inspect:T.inspect},original('PAL_HEX'));
      return models[key](...args);
    },{partial:!['fromMesh','sampleClips'].includes(key)});
  }
  Object.assign(retained,{inspect:T.inspect,select:T.select,edit:T.edit,revision:T.revision});
  const spatial=Object.fromEntries(['pointIndex','expand','boxOf','overlap'].map(key=>[key,(...args)=>load('KIT.procedural.spatial.'+key)(...args)]));
  retained.reviewOverlaps=T.reviewOverlaps=overlapAPI(docs,retained,()=>ink('portmesh_audit'));
  retained.health=T.health=healthAPI(I,docs,retained,()=>ink('portmesh_audit'));
  const imported=importedRepair(I,retained,original('KIT.procedural.data.freeze'));
  retained.repairImported=T.repairImported=imported.clean;
  let component;
  T.planTransform=(...args)=>{
    component??=componentEdits(ink('portmesh_patch'),I,retained,docs,load,original('KIT.procedural.data.freeze'),
      facingChanges(I),retained.planTransform);
    return component(...args);
  };
  let pivot;
  T.planPivot=(...args)=>{
    pivot??=pivotAPI(ink('portmesh_patch'),retained,docs);
    return pivot(...args);
  };
  let bevel;
  retained.planBevel=T.planBevel=(...args)=>{
    bevel??=bevelAPI(ink('portmesh_patch'),I,retained,docs,meshes,original('KIT'));
    return bevel(...args);
  };
  let boolean;
  T.planBoolean=(...args)=>{
    boolean??=booleanAPI(ink('portmesh_patch'),I,retained,docs,spatial,original('KIT.procedural.data.freeze'),load);
    return boolean(...args);
  };
  let patch;
  T.planRetopology=(...args)=>{
    patch??=retopology(ink('portmesh_patch'),ink('portmesh_project'),retained,docs,spatial,original('KIT.procedural.data.freeze'),
      volume=>load('KIT.procedural.sculptMasks.field')(volume));
    return patch(...args);
  };
  retained.skin=skin;
  const shapes=shapeKeys(I,retained,meshes,docs.read,original('KIT.procedural.data'),
    (...args)=>load('KIT.procedural.motion.geometryMorph')(...args));
  for(const [key,fn] of Object.entries(shapes))provide('KIT.meshTopology.shapeKeys.'+key,fn,{partial:key!=='status'});
  const repairs=repairAPI(I,retained,docs,original('KIT.procedural.data'),
    ()=>ink('portmesh_patch'),facingChanges(I),()=>ink('portmesh_audit'));
  T.planRepair=repairs.planRepair;
  let remesh;
  T.remeshImported=(...args)=>{
    remesh??=remeshAPI(ink('portmesh_solids'),retained,imported,repairs,spatial);
    return remesh(...args);
  };
  Object.assign(T,modifiers(I,retained,meshes,original('KIT'),docs.read));
  for(const [key,fn] of Object.entries(T))provide('KIT.meshTopology.'+key,fn,{partial:!['planPivot','reviewOverlaps','health','uv.inspect','select','inspect','revision','tintRemapSettings'].includes(key)});
}
