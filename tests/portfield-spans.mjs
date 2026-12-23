import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as spans} from '../build/portfield/spans.mjs';
import {functions as scheduler} from '../build/portfield/scheduler.mjs';
import {installSpans} from '../web/portfield-spans.mjs';
const ref=original.KIT.procedural.verticalSpans,api={};
const {near,report}=suite('portfield-spans');
const load=path=>path.split('.').reduce((v,k)=>v[k],original);
installSpans({ink:k=>({portfield_scheduler:scheduler,portfield_spans:spans})[k],original:load,load,
  provide:(p,f)=>api[p.split('.').at(-1)]=f});
const tile=x=>({id:'a'+x,bounds:{min:[x,-1,0],max:[x+2,3,2]},resolution:[4,2]});
const volumes=[{id:'water',kind:'water',field:(x,y,z)=>y-1.2+.1*z,current:(x,y,z)=>[x,y,z]},
  {id:'air',priority:3,kind:'air',field:(x,y)=>.3-y+x*.15}];
const solid=(x,y)=>y+.5-.1*x;
function compare(a,b){
  assert.ok(ref.isGrid(b));
  near(a.bounds,b.bounds);near(a.pack(),b.pack());near(a.count,b.count);
  for(let i=0;i<4;i++)for(let j=0;j<2;j++){
    near(a.center(i,j),b.center(i,j));near(a.column(i,j),b.column(i,j));
  }
}
const source={...tile(-2),sample:(x,z,i)=>i?[
  {min:-.8,max:0,kind:'water'},{min:0,max:.5,kind:'water'},{min:2,max:2.5,kind:'solid'}]:[]};
compare(ref.create(source),api.create(source));
for(const refine of [1,9,18]){
  const opts={...tile(0),solid,volumes,refine};
  compare(ref.bake(opts),api.bake(opts));
}
let a,b;
for(const ts of [[-2,0],[-2,0],[0,2],[2]]){
  const options={tiles:ts.map(tile),solid,volumes,refine:6,dirtyBounds:[tile(-2).bounds]};
  const left=ref.bakeTiles({...options,previous:a}),right=api.bakeTiles({...options,previous:b});
  near(left.work,right.work);near(left.ids,right.ids);
  right.tiles.forEach((grid,i)=>{
    assert.equal(a?.tiles.includes(left.tiles[i]),b?.tiles.includes(grid));compare(left.tiles[i],grid);
  });
  const layout=({entries,...info})=>({...info,entries:entries.map(({grid,...r})=>r)});
  near(layout(ref.layout(left.tiles)),layout(api.layout(right.tiles)));
  a=left;b=right;
}
for(const opts of [{step:0},{maxSamples:3},{solid:()=>NaN},{maxSpans:1}]){
  const options={...tile(0),solid,volumes,...opts};
  assert.throws(()=>ref.bake(options),e=>{assert.throws(()=>api.bake(options),{message:e.message});return true;});
}
report();
