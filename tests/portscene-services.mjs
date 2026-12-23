import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/services.mjs';
import {installServices} from '../web/portscene-services.mjs';

const {near,report,vec}=suite('scene graph services');
const lookup=path=>path.split('.').reduce((a,k)=>a[k],original);
const entries=new Map(),tested=new Set(),full=new Set();
installServices({ink(name){assert.equal(name,'portscene_services');return I;},load:lookup,
  provide(path,fn,{partial}){
    assert.equal(typeof lookup(path),'function',path);
    assert.ok(!entries.has(path),path);
    if(!partial)full.add(path);
    entries.set(path,fn);
  }});
const family=name=>method=>{
  const key=(name==='sceneGraph'?'KIT.':'KIT.procedural.')+name+'.'+method;
  assert.ok(entries.has(key),key);
  tested.add(key);
  return [lookup(key),entries.get(key)];
};
const G=family('sceneGraph'),S=family('sparseVolume'),M=family('sectionMeshes'),T=family('surfaceState');
function same(pair,...args){
  const [expected,actual]=pair.map(fn=>fn(...args));
  assert.deepStrictEqual(actual,expected);
  near(expected,actual,'value',0);
  return actual;
}
function fail([ref,fn],...args){
  let error;
  try{ref(...args);}catch(e){error=e;}
  assert.ok(error,'reference should reject input');
  assert.throws(()=>fn(...args),{name:error.name,message:error.message});
}
const base=same(G('transform'),{position:new Float32Array([1,2,3]),rotation:[.1,.2,.3,.9],scale:[1,-2,.5]});
assert.ok(Object.isFrozen(base)&&Object.isFrozen(base.position)&&Object.isFrozen(base.matrix));
for(const rotation of [[0,0,0,0],[1,2,3],[1e-12,0,0,0],[Infinity,0,0,1],Array(4).fill(Number.MAX_VALUE)])
  fail(G('transform'),{rotation});
same(G('transform'),{rotation:new Float64Array([1e300,-1e299,1e298,1e300])});
const shear=same(G('transform'),{matrix:[1,.2,.4,0,1,.5,.3,0,1]});
for(const frame of [base,shear,same(G('transform'))]){
  same(G('point'),frame,vec());
  same(G('compose'),frame,base);
  same(G('inverse'),frame);
}
for(let i=0;i<12;i++){
  const f=same(G('transform'),{rotation:vec(4),position:vec(),scale:[-1,.85,2]});
  same(G('inverse'),f);
  same(G('compose'),f,shear);
}
for(const value of ['root',{node:'root',socket:'end'},null,undefined])same(G('reference'),value);
fail(G('reference'),'constructor');
fail(G('transform'),{scale:0});
fail(G('compose'),base,{position:[0,0,0],matrix:Array(9).fill(0)});
fail(G('inverse'),{matrix:Array(9).fill(0)});
const nodes={child:{parent:{node:'root',socket:'end'},transform:shear},root:{transform:base,sockets:{end:{position:[1,1,0]}}}};
function exercise(create){
  const graph=create({nodes}),result=[graph.snapshot(),graph.update(),graph.frame('child'),graph.normal('child',[1,2,3])];
  graph.setVisible('root',false);
  result.push(graph.update(),graph.node('child'),graph.frame('child'));
  graph.setLocal('root',{scale:2});
  graph.reparent('child',null);
  result.push(graph.update(),graph.toLocal('child',[.7,.1,.3]),graph.snapshot());
  graph.add('new',{parent:'child'}).remove('new');
  graph.reset();
  return [...result,graph.snapshot(),graph.revision];
}
same(G('create').map(fn=>()=>exercise(fn)));
fail(G('create'),{nodes:{x:{parent:'x'}}});
fail(G('create'),{nodes:{x:{parent:'missing'}}});
fail(G('create'),{nodes:{x:{parent:{node:'p',socket:'missing'}},p:{}}});
const chain=Array.from({length:130},(_,i)=>['n'+i,i?{parent:'n'+(i-1)}:{}]);
fail(G('create'),{nodes:Object.fromEntries(chain)});
fail(G('create'),{nodes:Object.fromEntries([...chain].reverse())});
same(G('create').map(fn=>()=>fn({nodes:Object.fromEntries(chain.slice(0,129).reverse())}).update()));
function attach(fn,i){
  const graph=G('create')[i]({nodes});
  const world={data:new Float32Array(0),count:0,anim:{systems:[],add(s){this.systems.push(s);}}};
  const events=[];
  const light={p:[0,1,2],intensity:2,radius:2};
  const binding=fn(world,graph,{lights:[{node:'root',light}],
    adapters:[{node:'root',apply:f=>events.push(f.position),restore:()=>events.push('restore')}]});
  events.push({...light});
  graph.setLocal('root',{position:[3,2,1]});
  binding.apply();
  events.push({...light});
  binding.dispose();
  return [events,binding.disposed,world.anim.systems.length,world.sceneGraph];
}
same(G('attach').map((fn,i)=>()=>attach(fn,i)));
fail(G('attach'),{},{});
const rig={names:['','a','b'],list:[[],[0],[1]],M:Float32Array.from([base,shear,base].flatMap(f=>[...f.matrix,...f.position])),
  at:(id,p)=>id==='a'?[0,1,0]:p};
