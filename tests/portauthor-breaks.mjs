import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/breaks.mjs';
import {installBreaks} from '../web/portauthor-breaks.mjs';

const {near,report}=suite('breakable ownership, support and voxel selection');
const ref=original.KIT.authoring.breakables;
const api=installBreaks(I,original.TargetSelectors,(path,fn,{partial})=>{
  assert.equal(partial,!path.endsWith('.prepare'));
  assert.equal(fn.length,ref[path.split('.').at(-1)].length);
});
const scene={solids:[{id:'post',part:'base'},{id:'cap',part:'arch'},{id:'hole',carve:true}],
  brushRegion:{strokes:[{mode:'place',id:'trim'},{mode:'paint',id:'dust'}]}};
const a={id:'base',parts:['solid:post','part:base'],anchor:true};
const b={id:'arch',parts:['part:arch'],mode:'debris',mass:2};
const c={id:'trim',parts:['stroke:trim']};
const spec={groups:[a,b,c],links:[['trim','arch'],['base','arch']]};
function run(name,left,right=left){
  let expected;
  try{expected=ref[name](...left)}catch(error){
    assert.throws(()=>api[name](...right),{name:error.name,message:error.message},name);
    return;
  }
  const actual=api[name](...right);
  if(name==='bind'){
    assert.equal(actual,right[0]);
    assert.deepEqual(actual.breakables,expected.breakables);
    near(expected.breakables,actual.breakables,'groups',0);
    return actual;
  }
  assert.deepEqual(actual,expected);
  near(expected,actual,name,0);
  return actual;
}
assert.equal(run('prepare',[{...scene,breakables:spec}]),spec);
for(const breakables of [null,{},false,{groups:[]},{groups:[a,b],support:true},{...spec,links:[['base','ghost']]},
  {...spec,links:[['base','arch'],['arch','base']]},{...spec,links:[['arch','arch']]},
  {...spec,groups:[a,b,b]},{groups:[a,{...b,parts:a.parts}]},{groups:[{...a,mass:NaN}]},
  {groups:[{...a,strength:null}]},{groups:[{...b,mode:'rubble',fragmentSize:0}]},
  {groups:[{...b,parts:['solid:hole']}]},{groups:[{...c,parts:['stroke:dust']}]}])
  run('prepare',[{...scene,breakables}]);
function world(samples){
  const count=samples.length,data=new Float32Array(count*16);
  const objects=['base','arch','trim'],targets=[{entity:'post'},{entity:'cap'},{entity:'brush-stroke:trim',surface:'brush-region'}];
  const ids=samples.map(([slot,x,y=0,z=0,alpha=1],i)=>{
    data.set([x,y,z,alpha],16*i);
    return slot;
  });
  return {data,count,renderMetadata:{objectIds:ids,targetIds:ids,objects,targets}};
}
const points=[[0,.5],[1,.02],[2,-.5],[1,.11],[1,.21],[1,.2,.02],[1,.91,0,0,0]];
const left=world(points),right=world(points);
const bind=raw=>run('bind',[left,scene,raw],[right,scene,raw]);
bind();
bind({groups:[{id:'post',parts:['part:base']},{id:'overlap',parts:['solid:post']}]});
bind({groups:[{id:'bad',parts:['part:absent']}]});
bind(spec);
assert.ok(Object.isFrozen(right.breakables.groups[1].ids));
function sample(changes={},l=left,r=right){
  const settings={at:[0,0,0],...changes};
  return run('suggest',[l,settings],[r,settings]);
}
assert.deepEqual(sample().parts,['part:arch']);
for(const opts of [{minSamples:6},{at:[2,0,0],radius:.5},{voxel:.05},{at:[-.5,0,0],minSamples:1},
  {maxSamples:2,minSamples:1},{at:[.5,0,0],minSamples:1,radius:.1},{exclude:['part:arch']},
  {radius:.25,voxel:.06},{at:null},{radius:0},{radius:Infinity},{voxel:1e-7},{maxSamples:3}])sample(opts);
for(const samples of [[],[[1,.01],[1,.21]],[[1,.01],[1,.11,.1,.1],[1,.19,.18,.2]],[[1,.1],[2,-.1]],
  Array.from({length:4100},(_,i)=>[1,.001*(i%30)])]){
  const l=world(samples),r=world(samples);
  run('bind',[l,scene],[r,scene]);
  sample({minSamples:1},l,r);
  sample({maxSamples:4096},l,r);
}
report();
