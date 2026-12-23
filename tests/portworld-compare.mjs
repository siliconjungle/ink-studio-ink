import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/compare.mjs';
import {installComparison} from '../web/portworld-compare.mjs';

const {near,report}=suite('portworld-compare');
const lookup=path=>path.split('.').reduce((obj,key)=>obj[key],original);
const methods=new Map(),tested=new Set(),partial=new Set();
let installing=true;
const studio={ink:key=>{
  assert.equal(key,'portworld_compare');
  return new Proxy({...I},{get(obj,key){assert(!installing);return obj[key]}});
},provide(path,method,opts){
  assert.equal(typeof lookup(path),'function');
  assert(!methods.has(path));
  methods.set(path,method);
  if(opts?.partial)partial.add(path);
},load:path=>{assert(!installing);return lookup(path)}};
installComparison(studio);
installing=false;
function compare(key,run,invalid=false){
  const path='KIT.'+key;
  tested.add(path);
  assert(methods.has(path));
  let expected;
  try{expected=run(lookup(path));}catch(error){
    if(!invalid)throw error;
    assert.throws(()=>run(methods.get(path)),{name:error.name,message:error.message});
    return;
  }
  const actual=run(methods.get(path));
  near(expected,actual,key,0);
  return actual;
}
const view=(key,...args)=>compare('comparison.'+key,f=>f(...args),true);
for(const color of [null,0,'#00AbF0','#000000','#ffffff','red','#12345g','#eef'])view('color',color);
for(const options of [undefined,null,{axis:'z'},{divider:-0},{divider:NaN},{mode:'swipe',difference:{gain:1}},
  {difference:{gain:1001}},{difference:{unknown:true}},{difference:{positive:'bad'}}])view('settings',options);
for(const width of [0,1,2,3,Infinity,Number.MAX_SAFE_INTEGER])for(const mode of ['side-by-side','swipe'])view('dimensions',width,4,mode);
for(const [w,h] of [[1,1],[35,5],[2049,2]]){
  const bytes=(n,k)=>Uint8Array.from({length:w*h*n},(_,i)=>(i*k+13)%256);
  const a={w,h,rgb:bytes(3,37),alpha:bytes(1,11)},b={w,h,rgba:new Uint8ClampedArray(bytes(4,59))};
  for(const channel of ['red','green','blue','luminance']){
    assert(view('measure',a,b,{channel}));
    assert(view('compose',b,a,{mode:'difference',difference:{channel,gain:3.41,negative:'#00ACFF'}}));
  }
  assert(view('compose',a,b));
  for(const axis of ['x','y'])assert(view('compose',a,b,{axis,mode:'swipe',divider:.5}));
  view('measure',a,b,{channel:'unknown'});
  view('compose',a,{...b,h:0});
}
compare('comparison.create',create=>{
  const api=create({range:[.1,1.1],camera:{scale:2},loop:true,playing:true});
  const history=[];
  const off=api.subscribe(row=>{history.push(row);if(row.revision===1)api.update({axis:'y'})});
  const first=api.advance(2.731);
  assert.equal(first.camera,api.snapshot().camera);
  api.update({difference:{gain:12}});
  api.pause();
  assert.equal(api.advance(.01),api.snapshot());
  api.seek(8);
  api.play();
  api.update({loop:false});
  api.advance(2);
  off();
  assert.throws(()=>api.update({other:0}),/invalid comparison update/);
  return history;
});
const evidence=(key,...args)=>compare('procedural.adaptiveRehearsalEvidence.'+key,f=>f(...args));
for(const time of [0,-.000001,.123456,1/3,1e-10,{numerator:2,denominator:7},{numerator:'-7',denominator:'3'}])
  for(const rate of [44100,0,-8,48000])evidence('sample',time,rate);
for(const time of [Infinity,null,1e200,-1e200])compare('procedural.adaptiveRehearsalEvidence.sample',f=>f(time,48000),true);
const audio=(sampleRate,count,fn)=>({sampleRate,channels:2,samples:Float32Array.from({length:count*2},(_,i)=>fn(i))});
const waves=[audio(8000,3200,()=>0),audio(8000,3200,i=>Math.sin(i*.2)*.8),audio(8000,3200,i=>i===100?1.3:0)];
for(const wave of [...waves,audio(48000,9000,i=>i%131===1?-.75:0),audio(48000,0,()=>0)])
  for(const time of [-.01,0,.00625,.1,.125,.21,.4,1])evidence('audioEvidence',wave,time);
evidence('matched',waves,-18,-1);
const clip={kind:'segment',source:'main',at:0,from:0,to:.2,segment:'intro',layers:{},gain:1};
const other={...clip,at:.2,segment:'theme'};
const music={tracks:{bass:{mix:{gain:1},external:true}},events:{bass:[{time:.1,gate:.12,velocity:1,midi:48}]},
  arrangement:{parts:{bass:{role:'bass'}}}};
