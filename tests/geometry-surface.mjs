import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {surfaces} from '../web/geometry-surface.mjs';
import {texturedSurface} from '../web/geometry-grid.mjs';
import {transforms} from '../web/geometry-spatial.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as g} from '../build/geometry/grid.mjs';
import {functions as s} from '../build/geometry/surface.mjs';
import {functions as t} from '../build/geometry/spatial.mjs';

const {calls,near,number,random,vec,report}=suite('Surface carriers, lifted joins, textured grids and attachments');
const J=original.KIT.procedural,K=math(m),T=transforms(t,K.M);
const A=original.TexturedSurface,B=texturedSurface(g,K.V);
const C=J.surface,{api:D}=surfaces(s,K,T,J.data,B.grid);
function checkGrid(a,b,tag){
  assert.strictEqual(B.validate(b),b);
  for(const key of ['points','uvs','triangles','segments','bounds'])near(a[key],b[key],tag+' '+key,0);
  for(let i=0;i<40;i++){
    const u=i%5?random():i%2,v=i%3?random():i%2;
    near(a.sample(u,v),b.sample(u,v),tag+' sample');
    if(a.height){
      const p=vec(2,7);
      near(a.height(...p),b.height(...p),tag+' height',0);
    }
  }
}
for(const flip of [true,false]){
  const options={segments:[71,61],point:(u,v)=>[u,Math.sin(v*12)*u,u*u-v],flip};
  checkGrid(A.grid(options),B.grid(options),'grid');
  for(const height of [Float32Array.from(vec(120)),(x,z)=>Math.sin(x)*z]){
    const params={height,segments:[9,11],bounds:[-3,4,-4,5]};
    checkGrid(A.heightfield(params),B.heightfield(params),'heightfield');
  }
  const path={length:5,at:t=>({p:[t,t*t,Math.sin(t)],tan:[1,2*t,Math.cos(t)]})};
  const sweep={path,segments:21,closed:flip,profile:[[-1,0],[0,1],[1,0],[0,-1],[-1,0]]};
  checkGrid(A.sweep(sweep),B.sweep(sweep),'sweep');
}
for(const u of ['open','periodic','flip-v'])for(const v of ['open','periodic']){
  const a=C.topology({u,v}),b=D.topology({u,v});
  const check=calls(a,b);
  for(let i=0;i<160;i++){
    const point=()=>[a.periodicU?number(4):random(),a.periodicV?number(4):random()];
    const p=point();
    check('contains',p);check('canonical',p);check('orientationAt',i-80);
    check('liftNear',p,point(),[.1+random(),.1+random()]);
  }
}
const pose=T.local({rotation:[-.5,.3,.9],scale:[-1,2,1.7],position:[-.2,.1,2]});
const common={id:'layer',origin:[.1,-.2,.5]};
const descriptors=[
  ['plane',{...common,u:[1,.2,-.3],v:[.2,2,.55]}],
  ['cylinder',{...common,radius:1,height:1.5}],
  ['cylinder',{...common,radii:[2,.85],height:1.7,axis:[-.1,.6,.3],reference:[1,.05,.4]}],
  ['cylinder',{...common,radii:[.8,1.7],height:2.4,sweep:4.9,startAngle:.45}],
  ['mobius',{...common,halfTwists:-3}],['kleinBottle',{}],['helicoid',{pitch:-1.4}],['catenoid',{}]
];
for(const [kind,opts] of descriptors){
  const old=C[kind](opts),now=D[kind](opts);
  for(const [a,b] of [[old,now],[C.transform(old,pose),D.transform(now,pose)]]){
    const label=kind+' '+a.kind;
    assert.deepEqual(Object.keys(b).sort(),Object.keys(a).sort(),label);
    assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.data)&&Object.isFrozen(b.bounds));
    for(const key of ['id','kind','data','bounds','periodicU','periodicV'])near(a[key],b[key],label+' '+key);
    if(a.mesh)checkGrid(a.mesh({segments:[23,8]}),b.mesh({segments:[23,8]}),label);
    const check=calls(a,b);
    for(let i=0;i<128;i++){
      const at=[a.periodicU?number(5):random(),a.periodicV?number(5):random()];
      check('sample',at);check('samplePointNormal',at);
      const p=vec(3,2);
      if(a.planePoint)check('planePoint',at);
      if(a.project)check('project',p);
      if(a.closest)near(a.closest(p),b.closest(p),label+' closest',1e-9);
      if(a.raycast){
        const hit=a.sample([random(),random()]);
        check('raycast',p,vec(),6);
        check('raycast',J.transforms.point({R:K.M.id(),t:hit.n},hit.p),K.V.mul(hit.n,-1),10);
      }
    }
  }
}
for(const op of [s=>s.plane({}),s=>s.plane({...common,u:[1,0,0],v:[2,0,0]}),s=>s.cylinder(common),
  s=>s.cylinder({...common,height:2,radius:1,axis:[1,0,0]}),s=>s.topology({u:'flip-u'}),
  s=>s.mobius({halfTwists:2}),s=>s.helicoid({pitch:0}),s=>s.catenoid({radius:1e-5,height:1e4}),
  s=>s.mobius().sample([2,-1]),s=>s.kleinBottle().topology.liftNear([.3,.2],[0,2],[2,-1])]){
  assert.throws(()=>op(C),e=>{assert.throws(()=>op(D),{name:e.name,message:e.message});return true;});
}
for(const api of [A,B]){
  assert.throws(()=>api.validate({points:[1],uvs:[],triangles:[]}),/valid triangle/);
  assert.throws(()=>api.grid({point:()=>[Infinity,0,0]}),/finite XYZ/);
  assert.throws(()=>api.grid({point:()=>[0,0,0],segments:[1024,1024]}),/triangle budget/);
  assert.throws(()=>api.heightfield({bounds:[0,1,0,1],height:[1]}),/dimensions/);
}
report();
