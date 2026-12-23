import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {octree} from '../web/geometry-octree.mjs';
import {hermite} from '../web/geometry-hermite.mjs';
import {spatial} from '../web/geometry-spatial.mjs';
import {functions as I} from '../build/geometry/octree.mjs';
import {functions as H} from '../build/geometry/hermite.mjs';
import {functions as S} from '../build/geometry/spatial.mjs';

const {near,vec,report}=suite('Signed octrees, adaptive control, balance, trilinear lookup and shared leaves');
const P=original.KIT.procedural,A=P.geometry.octree,B=octree(I,hermite(H),P.data,spatial(S));
const bounds={min:[-1,-1,-1],max:[1,1,1]},sphere=(x,y,z)=>Math.hypot(x,y,z)-.71;
function compare(sdf,options,box=bounds){
  function sample(api){
    const calls=[];
    const field=(...p)=>{calls.push(p);return sdf(...p);};
    const normal=options.normal&&((...p)=>{calls.push(['n',...p]);return options.normal(...p);});
    const surfaceDepth=options.surfaceDepth&&((p,info)=>{
      calls.push(['control',p,info]);return options.surfaceDepth(p,info);
    });
    const tree=api(field,box,{...options,normal,surfaceDepth});
    assert.ok(Object.isFrozen(tree)&&Object.isFrozen(tree.root)&&Object.isFrozen(tree.leaves));
    assert.equal(tree.grid.field,field);
    const {lookup,at,grid,...state}=tree;
    assert.equal(grid.normal,normal);
    return {calls,state,grid,lookup,at};
  }
  const a=sample(A),b=sample(B);
  near(a.calls,b.calls,'field order',0);
  near(a.state,b.state,'tree');
  near(a.grid.zero,b.grid.zero,'quantum',0);
  const e=b.state.edge;
  for(const q of [[0,0,0],[e,e,e],[e,0,0],[-1,0,0],[e/2,e/2,e/2],[e-.25,e-.5,e-.75]]){
    near(a.grid.world(q),b.grid.world(q),'grid world',0);
    near(a.grid.find(...q)?.key,b.grid.find(...q)?.key,'leaf');
  }
  for(const leaf of b.state.leaves){
    assert.equal(b.grid.find(...leaf.origin),leaf);
    assert.equal(Object.isFrozen(leaf),true);
  }
  for(const p of [box.min,box.max,[0,0,0],[Infinity,0,0],[0,NaN,0],...Array.from({length:96},()=>vec(3,1.2))]){
    near(a.lookup(...p)?.key,b.lookup(...p)?.key,'lookup');
    near(a.at(...p),b.at(...p),'interpolated');
  }
  return b.state;
}
compare(()=>1e3,{minDepth:0,maxDepth:9});
compare(sphere,{maxDepth:3,iso:.023});
compare(sphere,{maxDepth:3,iso:.04,normal:(x,y,z)=>[x,y,z],refine:3});
compare((x,y,z)=>x*y*z+.01,{maxDepth:3,minDepth:0,variation:1.9,tolerance:.5,refine:0});
compare((x,y,z)=>x+.3*y-.1*z,{maxDepth:3,minDepth:2,lipschitz:0,variation:.3},
  {min:[-1.1,-.81,-.73],max:[.7,.88,1.03]});
const adaptive={maxDepth:4,minDepth:1,variation:2,tolerance:1,
  normal:()=>[1,0,0],surfaceDepth:([x,y,z])=>x>0&&y<0&&z<0?4:1};
assert.ok(compare(x=>x-.112,adaptive).work.splits>0);

// A full level-three tree needs one branch call per internal node and
// one classification per set of eight terminal siblings. The accelerated
// balance pass must preserve the externally visible 26-way work count.
const uniform={minDepth:3,maxDepth:3,lipschitz:0,maxBalance:512*26};
{
  const calls={};
  const native=new Proxy({}, {get(_,name){
    return (...args)=>{calls[name]=(calls[name]??0)+1;return I[name](...args);};
  }});
  const tree=octree(native,hermite(H),P.data,spatial(S))(sphere,bounds,uniform);
  near(A(sphere,bounds,uniform).work,tree.work,'balanced budget',0);
  assert.equal(tree.work.balance,512*26);
  assert.equal(calls.branches,73);
  assert.equal(calls.inspect,137);
  assert.equal(calls.normalize,undefined);
  assert.equal(calls.balance,1);
}

function reject(field,options){
  function invoke(api){
    let calls=0;
    try{api((...p)=>{calls++;return field(...p);},bounds,options);}catch(error){
      return {name:error.name,message:error.message,calls};
    }
    assert.fail('Expected rejection');
  }
  near(invoke(A),invoke(B),'invalid');
}
for(const options of [{minDepth:4,maxDepth:2},{maxDepth:0},{maxDepth:10},{variation:2.1},{tolerance:-1},
  {surfaceDepth:2},{normal:null},{iso:NaN},{lipschitz:Infinity},{maxSamples:5},{maxNodes:9},
  {maxDepth:3,minDepth:3,maxBalance:2},{surfaceDepth:()=>99},{maxDepth:3,normal:()=>[NaN,0,0],minDepth:1}])
  reject(sphere,options);
reject(()=>NaN,{});
reject(sphere,{...uniform,maxBalance:uniform.maxBalance-1});
reject(sphere,{...uniform,maxNodes:551});
reject(sphere,{...uniform,maxSamples:300});
report();
