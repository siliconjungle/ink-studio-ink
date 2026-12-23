import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {potentialFields} from '../web/geometry-potential.mjs';
import {gridDomains} from '../web/geometry-domain.mjs';
import {fieldViews} from '../web/geometry-views.mjs';
import {contours} from '../web/geometry-contours.mjs';
import {functions as I} from '../build/geometry/potential.mjs';
import {functions as C} from '../build/geometry/constraints.mjs';
import {functions as G} from '../build/geometry/domain.mjs';
import {functions as V} from '../build/geometry/views.mjs';
import {functions as M} from '../build/geometry/contours.mjs';

const {near,report,random,number}=suite('Masked Laplace fields, mixed boundary conditions and deterministic PCG residuals');
const P=original.KIT.procedural,A=P.fields.potential;
const views=fieldViews(V,P.data,()=>contours(M,P.data).march,original.KIT.fieldViews);
const B=potentialFields(I,C,gridDomains(G,P.data).gridDomain,key=>views[key.split('.').at(-1)]);
function compare(spec,configure){
  const a=A(spec),b=B(spec);
  near(a.bounds,b.bounds,'bounds',0);
  assert.ok(Object.isFrozen(b));
  function solve(api,log,initial){
    const settings=configure(log);
    return api.solve({...settings,initial});
  }
  let left,right;
  for(let pass=0;pass<2;pass++){
    const first=[],second=[];
    left=solve(a,first,left);
    right=solve(b,second,right);
    near(first,second,'boundary and pin order',0);
    near(left.stats,right.stats,'solver stats',0);
    near(left.channels,right.channels,'channels',0);
    assert.equal(right.frame(),right);
    assert.ok(Object.isFrozen(right.stats));
    const before=right.mask();
    right.mask().fill(0);
    near(before,right.mask(),'mask copy',0);
    near(left.mask(),right.mask(),'open',0);
    const [x,z]=a.bounds.min,[u,v]=a.bounds.max;
    const probes=[a.bounds.min,a.bounds.max,[x,v],[u,z],[NaN,z],[x-1,z+1],
      ...Array.from({length:15},()=>[x+(u-x)*random(),z+(v-z)*random()])];
    for(const channel of left.channels){
      const expected=left.data(channel),actual=right.data(channel);
      near(expected,actual,channel,0);
      assert.deepEqual(actual,expected);
      actual.fill(23);
      assert.deepEqual(right.data(channel),expected);
      const source=left.source(channel),target=right.source(channel);
      for(const [a,b] of probes){
        near(left.contains(a,b),right.contains(a,b),'inside',0);
        near(left.sample(channel,a,b),right.sample(channel,a,b),'interpolation',0);
        if(Number.isFinite(a))near(source.sample(a,0,b),target.sample(a,0,b),'view',0);
      }
    }
  }
  return {left,right};
}
const simple={width:13,height:9,cell:.25};
const boundary=log=>({boundary:{xMin:(x,z,i)=>{log.push([x,z,i]);return 2*z;},xMax:3,zMin:'insulate',
  zMax:(x,z,i)=>{log.push([i,x,z]);return i%2?null:-1;}},pin:(x,z,i)=>{log.push([i,x,z]);return i===16?.7:null;}});
const {left,right}=compare(simple,boundary);
const options={levels:[0,.1,.5,1,2],cell:.15};
near(left.contours(options),right.contours(options),'contour integration',0);
const projection={bounds:{min:[0,0,0],max:[1,1,1]},project:([x,y])=>[x,y],
  vectorToWorld:([x,y],p)=>[x,y,p[2]],units:'m/s'};
near(left.source('flow',projection).sample(.2,.4,.8),right.source('flow',projection).sample(.2,.4,.8),'projection',0);
compare({width:1,height:1},boundary);
compare({width:1,height:18,cell:[.03,.22],origin:[-1,-2]},boundary);
compare({...simple,mask:(x,z,i)=>i%13!==6&&i%13!==9},()=>({pins:[{at:[.1,.1],value:.5},
  {at:[1.3,1.3],radius:.29,value:-1}],floating:-.1}));
compare(simple,()=>({floating:2}));
compare(simple,()=>({pin:()=>-0}));
compare({...simple,cell:[1e-5,1e4]},()=>({boundary:{xMin:0,xMax:1},tolerance:1e-16,maxIterations:16}));
compare({...simple,mask:(x,z,i)=>i%3!==1},()=>({boundary:{zMin:2,zMax:-1},maxWork:1}));
compare({width:49,height:43,cell:.1},()=>({boundary:{xMin:-1,xMax:1},maxIterations:4}));
for(let t=0;t<8;t++){
  const mask=Array.from({length:169},()=>random()>.25),max=number();
  compare({...simple,mask:(x,z,i)=>mask[i]},()=>({maxIterations:7+t,maxWork:1200,boundary:{zMin:-.3,zMax:max}}));
}

function invalid(run){
  let expected;
  try{run(A);}catch(e){expected=e;}
  assert.ok(expected);
  assert.throws(()=>run(B),e=>e.name===expected.name&&e.message===expected.message);
}
for(const settings of [{pins:[{}]},{pins:[{at:[1,1],radius:.01,value:1}]},{pins:[{at:[-1,-1],value:1}]},
  {pins:[{at:[0,0],value:0},{at:[.1,.1],value:1},{}]},{boundary:{yMax:1}},{boundary:{xMin:()=>NaN}},
  {pin:()=>Infinity},{maxIterations:0},{tolerance:0},{maxWork:64000001}])
  invalid(api=>api(simple).solve(settings));
invalid(api=>api({...simple,mask:()=>false}));
invalid(api=>api(simple).solve({initial:api(simple).solve()}));
invalid(api=>api(simple).solve().source('potential',{vectorToWorld:()=>[]}));
invalid(api=>api(simple).solve().sample('unknown',0,0));
report();
