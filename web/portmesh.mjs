import {shapeKeys} from './portmesh-shapes.mjs';
import {documents} from './portmesh-documents.mjs';
import {edits} from './portmesh-edits.mjs';
import {modifiers} from './portmesh-modifiers.mjs';
import {selection} from './portmesh-selection.mjs';
import {skinWeights} from './portmesh-skin.mjs';
import {surface} from './portmesh-surface.mjs';
import {scene} from './portmesh-scene.mjs';
import {topology} from './portmesh-topology.mjs';

export function install({ink,provide,original,load=original}){
  const I=ink('portmesh_core'),uv=surface(I);
  for(const [key,fn] of Object.entries(uv))provide('MeshUV.'+key,fn);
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
  Object.assign(retained,{inspect:T.inspect,select:T.select,edit:T.edit,revision:T.revision});
  retained.skin=skin;
  const shapes=shapeKeys(I,retained,meshes,docs.read,original('KIT.procedural.data'),
    (...args)=>load('KIT.procedural.motion.geometryMorph')(...args));
  for(const [key,fn] of Object.entries(shapes))provide('KIT.meshTopology.shapeKeys.'+key,fn,{partial:key!=='status'});
  Object.assign(T,modifiers(I,retained,meshes,original('KIT'),docs.read));
  for(const [key,fn] of Object.entries(T))provide('KIT.meshTopology.'+key,fn,{partial:!['uv.inspect','select','inspect','revision','tintRemapSettings'].includes(key)});
}
