import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/assets.mjs';
import {installAssets} from '../web/portgraph-assets.mjs';
const {near,report}=suite('portgraph-assets');
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
import {functions as T} from '../build/animation/timecode.mjs';
import {timecode} from '../web/animation-timecode.mjs';
const linkedTime=timecode(T,path=>get(path));
const linkedFrame=frame=>linkedTime.create({fps:frame.fps}).at(frame.frame);
const load=path=>path==='KIT.procedural.takeTime'?linkedTime:
  path.startsWith('KIT.procedural.takeTime.')?linkedTime[path.split('.').at(-1)]:get(path);
const paths=new Map(),used=new Set();
let installing=true;
const tracked=Object.fromEntries(Object.entries(I).map(([key,fn])=>[key,(...args)=>{
  assert(!installing,'asset installation must not call '+key);
  return fn(...args);
}]));
installAssets({ink:name=>{assert.equal(name,'portgraph_assets');return tracked;},original:get,load,
  provide(path,fn,{partial}){
    assert.equal(partial,/regionObservations|trackRegions/.test(path));
    assert.equal(typeof get(path),'function',path);
    const id=path.slice('KIT.procedural.graph.'.length);
    const owner={proc:'generator',anim:'animationGraph',fx:'pixelEffects'}[id.split('.')[1]?.split('%2E')[0]];
    if(owner){
      const parent=path.slice(0,path.lastIndexOf('.'));
      assert.equal(get(parent),get(parent.replace('.graph.','.'+owner+'.')),id);
    }
    assert(!paths.has(id));
    paths.set(id,[get(path),fn]);
  }});
installing=false;
function compare(id,invoke){
  const [before,after]=paths.get(id);
  let expected;
  try{expected=invoke(before);}
  catch(e){assert.throws(()=>invoke(after),{name:e.name,message:e.message},id);return;}
  const actual=invoke(after);
  assert.deepStrictEqual(actual,expected,id);
  near(expected,actual,id);
  used.add(id);
  return actual;
}
const ctx={time:-1.25,seed:-17};
const proc=(name,arg,read=v=>v)=>compare('operations.proc%2E'+name+'.run',fn=>read(fn(arg,ctx)));
for(const kind of ['checker','stripes','dots','brick','rings','chevrons','unknown'])
  for(const axes of ['xy','xz','yz'])proc('pattern',{options:{kind,axes,angle:.8,size:[3,2],offset:[1,-.5],velocity:[.4,.2]}},
    ({value})=>Array.from({length:37},(_,i)=>value(i-8,4-i,i/7,i%3)));
proc('pattern',{},({value})=>value(-9,2));
proc('pattern',{options:{size:0}});
for(const source of [(x,y,z,t)=>x+y+z+t,{factor:3,sample(x,y,z,t){return {value:x*y+z*this.factor+t};}},()=>NaN,null])
  proc('sample',{source,options:{width:7,height:3,origin:[1,2,3],u:[0,2,3],v:[5,-1,4]}});
const images={};
for(const n of [1,2,3,4]){
  const data=Array.from({length:2*n},(_,i)=>i*63.5-2);
  images['n'+n]={width:2,height:1,data,channels:n};
  for(const row of [data,new Float32Array(data),new Uint8Array(data)])
    proc('repeat',{source:{width:2,height:1,data:row},options:{width:6,height:5,offset:[-3.25,4],scale:[.7,2]}});
}
proc('repeat',{source:images.n1,options:{scale:[0,2]}});
for(const tiles of [['n1','n2','n3','n4',null,'n3'],[null,null],['bad',null]])
  proc('tileImage',{layout:{status:'ok',width:2,height:tiles.length/2,tiles},images});
const cells=Array(8200).fill(null);
cells[8192]='a';
proc('tileImage',{layout:{status:'ok',width:100,height:82,tiles:cells},images:{a:{width:1,height:1,data:[27]}}},
  ({value})=>Array.from(value.data.slice(-36)));
