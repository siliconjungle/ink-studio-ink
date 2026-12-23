import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/water.mjs';
import {waterBoundaries} from '../web/portsocial-water.mjs';
const K=original.KIT,ref=K.world.waterBoundaries,port=waterBoundaries(I,K),s=suite('water boundaries');
const bounds={min:[0,0],max:[4,6]},fields={river:'stream/head'};
const grid={width:4,height:3,origin:[0,0],dx:1,dz:2,point:i=>[i%4+.5,Math.floor(i/4)*2+1]};
function run(fn){try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}}
function compare(label,fn){
  const a=run(()=>fn(ref)),b=run(()=>fn(port));
  assert.deepStrictEqual(b,a,label);s.near(a,b,label,0);return b.value;
}
function history(api,direction,side,axis){
  const rules={a:{kind:'source',rate:.4,bounds},b:{kind:'sink',rate:.1,bounds},
    c:{kind:'wall',axis,bounds:{min:[1,1],max:[3,5]}},d:{kind:'open',side,opening:.25,bounds},
    e:{kind:'open',side,opening:.75,bounds},f:{kind:'exchange',field:'river',direction,rate:.8,bounds},
    g:{kind:'exchange',field:'river',direction,rate:.2,bounds}};
  const service=api.create(rules,fields,grid),state=service.initial(),events=[],reads=[];
  service.checkFields({field:()=>({type:'number',units:'world',spatial:{space:'world'}})});
  const ctx={emit:(...args)=>events.push(args),query:{probe(name,at){
    reads.push([name,at]);return at[0]>3?{status:'missing'}:{status:'ok',value:at[2]/2};
  }}};
  const {flows,solver,wall,walls}=service.start(state,ctx);
  const cells=Array.from({length:12},(_,i)=>{
    const changes=[],edges=[0,1,2,3].map(side=>{
      const opening=solver.edge(i,side);
      if(opening)solver.export(i,side,.25);
      return opening;
    });
    for(const depth of [0,1,3])solver.apply(i,.5,.1,depth,value=>{changes.push(value);return value*.8;});
    return {changes,edges,wall:[wall(i,0),wall(i,1)],active:solver.cell(i)};
  });
  const saved={rules,flows};
  service.validate(saved);
  const edited=service.set(saved,{id:'a',rule:{...rules.a,enabled:false}},ctx);
  const removed=service.set(edited,{id:'e',rule:null},ctx);
  return {walls,cells,reads,events,saved,report:service.report(saved),next:service.report(removed)};
}
for(const side of ['x-min','x-max','z-min','z-max'])for(const direction of ['both','in','out'])
  for(const axis of ['x','z'])assert.ok(compare('flow',api=>history(api,direction,side,axis)));
for(const rule of [null,{}, {kind:'sink',rate:-1,bounds},{kind:'open',side:'bad',bounds},
  {kind:'wall',axis:'z',bounds:{min:[10,10],max:[11,11]}},{kind:'exchange',rate:1,field:'bad',bounds}]){
  compare('invalid action',api=>api.create({},fields,grid).checkAction({id:'x',rule}));
}
s.report();
