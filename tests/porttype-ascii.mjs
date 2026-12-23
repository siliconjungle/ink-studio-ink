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
for(const [w,h,g,px] of [[1,1,1,1],[9,31,1,3],[35,53,2,1],[11,29,1.5,2],[5,9,1,1.5],[21,97,1,4]]){
  const source={w,h,px,rgb:Uint8Array.from({length:w*h*3},()=>random()*256),
    detail:Uint8Array.from({length:w*h},()=>+(random()>.8))};
  const options={g,colour:'scene',set:'braille',pal:[0x07161e,0xeec05c,0xffffff]};
  assert.deepEqual(ports.draw(source,options),before.draw(source,options));
}
const sparse={w:18,h:29,rgb:new Uint8Array(18*29*3),detail:new Uint8Array(18*29)};
for(const pos of [0,17,18*15+5,18*28+17]){
  sparse.rgb.fill(255,pos*3,pos*3+3);
  sparse.detail[pos]=1;
}
assert.deepEqual(ports.draw(sparse,{g:1}),before.draw(sparse,{g:1}));
report();