function snapshot({graph,geometry}){return [graph.snapshot(),geometry];}
same(G('fromRig').map(fn=>()=>snapshot(fn(rig,{parts:{b:{joint:[1,2,3],parent:'a'}}}))));
fail(G('fromRig'),null);
same(G('fromDiorama').map(fn=>()=>snapshot(fn({spec:{id:'mini',solids:[]},data:new Float32Array(0),count:0}))));
const data=new Float32Array(32);
data.set([1,2,3,1]);data.set([4,-3,.5,1],16);
same(G('fromDiorama').map(fn=>()=>snapshot(fn({spec:{id:'mini',solids:[]},data:data.slice(),count:2}))));
fail(G('fromDiorama'),{});

const grid={size:[4,3,2],origin:[-.5,2,1],spacing:[1,.5,.25]};
const fields={density:{},velocity:{units:'m/s'},signedDistance:{},temperature:{background:20}};
const options={grid,fields,brickSize:2};
const sample=(name,p,i)=>name==='velocity'?[p[1],-p[2],i/3]:name==='signedDistance'?i-4:i%4;
const {document}=same(S('bake'),options,sample);
assert.ok(Object.isFrozen(document.bricks));
const other=same(S('bakeSparse'),options,[0,3,7,12,20],sample).document;
const large={grid:{...grid,size:[100000,100000,100000]},fields:{fuel:{},density:{}},brickSize:16};
const last=1e15-1;
const sparseLarge=same(S('bakeSparse'),large,[0,2,4,6,8,10,12,14,16,last-1,last],()=>1).document;
same(S('inspect'),sparseLarge);
same(S('combine'),sparseLarge,sparseLarge);
same(S('sampler').map(fn=>()=>fn(sparseLarge).sample('fuel',[99999,50001.75,25000.875])));
same(S('inspect'),same(S('bakeSparse'),options,[],sample).document);
const sparse=JSON.parse(JSON.stringify(document));
same(S('create'),sparse);
same(S('inspect'),document);
same(S('extract'),document,['velocity','temperature']);
same(S('combine'),document,other,{operations:{density:'multiply',signedDistance:'subtract'},mix:.31});
const dense=same(S('dense'),document);
same(S('pack'),dense);
same(S('resample'),document,{grid:{...grid,spacing:[.8,.31,.4]},channels:['density','velocity']});
for(const filter of ['linear','nearest']){
  const samplers=S('sampler').map(fn=>fn(other,{filter}));
  for(const p of [[0,2.25,1.125],[-.5,2,1],[.75,2.9,1.3],[4,3,5],[-1,1,0]]){
    for(const name of Object.keys(fields))same(samplers.map(s=>()=>s.sample(name,p)));
  }
  same(samplers.map(s=>()=>s.field('velocity').sample(0,2.25,1.125)));
  same(samplers.map(s=>()=>s.density().bounds));
}
fail(S('sampler'),other,{filter:'other'});
fail(S('create'),{...sparse,bricks:[sparse.bricks[0],sparse.bricks[0]]});
fail(S('bake'),{...options,maxCells:1},sample);
fail(S('bakeSparse'),options,[2,1],sample);
fail(S('resample'),document,{});
fail(S('inspect'),{});
fail(S('combine'),document,other,{operations:{velocity:'multiply'}});
fail(S('dense'),document,{maxCells:1});
fail(S('pack'),{...dense,values:{}});
fail(S('extract'),document,[]);

const profile=[[-1,-1],[1,-1],[1,1],[-1,1]];
const loft=same(M('loft'),[{y:0,profile},{y:1,profile,roll:.15,scale:.8}],
  {attachments:[{id:'pin',section:'section-0',u:.35}]});
