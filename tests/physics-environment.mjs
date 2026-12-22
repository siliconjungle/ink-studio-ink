import assert from 'node:assert/strict';
import {KIT,suite,benchmark} from './physics-reference.mjs';
import {math} from '../web/geometry.mjs';
import {functions as numeric} from '../build/geometry/math.mjs';
import {functions} from '../build/physics/environment.mjs';
import {environment} from '../web/physics-environment.mjs';

const {near,report,calls,number,random,vec}=suite('physics-environment');
const systems=[KIT.procedural.environmentFields,environment(functions,{...math(numeric),procedural:KIT.procedural})];
const E=calls(...systems),C=calls(...systems.map(s=>s.coating));
const coat={depth:.14,bias:.19,variation:.71,retention:{soil:.9,leaf:.68}};
const light={p:[.7,.1,-.34],intensity:.79,radius:1.9};
for(let i=0;i<360;i++){
  const p=vec(3,4),q=vec(3,4),normal=vec(),load=random(),texture=random(),covariance=[.01,.002,0,.002,.018,.001,0,.001,.011];
  const fog={height:.2+random()*8,cling:random(),density:random()};
  E('evaluate',{hour:random()*24,rate:number(20),latitude:number(89),declination:number(86),north:number(720),fog,coating:coat},i*110);
  E('opticalDepth',p,q,fog);E('scatter',p,q,light,fog);
  E('deposition',{normal,load,texture,shelter:.31});
  const amount=C('amount',{normal,load,texture,material:'leaf'},coat);
  C('thickness',amount,coat);C('color',[.27,.13,.21],amount,coat);
  C('shape',{point:p,normal,covariance,amount},coat);
}
for(const api of systems){
  assert.throws(()=>api.evaluate({latitude:100}),/clock/);
  assert.throws(()=>api.coating.profile({retention:{leaf:2}}),/retention/);
  assert.throws(()=>api.deposition({normal:[0,0,0],load:1}),/Deposition/);
  assert.ok(Object.isFrozen(api.evaluate({})));
}
report();
benchmark('seasonal light',k=>systems[k],(f,i)=>f.evaluate({rate:1.3},i),170);
benchmark('volumetric fog',k=>systems[k],(f,i)=>f.scatter([-.4,i*.001,1],[1,0,0],light),320);
benchmark('surface coatings',k=>systems[k].coating,(f,i)=>f.amount({normal:[0,1,0],load:i/400},coat),370);
