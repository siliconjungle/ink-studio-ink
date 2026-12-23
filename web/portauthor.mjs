import {installVariants} from './portauthor-variants.mjs';
import {installRegions} from './portauthor-regions.mjs';
import {installBreaks} from './portauthor-breaks.mjs';
import {installReview} from './portauthor-review.mjs';
import {installFixtures} from './portauthor-fixtures.mjs';
import {installDocuments} from './portauthor-documents.mjs';
import {installBrushes} from './portauthor-brushes.mjs';
import {installLayout} from './portauthor-layout.mjs';
import {installHybrid} from './portauthor-hybrid.mjs';
import {installPackages} from './portauthor-packs.mjs';
import {installMeshes} from './portauthor-meshes.mjs';
import {installRevisions} from './portauthor-revisions.mjs';
import {installCatalog} from './portauthor-catalog.mjs';
import {installPropertyPlan} from './portauthor-properties.mjs';
import {installCache} from './portauthor-cache.mjs';
import {installGroups} from './portauthor-groups.mjs';
import {installPaths} from './portauthor-paths.mjs';
import {prefabServices} from './portauthor-prefabs.mjs';
import {recordServices} from './portauthor-records.mjs';
import {numericKernels} from './portauthor-values.mjs';
import {constructionPlane,objectPoints} from './portauthor-adapters.mjs';

import {sheetServices,imageSheets,tileCollections} from './portauthor-sheets.mjs';
import {faceEdits,layerFrames,sceneLayers,componentSelection} from './portauthor-edits.mjs';
import {geometry,wrapEdits} from './portauthor-geometry.mjs';
import {installTiles} from './portauthor-tiles.mjs';

export function install({ink,provide,original}){
  const K=original('KIT'),recordKernels=ink('portauthor_records'),records=installRecords(recordKernels,provide);
  const views=installDocuments(recordKernels,K.authoring.data,records,provide);
  records.data.documentView=views.documentView;
  installMeshes(ink('portauthor_pixels'),K,provide,records.data,original);
  installRevisions(ink('portauthor_revisions'),K,provide);
  const catalog=installCatalog(ink('portauthor_catalog'),original,provide,records.data);
  installHybrid(ink('portauthor_hybrid'),original,provide);
  installPackages(ink('portauthor_packages'),original,provide,records.data,catalog);
  installCache(ink('portauthor_cache'),provide);
  const paths=installPaths(ink('portauthor_paths'),provide);
  records.world.selector=paths.selector;
  installRegions(ink('portauthor_regions'),K,original('SplatProvenance'),original('makeBuilder'),provide,records.data.hash);
  installBreaks(ink('portauthor_breaks'),original('TargetSelectors'),provide);
  installReview(ink('portauthor_review'),K,original('SemanticTextureMipmaps'),provide,records.world,records.data.clone);
  installPropertyPlan(ink('portauthor_records'),K,records,provide);
  const services={};
  const prefabs=installPrefabs(ink('portauthor_prefabs'),K,provide,services,records);
  services.sceneInstances=prefabs.sceneInstances;
  services.scenePrefabs={...K.authoring.scenePrefabs,...prefabs.scenePrefabs};
  // Keep one local copy of each tile namespace so new plans can call
  // the installed kernels without resolving the entire Studio wrapper.
  const tiles={};
  function provideTile(path,fn,options){
    const [,,domain,name]=path.split('.');
    if(domain.startsWith('tileset'))(tiles[domain]??={})[name]=fn;
    provide(path,fn,options);
  }
  const base=installTiles(ink('portauthor_tiles'),provideTile);
  const sheets=installSheets(ink('portauthor_sheets'),original('KIT.procedural.data.freeze'),base,provideTile);
  const localKit={authoring:K.authoring,procedural:K.procedural,meshTopology:K.meshTopology,sceneGraph:K.sceneGraph,
    world:{data:records.world},diorama:{solidBounds:K.diorama.solidBounds,solidFrames:{inverse:prefabs.inverse}}};
  Object.assign(services,installCore({ink,provide,original},sheets,prefabs,localKit),{tilesets:sheets});
  installLayout(ink('portauthor_layout'),K,provide,services);
  installVariants(ink('portauthor_variants'),K,provide,{...K.authoring,...services,customProperties:records.customProperties},records.world);
  const {worldFrame}=installFixtures(ink('portauthor_fixtures'),K,original('AreaLights'),provide,services,records.world,records.data.clone);
  installGroups(ink('portauthor_groups'),{data:{freeze:K.authoring.data.freeze,documentView:views.documentView},worldFrame},records.data,provide);
  services.sceneLayers=installEdits(ink('portauthor_edits'),localKit,provideTile,services);
  installBrushes(ink('portauthor_brushes'),K,provide,{...services,...tiles,
    meshTopologyScene:K.authoring.meshTopologyScene,assetReferences:paths.assetReferences});
}

export function installPrefabs(I,K,provide,services=K.authoring,records={world:K.world.data,data:K.procedural.data}){
  const api=prefabServices(I,K,services,records);
  // Scene review, import resolution and edit reports use host model services.
  const full=new Set(['origin','placements','checkProvenance','read','orient','assetSocket','tilesetRequirements']);
  for(const domain of ['scenePrefabs','prefabBillboards','sceneInstances'])
    for(const [key,fn] of Object.entries(api[domain]))
      provide('KIT.authoring.'+domain+'.'+key,fn,{partial:!full.has(key)});
  return api;
}

export function installRecords(I,provide){
  const services=recordServices(I);
  for(const domain of ['data','customProperties']){
    for(const [key,fn] of Object.entries(services[domain])){
      const partial=domain==='data'?['clone','merge','validate'].includes(key):key==='combine';
      provide('KIT.authoring.'+domain+'.'+key,fn,{partial});
    }
  }
  return services;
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
      const partial=key==='planWrap'||(domain==='sceneLayers'&&key==='plan')||
        domain==='sceneLayerFrames'||domain==='tilesetComponentSelection';
      provide('KIT.authoring.'+domain+'.'+key,fn,{partial});
    }
  return parts.sceneLayers;
}

export function installSheets(I,freeze,base,provide){
  const services=sheetServices(I), tilesets=imageSheets(I,freeze,base,services);
  const tilesetCollections=tileCollections(I,freeze,tilesets,services);
  for(const [api,methods] of Object.entries({tilesets,tilesetCollections}))
    for(const [name,fn] of Object.entries(methods))
      provide('KIT.authoring.'+api+'.'+name,fn,{partial:!['namedPalette','paletteMetadata','appendSwatch'].includes(name)});
  return {...base,...tilesets};
}

export function installCore({ink,provide,original},sheets,prefabs,kit=original('KIT')){
  const I=numericKernels(ink('portauthor_core')),selectors=original('TargetSelectors');
  const points=objectPoints(I,kit,selectors);
  const {sceneInstances,tilesets}=kit.authoring;
  const plane=constructionPlane(I,{
    procedural:kit.procedural,meshTopology:kit.meshTopology,
    authoring:{objectPoints:points,sceneInstances:prefabs?.sceneInstances??sceneInstances,tilesets:sheets??tilesets}
  },selectors,prefabs??original('CameraLens'));
  // Frozen reports must remain visible in Studio's private immutable-node registry.
  for(const [domain,api,full] of [
    ['constructionPlane',plane,['point','project','quantize']],
    ['objectPoints',points,['read','socketFrames','transform']]
  ])for(const [key,fn] of Object.entries(api))
    provide('KIT.authoring.'+domain+'.'+key,fn,{partial:!full.includes(key)});
  return {objectPoints:points,constructionPlane:plane};
}
