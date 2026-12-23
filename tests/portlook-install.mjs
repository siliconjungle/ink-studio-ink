import assert from 'node:assert/strict';
import {install} from '../web/portlook.mjs';

const seen=new Set();
const ink=key=>new Proxy({},{get:(_,name)=>()=>assert.fail('eager call '+key+'.'+String(name))});
const unexpected=key=>assert.fail('eager service '+key);
install({ink,original:unexpected,load:unexpected,provide(path,fn){
  assert.equal(typeof fn,'function',path);
  assert(!seen.has(path),path);
  seen.add(path);
}});
for(const path of ['KIT.pbr.prepare','SemanticTextureMipmaps.build','KIT.look.wax','KIT.procedural.materials.quilt',
  'SimulationMaterialLayers.slope','KIT.procedural.openPbr.read'])assert(seen.has(path),path);
console.log('Installed '+seen.size+' paths without running kernels');
