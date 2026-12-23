import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/bricks.mjs';
import {installConstruction} from '../web/portscene-construction.mjs';

const {near,report}=suite('scene brick meshes');
const lookup=path=>path.split('.').reduce((a,k)=>a[k],original);
const P=original.KIT.procedural,N=P.brickMeshes,A={};
installConstruction({ink(name){assert.equal(name,'portscene_bricks');return I;},load:lookup,original:lookup,
  provide(path,fn,{partial}){
    if(!path.startsWith('KIT.procedural.brickMeshes.'))return;
    assert.equal(partial,!path.endsWith('.layers'));
    A[path.split('.').at(-1)]=fn;
  }});
assert.equal(Object.keys(A).length,7);
function error(key,...args){
  function failure(api){
    try{api[key](...args);}catch(e){return [e.name,e.message];}
    assert.fail('expected '+key+' to reject');
  }
  assert.deepStrictEqual(failure(A),failure(N));
}
const bricks=P.sparseBricks.create({cell:.25,brickSize:4,base:(x,y,z)=>Math.hypot(x,y,z)-.55});
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const spec={bricks,bounds,objectId:'orb',materials:[{id:'a',color:0xaa44bb}]};
for(const options of [{maxCells:4},{maxBricks:1},{materials:[]},{bounds:{min:[-1e14,0,0],max:[1,1,1]}}])
  error('create',{...spec,...options});
error('create',null);
const ctrl=A.create(spec),rev=ctrl.current(),foreign=N.create(spec);
near(rev.work,foreign.current().work,'work',0);
assert.equal(I.partition({min:{x:-1,y:-1,z:-1},max:{x:1,y:1,z:1}},.25,4,512).cells,rev.work.cells);
for(const row of [ctrl,rev,foreign,foreign.current()]){
  const world={brickMeshes:[row]};
  assert.equal(A.frame(world)[0],N.frame(world)[0]);
  assert.deepStrictEqual(A.frame(world,false),[]);
}
for(const brickMeshes of [null,[rev,ctrl],[{}],Array(9).fill(ctrl)])error('frame',{brickMeshes});
assert.deepStrictEqual(A.frame({}),[]);
const hit={mesh:'missing',triangle:0};
assert.equal(A.describeHit(rev,hit),hit);
assert.equal(A.fullView(rev),rev);
error('fullView',{});
error('splatWorld',rev);
const sculptMasks={masks:[{id:'side',volumes:[{kind:'box',min:[.21,-2,-2],max:[2,2,2]}]}],
  faceSets:[{id:'set',mask:'side'}],controls:{hidden:['set']}};
const sculpt=A.create({...spec,sculptMasks,derived:{splats:true}}).current();
const all=A.fullView(sculpt);
assert.equal(all,N.fullView(sculpt));
assert.notEqual(all,sculpt);
let shifted=false;
for(const revision of [sculpt,all]){
  for(const {id} of revision.assets.meshes){
    for(const triangle of [-1,0,1,3,5,10,15,20,999,'0']){
      const pick={mesh:id,triangle};
      const ref=N.describeHit(revision,pick);
      assert.deepStrictEqual(A.describeHit(revision,pick),ref);
      if(typeof triangle==='number'&&ref.sourceTriangle>triangle)shifted=true;
    }
  }
}
assert.ok(shifted);
const list=[rev,sculpt],layers=A.layers(list),expected=N.layers(list);
assert.equal(layers.length,expected.length);
layers.forEach((layer,i)=>assert.equal(layer,expected[i]));
const sparse=[,{assets:{paintBakes:[,hit]}},{assets:{paintBakes:17}}];
assert.deepStrictEqual(A.layers(sparse),N.layers(sparse));
const [world,ref]=[A,N].map(api=>api.splatWorld(sculpt,{seed:42}));
assert.equal(world.brickSnapshot,sculpt);
for(const key of ['count','seed','radius','data','dither'])assert.deepStrictEqual(world[key],ref[key]);
const [field,base]=[A,N].map(api=>api.clearance([rev],[{id:'wall',bounds,distance:p=>p[0]+.13}]));
assert.deepStrictEqual(field.query(bounds,['orb']).map(s=>s.id),base.query(bounds,['orb']).map(s=>s.id));
for(const options of [{spacing:.25},{spacing:.17,padding:.01},{spacing:.7,exclude:['wall']}]){
  near(field.probe(bounds,options),base.probe(bounds,options),'contacts',0);
}
assert.throws(()=>field.probe(bounds,{budget:1}),/budget/);
error('clearance',[rev,rev]);
report();