same(M('sweep'),[[0,0,0],[.1,1,.2],[.1,2,.4]],{shape:'round',twist:.03},{sides:6});
for(const shape of ['flat','rect','round'])
  same(M('sweep'),[[0,0,0],[.1,1,.2],[.1,2,.4]],{shape,w:t=>.11+t*.03,h:.05,fold:.13,cup:.2,round:.45},
    {sides:11,profileCreases:[0,4,9]});
same(M('sweep'),[[0,0,0],[1,0,0],[1,1,0],[0,1,0],[0,0,0]],{shape:'rect',round:0},{sides:8});
const turned=same(M('revolve'),[[[0,0],[1,0],[.8,1],[0,1]]],[1,0,0],{sides:8});
// Reversed and mirrored lofts retain the same local diagonal and corner IDs.
const backward=profile.slice().reverse();
const mirrored=same(M('loft'),[{y:0,profile:backward},{y:1,profile:backward,crease:.4},
  {y:2,profile:backward,roll:.04}],{pose:{scale:[-1,2,1]},sides:8,profileCreases:[0,2],capMaterial:'rim',
    attachments:[{id:'snap',section:'section-1',u:.72}]});
same(M('plan'),mirrored.source,{sections:[{id:'section-1',scale:1.4,crease:1,material:'brass'}]});
same(M('revolve'),[[[.5,0],[2,0],[2,2],[.5,2]],[[1,.5],[1.5,.5],[1.5,1],[1,1]]],
  [0,-.5,.3],{sides:7,profileCreases:[1,4]});
same(M('revolve'),[[[0,0],[0,1],[1,1],[1,0],[0,0]]],[0,0,0],{sides:5,profileCreases:[0,2]});
fail(M('revolve'),[[[0,0],[1,0],[1,0],[1,1],[0,1]]]);
fail(M('revolve'),[[[0,0],[2,0],[2,2],[0,2]],[[1,1],[3,1],[3,3],[1,3]]]);
fail(M('loft'),[{y:0,profile:[[0,0],[2,2],[1,0],[0,2]]},{y:1,profile}]);
same(M('create'),JSON.parse(JSON.stringify(loft.source)));
same(M('compile'),loft.source);
same(M('revision'),loft.source);
const longLoft={...loft.source,profileCreases:[3,-0,2,1],attachments:Array.from({length:180},
  (_,i)=>({id:'anchor-'+i,section:'section-0',u:i/180}))};
const loftSource=same(M('create'),longLoft);
assert.ok(Object.isFrozen(loftSource.attachments)&&Object.isFrozen(loftSource.sections[0].profile[0]));
assert.equal(M('create')[1](loftSource),loftSource);
same(M('revision'),longLoft);
for(const pose of [{position:undefined},{scale:[1,,1]},{position:NaN},{position:0n}])fail(M('create'),{...loft.source,pose});
same(M('plan'),loft.source,{sections:[{id:'section-0',center:[.2,.3]}]});
for(const u of [0,.3,.5,1])same(M('anchor'),loft.source,{section:'section-1',u},{mesh:loft.mesh});
same(M('anchor'),turned.source,{section:'section-0-0',u:.5});
for(const method of ['loft','sweep','compile','create','revolve','revision'])fail(M(method),{});
fail(M('plan'),loft.source,{sections:[]});
fail(M('anchor'),loft.source,{section:'missing',u:0});

const box={min:[.2,.3],max:[.6,.9]};
for(const uv of [[0,1],[0,1.1],[1,2,3],new Float32Array([0,1]),null])same(T('isUv'),uv);
for(const b of [box,{min:[0,1],max:[1,1]},null])same(T('window'),b);
same(T('into'),[.1,.2],box);
same(T('into'),[.3,.7]);
same(T('editBounds'),{padding:[.1,.4]});
same(T('editBounds'));
fail(T('editBounds'),{padding:[.5,.1]});
same(T('channels'),{level:{type:'number',min:1,max:3,default:2},ink:{type:'color'}});
fail(T('channels'),{heat:{type:'color'}});
const definitions=same(T('materialChannels'),{masks:['ash']});
fail(T('materialChannels'),{masks:['bad name']});
for(const [name,value] of Object.entries({paint:'#ffdd11',normal:[1,.2,.4],emission:[0,1,10],grime:.4,
  pigment:{swatch:'leaf',color:'#ABFF12'}}))same(T('valueOf'),definitions[name],value);
