import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as effects} from '../build/portlens/effects.mjs';
import {functions as effectmath} from '../build/portlens/effectmath.mjs';
import {installEffects} from '../web/portlens.mjs';
const {near,report}=suite('Render graph effects, masking and reconstruction');
const ref=original.KIT.renderGraph.effects;
let render;
installEffects({ink:k=>({effects,effectmath})[k.slice(9)],load:k=>{assert.equal(k,'KIT.renderGraph.effects.hash');return ref.hash;},
  provide(path,fn,{partial}){assert.equal(path,'KIT.renderGraph.effects.render');assert(partial);render=fn;}});
const w=7,h=5;
const input=Uint8Array.from({length:w*h*4},(_,i)=>i%4===3?Math.floor(i/4)%6===0?0:224:i*39%225);
for(const settings of [
  {type:'bloom',radius:2.5,threshold:.05,intensity:1.1},{type:'halation',radius:3,threshold:.15},
  {type:'outline',side:'both'},{type:'outline',side:'inner'},{type:'outline',side:'outer'},
  {type:'chromatic',offset:[1,-1],radial:1.2},{type:'blocks',blockSize:[2,2],offset:[1,1],probability:.8},
  {type:'pixelSort',span:4,threshold:[0,1]},{type:'pixelSort',span:3,axis:'y',descending:true}
])for(const [maskMode,filter,width,height] of [
  ['source','nearest',w,h],['output','linear',4,3],['both','nearest',3,2],['both','linear',w,h]
]){
  const node={...settings,...ref.settings({...settings,budget:{filter},maskMode}),opacity:.73};
  const label=[settings.type,settings.side,maskMode,filter].join('/');
  function run(fn){
    const calls=[];
    const wrap=(name,f)=>(x,y)=>{calls.push([name,x,y]);return f(x,y);};
    const params={time:-.36,weight:wrap('w',(x,y)=>x<1.5?0:y>3?.8:.5),
      group:wrap('g',(x,y)=>x>4?2:1),depth:wrap('z',(x,y)=>x>5?Infinity:y>3?2:1)};
    const data=input.slice(),out=fn(node,data,w,h,{width,height,samples:9},params);
    assert.deepEqual(data,input);
    return {out,calls};
  }
  const expected=run(ref.render),actual=run(render);
  near(expected.out,actual.out,label,0);
  assert.deepEqual(actual.calls,expected.calls,label);
}
report();
