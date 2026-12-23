import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as cells} from '../build/portfield/cells.mjs';
import {installCells} from '../web/portfield-cells.mjs';
const {near,report}=suite('portfield-cells');
const api={},ref=original.KIT.procedural.surfaceCells;
installCells({ink:()=>cells,load:path=>path.split('.').reduce((v,k)=>v[k],original),provide:(k,f)=>api[k.split('.').at(-1)]=f});
const input=[{key:'one',inset:{min:[-1,-1],max:[1,1]}},{id:'two',polygon:[[0,0],[1,2],[2,0]]},
  {id:'one',polygon:[[1,1],[2,1],[2,2],[1,2]]}];
const square=[[-.3,-.3],[.3,-.3],[.3,.3],[-.3,.3]],triangle=[[.2,.1],[.6,.9],[.1,.5]];
for(const opts of [{},{boundary:square},{holes:[square]},{holes:[triangle,square]},{boundary:triangle,holes:[square]},
  {work:1,holes:[square]},{budget:3,holes:[square]},{boundary:[[0,0],[0,0],[0,0]]}]){
  let expected;
  try{expected=ref.clip(input,opts);}catch(e){assert.throws(()=>api.clip(input,opts),{message:e.message});continue;}
  const result=api.clip(input,opts);
  near(expected,result);
  const a=ref.index(expected),b=api.index(result);
  for(const key of ['one','two','other']){
    near(a.get(key),b.get(key));
    near(a.excluding(new Set([key])),b.excluding(new Set([key])));
    for(let i=-10;i<21;i++)for(let j=-5;j<9;j++)assert.equal(a.contains(key,[i/10,j/5]),b.contains(key,[i/10,j/5]));
  }
}
assert.throws(()=>api.index({cells:[{key:'bad',fragments:[]}]}),/unique keys/);
report();
