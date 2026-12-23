import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portfield/shape.mjs';
import {functions as color} from '../build/portcolor/core.mjs';
import {curves} from '../web/portcolor-curves.mjs';
import {installShape} from '../web/portfield-shape.mjs';

const {near,report,vec}=suite('portfield-shape');
const ref=original.KIT.procedural.shapeLibrary,api={},ops={};
installShape({ink:()=>I,load:path=>{if(path==='KIT.procedural.shapeLibrary.presets')return ref.presets;assert.equal(path,'ColorCurves.scalar');return curves(color).scalar;},
  provide:(path,fn)=>{
    if(path.endsWith('.run'))ops[decodeURIComponent(path.split('.').at(-2))]=fn;
    else api[path.split('.').at(-1)]=fn;
  }});
function run(name,p){
  const op='shape.'+name;
  const a=ref.operations[op].run(p),b=ops[op](p);
  if(name!=='field')near(a,b);
  else for(const key of Object.keys(a))for(let i=0;i<10;i++){
    const xy=vec(2,1);
    near(a[key](...xy),b[key](...xy),op+'.'+key);
  }
}
const source=ref.presets;
assert.equal(api.open(source),source);
const mutable={type:'rectangle',center:[.3,.1],size:[.2,.4],angle:45};
const before=ref.compile(mutable),after=api.compile(mutable);
mutable.center[0]=4;
mutable.size[1]=10;
near(before.field(.25,.25),after.field(.25,.25));
near(ref.open(source),api.open(source));run('library',{source});
const serialized=JSON.parse(JSON.stringify(source));
near(ref.open(serialized),api.open(serialized));
run('library',{source:serialized});
const packet=api.open(serialized);assert.equal(api.open(packet),packet);
for(const [id,{definition}] of Object.entries(source.entries)){
  assert.equal(api.pick(source,id),definition);
  near(ref.pick(source,id),api.pick(source,id));run('pick',{source,id});
  run('field',{source:definition});run('define',{definition});
}
for(const definition of [...Object.values(source.entries).map(e=>e.definition),
  {type:'stroke',closed:true},{type:'rectangle',angle:23},{type:'linear',address:'repeat'},
  {type:'radial',address:'mirror',clip:{type:'disc'}},{type:'spot',falloff:'linear'},
  {type:'gradient',source:{type:'spot'},curve:{interpolation:'bezier',stops:[[0,1],[1,0]]}}]){
  const a=ref.compile(definition),b=api.compile(definition);
  const frozen=api.define(definition);
  assert.equal(api.define(frozen),frozen);assert.ok(Object.isFrozen(frozen));
  assert.equal(api.compile(frozen),api.compile(frozen));
  assert.deepEqual(Object.keys(a),Object.keys(b));near(a.cost,b.cost);
  for(const key of Object.keys(a).filter(k=>k!=='cost')){
    for(const xy of [[0,0],[.5,.5],[.3,.7],[1,1],vec(2,2)])
      near(a[key](...xy),b[key](...xy),definition.type+'.'+key);
  }
}
for(const row of [null,{},source,{type:'unknown'},{type:'disc',radius:0},{type:'polygon',points:[[1,1],[1,1],[2,2]]}]){
  near(ref.validShape(row),api.validShape(row));near(ref.valid(row),api.valid(row));
  if(!ref.validShape(row))assert.throws(()=>api.define(row));
}
report();
