import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/history.mjs';
import {installHistory} from '../web/portlens.mjs';
const {near,report}=suite('Frame history, effect diagnostics and layer masks');
const ref=original.KIT.renderGraph,api={},load=p=>p.split('.').reduce((v,k)=>v[k],original);
installHistory({ink:k=>{assert.equal(k,'portlens_history');return I;},load,provide(path,fn,{partial}){
  assert(partial);api[path.split('.').at(-1)]=fn;
}});
function history(make){
  const events=[],state=make({release:v=>events.push(['release',v]),releaseAge:v=>events.push(['age',v])});
  const bank={fps:12,rules:[{phase:1,every:3}],grid:{every:4,size:[3,3]},refresh:true};
  const passes=[{type:'history',halfLife:.5,cameraMotion:'reset'},
    {type:'motionSmear',halfLife:.1,blockMemory:{rect:[-1,3,4,8],cadence:bank}},
    {type:'frameBank',bank},{type:'frameAge',fps:10,lag:3,pins:[0,1,5],slots:5,regions:[]}]
    .map((row,i)=>({...row,id:'n'+i,input:'scene',historyKey:'h'+i,enabled:true,dependencies:['scene']}));
  const plan={passes,historyPasses:passes,lastUse:new Map([['scene',3]])};
  let n=0;
  for(const time of [0,0,.1,.3,.35,.51,.75,1.21,.23,.5]){
    const camera={view:[1,2,3,time>.6?1:0],tangent:1,aspect:1,ortho:false,depthRange:[.2,400]};
    const step=state.begin(plan,{source:'world',w:8,h:9,time,camera});
    for(const node of passes){
      const {save,sample,...row}=step(node);
      events.push(row);
      if(sample)for(const mode of ['hold','delay','replay'])events.push(sample({mode,start:0,frames:2}));
      if(row.capture)save(++n);
    }
  }
  state.clear();
  return events;
}
near(history(ref.history),history(api.history),'history',0);
function inspect(make){
  const world={count:1,data:new Float32Array(16),id:'scene',materialResponse:{effectPass:id=>id}};
  const probe=make(world,[1,2],4,5,.5,'test');
  const node={id:'mark',enabled:true,select:'any'},raster={w:11,h:13};
  assert.equal(probe.effect(node),'mark');
  const entry={kind:'projected-field',inspect:()=>[.2,.6].map(value=>({kind:'light',threshold:.4,rgb:[117,20,30],sample:{value,event:4}}))};
  probe.note(node,entry,{raster});
  probe.setReceiver(world,1);
  for(const status of [0,1,2,3]) probe.note(node,entry,{selected:true,status,cell:[1,2],alpha:3,raster});
  const particle={kind:'particle',inspect:(time,camera,w,h,x,y)=>({alpha:.5,depth:1,rgb:[x,y,0]})};
  for(const alpha of [0,1])probe.note(node,particle,{alpha,gate:4,raster,camera:{}});
  return probe.finish([3,2,1,4],[1,2,3,255]);
}
near(inspect(ref.effectProbe),inspect(api.effectProbe),'probe',0);
assert.throws(()=>api.effectProbe({},[-1,0],3,4),RangeError);
for(const slot of [{name:'art'},{name:'art',range:[0,255],channel:'r'},{name:'art',range:[0,255],match:70}]){
  const art={width:2,height:2,channels:4,data:Uint8Array.from({length:16},(_,i)=>i*10)};
  const args=[{slot,layer:{}},2,2,{},0,undefined,undefined,0,{art}];
  near(ref.layer(...args),api.layer(...args),'layer',0);
}
assert.equal(api.layer({slot:{},layer:{opacity:0}}),undefined);
report();
