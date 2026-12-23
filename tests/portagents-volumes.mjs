import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/volumes.mjs';
import {installVolumes} from '../web/portagents.mjs';

const {near,report}=suite('oriented contact volumes'),P=original.KIT.procedural,api={};
installVolumes({ink(name){assert.equal(name,'portagents_volumes');return I;},
  load(name){assert.equal(name,'KIT.procedural.data.freeze');return P.data.freeze;},
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);
    assert.equal(path,'KIT.procedural.contacts.'+key);assert(!partial&&!api[key]);api[key]=fn;
  }});
function check(name,run){
  const expected=run(P.contacts),actual=run(api);
  assert.deepEqual(actual,expected,name);near(expected,actual,name,0);
}
function fail(call){try{call();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const square=[[-1,-1],[-1,1],[1,1],[1,-1]];
const frame=angle=>{
  const c=Math.cos(angle),s=Math.sin(angle);
  return [c,-s,0,s,c,0,0,0,1];
};
check('boxes and prisms',C=>{
  const center=[0,0,0],half=[1,.3,.5],angle=frame(.51);
  const base=C.orientedBox(center,half,angle);
  [center,half,angle].forEach(a=>a.fill(5));
  assert(Object.isFrozen(base)&&Object.isFrozen(base.axes[0]));
  const boxes=[base,C.orientedBox([0,0,0],[1,1,1]),C.orientedBox([2+1e-8,0,0],[1,1,1]),
    C.orientedBox([2+2e-8,0,0],[1,1,1]),C.orientedBox([.5,.2,1.1],[1,.2,.5],frame(-.2)),
    C.orientedBox([.5,2,0],[1,.5,1],[0,0,1,0,1,0,-1,0,0])];
  const prisms=[C.verticalPrism(square,0,1),C.verticalPrism(square,-1,.2,{origin:[.3,.2],gradient:[.1,-.3]}),
    C.verticalPrism([[0,0],[2,0],[0,2]],.1,1.1,{gradient:[1,.25]}),C.verticalPrism(square,1.01,2)];
  const rows=prisms.map(({footprint,bounds,containsPlan})=>({
    footprint,bounds,inside:[[0,0],[1,1],[1.000000001,0],[2,0],[-1,-1]].map(p=>containsPlan(...p))
  }));
  const all=[...boxes,...prisms],results=[];
  for(const a of all)for(const b of all)for(const tolerance of [0,1e-8,.25]){
    results.push(C.volumeContact(a,b,tolerance));
    if(boxes.includes(a)&&boxes.includes(b))results.push(C.boxContact(a,b,tolerance));
  }
  return {rows,boxes,results};
});
check('sets',C=>{
  const items=Array.from({length:33},(_,i)=>C.orientedBox([3*i,i%3,0],[.5,.5,.5],frame(i*.1)));
  const first=C.volumeSet(items),second=C.volumeSet(items.map((_,i)=>C.orientedBox([3*i,0,2],[.4,.4,.5])));
  const last=C.volumeSet([C.verticalPrism([[95,-1],[97,-1],[97,1],[95,1]],1,3)]);
  const empty=C.volumeSet([]);
  items.fill(null);
  assert(Object.isFrozen(first.bounds));
  return {first,second,last,empty,hits:[C.volumeSetsContact(first,second),C.volumeSetsContact(first,last),
    C.volumeSetsContact(first,second,1),C.volumeSetsContact(last,first),C.volumeSetsContact(empty,first),
    C.volumeSetsContact(first,empty),C.volumeSetsContact(first,first)]};
});
check('validation',C=>{
  const box=C.orientedBox([1,1,1],[1,1,1]),prism=C.verticalPrism(square,0,1),set=C.volumeSet([box]);
  const bad=[()=>C.orientedBox([],[]),()=>C.orientedBox([0,0,0],[1,1,1],new Array(9).fill(1)),
    ()=>C.orientedBox([1e308,0,0],[1e308,1,1]),()=>C.verticalPrism(square,0,0),
    ()=>C.verticalPrism(square,0,1,{origin:[]}),()=>C.verticalPrism(square,0,1,{gradient:[1e308,1e308]}),
    ()=>C.boxContact(prism,box),()=>C.boxContact({...box},box),()=>C.boxContact(box,box,-1),
    ()=>C.volumeContact({},{}),()=>C.volumeContact(prism,{},1),()=>C.volumeContact(prism,box,NaN),
    ()=>C.volumeSet([{}]),()=>C.volumeSet([box,,box]),()=>C.volumeSetsContact(set,{...set})];
  for(const p of [null,[],[[0,0],[1,1],[2,2]],[[0,0],[1,0],[.1,.1],[0,1]],
    [[0,0],[1e-10,0],[1,0],[0,1]],[[0,0],[1,0],[0,1],[0,0]]])bad.push(()=>C.verticalPrism(p,0,1));
  return bad.map(fail);
});
report();
