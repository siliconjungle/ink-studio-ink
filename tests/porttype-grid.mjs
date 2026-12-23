import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/porttype/grid.mjs';
import {installGrid} from '../web/porttype-grid.mjs';
const get=path=>path.split('.').reduce((v,k)=>v[k],original);
const ports={},before=original.KIT.glyphGrid,{near,report}=suite('glyph grid');
installGrid({ink:name=>{assert.equal(name,'porttype_grid');return I;},original:get,load:get,
  provide(path,fn){assert.equal(typeof get(path),'function');ports[path.slice(14)]=fn;}});
assert.equal(Object.keys(ports).length,13);
function invalid(a,b,...args){
  let err;
  try{a(...args);}catch(e){err=e;}
  assert.ok(err);
  assert.throws(()=>b(...args),{name:err.name,message:err.message});
}
const table=Uint8Array.from({length:16},(_,i)=>15-i);
for(const [key,arg] of [['life'],['elementary',177],['rule30'],['rule90'],['rule110'],['cyclic',{states:5}],
    ['briansBrain'],['excitable',{threshold:2,recovery:3,refractory:3}],['blockGas'],['blockRotate',3],['margolus',table]]){
  const a=before.rules[key](arg),b=ports['rules.'+key](arg);
  const line=key==='elementary'||key.startsWith('rule');
  if(typeof a==='function')near(a({state:0,neighbors:[1,0]}),b({state:0,neighbors:[1,0]}));
  else near(a,b);
  for(const boundary of ['empty','wrap']){
    const spec={width:8,height:line?undefined:6,seed:37,boundary,initial:({random})=>+(random()>.5)};
    const left=before.create({...spec,rule:a}),right=ports.create({...spec,rule:b});
    near(left.snapshot(),right.snapshot());
    for(const obj of [left,right])obj.edit([{x:0,y:0,locked:true},{x:2,y:0,blocked:true}]);
    for(let i=0;i<6;i++){
      near(left.step(),right.step());
      near(left.snapshot(),right.snapshot(),key);
    }
    if(a.type==='margolus'){
      near(left.back(5),right.back(5));
      near(left.snapshot(),right.snapshot());
    }
    near(left.revision,right.revision);
  }
}
for(const [name,arg] of [['life',{birth:[33]}],['elementary',-1],['cyclic',{states:1}],['briansBrain',{birth:0}],
  ['excitable',{threshold:0}],['blockRotate',4],['margolus',new Uint8Array(16)]])
  invalid(before.rules[name],ports['rules.'+name],arg);
for(const lattice of ['hex','voxel','square']){
  const size=lattice==='voxel'?36:12;
  const spec={width:4,height:3,depth:size/12,lattice,states:3,boundary:'wrap',seed:10,
    patterns:[Array.from({length:size},(_,i)=>i%3),new Uint8Array(size).fill(2)],
    rule:({neighbors,random})=>(neighbors[0]+Math.floor(random()*3))%3};
  const a=before.create(spec),b=ports.create(spec);
  for(const grid of [a,b]){
    grid.step(3);
    grid.recall(2,{fraction:.8,temperature:.4});
    grid.recall();
  }
  near(a.position(1,2),b.position(1,2));
  near(a.slice(),b.slice());
  near(a.snapshot(),b.snapshot());
  invalid(a.get,b.get,10);
}
invalid(before.create,ports.create,{width:0});
for(const mode of ['pixel','glyph']){
  const options={mode,tiles:[null,{color:'#2380ff60',background:'#400000',...(mode==='glyph'?{glyph:'A'}:{})}]};
  const a=before.paint(options),b=ports.paint(options);
  const frame={width:2,height:2,cells:[0,1,1,0],states:2};
  near(a.raster(frame,{scale:2}),b.raster(frame,{scale:2}));
  const run=obj=>{
    const points=[];
    const result=obj.emit(frame,{point:(...args)=>points.push(args)},{background:true,maxSplats:5});
    return {points,result};
  };
  near(run(a),run(b));
  invalid(a.raster,b.raster,frame,{scale:0});
}
invalid(before.paint,ports.paint,{tiles:[]});
for(const states of [2,5,13]){
  const patterns=Array.from({length:5},(_,j)=>({
    cells:Uint8Array.from({length:63},(_,i)=>(i*j+j+7)%states),weight:j/4
  }));
  const options={width:9,height:7,states,seed:-127,initial:({random})=>Math.floor(random()*states),patterns};
  const a=before.create(options),b=ports.create(options);
  const changes=[{x:0,y:1,locked:true},{x:1,y:1,blocked:true},{x:5,y:2,locked:true,state:1}];
  a.edit(changes);b.edit(changes);
  for(const temperature of [0,.05,.81,1]){
    const params={fraction:.73,temperature};
    near(a.recall(4,params),b.recall(4,params));
    near(a.snapshot(),b.snapshot(),'weighted recall');
  }
  const locks=Array.from({length:63},(_,i)=>({x:i%9,y:Math.floor(i/9),locked:true}));
  a.edit(locks);b.edit(locks);
  a.recall();b.recall();
  near(a.snapshot(),b.snapshot(),'no editable cells');
}
report();
