import {edits} from './portmesh-edits.mjs';
import {modifiers} from './portmesh-modifiers.mjs';
import {selection} from './portmesh-selection.mjs';
import {skinWeights} from './portmesh-skin.mjs';
import {surface} from './portmesh-surface.mjs';
import {scene} from './portmesh-scene.mjs';
import {topology} from './portmesh-topology.mjs';

export function install({ink,provide,original}){
  const I=ink('portmesh_core'),uv=surface(I);
  for(const [key,fn] of Object.entries(uv))provide('MeshUV.'+key,fn);
  const meshes=scene(I,uv,original('SpriteSurface'),original('SemanticTextureMipmaps'),original('SimulationMaterialLayers'));
  for(const [key,fn] of Object.entries(meshes)){
    const partial=!['channelUV','clipUV','inspectUV','list','proxyPlan','objectTexelFrame',
      'bindTileWraps','trianglePigment','scanFrame','scanMaterial'].includes(key);
    for(const prefix of ['KIT.sceneMeshes','SceneMeshes'])provide(prefix+'.'+key,fn,{partial});
  }
  const retained={...original('KIT.meshTopology')};
  const skin=skinWeights(I,retained,meshes,original('KIT.procedural.spatial'));
  for(const [key,fn] of Object.entries(skin))provide('KIT.meshTopology.skin.'+key,fn,{partial:true});
  const T=topology(I,retained,original('KIT.procedural.data.freeze'),uv,original('KIT.procedural.geometry.triangulate2D'));
  Object.assign(T,selection(I,retained),edits(I,retained,original('KIT.procedural.data')));
  Object.assign(retained,{inspect:T.inspect,select:T.select,edit:T.edit,revision:T.revision});
  Object.assign(T,modifiers(I,retained,meshes,original('KIT')));
  for(const [key,fn] of Object.entries(T))provide('KIT.meshTopology.'+key,fn,{partial:key!=='tintRemapSettings'});
}