fail(T('valueOf'),definitions.normal,[0,0,0]);
const corners=[[0,0],[1,0],[1,1]].map(uv=>({chart:'top',uv}));
same(T('correspondence'),corners,[.1,.45,.45]);
same(T('correspondence'),[...corners.slice(0,2),{chart:'side',uv:[1,0]}],[0,0,1]);
fail(T('correspondence'),corners,[1,1,1]);
const brush={kind:'rect',min:[0,0],max:[1,1]};
const stamps=[{channel:'paint',value:'#ffff22',strength:.45,brush},
  {channel:'paint',value:'#af2345',strength:.7,brush:{...brush,kind:'bitmap',rows:['.#','#.']}},
  {channel:'heat',mode:'add',value:110,strength:.5,brush},
  {channel:'grime',value:.7,strength:.5,brush,window:box}];
const prepared=T('prepare').map(fn=>fn(stamps));
for(const p of [[0,1],[1,0],[.5,.5],[.25,.6]])same(prepared.map(row=>row.sample),p);
fail(T('prepare'),[{channel:'missing'}]);
const tip={format:'ink-studio/pixel-brush',version:1,width:1,height:1,slots:[0],anchor:[0,0],
  palette:[{id:'sky',color:'#44ffff'}],settings:{size:[1,1],angle:0,swatch:{mode:'original'}}};
const retained={kind:'retained',space:'uv',tip,at:[.5,.5],pixelSize:[.2,.2]};
const retainedSamples=T('prepare').map(fn=>fn([{channel:'paint',brush:retained}]).sample);
same(retainedSamples,[.5,.5]);
same(retainedSamples,[.2,.7]);
const stroke={kind:'stroke',points:[[.1,.1],[.9,.9]],width:.12};
same(T('prepare').map(fn=>fn([{channel:'wear',brush:stroke,value:.5}]).sample),[.5,.5]);
const chart={origin:[1,2,3],u:[2,0,0],v:[.1,1,0],stamps:[...stamps,
  {channel:'normal',value:[.5,.2,1],brush},{channel:'mask:ash',value:.2,brush},
  {channel:'roughness',value:.6,brush},{channel:'opacity',value:.8,brush}]};
same(T('restSampler').map(fn=>fn(chart,definitions).sample),[.2,.7]);
fail(T('restSampler'),{...chart,u:[0,0,0]});
const locate=T('projection').map(fn=>fn({charts:{top:chart},masks:['ash']}));
const normal=[0,0,1],p=[1.5,2.6,3];
const hit=same(locate,p,normal);
for(const coordinatesOnly of [true,false]){
  const stacked=T('projection').map(fn=>fn({masks:['ash'],charts:{
    tilted:{...chart,origin:[1,2,2.99],twoSided:true},top:chart
  }},{coordinatesOnly}));
  same(stacked,p,normal);
  same(stacked,p,[0,0,-1]);
}
same(locate,[1,2,4],normal);
same(locate,p,[0,0,-1]);
same(locate.map(l=>l.inspect),'top',p,normal);
same(locate.map(l=>l.chart('top').read),p,normal);
fail(T('projection'),{charts:{}});
const palette=[[0,0,0],[100,80,60],[230,220,100]];
const baseMaterial={r:[1,2],model:{roughness:.8,opacity:.7}};
same(T('ramp'),[1,2],palette,hit.values);
same(T('ramp'),[1],palette,{});
for(const fn of T('ramp')){
  const indices=[1,2];
  assert.equal(fn(indices,palette,{}),indices);
}
function inspectAppearance({model,...rest}){return {...rest,model:typeof model==='function'?model(p,normal):model};}
same(T('appearance').map(fn=>()=>inspectAppearance(fn(baseMaterial,hit,palette,p))));
same(T('appearance'),baseMaterial,{chart:'blank',values:{}},palette,p);
same(T('bind').map((fn,i)=>()=>{
  const state=fn(baseMaterial,locate[i],palette).surfaceState;
  assert.equal(state.locate,locate[i]);
  return inspectAppearance(state.apply(baseMaterial,hit,p));
}));
assert.equal(entries.size,41);
assert.equal(tested.size,entries.size);
assert.deepEqual(full,new Set(['KIT.sceneGraph.transform','KIT.sceneGraph.compose','KIT.sceneGraph.inverse','KIT.sceneGraph.point','KIT.sceneGraph.reference',
  'KIT.procedural.sectionMeshes.create','KIT.procedural.sectionMeshes.revision',
  ...['ramp','valueOf','correspondence','editBounds','window','into','isUv'].map(k=>'KIT.procedural.surfaceState.'+k)]));
console.log('Compared',tested.size,'paths,',full.size,'fully converted,',entries.size-full.size,'partial');
report();
