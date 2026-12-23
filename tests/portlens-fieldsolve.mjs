import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as bake} from '../build/portlens/bake.mjs';
import {functions as fieldsolve} from '../build/portlens/fieldsolve.mjs';
import {installLightFields} from '../web/portlens.mjs';
const {near,report}=suite('Angular light fields and reusable pyramids');
const ref=original.KIT.rendering.lightField,api={};
installLightFields({ink:key=>({fieldsolve,bake})[key.slice(9)],provide(path,fn){
  const name=path.split('.').at(-1);assert.equal(typeof ref[name],'function');assert(!api[name]);api[name]=fn;
}});
for(const n of [2,4,8,16]){
  const mask=Int8Array.from({length:n*n},(_,i)=>i%7===1?1:i%11===3?-1:0);
  const a=new Map(),b=new Map();
  near(ref.solve(mask,n),api.solve(mask,n),'fresh',0);
  near(ref.solve(mask,n,a),api.solve(mask,n,b),'initial',0);
  near(a.get(n),b.get(n),'scratch',0);
  const held=b.get(n)[0].right;
  mask.reverse();mask[0]=1;
  near(ref.solve(mask,n,a),api.solve(mask,n,b),'reuse',0);
  near(a.get(n),b.get(n),'cached',0);
  assert.equal(b.get(n)[0].right,held);
}
for(const n of [1,3,129])assert.throws(()=>api.solve(new Int8Array(n*n),n),/Invalid light grid/);
const bank={n:256,step:.15,patches:[new Uint32Array([0,1,256,257,258])],
  blockers:[[1,4,3,5,.2],[4,3,4,3,.5]]};
near(ref.bank(bank),api.bank(bank),'river bank',0);
assert.throws(()=>api.bank({...bank,patches:[[]]}),/at least one cell/);
assert.throws(()=>api.bank({...bank,patches:[[-1]]}),/outside the grid/);
const source={x:.15,z:-.32,y:2,radius:.25,reach:1.5,index:2,colour:[.1,.3,.6]};
const blocker={x:.5,z:-1,u:.5,v:1,r:.1,base:0,top:2};
const painted={n:3,cell:.5,materials:[{material:4,rise:.5,index:0,colour:[1,.3,.2],reach:1.5}],
  paint:new Uint8Array([0,4,4,0,4,0,4,0,0]),ground:[0,0,0,.6,0,0,1,1.2,1]};
for(const def of [{step:1},{step:.5,sources:[source],blockers:[blocker]},
    {step:.5,painted,blockers:[blocker]},{step:.5,sources:[source],painted}]){
  const actual=api.bake(def);
  near(ref.bake(def),actual,'baked lights',0);
  if(def.sources)assert.equal(actual[0].colour,source.colour);
}
assert.throws(()=>api.bake({step:1,sources:[{...source,reach:100}]}),/reach too large/);
assert.throws(()=>api.bake({step:1,blockers:[{}]}),/Invalid light blocker/);
report();
