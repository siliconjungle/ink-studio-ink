import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {fields} from '../web/geometry-fields.mjs';
import * as module from '../build/geometry/fields.mjs';

const {near,vec,report}=suite('Terrain expression values, analytic derivatives and domain warps');
const reference=original.KIT.procedural.fields.compile;
const {compile}=fields(module,path=>path.split('.').reduce((x,k)=>x[k],original));
const axis=(axis,scale=1)=>({type:'axis',axis,scale});
const x=axis('x'),y=axis('y',-.25),z=axis('z',2),time=axis('time',.5);
const add=(...inputs)=>({type:'add',inputs});
const mul=(...inputs)=>({type:'multiply',inputs});
const noise={type:'simplex',scale:[1,.51,2.5],axes:['z','x','y']};
const periodic={type:'periodic',period:[2.5,null,2],scale:[.7,2,.51],axes:['z','x']};
const loop={type:'loop',period:.8,radius:.53,scale:.33};
const distance={type:'distance',point:[1,2,3],radius:.3};
const contact={type:'distance',paths:[[[0,0,0],[1,2,3],[3,1,-1]],[[1,0,0],[2,.1,1]]],radius:.1};
const mapping={plane:'xz',steps:[{type:'affine',scale:[.25,2],spin:.03,velocity:[-.5,.6]},{type:'conjugate'}]};
const cases=[
  2.5,x,y,z,time,noise,periodic,loop,distance,contact,{...contact,axes:'xz'},{...distance,axes:'xz'},
  {type:'namedNoise',stream:['terrain','detail'],axes:['x','y']},
  add(x,y,z,time,-1,mul(x,y,z)),mul(x,y,z,time,3),
  {type:'max',inputs:[x,y,z,0,.25]}, {type:'min',inputs:[x,0,z,y,time]},
  {type:'clamp',source:add(x,y),min:-2,max:.25},
  {type:'terrace',source:add(x,z,time),offset:-1,step:.2},
  {type:'terrace',source:x,transition:0},
  {type:'fbm',octaves:4,seed:19}, {type:'ridge',source:loop,octaves:3,offset:.8,feedback:1.2},
  {type:'billow',source:periodic,gain:.75,lacunarity:1.2},
  {type:'warp',source:add(distance,mul(x,y)),iterations:2},
  {type:'warp',source:loop,vector:[add(y,z),mul(x,time),periodic],iterations:3,strength:.06},
  {type:'coordinateMap',mapping,source:add(x,y,z,time)},
  {type:'mathMask',pattern:'rings',mapping,frequency:1.5,feather:.2,rate:.15},
  add({type:'terrace',source:{type:'ridge',source:periodic}},contact,mul(x,noise),.2),
  add(...Array.from({length:17},()=>add(...Array.from({length:10},(_,i)=>axis('x',i)))))
];
for(const [i,spec] of cases.entries()){
  const options={seed:i%2?89:4294967295};
  const a=reference(spec,options),b=compile(spec,options);
  assert.ok(Object.isFrozen(b));
  if(typeof b.spec==='object')assert.ok(Object.isFrozen(b.spec));
  assert.deepEqual(b.spec,a.spec);
  assert.equal(b.seed,a.seed);
  assert.deepEqual(Object.keys(b),Object.keys(a));
  const coordinates=[[0,0,0,0],[1,2,3,0],[-1,0,2,-.8],[.125,.5,1],[-1.03,.125,.9,1e-9],
    ...Array.from({length:32},()=>vec(4,3))];
  for(const point of coordinates){
    const label=i+' '+point.join(',');
    near(a(...point),b(...point),'value '+label,2e-9);
    near(a.sample(...point),b.sample(...point),'sample '+label,2e-9);
    near(a.gradient(...point),b.gradient(...point),'derivatives '+label,2e-9);
  }
}
const invalid=[
  null,{type:'unknown'}, {type:'constant',value:NaN}, {type:'axis',axis:'u'}, {type:'loop',period:0},
  {type:'simplex',scale:0}, {...noise,axes:['x','x']}, {...periodic,period:[1,2]},
  {...periodic,period:[1,2,1e9],scale:1e-8}, {type:'distance',point:[0,0]},
  {...distance,axes:'xy'}, {...distance,paths:[]}, {type:'distance',paths:[[[1,1,1],[1,1,1]]]},
  {type:'min',inputs:[0]}, {type:'clamp',source:0,min:1,max:1}, {type:'terrace',source:0,transition:1.1},
  {type:'warp',source:x,vector:[x,y]}, {type:'billow',octaves:13},
  {type:'coordinateMap',source:x,unused:0},{type:'mathMask',unknown:true}
];
const cycle=add(0);cycle.inputs.push(cycle);
invalid.push(cycle);
let deep=x;
for(let i=0;i<27;i++)deep={type:'clamp',source:deep};
invalid.push(deep);
function rejected(a,b){
  let failure;
  try{a();}catch(error){failure=error;}
  assert.ok(failure,'Expected original to reject invalid input');
  assert.throws(b,{name:failure.name,message:failure.message});
}
for(const spec of invalid)rejected(()=>reference(spec),()=>compile(spec));
for(const options of [{seed:-4294967296},{maxOperations:2},{maxOperations:65537}]){
  const spec={type:'warp',source:x};
  rejected(()=>reference(spec,options),()=>compile(spec,options));
}
for(const p of [[1,2],[0,0,NaN],[0,0,0,1e10],[1e9,0,0]]){
  const spec={type:'simplex',scale:1e-8};
  rejected(()=>reference(spec)(...p),()=>compile(spec)(...p));
}
const definition=add(x,1),saved=compile(definition);
definition.inputs[1]=2;
assert.equal(saved(2,3,4),3);
report();
