import {numericKernels} from './portauthor-values.mjs';
import {constructionPlane,objectPoints} from './portauthor-adapters.mjs';

import {sheetServices,imageSheets,tileCollections} from './portauthor-sheets.mjs';
import {faceEdits,layerFrames,sceneLayers,componentSelection} from './portauthor-edits.mjs';
import {geometry,wrapEdits} from './portauthor-geometry.mjs';
import {installTiles} from './portauthor-tiles.mjs';

export function install({ink,provide,original}){
  const base=installTiles(ink('portauthor_tiles'),provide);
  const sheets=installSheets(ink('portauthor_sheets'),original('KIT.procedural.data.freeze'),base,provide);
  const core=installCore({ink,provide,original},sheets);
  installEdits(ink('portauthor_edits'),original('KIT'),provide,{...core,tilesets:sheets});
}

export function installEdits(functions,K,provide,core={}){
  const I=numericKernels(functions), {freeze}=K.procedural.data;
  const faces=faceEdits(I), A=K.authoring;
  // Use a separate branch since Studio freezes its public namespaces.
  const services={scenePrefabs:A.scenePrefabs,sceneInstances:A.sceneInstances,
    meshTopologyScene:A.meshTopologyScene,objectPoints:A.objectPoints,constructionPlane:A.constructionPlane,...core};
  services.sceneLayerFrames=layerFrames(I,K,services);
  Object.assign(faces.tilesetFaces,wrapEdits(I,K.meshTopology,freeze,core.tilesets??A.tilesets,faces.tilesetFaces.isSourceBinding));
  const parts={...faces,tilesetPrimitiveGeometry:geometry(I),sceneLayerFrames:services.sceneLayerFrames,sceneLayers:sceneLayers(I,K,services,freeze),
    tilesetComponentSelection:componentSelection(I,K,services,freeze,faces.tilesetFaces.isSourceBinding)};
  for(const [domain,methods] of Object.entries(parts))
    for(const [key,fn] of Object.entries(methods)){
      const partial=key==='planWrap'||(domain==='sceneLayers'&&key!=='visibleBreakables')||
        domain==='sceneLayerFrames'||domain==='tilesetComponentSelection';
      provide('KIT.authoring.'+domain+'.'+key,fn,{partial});
    }
}

export function installSheets(I,freeze,base,provide){
  const services=sheetServices(I), tilesets=imageSheets(I,freeze,base,services);
  const tilesetCollections=tileCollections(I,freeze,tilesets,services);
  for(const [api,methods] of Object.entries({tilesets,tilesetCollections}))
    for(const [name,fn] of Object.entries(methods))
      provide('KIT.authoring.'+api+'.'+name,fn,{partial:!['namedPalette','paletteMetadata','appendSwatch'].includes(name)});
  return {...base,...tilesets};
}

export function installCore({ink,provide,original},sheets){
  const I=numericKernels(ink('portauthor_core')), kit=original('KIT'), selectors=original('TargetSelectors');
  const points=objectPoints(I,kit,selectors);
  const {sceneInstances,tilesets}=kit.authoring;
  const plane=constructionPlane(I,{
    procedural:kit.procedural,meshTopology:kit.meshTopology,
    authoring:{objectPoints:points,sceneInstances,tilesets:sheets??tilesets}
  },selectors,original('CameraLens'));
  // Frozen reports must remain visible in Studio's private immutable-node registry.
  for(const [domain,api,full] of [
    ['constructionPlane',plane,['point','project','quantize']],
    ['objectPoints',points,['read','socketFrames','transform']]
  ])for(const [key,fn] of Object.entries(api))
    provide('KIT.authoring.'+domain+'.'+key,fn,{partial:!full.includes(key)});
  return {objectPoints:points,constructionPlane:plane};
}
