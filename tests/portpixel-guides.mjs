import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/guides.mjs';
import {installGuides} from '../web/portpixel-guides.mjs';
const {near,report,random}=suite('native pixel guides');
const api={},ref=original.KIT.pixelGuides;
installGuides({ink:()=>I,provide(path,fn){api[path.split('.').pop()]=fn;}});
const list=[{kind:'grid',id:'background',at:[-4,1],step:[4,3]},
  {kind:'axis',axis:'x',at:2.5,id:'z'},{kind:'axis',axis:'x',at:3.5,id:'a'},
  {kind:'axis',axis:'y',at:1,id:'vertical',frame:'one'},
  {kind:'pivot',id:'root',at:[.5,4.5],frame:'two'},
  {kind:'registration',id:'pin',at:[1.5,4.5],frame:'two'}];
const frames=new Set(['one','two']);
const compare=(key,...args)=>near(ref[key](...args),api[key](...args),key,0);
assert.equal(api.prepare(list,frames),list);
compare('prepare');compare('prepare',list,frames);
compare('active');
for(const frame of [undefined,'one','two','three']){
  compare('active',list,frame);
  const active=ref.active(list,frame);
  for(const radius of [0,.5,1,4,32]){
    const opts={width:10,height:7,radius};
    for(const point of [[3,1],[1,4.5],[7.5,6.5],[-.5,14],[3.4999999999999996,2]]){
      compare('snap',active,point,opts);
      compare('snap',active.slice().reverse(),point,opts);
    }
    for(let i=0;i<70;i++)compare('snap',active,[random()*20-5,random()*16-5],opts);
  }
}
for(const [key,...args] of [['snap',[],[0,1]],['snap',[],[0,1],{width:2,height:2,radius:33}],
    ['prepare',list],['prepare',[list[0],list[0]]],['prepare',[{...list[1],at:1.25}]],
    ['prepare',[{...list[0],at:[.5,2]}]],['prepare',[{...list[5],at:[0,8193]}],frames]]){
  let e;
  try{ref[key](...args);}catch(error){e=error;}
  assert.ok(e);
  assert.throws(()=>api[key](...args),{name:e.name,message:e.message});
}
report();
