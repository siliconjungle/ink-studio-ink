import {derived} from './portscene-derived.mjs';
import {protection} from './portscene-protection.mjs';
import {cutaway} from './portscene-cutaway.mjs';
import {sculpt} from './portscene-sculpt.mjs';
import {brickMeshes} from './portscene-bricks.mjs';
import {density} from './portscene-density.mjs';
import {construct} from './portscene-construct.mjs';

export function installConstruction({ink,load,provide,original}){
  function group(name,module,create,methods,full){
    let api;
    for(const path of methods){
      const prefix=name==='cutaway'?'KIT.':'KIT.procedural.';
      provide(prefix+name+'.'+path,(...args)=>{
        api??=create(ink('portscene_'+module),load,original);
        return api[path](...args);
      },{partial:!full.includes(path)});
    }
  }
  group('cutaway','assets',cutaway,['prepare','margin','edgeWeight','uniforms'],['margin','edgeWeight','uniforms']);
  group('sdfDerivedAssets','assets',derived,['settings','paint','splats','assemble','splatWorld'],['settings','paint']);
  group('sdfProtection','assets',protection,['check','blocked','verify','faceKey','retainFaces'],['check','blocked','faceKey','retainFaces']);
  const brushes=['settings','radius','reflect','prepare','solid'];
  group('freeformSculpt','sculpt',sculpt,brushes,brushes);
  group('brickMeshes','bricks',brickMeshes,
    ['create','frame','layers','splatWorld','clearance','fullView','describeHit'],['layers']);
  group('construct','construct',construct,
    ['constraints.compile','damage','extrude','loadPaths','offset','profile','supportGraph','weightedRoof'],['supportGraph']);
  group('density','density',density,['bounded','fromSdf','fromPath','fromTerrain','sparse','toMesh','scatter'],
    ['bounded','fromSdf','fromPath','fromTerrain','sparse','scatter','toMesh']);
}
