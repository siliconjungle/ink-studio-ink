import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as generator} from '../build/portfield/generator.mjs';
import {functions as weather} from '../build/portfield/weather.mjs';
import {functions as sample} from '../build/portfield/sample.mjs';
import {functions as plasma} from '../build/portfield/plasma.mjs';
import {functions as assets} from '../build/portgraph/assets.mjs';
import {installAssets} from '../web/portgraph-assets.mjs';
import {functions as effects} from '../build/portfield/effects.mjs';
import {functions as sprite} from '../build/portfield/sprite.mjs';
import {functions as objects} from '../build/portfield/objects.mjs';
import {functions as plume} from '../build/portfield/plume.mjs';
import {installGenerator} from '../web/portfield-generator.mjs';

const {near,report}=suite('portfield-generator');
const ref=original.KIT.procedural.generator,api={},ops={};
const linked=new Map();
const load=path=>linked.get(path)??path.split('.').reduce((o,key)=>o[decodeURIComponent(key)],original);
installAssets({ink:()=>assets,load,provide:(path,fn)=>linked.set(path,fn)});
const modules={portfield_plume:plume,portfield_objects:objects,portfield_effects:effects,portfield_sprite:sprite,portfield_plasma:plasma,portfield_generator:generator,portfield_weather:weather,portfield_sample:sample};
installGenerator({ink:key=>modules[key],load,
  provide(path,fn){
    if(path.endsWith('.run'))ops[decodeURIComponent(path.split('.').at(-2))]=fn;
    else api[path.split('.').at(-1)]=fn;
  }});
const source={width:3,height:2,channels:4,data:Uint8Array.from({length:24},(_,i)=>i*10)};
const context={time:1.125,seed:73};
function check(key,options){
  const args=key==='projectSphere'?[source,options]:[options];
  const name='proc.'+key;
  for(const [before,after,params] of [[ref[key],api[key],args],[ref.operations[name].run,ops[name],[{source,options},context]]]){
    let expected;
    try{expected=before(...params);}catch(e){
      assert.throws(()=>after(...params),{name:e.name,message:e.message});
      continue;
    }
    const output=after(...params);
    near(expected,output,key);
    for(const attr of Object.keys(expected))if(expected[attr]?.data)assert.deepEqual(output[attr].data,expected[attr].data,key+'.'+attr);
  }
}
const size={width:21,height:16};
for(const key of ['flowPlume','sphereMap','projectSphere','rain','sparks','cellEdges','plasma']){
  check(key,size);check(key,{...size,width:0});check(key,{width:2,height:3,seed:-1});
}
for(const options of [{spacing:2,jitter:0},{spacing:4.25,seed:-93},{spacing:1}])check('cellEdges',{...size,...options});
for(const options of [{widths:[2,3],start:[1,0],end:[12,13],bands:3,time:-1.25,seed:-34},
  {taper:0,turbulence:0,palette:['#000001','#00ff00']},{start:[1,1],end:[1,1]}])check('flowPlume',{...size,...options});
for(const key of ['sphereMap','projectSphere']){
  for(const options of [{steps:1,yaw:-7,pitch:1,roll:.4,filter:'linear'},{light:[0,0,0]},
    {radius:4,center:[4.5,4.5],steps:7,ambient:0,rim:0},{filter:'bad'}])check(key,{...size,...options});
}
for(const options of [{preset:'snow',count:15,time:-3},{wind:0,speed:13,length:2},{count:0},{preset:'hail'},
  {mask:{...size,channels:1,data:new Float32Array(size.width*size.height).fill(.5)}}])check('rain',{...size,...options});
for(const options of [{time:2.2,rate:19,origin:[5,8],gravity:-2,tail:.04},{time:-1},{tail:0},{lifetime:[.2,.1]}])
  check('sparks',{...size,...options});
for(const opts of [{geometry:[{id:'a',type:'spiral',arms:-3,wave:'triangle'}],motion:{a:{rate:1,velocity:[1,-2]}},palette:[0,1,2]},
  {geometry:[{id:'bad',weight:0}]},{palette:[]},{geometry:[{id:'x'}],motion:{bad:{phase:0}}}]){
  check('plasma',{...size,...opts});
}
for(const options of [{radius:.5},{radius:.4,mask:(x,y)=>x-y,attempts:3,maxPoints:8},
  {grid:{id:'g',origin:[0,0],step:.3},mask:source},{bounds:{min:[0,0,0],max:[1,1,1]},mask:source,maxPoints:6},
  {mask:{}},{grid:{},maxPoints:4}])check('scatter',options);
for(const layers of [[],[{source}],[{source,repeat:'xy',velocity:[1,2],factor:[1,.3]}]]){
  const options={...size,camera:[-1,2]};
  near(ref.parallax(layers,options),api.parallax(layers,options));
  near(ref.operations['proc.parallax'].run({layers,options},context),ops['proc.parallax']({layers,options},context));
}
assert.throws(()=>api.parallax([{}]),RangeError);
for(const [key,...args] of [
  ['sample',(x,y)=>x+y,size],['sample',{sample:(x,y,z,t)=>({value:t-y})},{...size,time:3}],
  ['repeat',source,{...size,scale:[.8,1.2]}],['repeat',source],
  ['path',[[1,2],[2,4],[7,5]],{closed:true,samples:8}],['path',[[0,0,1],[2,3,4]]],
  ['tileImage',{status:'ok',width:2,height:1,tiles:['cell',null]},{cell:source}],
  ['smpteColorBars',size],['smpteColorBars',{...size,pattern:'rp219'}],
  ['tvStatic',size],['tvStatic',{...size,preset:'tracking',time:1.2,seed:-9}]
])near(ref[key](...args),api[key](...args),key);
for(const kind of ['dots','stripes','brick','rings','checker','chevrons']){
  const options={kind,axes:'xz',angle:.4,offset:[1,-1],velocity:[-2,2]};
  const x=ref.pattern(options),y=api.pattern(options);
  for(let i=0;i<20;i++)near(x(i,0,-i,i/5),y(i,0,-i,i/5));
}
for(const key of ['pattern','sample','path','repeat','tileImage','tvStatic','smpteColorBars']){
  let error;
  try{ref[key]({width:0,kind:'bad'});}catch(e){error=e;}
  assert.ok(error,key);
  assert.throws(()=>api[key]({width:0,kind:'bad'}),{name:error.name,message:error.message});
}
for(const options of [{detail:4,branches:3},{detail:8,branches:0,haloRadius:0,seed:-9,time:-2},
  {points:[[1,1],[5,8],[18,8]],branchReach:0},{detail:0}])check('discharge',{...size,...options});
