import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as M} from '../build/portpixel/mesh.mjs';
import {functions as I} from '../build/portpixel/core.mjs';
import {installWarp as install} from '../web/portpixel.mjs';
const {near,report,random}=suite('pixel warp');
import {functions as RI} from '../build/portfield/raster.mjs';
import {functions as RO} from '../build/portfield/ops.mjs';
import {raster as rasterApi} from '../web/portfield-raster.mjs';
const R=rasterApi(RI,RO);
const load=path=>path.startsWith('KIT.procedural.raster.')?R[path.split('.').at(-1)]:lookup(path);
const lookup=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const functions=new Map();
install({ink:name=>({portpixel_core:I,portpixel_mesh:M})[name],original:lookup,load,
  provide(path,fn,options){
    assert.equal(typeof lookup(path),'function');
    assert.ok(!functions.has(path));
    functions.set(path,fn);
  }});
const seen=new Set();
function compare(name,args,invoke=(f,args)=>f(...args),throws=false){
  const path='KIT.procedural.rasterWarp.'+name;
  const expected=lookup(path),actual=functions.get(path);
  assert.equal(typeof actual,'function',name);
  if(throws){
    let error;
    try{invoke(expected,args);}catch(e){error=e;}
    assert.ok(error,name);
    assert.throws(()=>invoke(actual,args),{name:error.name,message:error.message});
  }else{
    const a=invoke(expected,args),b=invoke(actual,args);
    near(a,b,name,0);
    seen.add(path);
  }
}
const call=(name,...args)=>compare(name,args);
const bad=(name,...args)=>compare(name,args,undefined,true);
const graph=(name,input)=>call('operations.warp%2E'+name+'.run',input);
const width=5,height=3;
const raster=(channels,data)=>({width,height,channels,data});
const seq=(n,f)=>Array.from({length:n*width*height},(_,i)=>f(i));
const source=raster(4,Uint8Array.from(seq(4,i=>i%12===3?0:random()*256)));
const motion=raster(2,Float32Array.from(seq(2,()=>random()*4-2)));
const confidence=raster(1,Float32Array.from(seq(1,()=>random())));
const uv=raster(3,Float32Array.from(seq(3,i=>i%3===2?random():random()*2-.5)));
const matrix=[[1.2,-.1,-.2],[.03,.9,.05]];
const points=[[0,0],[.5,.5],[2.3,.8],[-1,2],[5,1],[4.99,2.9]];
const fields=[uv,original.KIT.procedural.rasterWarp.field({width,height,matrix})];
call('field',{width,height});
graph('field',{width,height,matrix});
bad('field');bad('field',{width,height,matrix:[]});
for(const edge of ['mirror','wrap','clamp','transparent'])for(const filter of ['nearest','linear']){
  const options={edge,filter,edgeV:'wrap'};
  call('sample',source,uv,options);
  graph('sample',{source,field:uv,options});
  call('composeFields',fields,options);
  graph('compose',{fields,options:{...options,width:7}});
  for(const Type of [Float32Array,Float64Array,Uint8Array])compare('createSampler',[source,options],(fn,args)=>{
    const at=fn(...args);
    return points.map(([u,v])=>{const out=new Type(5).fill(7);assert.equal(at(u,v,out),undefined);return out;});
  });
}
call('sample',source,fields[1]);call('composeFields',fields);
bad('sample',source,confidence);bad('sample',source,{...uv,data:uv.data.map(()=>2)});
bad('composeFields',[],{width,height});bad('composeFields',fields,{filter:'bad'});
bad('createSampler',source,{edge:'bad'});bad('createSampler',source,{filter:'bad'});
for(const mode of ['fromPolar','toPolar']){
  const options={mode,angle:-.7,clockwise:false,width:8,height:7,radii:[.1,.8]};
  call('polar',source,options);graph('polar',{source,options});
}
call('polar',source);bad('polar',source,{radii:[1,0]});
for(const edge of ['transparent','wrap','clamp']){
  const options={continuousEdges:true,center:[.2,-.3],scale:[3,-2],edge,units:'normalized'};
  call('displace',source,motion,options);graph('displace',{source,map:confidence,options});
}
call('displace',source,confidence);bad('displace',source,source);bad('displace',source,motion,{continuousEdges:true,edge:'mirror'});
call('refract',source,source);graph('refract',{source,map:confidence,options:{depth:2,heightScale:3}});
bad('refract',source,confidence,{index:0});
const options={scale:-.75,minConfidence:.3,confidence};
for(const s of [undefined,options]){
  compare('flowSampler',[motion,s],(fn,args)=>{
    const at=fn(...args);
    return points.map(([x,y])=>{const out=new Float32Array(2);assert.equal(at(x,y,out),out);return [at(x,y),out];});
  });
  call('flowPoints',points,motion,s);call('flow',source,motion,s);
}
graph('flow',{source,motion,confidence,options});graph('flowPoints',{points,motion,confidence:null,options});
bad('flowSampler',motion,{confidence:source});bad('flowPoints',[[0,Infinity]],motion);
bad('flow',source,confidence);
const from=[[0,0],[1,0],[0,1],[1,1]],to=[[.1,0],[1.1,-.3],[.25,.65],[1,1]];
const control={from,to,triangles:[[0,1,2],[1,3,2]]},grid={points:to,columns:2,rows:2};
const settings={width:9,height:6,edge:'transparent'};
call('mesh',source,control);graph('mesh',{source,control,options:settings});
call('mesh',source,{...control,to:from,triangles:Uint16Array.of(1,2,3)});
call('mesh',source,{...control,to:from.map(()=>[.5,.5])});
call('grid',source,grid);graph('grid',{source,control:grid,options:settings});
const other={...source,data:source.data.slice().reverse()};
for(const amount of [0,1,.2,.5]){
  call('morph',source,other,control,amount);
  graph('morph',{a:source,b:other,control,amount,options:settings});
}
bad('grid',source,{});bad('mesh',source,{...control,triangles:[0,0,1]});bad('morph',source,other,control,1.2);
const wide={width:1031,height:7,channels:1,data:Uint8Array.from({length:1031*7},(_,i)=>i*19)};
call('field',{width:wide.width,height:wide.height,matrix});
call('refract',source,wide,{depth:11});
call('polar',source,{width:wide.width,height:wide.height,angle:.2});
call('displace',source,{...wide,data:Array.from(wide.data)},{continuousEdges:true,edge:'transparent'});
assert.equal(seen.size,functions.size);
report();
