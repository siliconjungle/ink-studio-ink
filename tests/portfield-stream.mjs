import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as stream} from '../build/portfield/stream.mjs';
import {functions as scheduler} from '../build/portfield/scheduler.mjs';
import {functions as chunks} from '../build/portfield/chunks.mjs';
import {functions as realizer} from '../build/portfield/realizer.mjs';
import {installStream} from '../web/portfield-stream.mjs';
import {installScheduler} from '../web/portfield-scheduler.mjs';
import {installChunks} from '../web/portfield-chunks.mjs';
const {near,report}=suite('portfield-stream');
const ref=original.KIT.procedural.chunks,api={visibility:{screen:ref.visibility.screen}};
const host={ink:k=>({portfield_stream:stream,portfield_scheduler:scheduler,portfield_chunks:chunks,portfield_realizer:realizer})[k],
  load:()=>api,provide(path,f){(path.includes('.visibility.')?api.visibility:api)[path.split('.').at(-1)]=f;}};
installChunks(host);installScheduler(host);installStream(host);
async function run(chunks,opts){
  const events=[];
  const scene=chunks.createSceneStream({budgetBytes:31,maxSplats:24,startsPerFrame:2,concurrency:2,...opts,
    layers:{grass:{maxSplats:16,splatsPerPixel:1}},
    query:()=>[3,0,2,1].map(i=>({id:'p'+i,layer:i%2?'grass':'rock',subjects:['s'+i],
      bounds:{min:[i-1,0,0],max:[i,1,1]},
      levels:[0,1,2].map(j=>({id:'l'+j,bytes:2+j*4,splats:1+j*3,revision:1,error:1/(j+1),maxDistance:12-j*3}))})),
    load:row=>{events.push(['load',row.key]);return row.key;},
    release:key=>events.push(['release',key])});
  const capture=q=>events.push([q.sequence,q.views.map(v=>v.entries.map(e=>[e.key,e.value,e.fallback,e.errorPx??null])),q.budget,scene.stats()]);
  capture(scene.snapshot());
  for(const x of [0,0,0,0,1,3,5,5,8,0]){
    const camera={eye:[x,0,5],right:[1,0,0],up:[0,1,0],back:[0,0,1],tangent:.7,aspect:1,pixelHeight:100};
    capture(scene.advance({place:'a',camera,selected:x===1?['s3']:[],
      visibleDetail:x?new Map([['p0',3],['p3',7]]):undefined}));
    for(let i=0;i<14;i++)await Promise.resolve();
    capture(scene.snapshot());assert.equal(scene.snapshot(),scene.snapshot());
  }
  scene.dispose();assert.throws(()=>scene.advance({}),/disposed/);
  return events;
}
for(const opts of [{},{guardPixels:100,coarseFirst:true,retainDetail:true,projectedError:{targetPx:10}},
  {projectedError:{targetPx:12},budgetBytes:18,retainDetail:true}])near(await run(ref,opts),await run(api,opts));
report();
