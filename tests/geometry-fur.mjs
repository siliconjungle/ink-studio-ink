import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {modelFur} from '../web/geometry-fur.mjs';
import {functions as I} from '../build/geometry/fur.mjs';

const {near,report}=suite('Deterministic fur roots, crossed cards, tapered locks and cutout pixels');
const A=original.KIT.procedural.geometry.modelFur,B=modelFur(I);
const points=[[0,0,0],[1,0,0],[1,1,0],[0,1,0],[0,1,1],[1,1,1]];
const faces=[[0,1,2],[2,3,0],[3,4,5],[5,2,3],[1,1,2]];
const fur={len:.21,lay:.15,droop:.7,clump:.51,comb:[0,0,1],rim:['red','green'],w:1};
const colors={red:[1,.02,.1],green:[0,.8,.3],blue:[.08,.2,.7],black:[.02,.03,.05],white:[1,1,1]};
let texture;
function run(api,settings,repeat,material,exclude){
  const log=[];
  const surface={surfaceAt(x,y,z){
    log.push(['surface',x,y,z]);
    return {material:exclude&&(x>.8||z>.3)?{...material,fur:{}}:material,tag:y>.75?'upper':'lower'};
  }};
  function noise(x,y,z){log.push(['noise',x,y,z]);return Math.sin(x*2.3+y*.1-z)*.5+.5;}
  function color(name){log.push(['color',name]);return colors[name];}
  const mesh={points,faces:Array.from({length:repeat},()=>faces).flat()};
  const parts=api(mesh,surface,noise,color,settings);
  for(const part of parts){
    assert.ok(faces.includes(part.skinAnchors[0].indices));
    assert.equal(part.skinAnchors[0],part.skinAnchors[1]);
    assert.equal(part.skinPoints[0],part.skinPoints[1]);
    if(part.name==='Fur cards'){
      assert.equal(part.colors[0],part.colors[1]);
      if(api===B){
        texture??=part.materials[0].texture;
        assert.equal(texture,part.materials[0].texture);
      }
    }
  }
  return {parts,log};
}
function compare(settings,repeat=1,coat=fur,exclude=false){
  const material={fur:coat,r:['black','blue','white']};
  const a=run(A,settings,repeat,material,exclude),b=run(B,settings,repeat,material,exclude);
  near(a,b,'groom',0);
  return b;
}
assert.equal(compare({maxLocks:0}).parts.length,0);
assert.equal(compare({},1,null).parts.length,0);
assert.equal(compare({density:1.41,maxLocks:7}).parts.length,2);
assert.equal(compare({density:.76,maxLocks:6},1,{}).parts.length,2);
assert.equal(compare({density:11,maxLocks:9},12,fur,true).parts.length,2);
assert.equal(compare({density:20,maxLocks:1},1,{len:0,lay:0,clump:0,droop:0}).parts.at(-1).points.length,16);
assert.ok(texture.pixels instanceof Uint8Array);
assert.equal(texture.pixels.length,64*64*4);
for(const options of [{maxLocks:-1},{maxLocks:6001},{maxLocks:.5},{density:0},{density:Infinity}])
  for(const api of [A,B])assert.throws(()=>api({},null,null,null,options),/Invalid model fur budget/);
report();
