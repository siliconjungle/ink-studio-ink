import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as T} from '../build/portcolor/clusters.mjs';
import {tracking} from '../web/portcolor-tracking.mjs';

const {near,report,random}=suite('portcolor-clusters');
const before=original.ColorClusters,after=tracking(T,original.TargetSelectors);
function handle(api){
  const h=api.history(),value={label:1},empty=h.previous();
  h.store(value);
  const same=h.previous()===value;
  h.clear();
  return [empty,same,h.previous(),Object.isFrozen(h)];
}
near(handle(before),handle(after),'history',0);
const world={count:2,data:new Float32Array(32),renderMetadata:{materialIds:[0,1],materials:['cloth','metal']}};
const select={material:'cloth'};
function frame(w,h,colors){
  const rgb=new Uint8Array(w*h*3);
  for(let i=0;i<w*h;i++)rgb.set([colors[i]>>16,colors[i]>>8,colors[i]],i*3);
  return {w,h,rgb};
}
const empty=frame(1,1,[0]);
near(before.apply(empty),after.apply(empty),'no plan',0);
for(const boundaries of [true,false])for(const details of [true,false])for(const minPixels of [2,4,18]){
  const plan=before.prepare({targets:[{select,minPixels,protect:{boundaries,details,swatches:['#0033ff']},
    grain:{angle:32,strength:.5}}]});
  const w=14,h=11,n=w*h;
  const pixels=frame(w,h,Array.from({length:n},()=>[0,0x0033ff,0xffffff,0xf0f0f0,0xcc0066][Math.floor(random()*5)]));
  const passes={splatId:Uint32Array.from({length:n},()=>random()<.1?2:1),
    emission:Float32Array.from({length:n*3},(_,i)=>i%47===0?.4:0),protected:Uint8Array.from({length:n},(_,i)=>+(i%31===0))};
  const apply=api=>api.apply(pixels,passes,plan,world);
  const expected=apply(before);
  if(!boundaries&&!details)assert(expected.mergedClusters>0);
  near(expected,apply(after),'spatial',0);
}
const plan=before.prepare({targets:[{select,minPixels:1,protect:{boundaries:false},
  coherence:[{swatches:['#ff0000'],birthFrames:2,holdFrames:1,splitFrames:2,mergeFrames:2}]}]});
const frames=['.......','..###..','..###..','..#.#..','..#.#..','..###..','..###..','.......','.......'];
function run(api,project){
  const history=api.history();
  return frames.map((row,time)=>{
    const pixels=frame(7,1,[...row].map(c=>c==='#'?0xff0000:0x003377));
    const out=api.apply(pixels,{splatId:new Uint32Array(7).fill(1)},plan,world,{history,time,captureLabels:true,project});
    const state=history.previous();
    return [out,state.nextId,[...state.pending],state.colors,state.domain];
  });
}
for(const project of [undefined,()=>[1.5,.5,1,2],()=>null]){
  const result=run(before,project);
  if(!project){
    assert(result.some(([out])=>out.tracking.deferredBirths));
    assert(result.some(([out])=>out.tracking.deferredSplits));
    assert(result.some(([out])=>out.tracking.deferredMerges));
    assert(result.some(([out])=>out.tracking.heldPixels));
  }
  near(result,run(after,project),'temporal',0);
}
function resetCases(api){
  const history=api.history(),states=[];
  for(const [time,reset,projection] of [[0,false,'a'],[1,false,'a'],[2,true,'a'],[1,false,'a'],[2,false,'b']]){
    const pixels=frame(3,1,[0,time===0?0xff0000:0,0]);
    const out=api.apply(pixels,{splatId:Uint32Array.of(1,1,1)},plan,world,{history,time,reset,projection,captureLabels:true});
    states.push([out,history.previous().time,history.previous().nextId]);
  }
  return states;
}
near(resetCases(before),resetCases(after),'resets',0);
const full=frame(41,33,new Array(41*33).fill(0xff0000)),passes={splatId:new Uint32Array(41*33).fill(1)};
near(before.apply(full,passes,plan,world),after.apply(full,passes,plan,world),'large extent',0);
report();
