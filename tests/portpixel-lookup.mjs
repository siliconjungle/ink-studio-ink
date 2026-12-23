import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/lookup.mjs';
import {installLookup} from '../web/portpixel-lookup.mjs';
const {near,report}=suite('pixel palette lookup');
const ports={};
installLookup({ink:key=>{assert.equal(key,'portpixel_lookup');return I;},
  provide:(path,f)=>{assert.ok(path.startsWith('PixelLook.paletteLookup.'));ports[path.split('.').at(-1)]=f;}});
const ref=original.PixelLook.paletteLookup;
for(const [colors,count] of [[[]],[[0xff123456]],[[0,0,0xff0000,0xffffff,0x0000ff],4],[Uint32Array.of(0xff0000,0x004055,0xffffff,0x808080,0x808081)]]){
  const a=ref.compile(colors,count),b=ports.compile(colors,count);
  assert.deepEqual(b,a);assert.equal(b,ports.compile(colors,count));assert.ok(Object.isFrozen(b));
  near(a.texels.length,b.texels.length,'table length',0);
}
function upload(fn){
  const calls=[];
  const gl={TEXTURE0:100,TEXTURE_2D:1,TEXTURE_MIN_FILTER:2,TEXTURE_MAG_FILTER:3,NEAREST:4,RGBA8UI:5,RGBA_INTEGER:6,UNSIGNED_BYTE:7};
  for(const key of ['activeTexture','bindTexture','texParameteri','texImage2D'])gl[key]=(...args)=>calls.push([key,...args]);
  const bind=fn(gl,{},3),table={width:2,height:1,texels:Uint8Array.of(1,2,3,4,5,6,7,8)};
  bind();bind(null);bind(table);bind(table);bind();bind({...table});
  return calls;
}
near(upload(ref.webgl),upload(ports.webgl),'WebGL upload',0);
report();
