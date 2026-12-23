import {numericKernels} from './portauthor-values.mjs';
import {constructionPlane,objectPoints} from './portauthor-adapters.mjs';

import {installTiles} from './portauthor-tiles.mjs';

export function install({ink,provide,original}){
  installTiles(ink('portauthor_tiles'),provide);
  installCore({ink,provide,original});
}

export function installCore({ink,provide,original}){
  const I=numericKernels(ink('portauthor_core')), kit=original('KIT'), selectors=original('TargetSelectors');
  const points=objectPoints(I,kit,selectors);
  const {sceneInstances,tilesets}=kit.authoring;
  const plane=constructionPlane(I,{
    procedural:kit.procedural,meshTopology:kit.meshTopology,
    authoring:{objectPoints:points,sceneInstances,tilesets}
  },selectors,original('CameraLens'));
  // Only coordinate projection, quantization, point placement and the
  // affine point transform are independent of Studio's service namespaces.
  for(const [domain,api,full] of [
    ['constructionPlane',plane,['point','project','quantize']],
    ['objectPoints',points,['transform']]
  ])for(const [key,fn] of Object.entries(api))
    provide('KIT.authoring.'+domain+'.'+key,fn,{partial:!full.includes(key)});
}
