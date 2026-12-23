import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as tiles} from '../build/portfield/tiles.mjs';
import {functions as solver} from '../build/portfield/solver.mjs';
import {functions as sample} from '../build/portfield/sample.mjs';
import {functions as patterns} from '../build/portfield/pattern.mjs';
import {installTiles} from '../web/portfield-tiles.mjs';
const {near,report}=suite('portfield-tiles');
const P=original.KIT.procedural,ref=P.tiles,api={};
const modules={portfield_pattern:patterns,portfield_tiles:tiles,portfield_solver:solver,portfield_sample:sample};
installTiles({ink:key=>modules[key],provide:(path,fn)=>api[path.split('.').at(-1)]=fn});
const labels=[0,1],directions=['north','east','south','west'];
const set=Array.from({length:16},(_,i)=>({id:'T'+i,weight:i+1,
  sockets:Object.fromEntries(directions.map((side,j)=>[side,(i>>j)&1]))}));
const pair=[{id:'L',sockets:{east:true,west:false}},{id:'R',sockets:{east:false,west:true}}];
function compare(key,defs,opts,settings){
  function run(system){
    const model=system.compile(defs,settings);
    if(key==='compile')return model;
    return system[key](model,opts);
  }
  let expected;
  try{expected=run(ref);}catch(e){assert.throws(()=>run(api),{message:e.message,name:e.name});return;}
  const actual=run(api);
  assert.equal(Object.isFrozen(actual),true);
  const {at,...before}=expected,{at:after,...value}=actual;
  assert.deepEqual(value,before,JSON.stringify(opts));near(before,value);
  if(at)for(const [x,z] of [[0,0],[1,2],[-1,1],[2,1.5],opts.origin??[3,2]])near(at(x,z),after(x,z));
}
const size={width:5,height:4};
for(const defs of [[],set,[...set,set[0]],[{id:'a',weight:0}],[{id:'x',sockets:{bad:1}}]])compare('compile',defs,{});
for(const defs of [pair,set,[{id:'none'}],set.slice(2,8)])for(const opts of [
  {},{mask:(x,z)=>(x+z)%3!==0},{wrap:true},{wrap:[true,false],width:1},{maxWork:1},
  {ports:[{x:0,z:0,direction:'north',socket:1}]},{boundary:{west:0,east:0}},
  {pins:[{x:1,z:1,tile:defs[0].id}]},{pins:[{x:0,z:0,tiles:['missing']}]},
  {wrap:true,maxBacktracks:0},{ports:[{x:8,z:0}]},{mask:()=>false},{seed:-34}
])compare('solve',defs,{...size,...opts});
for(const count of [64,65,128,129,192,193,256]){
  const defs=Array.from({length:count},(_,i)=>({id:'x'+i}));
  compare('solve',defs,{width:2,height:1,pins:[{x:0,z:0,tile:defs.at(-1).id}]});
}
compare('solve',pair,size,{matches:(a,b,side)=>side==='north'||side==='south'||a!==b});
for(const defs of [set,pair,[...set,{...set[0],id:'extra',weight:3}]]){
  for(const origin of [[0,0],[-101,236],[999999999,-1000000000]])compare('wang',defs,{...size,origin,labels,seed:42});
}
compare('wang',set,{...size,labels:[0,0]});
for(const options of [{...size,mode:'wang',labels},{...size,wrap:true},{...size,maxWork:1}]){
  near(P.generator.tiles(set,options),api.tiles(set,options));
  const p={definitions:set,options},ctx={seed:23};
  near(P.generator.operations['proc.tiles'].run(p,ctx),api.run(p,ctx));
}
assert.throws(()=>api.tiles(set,{mode:'no'}),RangeError);
function both(run){
  let first;
  try{first=run(ref);}catch(e){assert.throws(()=>run(api),{name:e.name,message:e.message});return;}
  const second=run(api);
  const {at,...left}=first,{at:after,...right}=second;
  assert.deepEqual(left,right);near(left,right);
  if(at)for(const [x,z] of [[0,0],[4,3],[-1,-1]])near(at(x,z),after(x,z));
}
for(const swatch of [['ababa','babab','ababa'],[[1,false],[null,'x']],['abc','bba','cac'],['a']]){
  for(const options of [{},{periodic:true,symmetry:true},{periodic:true,size:3},{maxPatterns:1}]){
    both(t=>t.learn(swatch,options));
    for(const output of [{},{wrap:true},{wrap:[true,false],pins:[{x:4,z:3,value:'b'}]},
      {pins:[{x:1,z:1,value:88}]},{maxWork:1}]){
      both(t=>t.overlap(t.learn(swatch,options),{...size,...output}));
    }
  }
}
for(const template of [()=>null,()=>['T1',null,['T2','T3'],null],()=>['bad'],()=>['T1','T1','T1','T1']]){
  const coarse={status:'ok',width:2,height:2,tiles:['A','B',null,'A']};
  both(t=>t.refine(coarse,t.compile(set),{template,mask:(x,z)=>x+z!==3}));
}
for(const seed of [0,1,7,18,32])for(const maxWork of [2,17,64,150,500,2500000]){
  compare('solve',set.slice(seed%5,10+seed%6),{...size,seed,maxWork,wrap:seed%2===1});
}
report();
