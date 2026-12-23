import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as generator} from '../build/portfield/generator.mjs';
import {functions as weather} from '../build/portfield/weather.mjs';
import {functions as sample} from '../build/portfield/sample.mjs';
import {functions as plasma} from '../build/portfield/plasma.mjs';
import {functions as assets} from '../build/portgraph/assets.mjs';
import {installAssets} from '../web/portgraph-assets.mjs';
import {installGenerator} from '../web/portfield-generator.mjs';

const {near,report}=suite('portfield-generator');
const ref=original.KIT.procedural.generator,api={},ops={};
const linked=new Map();
const load=path=>linked.get(path)??path.split('.').reduce((o,key)=>o[decodeURIComponent(key)],original);
installAssets({ink:()=>assets,load,provide:(path,fn)=>linked.set(path,fn)});
const modules={portfield_plasma:plasma,portfield_generator:generator,portfield_weather:weather,portfield_sample:sample};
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
assert.equal(Object.keys(api).length,16);
assert.equal(Object.keys(ops).length,9);
for(const key of ['sample','tvStatic']){
  const args=key==='sample'?[()=>1,null]:[null];
  assert.throws(()=>ref[key](...args),TypeError);
  assert.throws(()=>api[key](...args),TypeError);
}
report();