for(const points of [[[1,-1],[1,-1],[2,4],[-3,3]],[[1,2,-3],[0,4,11],[4,1,1]],[[0,0],[0,0]]])
  for(const closed of [true,false])for(const mode of ['linear','spline'])for(const samples of [undefined,9])
    proc('path',{points,options:{closed,mode,samples,steps:5}},r=>{assert.equal(r.value.points,r.points);return r;});
for(const pattern of ['eg1','rp219','invalid'])for(const levels of ['full','limited'])for(const blueOnly of [true,false])
  for(const width of [1,17,64])proc('smpteColorBars',{options:{width,pattern,levels,blueOnly}});
for(const preset of ['snow','chroma','weak-signal','tracking','invalid'])
  for(const extra of [{},{rate:0,density:.6,grain:[2,3],opacity:.2},{time:4,seed:30,band:{speed:-1,strength:.7}},{grain:[0,1]}])
    proc('tvStatic',{options:{width:17,height:11,preset,...extra}});
for(const settings of [{},{height:(x,y,t,c)=>x*y+t+c.d,ink:2,wetness:-1,palette:()=>''},{spacing:0},{height:()=>Infinity}])
  compare('material',fn=>{
    const asset=fn(settings);
    assert(Object.isFrozen(asset));
    return Object.values(asset).map(read=>read(-.1,.2,1,{d:3}));
  });
const bounds={min:[-2,-3.5],max:[4.5,2]};
compare('material',fn=>{
  const calls=[];
  const output=name=>(x,y,time,ctx)=>{
    calls.push([name,x,y,time,ctx.id]);
    return name==='palette'?'flow':Math.sin(x*y);
  };
  const m=fn({height:output('height'),ink:output('ink'),wetness:output('wetness'),palette:output('palette')});
  return {sample:m.sample(1.3,-5,.7,{id:5}),calls};
});
compare('operations.tiles.run',fn=>{
  const calls=[];
  const settings={bounds,time:.7,seed:4331,jitter:1,cell:[.5,1.1],
    mask(...p){calls.push(['mask',...p]);return .4;},
    vector(...p){calls.push(['vector',...p]);return [1,5];},
    scale(...p){calls.push(['scale',...p]);return 1;}};
  return {tiles:fn({settings},ctx),calls};
});
for(const settings of [{bounds},{bounds,mask:()=>.5,vector:(x,y,t)=>[x,y+t],scale:(x,y,t,g)=>g+2,seed:42},
  {bounds,limit:1},{bounds,vector:()=>null},{bounds,mask:()=>NaN},{}]){
  compare('tiles',fn=>fn(settings));
  compare('operations.tiles.run',fn=>fn({settings},ctx));
}
const make=n=>[n,255,0,127,0,10,200,n];
const source={width:2,height:1,fps:6,pivot:[0,2],layers:{
  back:{frames:[make(30),make(20),make(230)],opacity:.3},
  front:{frames:[make(90),{data:make(250),pivot:[3,4]}],opacity:.7,parent:'back',material:'cloth',pivot:[1,1]}
},tags:{end:{start:1,end:3,loop:false},wrap:{start:1,end:3,fps:8}}};
const settings=[{},{time:7,tag:'end',parts:{back:{hold:0},front:{offset:-1}}},
  {time:.25,parts:{front:{clock:{rate:2}}},strips:[{rect:[-1,0,2,1],hold:1},{rect:[1,0,2,1],offset:-2}]}];
compare('raster',fn=>{
  const r=fn(source);
  assert(Object.isFrozen(r));
  assert.equal(fn(r),r);
  r.snapshot().layers.front.frames[0].data.fill(0);
  return [r.layers,r.tags,r.snapshot(),...r.tags.flatMap(tag=>[r.clipInfo(tag),...[-2,0,.18,.25,2].flatMap(time=>
    [r.frameAt(time,tag),r.layer('front',time,tag),r.composite(time,{tag}),r.composite(time,{layers:[]})])]),
    ...settings.map(s=>r.spriteDesync(s))];
});
for(const bad of [{},{...source,tags:{all:{}}},{...source,layers:{x:{parent:'x',frames:[make(1)]}}}])
  compare('raster',fn=>fn(bad));
