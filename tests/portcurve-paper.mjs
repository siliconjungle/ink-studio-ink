import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as paper} from '../build/portcurve/paper.mjs';
import {installPaper} from '../web/portcurve.mjs';

const {near,report,vec}=suite('cut paper, distance queries, relief and baked shadows');
const ref=original.KIT.paper,api={},seen=new Set();
installPaper({ink:k=>{assert.equal(k,'portcurve_paper');return paper;},
  load:key=>key.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){
    assert(path.startsWith('KIT.paper.'));
    const k=path.split('.').pop();
    assert(!api[k]);
    assert.equal(fn.length,ref[k].length);
    api[k]=fn;
  }});
function check(k,...args){
  near(ref[k](...args),api[k](...args),k,0);
  seen.add(k);
}
const square=r=>[[-r,-r],[r,-r],[r,r],[-r,r]];
const layers=[{id:'base',profile:square(2),color:'#ff4400',thickness:0},
  {rings:[square(1).reverse(),square(.4)],color:[33,81,119],depth:.35,rotation:[.2,.15,0]},
  {profile:[[-.5,0],[.5,0],[0,1],[-.5,0]],position:[.2,-.3,.4],thickness:.2}];
const bounds={min:[-2,-2],max:[2,2]},cell=.25;
check('finish');
check('finish',{grain:0,seed:0,fibers:.1,scale:2});
check('stack',layers);
check('stack',layers,{gap:.25,thickness:.12});
check('cut',()=>1,{bounds,cell});
check('cut',(x,y)=>Math.hypot(x,y)-.87,{bounds,cell});
check('relief',(x,y)=>1.1-Math.hypot(x,y),{bounds,cell,levels:[.1,.5],gap:.25});
const a=ref.stack(layers),b=api.stack(layers);
assert(Object.isFrozen(b));
for(const [u,v] of [[a,b],[JSON.parse(JSON.stringify(a)),JSON.parse(JSON.stringify(b))]]){
  const f=ref.sdf(u),g=api.sdf(v);
  for(let i=0;i<80;i++){
    const p=vec(3,1.6);
    near(f(...p),g(...p),'sdf',0);
    const d=vec(3);
    near(ref.raycast(u,p,d),api.raycast(v,p,d),'raycast',0);
  }
  for(const opts of [{texel:.25,samples:3},{enabled:false},{texel:.18,softness:0,light:[0,0,1]}])
    near(ref.shadows(u,opts),api.shadows(v,opts),'shadows',0);
}
for(const k of ['raycast','sdf','shadows'])seen.add(k);
for(const [k,...args] of [['finish',{seed:-1}],['cut',()=>-1,{bounds,cell,maxVertices:2}],
  ['relief',()=>1,{levels:[1,0]}],['stack',[]],['raycast',a,[0,0,0],[0,0,0]],['sdf',{}],
  ['shadows',a,{texel:.02,maxPixels:1}]]){
  assert.throws(()=>ref[k](...args),e=>{assert.throws(()=>api[k](...args),{message:e.message});return true;});
}
for(const draw of [
  {paint:'native',texture:false,shadowStep:1.3,shadowSamples:2},
  {paint:'atlas',texture:{grain:.34,fibers:.13,seed:4294967295},texel:.35,shadowSamples:2},
  {paint:'atlas',texture:false,shadowStrength:0,texel:.45}
]){
  function render(lib,plan){
    const builder=original.makeBuilder(1,[0x998877,0x110033]);
    const batch=lib.draw(builder,plan,draw);
    return [batch,builder.count()];
  }
  assert.deepEqual(render(api,b),render(ref,a));
  assert.deepEqual(api.world(b,{draw,background:[36,21,225],camera:{dist:7}}),
    ref.world(a,{draw,background:[36,21,225],camera:{dist:7}}));
}
for(const opts of [{paint:'invalid'},{paint:'native',maxMarks:1}])
  assert.throws(()=>ref.world(a,{draw:opts}),e=>{assert.throws(()=>api.world(b,{draw:opts}),{message:e.message});return true;});
seen.add('draw');
seen.add('world');
assert.equal(seen.size,9);
assert.deepEqual(seen,new Set(Object.keys(api)));
report();
