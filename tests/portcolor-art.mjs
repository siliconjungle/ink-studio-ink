import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/art.mjs';
import {installArt} from '../web/portcolor-art.mjs';
const {near,vec,random,report}=suite('art-direction-passes');
const entries=new Map();
const find=path=>path.split('.').reduce((v,k)=>v[k],original);
installArt({original:find,ink:key=>{assert.equal(key,'portcolor_art');return I;},provide:(key,fn)=>entries.set(key,fn)});
assert.equal(entries.size,10);
const tested=new Set();
function compare(key,run){
  const expected=run(find(key)),actual=run(entries.get(key));
  near(expected,actual,key,0);
  tested.add(key);
}
function invalid(key,run){
  const check=fn=>{try{run(fn);}catch(e){return [e.name,e.message];}assert.fail('expected rejection');};
  near(check(find(key)),check(entries.get(key)),key,0);
}
const D='ArtDirection.',P='ArtPasses.';
const samples=[-.01,0,.0001,.25,.5,.75,.999,1,1.1,NaN];
for(const d of [undefined,false,{},...original.ArtDirection.presets,
  {foreground:false,cloudEdge:.25,atmosphereBands:64,cadence:{scene:2.5,cloth:1,rain:0,water:4,emissive:7}}]){
  compare(D+'prepare',fn=>{
    const p=fn(d,true);
    return p&&[p.cadence,p.windResponse,p.sceneCadence,p.atmosphereBands,p.cloudHardness,
      samples.map(x=>[p.bands?.(x),p.cloudEdge?.(x),p.foreground?.(x*25,.1,.7,1,new Float32Array(3))])];
  });
  const plan=original.ArtDirection.prepare(d);
  for(const t of [-1.1,-1/12,0,.3,1.8,random()]){
    compare(D+'time',fn=>[fn(plan,t),fn(plan,t,'rain'),fn(plan,t,'other')]);
    compare(D+'motion',fn=>[fn(plan,t),fn(plan,t,t+.2),fn(plan,t,t-.5,1.5)]);
  }
}
for(const d of ['missing',{atmosphereBands:1},{foreground:{far:0}},{cadence:{snow:2}}])invalid(D+'prepare',fn=>fn(d));
for(const a of samples){
  const c=vec(3,2);
  compare(D+'gradeContrast',fn=>[fn(...c,a,.5,[]),fn(...c,a,.4,new Float32Array(3),.35)]);
  compare(D+'remapOpacity',fn=>{
    const v=new Float32Array([...c,a]),calls=[];
    return [v===fn(v,x=>{calls.push(x);return x*x;}),v,calls];
  });
  for(const write of [false,true,0,null])compare(P+'ownsSurface',fn=>fn(a,write,2,2));
}
for(const request of [true,false,null,[],['depth','sourceTriangle','sourceSurface','sourceSplatFront'],
  ['environment','part-motion','strands','opaque-surface','depth-proxy','motion','partId'],original.ArtPasses.channels]){
  compare(P+'select',fn=>[fn(request),Object.isFrozen(fn(request))]);
  const selected=original.ArtPasses.select(request);
  compare(P+'needsPartMotion',fn=>fn(selected));
  const passes=Object.fromEntries([...selected,'motionValid','previousDepthValid','objects','materials','parts','strands','targets',
    'surfaceSources','splatSources','paletteOwners'].map(key=>[key,[key]]));
  compare(P+'subset',fn=>fn({...passes,w:10,h:1},selected));
}
invalid(P+'select',fn=>fn(['missing']));
invalid(P+'pick',fn=>fn({},0,0));
const p={w:2,h:1,depth:[1,Infinity],surfaceKind:[1,0],position:new Float32Array([1,2,3,4,5,6]),
  surfaceUVValid:[1],surfaceUV:new Float32Array([.1,.5]),partId:[0],parts:[{part:'head'}],objectId:[1],objects:[null,'body']};
for(const x of [-1,0,.5,1,2])compare(P+'pick',fn=>fn(p,x,0));
assert.equal(tested.size,entries.size);
report();