compare('raster',fn=>{
  const frame=Uint8Array.from({length:4096*5*4},(_,i)=>i*13);
  const plane={frames:[frame],opacity:.35};
  const r=fn({width:4096,height:5,layers:{a:plane,b:plane}});
  return [r.layer('a').data.slice(65528,65544),r.composite().data.slice(32760,32776),r.composite().data.slice(-8)];
});
for(const options of [{tag:'missing'},{parts:{front:{hold:-1}}},{strips:[{}]},{parts:{other:{}}}])
  compare('raster',fn=>fn(source).spriteDesync(options));
compare('operations.anim%2EspriteDesync.instantiate',fn=>{
  const run=fn(),take=original.KIT.procedural.takeTime.create({fps:24}).at(1);
  return [...settings.map(options=>run({source,options},{time:.22,take})),run({source:{...source,fps:12},options:{}},ctx)];
});
compare('operations.anim%2EspriteDesync.instantiate',fn=>fn()({source,options:{}},{time:0,take:{}}));
const patchSource={width:4,height:3,data:Uint8Array.from({length:24},(_,i)=>i),pivot:[2,1]};
const banks={a:{width:3,height:2,data:Array.from({length:12},(_,i)=>100.5-i)}};
const blocks=[{rect:[-1,1,7,3],from:[0,0],bank:'a'},{rect:[1,-1,4,4],from:[0,0]}];
const patch=(options,donors=banks)=>compare('operations.fx%2EblockSubstitute.run',
  fn=>fn({source:patchSource,banks:donors,options}));
for(const channels of [1,2,3,4]){
  const mask={width:4,height:3,channels,data:Uint8Array.from({length:12*channels},(_,i)=>i*97)};
  for(const maskChannel of [0,1,3,'r','g','b','alpha','luma',null,'x'])patch({blocks,mask,maskChannel});
}
for(const options of [undefined,{blocks},{blocks:[blocks[1]]},{blocks:[{rect:[90,0,5,5],bank:'a'}]},
  {blocks:[{rect:[0,0,0,1]}]},{blocks:[null]},{blocks,mask:{}},{blocks,maskThreshold:Infinity}])patch(options);
for(const donors of [null,{},images,{a:images.n3}])patch({blocks},donors);
const issuedTake=original.KIT.procedural.takeTime.create({fps:24}).at(2);
const [jsSprite,inkSprite]=paths.get('operations.anim%2EspriteDesync.instantiate');
assert.deepEqual(inkSprite()({source,options:settings[2]},{time:.25,take:linkedFrame(issuedTake)}),
  jsSprite()({source,options:settings[2]},{time:.25,take:issuedTake}));
const fx=(name,source,options)=>compare('operations.fx%2E'+name+'.run',fn=>fn({source,options},ctx));
for(const input of [patchSource,...Object.values(images)]){
  for(const options of [{},{preset:'tracking',density:.8,opacity:.35},{preset:'chroma',seed:4},{preset:'bad'}])
    fx('tvStatic',input,options);
  for(const edits of [undefined,[],[{mode:'skip',start:0},{mode:'repeat',start:2}],
    [{mode:'blank',start:1,count:3},{mode:'repeat',source:0,start:2}],
    [{mode:'repeat',start:0,source:5}],[{mode:'skip',start:90}],[null],[{mode:'bad',start:0}]])
    fx('scanlineRemap',input,{edits});
}
const frames=Array.from({length:4},(_,i)=>({width:7,height:4,channels:1,
  data:Uint8Array.from({length:28},(_,j)=>j===9+i||j===16+i?255:0)}));
