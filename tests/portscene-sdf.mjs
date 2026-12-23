import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/core.mjs';
import {install} from '../web/portscene.mjs';
import {pathFields} from '../web/bridge.mjs';

const prefix='KIT.procedural.sceneGraph.';
const lookup=path=>pathFields(path).reduce((a,k)=>a[k],original);
const ref=lookup(prefix.slice(0,-1));
const {near,report,vec}=suite('scene graph analytic fields');
const functions=new Map(),tested=new Set();
let nativeReads=0;
const sceneGraph={...ref};
for(const key of ['sdfTags','sdfTagCatalog','sdfSampler']){
  sceneGraph[key]=(...args)=>{nativeReads++;return ref[key](...args);};
}
const KIT={...original.KIT,procedural:{...original.KIT.procedural,sceneGraph}};
install({ink:name=>{assert.equal(name,'portscene_core');return I;},load:lookup,
  original:path=>path==='KIT'?KIT:lookup(path),provide(path,fn,opts){
    if(!path.startsWith(prefix))return;
    assert.equal(typeof lookup(path),'function');
    assert.ok(!functions.has(path));
    functions.set(path,{fn,partial:!!opts?.partial});
  }});
function call(name,...args){
  const {fn,partial}=functions.get(prefix+name);
  assert.ok(partial,name);
  tested.add(name);
  return fn(...args);
}
function fail(name,...args){
  let error;
  try{lookup(prefix+name)(...args);}catch(e){error=e;}
  assert.ok(error,name);
  assert.throws(()=>call(name,...args),{name:error.name,message:error.message},name);
}
function field(a,b,label){
  assert.equal(Object.isFrozen(b),true);
  assert.deepEqual(b.bounds,a.bounds,label);
  assert.deepEqual(ref.sdfTagCatalog([b]),ref.sdfTagCatalog([a]),label+' native metadata');
  assert.deepEqual(call('sdfTagCatalog',[b],'default'),ref.sdfTagCatalog([a],'default'),label);
  const f=ref.sdfSampler(a,.5),g=call('sdfSampler',b,.5);
  const ta=ref.sdfTags(a,.5),tb=call('sdfTags',b,.5);
  assert.equal(!!ta,!!tb,label);
  for(const p of [[0,0,0],[.5,-.2,.3],[-.23,.2,.8],[1,1,1],...Array.from({length:9},()=>vec(3,1.8))]){
    const expected=f(...p);
    assert.deepEqual(b(...p,.5),expected,label+' direct sample');
    const value=g(...p);
    assert.deepEqual(value,expected,label+' '+p+' '+value+' vs '+expected);
    near(expected,value,label,0);
    if(ta){
      const left=ta(...p),right=tb(...p);
      assert.deepEqual(right,left,label);
      assert.equal(Object.isFrozen(right),Object.isFrozen(left),label);
      if(right.color)assert.ok(Object.isFrozen(right.color));
    }
  }
}
function create(name,...args){
  const a=ref[name](...args),b=call(name,...args);
  field(a,b,name);
  return b;
}
for(const kind of ['sphere','box','torus','capsule','cylinder']){
  create('shape',kind);
  create('shape',kind,{center:[-.3,.2,.45],rotation:[.23,.44,-1],round:.23});
}
const sphere=create('shape','sphere',{radius:1});
const block=create('shape','box',{round:.08,half:[.42,.57,.63]});
const a=create('tagSDF',sphere,{objectId:'A',materialId:'metal',color:'#802010'});
const b=create('tagSDF',block,{objectId:'B',materialId:'paint',color:[0,.5,1,1]});
const tagged=create('tagSDF',b,{objectId:'C'});
const moved=create('transformSDF',tagged,{position:[.1,.2,-.3],rotation:[.25,.8,.33],scale:[-2,1,.7]});
const bound=create('boundSDF',moved,{min:[-2,-2,-2],max:[2,2,2]});
const union=create('combineSDF',[a,bound]);
create('combineSDF',[union,b],{operation:'intersection'});
create('combineSDF',[a,b,block],{operation:'subtract'});
create('combineSDF',[a,block],{operation:'subtract'});
create('combineSDF',[block,b,a],{operation:'union'});
create('combineSDF',[b,block],{operation:'intersection'});
create('transformSDF',union,{scale:-1.5});
assert.deepEqual(call('sdfTagCatalog',[a,b,a,tagged],'B'),ref.sdfTagCatalog([a,b,a,tagged],'B'));
const tags=call('sdfTags',a);
assert.equal(tags(0,0,0),tags(.1,.2,.3));
for(const group of ['operations','sdfOperations']){
  const path=(key,method='run')=>group+'.sdf%2E'+key+'.'+method;
  for(const [key,input] of Object.entries({
    shape:{kind:'torus',options:{minor:.12}},primitive:{kind:'capsule',radius:.4,length:.7},
    bound:{source:a,min:[-3,-3,-3],max:[4,4,4]},transform:{source:b,position:[0,1,0],options:{position:[2,0,0]}},
    attributes:{source:a,materialId:'fur'},combine:{sources:[a,b],options:{operation:'union'}},
    boolean:{a,b,operation:'subtract'}
  })){
    const name=path(key);
    field(lookup(prefix+name)(input,{}).value,call(name,input,{}).value,name);
    fail(name,{},{});
  }
  for(const source of [a,union,sphere]){
    const name=path('sample'),input={source,position:[.1,.25,.3]};
    assert.deepEqual(call(name,input,{time:.75}),lookup(prefix+name)(input,{time:.75}));
  }
  fail(path('sample'),{source:sphere,position:[0,0,0]},{time:Infinity});
  for(const [key,spec,inputs] of [
    ['primitive',{},{kind:'sphere'}],['primitive',{inputs:{kind:{value:'box'}}},{kind:'box'}],
    ['primitive',{params:{kind:'torus'}},{kind:'torus'}],
    ['bound',{}, {source:a,min:[-2,-2,-2],max:[2,2,2]}],
    ['bound',{inputs:{bounds:null}},{source:b,bounds:sphere.bounds}],
    ['attributes',{},{source:b,materialId:'red'}],['attributes',{params:{color:null}},{source:a,color:'#2845ff'}],
    ['transform',{params:{scale:0}},{source:a,options:{scale:1},scale:2,position:[3,0,0]}]
  ]){
    const name=path(key,'specialize');
    const {run,...meta}=lookup(prefix+name)(spec),{run:other,...actual}=call(name,spec);
    assert.deepEqual(actual,meta,name);
    field(run(inputs,{}).value,other(inputs,{}).value,name);
  }
  fail(path('primitive','specialize'),{inputs:{kind:{node:'dynamic'}}});
}
assert.equal(nativeReads,0,'small field queries must use the Ink evaluation plan');
for(const [name,args] of Object.entries({shape:['bad'],tagSDF:[sphere,{color:[1,1,1,0]}],
  boundSDF:[a,{}],transformSDF:[b,{scale:0}],combineSDF:[[],{}],sdfSampler:[a,NaN]}))fail(name,...args);
// Foreign fields and large graphs must retain the pinned sampler and its work accounting.
const foreign=ref.tagSDF(ref.shape('cylinder'),{objectId:'foreign'});
field(foreign,foreign,'foreign');
const repeated=call('repeatSDF',a,{count:[6,1,1]});
field(ref.repeatSDF(a,{count:[6,1,1]}),repeated,'brick');
assert.ok(nativeReads>0);
const external={sample(x,y,z,t){return {value:x+y+z+t};},bounds:sphere.bounds};
assert.equal(call('sdfSampler',external,1)(1,2,3),7);
assert.equal(call('sdfTags',external),null);
assert.deepEqual(call('sdfTagCatalog',[a,external]),ref.sdfTagCatalog([a,external]));
assert.equal(tested.size,33);
report();
export {tested as testedFields};
