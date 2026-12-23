import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/sculpt.mjs';
import {installConstruction} from '../web/portscene-construction.mjs';

const {near,report}=suite('freeform sculpt');
const A={},N=original.KIT.procedural.freeformSculpt;
installConstruction({ink(name){assert.equal(name,'portscene_sculpt');return I;},
  provide(path,fn,{partial}){
    if(!path.startsWith('KIT.procedural.freeformSculpt.'))return;
    assert.equal(partial,false);
    A[path.split('.').at(-1)]=fn;
  }});
assert.equal(Object.keys(A).length,5);
function equal(fn){
  const a=fn(N),b=fn(A);
  assert.deepStrictEqual(b,a);
  near(a,b,'brush',0);
}
function fail(key,...args){
  let e;
  try{N[key](...args);}catch(error){e=error;}
  assert.ok(e);
  assert.throws(()=>A[key](...args),{name:e.name,message:e.message});
}
const size={unit:'pixels',radius:3};
equal(api=>api.radius(size,.25));
equal(api=>api.radius({unit:'world',radius:.4}));
fail('radius',size);
const brush={origin:[.2,-.3,.4],radius:.85,axes:[[1,.2,.3],[.05,1,.04],[-.25,.4,1.12]]};
for(const axis of ['x','y','z'])equal(api=>api.reflect(brush,{axis,at:.25}));
fail('reflect',brush,{axis:'w'});
const base=(x,y,z)=>x+y*z-.02;
for(const mode of N.modes){
  const delta=[.12,.09,-.03];
  const depth=['scrape','crease'].includes(mode)?.13:undefined;
  equal(api=>api.settings(mode,{size,delta:mode==='grab'?delta:undefined,depth,mirror:{axis:'z'}}));
  const stamps=[0,4,1.8,-.2,3.1].map(x=>({...brush,origin:[x,0,0],drag:mode==='grab'?delta:undefined}));
  const raw={mode,depth,strength:.63,stamps};
  equal(api=>{
    const {field,pull,...plan}=api.prepare(raw);
    const values=[];
    for(const conservative of [false,true]){
      const sample=field(base,conservative);
      for(const p of [[0,0,0],[.16,.02,.03],[.99,.14,-.2],[3.7,.4,-.1],[10,0,0]]){
        values.push(sample(...p));
        if(pull)values.push(pull(p),pull(p)===p);
      }
    }
    return {plan,values};
  });
  equal(api=>{
    const solid={bc:[0,1,2],br:.8,reach:.01,res:.2,mat:'clay',geometryBounds:{min:[-2,-2,-2],max:[1,1,1]},
      sourceLocal:p=>p,sample(visit){visit(this.res,0,0);}};
    const host={psd:(_,x,y,z)=>base(x,y,z),mapSurfaceState:(mat,pull)=>[mat,pull([0,0,0])],
      add({bc,br,sd,sourceLocal,geometryBounds,sample},mat,settings){
        const points=[];
        sample.call({res:.11},(...p)=>points.push(p));
        assert.equal(solid.res,.2);
        return {bc,br,geometryBounds,mat,settings,points,sd:sd(.1,0,.1),local:sourceLocal([.1,0,.1])};
      }};
    return api.solid(host,solid,api.prepare(raw),{tag:1});
  });
}

// A host sampling failure must restore the old resolution before unwinding.
for(const api of [N,A]){
  const host={psd:()=>1,add:row=>row};
  const base={bc:[0,0,0],br:1,reach:0,res:.3,sample(){throw Error('sampling failed');}};
  const program=api.prepare({mode:'flatten',stamps:[{...brush,axes:[[100,0,0],[0,100,0],[0,0,1]]}]});
  const primitive=api.solid(host,base,program);
  primitive.res=.01;
  assert.throws(()=>primitive.sample(()=>{}),/sampling failed/);
  assert.equal(base.res,.3);
  base.sample=()=>{};
  assert.throws(()=>primitive.sample(()=>{}),/surface sample budget/);
}
fail('settings','grab',{size});
fail('prepare',{mode:'grab',stamps:[brush]});
fail('prepare',{mode:'flatten',stamps:[{...brush,axes:Array(3).fill([1,0,0])}]});
report();