for(const options of [{layers:4,segments:8},{layers:5,segments:12,seed:123,time:-.3,turns:-2},{breakup:1},{segments:1}])
  check('vortex',{...size,...options});
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const field={bounds,sample:(x,y,z)=>Math.hypot(x,y,z)-.83};
const params={...size,steps:32,orbit:[.5,.2],roll:.3,bands:3};
const surface=ref.fieldSprite(field,params).surface;
const frame={...bounds,span:[2,2,2],center:[0,0,0]};
for(const projection of ['xy','xz','yz','cylinder-y','triplanar']){
  const input={texture:source,projection,filter:'linear',maskTexture:source,scale:[1.1,.9],offset:[.1,.2],
    mask:(x,y,z)=>x-y,maskFeather:.3,ramp:['#336699','#ff6600']};
  const compare=(a,b)=>{
    assert.equal(a.format,b.format);
    for(const pos of [[.3,.2,.1],[-.8,.4,.6],[.7,-.2,0]])for(const normal of [[0,0,0],[1,0,0],[.5,-.3,.8]]){
      const left=[0,0,0],right=[0,0,0],args=[pos,normal,frame,.6,0];
      near(a.sample(...args,left),b.sample(...args,right));near(left,right);
    }
  };
  compare(ref.fieldMaterial(input),api.fieldMaterial(input));
  const {texture,maskTexture,ramp,mask,...options}=input;
  const row={options,texture,maskTexture,ramp,mask};
  compare(ref.operations['proc.fieldMaterial'].run(row).value,ops['proc.fieldMaterial'](row).value);
}
for(const options of [params,{...size,scale:5,bands:1,paint:(p,n,t)=>[128,10,t*100]}]){
  const a=[ref.fieldMaterial({texture:source})],b=[api.fieldMaterial({texture:source})];
  near(ref.fieldSprite(field,{...options,materials:a}),api.fieldSprite(field,{...options,materials:b}));
  near(ref.shadeFieldSprite(surface,a),api.shadeFieldSprite(surface,b));
  for(const key of ['proc.fieldSprite','proc.fieldSpriteShade']){
    const p={source:field,surface,options};
    near(ref.operations[key].run({...p,materials:a},context),ops[key]({...p,materials:b},context));
  }
}
near(ref.shadeFieldSprite(surface),api.shadeFieldSprite(surface));
near(ref.fieldSprite(()=>0,{...size,bounds}),api.fieldSprite(()=>0,{...size,bounds}));
assert.throws(()=>api.fieldSprite(null),RangeError);
assert.throws(()=>api.fieldMaterial({projection:'bad'}),RangeError);
assert.throws(()=>api.shadeFieldSprite({}),TypeError);
for(const species of ['pine','broadleaf','bare','other'])
  for(const levels of [1,4,6])check('tree',{...size,species,levels,pixelsPerUnit:6,seed:-23});
check('tree',{...size,species:'bare',foliage:'#445566',root:[.2,.3,.4]});
for(const end of [[1,1,0],[0,2,0],[-1,1,3]])for(const sag of [0,.01,.5]){
  const start=[0,0,0],options={...size,sag,segments:10,pixelsPerUnit:5};
  near(ref.cable(start,end,options),api.cable(start,end,options));
  const args={start,end,options};
  near(ref.operations['proc.cable'].run(args),ops['proc.cable'](args));
}
for(const mask of [undefined,source,{...source,width:1}])
  check('reaction',{width:3,height:2,steps:4,mask,spots:[1,3],threshold:100});
for(const representation of ['volume','splat','other'])
  for(const time of [0,1.75])check('plume',{...size,representation,time,pixelsPerUnit:6,slices:5});
check('plume',{...size,slices:1});
const band={id:'ridge',source,radius:10,height:[-2,4]};
for(const bands of [[band],[band,{...band,id:'b',gain:'sun',repeat:3}],[band,band],[],[{...band,tint:''}]]){
  const options={camera:{yaw:[0,180],pitch:[-80,0],fade:{yaw:90}}};
  for(const [before,after,args] of [[ref.horizon,api.horizon,[bands,options]],
    [ref.operations['proc.horizon'].run,ops['proc.horizon'],[{bands,options}]]]){
    let expected;
    try{expected=before(...args);}catch(e){assert.throws(()=>after(...args),{name:e.name,message:e.message});continue;}
    near(expected,after(...args));
  }
}
assert.equal(Object.keys(api).length,26);
assert.equal(Object.keys(ops).length,19);
for(const key of ['sample','tvStatic']){
  const args=key==='sample'?[()=>1,null]:[null];
  assert.throws(()=>ref[key](...args),TypeError);
  assert.throws(()=>api[key](...args),TypeError);
}
report();
