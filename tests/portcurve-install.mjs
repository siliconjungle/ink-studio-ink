import assert from 'node:assert/strict';
import {install} from '../web/portcurve.mjs';

// Loading the bridge must not evaluate kernels, even for module constants.
const paths=new Set();
const ink=module=>new Proxy({},{
  get:(_,key)=>()=>assert.fail('eager Ink execution '+module+'.'+String(key))
});
const missing=path=>assert.fail('unexpected service resolution '+path);
install({ink,load:missing,original:missing,provide(path,fn){
  assert.equal(typeof fn,'function',path);
  assert(!paths.has(path),path);
  paths.add(path);
}});
for(const path of ['KIT.procedural.routes.terrain','KIT.cellular.create','KIT.textile.draw',
  'KIT.procedural.rationalSurface.mesh'])assert(paths.has(path),path);
console.log('Installed '+paths.size+' paths without running kernels');