const timeline={duration:.4,placements:[clip,other],compiled:{main:music},markers:[{from:'intro',to:'theme',time:.2,serial:1}],
  cueDecisions:[{time:.13,segment:'intro',status:'played'}],segments:{}};
for(const from of [0,.1,.11,.2])evidence('placementAttack',timeline,{...clip,from},null,new Map(),8000);
evidence('placementAttack',timeline,null,[],new Map(),8000);
const trace={entry:'intro',id:'example',end:.4,worldEvents:[{cue:'hit',time:.12}],
  requests:[{time:.03,outcome:'committed',serial:1},{id:'cancel',time:.1,outcome:'cancelled',resolvedAt:.3}]};
for(const value of waves)evidence('observe',trace,timeline,{report:{peak:1,rms:.1},value},{watchTracks:['bass'],radius:.1});
const tracePath='procedural.adaptiveRehearsalTrace.';
const record=(key,...args)=>compare(tracePath+key,f=>f(...args));
const invalid=(key,...args)=>compare(tracePath+key,f=>f(...args),true);
const table=(count,value)=>Object.fromEntries(Array.from({length:count},(_,i)=>['item'+i,value]));
for(const raw of [null,{},0,'',undefined,[],{bass:.2},{bass:{fast:1}},table(64,1),table(65,1),
  {bass:{}},{drums:{'2.val':.3}},{bass:{prototype:.4}},table(8,table(8,1)),table(9,table(8,1)),
  {piano:table(9,0)},{bass:{gain:-0}},{bass:{gain:Infinity}}]){
  record('layerGains',raw);
  record('layerFactors',raw);
}
record('mergeLayerFactors');
record('mergeLayerFactors',{main:{a:1,b:0},first:{}},{main:{b:1},last:{}});
const score={entry:'intro',sections:{intro:{resource:'a'},theme:{resource:'b'}},parameters:{run:{}},
  cues:{hit:{resource:'cue'}},transitions:[{id:'move',from:'intro',to:'theme',quantize:'beat',when:{path:'/parameters/run',op:'gt',value:.4}}]};
const updates=[{time:.1,parameters:{run:1}},{time:.2,parameters:{run:0}},{time:.3,parameters:{run:1},cues:[{cue:'hit'}]}];
const saved=record('captureScore',score,updates,{id:'score',end:2});
assert(Object.isFrozen(saved));
assert.equal(saved.requests.length,2);
record('captureScore',score,updates,{id:'score',end:.4});
for(const count of [0,1,3,7,64,257,4096]){
  const worldEvents=Array.from({length:count},(_,i)=>({cue:'hit'+i,time:((i*13)%19)/20}));
  const result=record('validate',{...saved,worldEvents});
  if(count)assert(worldEvents.includes(result.worldEvents[0]));
}
invalid('validate',{...saved,worldEvents:[{time:2,cue:'bad'}]});
invalid('validate',{...saved,requests:[saved.requests[0],saved.requests[0]]});
invalid('captureScore',score,[],{id:'score',end:0});
const runtime=original.KIT.world.runtime.create({id:'concert',dt:.1,systems:{score:{kind:'adaptive-music',config:score}}});
runtime.advance(3);
record('captureWorld',runtime.recording(),{id:'concert'});
invalid('captureWorld',runtime.recording(),{id:'concert',system:'missing'});
compare('comparison.create',create=>{
  const player=create({playing:true,rate:Number.MAX_VALUE});
  const history=[];
  const stop=player.subscribe(state=>{
    history.push(state.time);
    if(state.time===.25){player.seek(.5);throw Error('listener failure');}
  });
  assert.throws(()=>player.advance(2),/elapsed time exceeds supported range/);
  assert.throws(()=>player.seek(.25),/listener failure/);
  assert.equal(player.snapshot().time,.5);
  stop();
  return history;
});
for(const mode of ['difference','side-by-side','swipe']){
  const image={w:3,h:1,rgb:new Uint8Array([255,0,0,0,255,0,0,0,255])};
  const left={...image,alpha:new Uint8Array([0,128,255])};
  assert(view('compose',left,image,{mode,axis:'x',divider:0,difference:{gain:1000,opacity:0}}));
  assert(view('compose',left,image,{mode,axis:'y',divider:1}));
}
for(const samples of [[0,0,1,1,0],[0,0,1,1],[0,0,0,0],[-0,.1,1.1,-1.1]]){
  const expected=original.KIT.procedural.adaptiveRehearsalEvidence.audioEvidence;
  const actual=methods.get('KIT.procedural.adaptiveRehearsalEvidence.audioEvidence');
  for(const time of [0,.01,1])assert.deepEqual(actual({samples,sampleRate:100},time),expected({samples,sampleRate:100},time));
}
assert.equal(tested.size,methods.size);
console.log('Compared paths',tested.size,'partial',partial.size);
report();
