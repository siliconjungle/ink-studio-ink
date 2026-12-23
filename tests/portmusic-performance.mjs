import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/performance.mjs';
import {installPerformance} from '../web/portmusic-performance.mjs';
const {near,report}=suite('phrase gestures and comp boundaries');
const api={},ref={},read=p=>p.split('.').reduce((x,k)=>x[k],original);
installPerformance(I,(path,fn,options)=>{
  const k=path.split('.').at(-1);
  assert.equal(!!options?.partial,['compile','comp'].includes(k));
  api[k]=fn;ref[k]=read(path);
},read);
assert.equal(Object.keys(api).length,4);
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
function compare(k,run){
  const a=attempt(()=>run(ref[k])),b=attempt(()=>run(api[k]));
  near(a,b,k,0);assert.deepEqual(b,a);return b.value;
}
const clock={timeAt:({beat})=>beat*3/7,sample:t=>({beat:t*7/3})};
const donor={take:'one',lane:'keys',from:0,to:4};
for(const patch of [{},{reference:'one'},{grid:1/32},{grid:0},{to:.00001},{reference:'two',grid:1},{lane:0}])
  compare('validateSource',f=>f({...donor,...patch}));
const notes=Array.from({length:10},(_,i)=>({clip:'verse',voice:'lead',note:'n'+i,beat:i*.5,end:clock.timeAt({beat:i*.5+1})}));
const track={clips:{notes:notes.slice(0,7),extra:notes.slice(7)}};
const knots=(n,a)=>Array.from({length:n},(_,i)=>({id:'k'+i,beat:4*i/(n-1),value:(1+Math.sin(i+a))*.5}));
const phrase=i=>({id:'take'+i,from:0,to:4,drivers:{touch:knots(14,i),air:knots(19,-i)},
  mapping:{pressure:{base:.1,from:{touch:.3,air:.5}},pitchCents:{base:-430,from:{air:1000}}},
  notes:notes.slice(0,8).map(({clip,voice,note})=>({clip,voice,note,accent:1+i*.3,fit:true,gate:1+i*.04})),borrowed:donor});
const run=rows=>compare('compile',f=>f(rows,8,clock,track));
for(const rows of [undefined,[],null,[null],[phrase(0),phrase(1)],[phrase(0),phrase(0)],
  [{...phrase(0),drivers:{touch:[]}}],[{...phrase(1),mapping:{pressure:{base:0,from:{air:2}}}}],
  [{...phrase(0),notes:[{}]}],[{...phrase(0),sources:[]}],[{...phrase(0),borrowed:{}}]])run(rows);
const takes=[0,1,2].map(i=>run([phrase(i)])[0]);
for(const p of takes)for(let i=0;i<32;i++)for(const choke of [undefined,.43,1.2]){
  const out=compare('bind',f=>{
    const note={time:i/17,start:i/17-.013,gate:.31,choke};
    return [f(note,p,.08),note];
  });
  assert.ok(out[0]>=2);
}
for(const blend of [undefined,0,.01,.5,1]){
  const sections=[{take:'one',from:0,to:1},{take:'two',from:1,to:2,blend},{take:'three',from:2,to:4,blend}];
  const result=compare('comp',f=>f('mix',sections,takes,track,clock));
  if(blend!==1){assert.equal(result.notes.length,8);assert.equal(run([result]).length,1);}
}
report();
