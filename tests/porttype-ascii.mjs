import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/porttype/ascii.mjs';
import {installAscii} from '../web/porttype-ascii.mjs';
const get=path=>path.split('.').reduce((v,k)=>v[k],original);
const {near,report,random}=suite('ASCII atlas and drawing'),ports={};
installAscii({ink:key=>{assert.equal(key,'porttype_ascii');return I;},original:get,
  provide(path,fn){ports[path.split('.').pop()]=fn;}});
const before=original.KIT.ascii;
const atlas=ports.atlas();
assert.deepEqual(atlas,before.atlas());
assert.equal(atlas,ports.atlas());
assert.equal(atlas.SET,before.SET);
const picture={w:19,h:11,rgb:Uint8Array.from({length:19*11*3},()=>random()*256)};
for(const set of [...atlas.SET,'unknown']){
  const o={set,g:1,px:2,colour:set==='blocks'?'mono':'scene',pal:[0,0xffffff,0x776655,0xff0088]};
  near(before.draw(picture,o),ports.draw(picture,o),set);
}
picture.rgb.fill(0);
near(before.draw(picture),ports.draw(picture));
picture.detail=new Uint8Array(19*11);
picture.detail[0]=1;
picture.rgb.fill(255,0,3);
for(const o of [{colour:'ink',ink:1},{g:1,px:1,pal:Array.from({length:257},(_,i)=>i*65535)}])
  near(before.draw(picture,o),ports.draw(picture,o));
report();
