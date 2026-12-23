import assert from 'node:assert/strict';
import {original} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/core.mjs';
import {install} from '../web/portscene.mjs';

const lookup=path=>path.split('.').reduce((o,k)=>o[k],original);
const prefix='KIT.procedural.sceneGraph.';
function connect(){
  const methods=new Map(),calls=[];
  let installing=true;
  const functions=new Proxy({},{
    get(_,key){
      assert.ok(!installing,'eager scene kernel lookup '+String(key));
      return (...args)=>{
        calls.push(key);
        return I[key](...args);
      };
    }
  });
  install({original:lookup,load:lookup,ink(name){
    assert.equal(name,'portscene_core');
    return functions;
  },provide(path,fn){methods.set(path,fn);}});
  installing=false;
  assert.equal(calls.length,0);
  return {calls,camera:methods.get(prefix+'camera'),node:methods.get(prefix+'operations.scene%2Ecamera.run')};
}
const first=connect(),second=connect(),reference=lookup(prefix+'camera');
const defaults=instance=>instance.calls.filter(key=>key==='defaultFov').length;
assert.throws(()=>first.camera({projection:'bad'}),RangeError);
assert.deepStrictEqual(first.camera({fov:1.2}),reference({fov:1.2}));
assert.equal(defaults(first),0);
for(const options of [undefined,{sensorHeight:36},{focalLength:35},{fov:null},{}]){
  assert.deepStrictEqual(first.camera(options),reference(options));
  assert.deepStrictEqual(first.node({options},{}),{value:reference(options)});
}
assert.equal(defaults(first),1);
assert.equal(second.calls.length,0);
assert.deepStrictEqual(second.camera(),reference());
assert.equal(defaults(second),1);
console.log('Scene install reads no kernels. Each installation computes the camera default once on demand.');