for(const options of [{},{fps:10,channel:0,contours:true},{fps:-1},{contours:1}]){
  compare('operations.fx%2EregionObservations.run',fn=>fn({frames,options}));
}
const tracking=compare('operations.fx%2EtrackRegions.instantiate',fn=>{
  const run=fn(),options={fps:10,channel:0};
  const samples=[0,.1,.3,.3,.1].map(time=>run({frames,options},{time}));
  assert.equal(samples[2],samples[3]);
  run.clear();
  return [...samples,run({frames,options},{time:.2})];
});
assert.equal(tracking[2].frame,3);
compare('operations.fx%2EtrackRegions.instantiate',fn=>fn()({frames:[frames[0],images.n1],options:{}},{time:0}));
for(const parents of [[2,2,-1],[1,2,3,-1],[-1,3,3,1],[2,0,1],[1,4],[1,2,1,4,3]]){
  const layers=Object.fromEntries(parents.map((parent,i)=>['p'+i,{frames:[make(i)],...(parent>=0&&{parent:'p'+parent})}]));
  compare('raster',fn=>fn({...source,layers,tags:{}}).snapshot());
}
compare('raster',fn=>fn(source).spriteDesync({time:2,tag:'wrap',strips:[
  {rect:[0,0,1,1],hold:0},{rect:[1,0,1,1],hold:0},{rect:[1,0,1,1],offset:1}]}));
const mouth='operations.raster%2EmouthCels.instantiate';
const sheet={format:'ink-studio/mouth-cels',version:1,id:'face',fps:24,frames:5,
  rig:{grid:[2,1],size:[1,1],origin:[1,0],poses:['rest','open'],rest:'rest'},
  holds:[{id:'a',from:0,to:1,pose:'rest',approval:'approved',phones:[]},
    {id:'b',from:1,to:4,pose:'open',approval:'proposed',phones:['phone-1']},
    {id:'c',from:4,to:5,pose:'rest',approval:'approved',phones:[]}]};
const face={width:2,height:1,data:Uint8Array.from(make(10)),pivot:[1,0]};
const cels=Object.fromEntries(['rest','open'].map((key,i)=>[key,{width:1,height:1,data:Uint8Array.of(10,i*255,15,128)}]));
const args={sheet,face,cels,approvedOnly:false};
const played=compare(mouth,fn=>{
  const run=fn(),at=n=>run(args,{time:{numerator:n,denominator:24}});
  const rows=[-1,0,1,2,3,4,5,6].map(at);
  assert.equal(rows[2].hold,rows[4].hold);
  assert.notEqual(rows[6].hold,rows[7].hold);
  assert(Object.isFrozen(rows[2].hold)&&Object.isFrozen(rows[2].hold.phones));
  assert.throws(()=>run({...args,approvedOnly:true},{time:0}),/animator approval/);
  assert.equal(at(1).hold,rows[2].hold);
  assert.notEqual(run({...args,sheet:{...sheet}},{time:0}).hold,rows[1].hold);
  return [...rows,run(args,{take:issuedTake})];
});
assert.equal(played[2].hold.pose,'open');
assert.deepEqual(paths.get(mouth)[1]()({...args,approvedOnly:undefined},{take:linkedFrame(issuedTake)}),played.at(-1));
for(const changes of [{frames:6},{fps:0},{rig:{...sheet.rig,origin:[2,0]}},{holds:[sheet.holds[1]]},
  {id:'constructor'},{holds:[{...sheet.holds[0],to:'1'}]},{rig:{...sheet.rig,poses:['open']}}])
  compare(mouth,fn=>fn()({...args,sheet:{...sheet,...changes}},{time:0}));
for(const input of [{approvedOnly:true},{cels:{}},{face:{}}])compare(mouth,fn=>fn()({...args,...input},{time:0}));
compare(mouth,fn=>fn()(args,{take:{}}));
assert.equal(paths.size,18);
assert.deepEqual(used,new Set(paths.keys()));
report();
