import {brickMeshes} from './portscene-bricks.mjs';
import {density} from './portscene-density.mjs';
import {construct} from './portscene-construct.mjs';

export function installConstruction({ink,load,provide,original}){
  function group(name,module,create,methods,full){
    let api;
    for(const path of methods){
      provide('KIT.procedural.'+name+'.'+path,(...args)=>{
        api??=create(ink('portscene_'+module),load,original);
        return api[path](...args);
      },{partial:!full.includes(path)});
    }
  }
  group('brickMeshes','bricks',brickMeshes,
    ['create','frame','layers','splatWorld','clearance','fullView','describeHit'],['layers']);
  group('construct','construct',construct,
    ['constraints.compile','damage','extrude','loadPaths','offset','profile','supportGraph','weightedRoof'],['supportGraph']);
  group('density','density',density,['bounded','fromSdf','fromPath','fromTerrain','sparse','toMesh','scatter'],
    ['bounded','fromSdf','fromPath','fromTerrain','sparse','scatter','toMesh']);
}
