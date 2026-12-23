import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/regions.mjs';
import {installRegions} from '../web/portauthor-regions.mjs';

const {near,report}=suite('brush region validation, sculpt sampling and incremental updates');
const K=original.KIT,ref=K.authoring.brushRegions;
const api=installRegions(I,K,original.SplatProvenance,original.makeBuilder,(path,fn,{partial})=>{
  const name=path.split('.').at(-1);
  assert.equal(fn.length,ref[name].length);
  assert.equal(partial,name==='create');
});
const roles={stone:[0,1,2],moss:[1,2,3]};
const settings={roles,sun:[.2,.8,.4],palette:K.diorama.sceneMaterials({}).palette};
const bounds={min:[-.8,-.8,-.8],max:[.8,.8,.8]},region={bounds,cell:.2,chunkCells:4};
const rock={id:'rock',mode:'sculpt',points:[[-.2,0,0],[.1,.1,.1]],radius:.34};
const moss={id:'moss',mode:'paint',material:'moss',points:[[0,.3,0]],radius:.29};
const place={id:'box',mode:'place',shape:'box',points:[[.4,-.1,.1]],radius:.22};
const scatter={id:'pebbles',mode:'scatter',points:[[-.35,.4,.2]],radius:.3,count:6,size:.13,seed:3};
const cut={id:'cut',mode:'erase',points:[[0,.1,-.2]],radius:.2};
const spec={id:'room',seed:3,solids:[],brushRegion:region};
function compare(input){
  let expected;
  try{expected=ref.prepare(input,roles)}catch(error){
    assert.throws(()=>api.prepare(input,roles),{name:error.name,message:error.message});
    return;
  }
  const actual=api.prepare(input,roles);
  assert.deepEqual(actual,expected);
  near(expected,actual,'prepare',0);
  return actual;
}
for(const changes of [{bounds},{...region,cell:'0.2'},{...region,cell:.001},{...region,cell:.04,chunkCells:2},
  {...region,cell:0},{...region,chunkCells:1},{...region,strokes:[rock,moss,place,scatter,cut]},
  {...region,strokes:[rock,rock]},{bounds:{min:[0,0,0],max:[1,1,0]}},null])
  compare({...spec,brushRegion:changes});
for(const stroke of [null,{...rock,points:[]},{...rock,mode:'bad'},{...rock,material:'chalk'},
  {...place,shape:'mesh'},{...scatter,count:1025},{...scatter,seed:NaN},{...cut,points:[[3,2,4]]}])
  compare({...spec,brushRegion:{...region,strokes:[stroke]}});
for(const extra of [{},{part:'arm'},{hold:true},{ghost:true}])
  compare({...spec,solids:[{id:'stone',...extra}],brushRegion:{...region,solids:['stone']}});
const before=ref.create(),after=api.create();
assert.ok(Object.isFrozen(after));
assert.equal(after.build.length,before.build.length);
function build(strokes){
  const scene={...spec,brushRegion:{...region,strokes}};
  const expected=before.build(scene,{},settings),actual=after.build(scene,{},settings);
  const read=world=>({count:world.count,data:Array.from(world.data.slice(0,world.count*16)),
    ids:world.splatIds,work:world.brushRegion.work,keys:[...world.brushRegion.chunks.keys()]});
  assert.deepEqual(read(actual),read(expected));
  assert.deepEqual(actual.brushRegion.chunks,expected.brushRegion.chunks);
  near(read(expected),read(actual),'build',0);
  return actual;
}
assert.ok(build([rock]).count>0);
assert.equal(build([rock]).brushRegion.work.rebuilt.length,0);
assert.equal(build([rock,moss]).brushRegion.work.sampled.length,0);
build([rock,moss,place,scatter,cut]);
build([place,rock,cut]);
build([]);
report();
