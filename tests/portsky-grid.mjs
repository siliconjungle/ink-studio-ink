import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/grid.mjs';
import {installGrid} from '../web/portsky-grid.mjs';

const g={}, ref=original.RenderGrid;
installGrid({ink:n=>{assert.equal(n,'portsky_grid');return I;},provide:(p,f)=>g[p.split('.')[1]]=f});
const {near,report}=suite('RenderGrid');
for(const mode of ['hex','diamond','triangle']){
  for(const def of [mode,{mode,origin:[13,-5],angle:.27,aspect:1.9,size:3.7,gap:.14,gapColor:[91,108,200]}]){
    const p=g.prepare(def);
    assert.deepEqual(p,ref.prepare(def));
    assert.ok(Object.isFrozen(p)&&Object.isFrozen(p.origin));
    assert.equal(g.prepare(p),p);
    assert.deepEqual(g.dimensions(p,77,59),ref.dimensions(p,77,59));
    for(const x of [-16,-4,0,1,4,8,13,99.375])for(const y of [-5,0,Math.sqrt(3)*4,.01,8])
      near(ref.cellAt(def,x,y),g.cellAt(p,x,y),mode,0);
    for(const b of [[0,0,4,4],[-39,-21,101,96]])near(ref.cells(def,b),g.cells(p,b),mode,0);
    for(const alpha of [undefined,Uint8Array.from({length:77*59},(_,i)=>i%255)]){
      const frame={w:77,h:59,rgb:Uint8ClampedArray.from({length:77*59*3},(_,i)=>i%251),alpha,extra:5};
      assert.deepEqual(g.apply(frame,p),ref.apply(frame,def));
      assert.equal(g.apply(frame,false),frame);
    }
  }
}
for(const [name,...args] of [['prepare',null],['prepare','bad'],['prepare',{size:1}],['prepare',{gapColor:[256,2,0]}],
  ['dimensions',{},0,2],['dimensions',{maxPixels:2},3,4],['cellAt',false],['cellAt',{},NaN,0],
  ['cells',{},[1,2,3,4],{maxCells:2}],['cells',{},[0,0,-1,4]],['apply',{w:2,h:2,rgb:[]},{}]]){
  let error;
  try{ref[name](...args);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>g[name](...args),{name:error.name,message:error.message});
}
report();
