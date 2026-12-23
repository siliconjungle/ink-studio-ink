import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as water} from '../build/portfield/water.mjs';
import {installWater} from '../web/portfield-water.mjs';
const {near,report}=suite('portfield-water');
const api={},P=original.KIT.procedural,ref=P.waterBodies;
const load=path=>path.split('.').reduce((v,k)=>v[k],original);
installWater({ink:()=>water,load,original:load,provide:(k,f)=>api[k.split('.').at(-1)]=f});
for(const options of [{},{optical:{}},{tint:[.1,.2,.3],deepTint:[0,.2,1],
  optical:{absorption:1.1,scattering:2.7,scatteringColor:'#0987ac',reflection:.22,depth:{scale:3}}},
  {reflection:{plane:'sea',detail:true,blur:3,proxy:{probe:'sky'}}},
  {sediment:{strength:.5},reflection:{plane:'lake',detail:{distance:[2,5]}}}]){
  near(ref.optics(options),api.optics(options));
  assert.ok(Object.isFrozen(api.optics(options).tint));
}
for(const opts of [{foam:-1},{reflection:{plane:''}},{optical:{absorption:50}},{reflection:{plane:'sea',proxy:{distance:[5,2]}}}])
  assert.throws(()=>ref.optics(opts),e=>{assert.throws(()=>api.optics(opts),{message:e.message});return true;});
const grid=(x,kind='water')=>P.verticalSpans.create({bounds:{min:[x,0,0],max:[x+1,4,1]},
  sample:()=>[{kind,min:1,max:2}]});
const a=grid(0),b=grid(2),dry=grid(5,'solid');
let left,right;
for(const tiles of [[a,dry],[a],[b,a],[a,b],[grid(0)],[],[]]){
  let w1,w2;
  const x=ref.sceneFromSpans(tiles,{previous:left,onWork:w=>w1=w});
  const y=api.sceneFromSpans(tiles,{previous:right,onWork:w=>w2=w});
  assert.equal(x===left,y===right);
  near(w1,w2);near(x.count,y.count);
  near(x.raySegments([.5,3,.5],[0,-1,0],5),y.raySegments([.5,3,.5],[0,-1,0],5));
  left=x;right=y;
}
assert.equal(api.sceneFromSpans([],{previous:left}),left);
report();
