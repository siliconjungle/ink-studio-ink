import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/core.mjs';
import {installCore as install} from '../web/portgraph.mjs';

const {near,vec,random,report}=suite('portgraph-core');
const paths=new Map(),used=new Set();
install({ink:name=>{assert.equal(name,'portgraph_core');return I;},provide(path,fn,options){
  assert(!options?.partial&&!paths.has(path));
  const before=path.split('.').reduce((obj,k)=>obj[k.replaceAll('%2E','.')],original);
  assert.equal(typeof before,'function',path);
  paths.set(path,[before,fn]);
}});
function pair(name,method,arrays=false){
  const path='KIT.procedural.graph.'+(arrays?'arrays.':'')+'operations.'+name.replace('.','%2E')+'.'+method;
  used.add(path);
  return paths.get(path);
}
function compare([before,after],args,label){
  let expected;
  try{expected=before(args);}
  catch(e){
    assert.throws(()=>after(args),{name:e.name,message:e.message},label);
    return;
  }
  const actual=after(args);
  assert.deepStrictEqual(actual,expected,label);
  near(expected,actual,label);
  return actual;
}
function specialize(name,type,operation,params={},inputs={}){
  const [before,after]=pair('fn.'+name,'specialize');
  const node={type,params:{operation,...params},inputs},label=JSON.stringify([name,node]);
  let expected;
  try{expected=before(node);}
  catch(e){
    assert.throws(()=>after(node),{name:e.name,message:e.message},label);
    return ()=>{};
  }
  const actual=after(node);
  assert.deepEqual({...actual,run:null},{...expected,run:null},label);
  return args=>compare([expected.run,actual.run],args,label+' '+JSON.stringify(args));
}
for(const type of ['integer','number']){
  const ops=['add','subtract','multiply','divide','modulo','min','max','power','negate','abs','clamp'];
  if(type==='number')ops.push('floor','ceil','round','sqrt','sin','cos','tan','exp','log','atan2','lerp','smoothstep');
  for(const op of ops){
    const run=specialize('math',type,op);
    for(const [a,b] of [[0,-0],[-0,2],[-7,2],[3,-3],[1,120],[-1,131],[0,53],[2,53],[2,52],
      [Number.MAX_SAFE_INTEGER,3],[-10,0],...(type==='number'?[[.5,-.5],[-.2,.3],[1e300,1e-100]]:[])])
      run({a,b,min:-2,max:3,x:b,y:a,t:.3});
    if(['clamp','smoothstep'].includes(op))run({a:1,min:2,max:1});
  }
}
specialize('math')({a:1,b:3});
specialize('math','number','smoothstep')({min:-1e308,max:1e308,a:1});
for(const op of ['sin','cos','tan','atan2','exp','log','power','modulo','round','smoothstep']){
  const evaluate=specialize('math','number',op);
  for(let i=0;i<40;i++){
    const a=random()*16,b=random()*3-1;
    evaluate({a,b,x:b,y:a,min:-1,max:12});
  }
}
for(const op of ['divide','power']){
  const evaluate=specialize('math','integer',op);
  for(const a of [Number.MIN_SAFE_INTEGER,-1,0,1,2,Number.MAX_SAFE_INTEGER]){
    for(const b of [-3,-1,0,1,2,3,51,53,Number.MAX_SAFE_INTEGER])evaluate({a,b});
  }
}
specialize('math','integer','sin');
specialize('math','unknown');
specialize('math','number','add',{}, {operation:{input:'op'}});
specialize('math','number','add',{}, {operation:{value:'subtract'}})({a:3,b:1});
for(const rounding of ['exact','floor','ceil','round','trunc','bogus',undefined]){
  for(const a of [-0,-.5,-.1,1,1.5,1e20]){
    compare(pair('fn.toInteger','run'),{a,rounding},'toInteger');
    specialize('cast','integer',undefined,{from:{value:'number'}})({a,rounding});
  }
}
for(const from of ['integer','number','unitScalar','boolean'])
  for(const to of ['integer','number','unitScalar','boolean'])
    for(const a of from==='boolean'?[false,true]:[-1,0,.5,1])specialize('cast',to,undefined,{from})({a,rounding:'round'});
specialize('cast','integer',undefined,{from:'string'});
specialize('cast','string',undefined,{from:'integer'});
for(const op of ['and','or','xor','not',undefined])
  for(const a of [false,true])for(const b of [false,true])specialize('logic',undefined,op)({a,b});
specialize('logic',undefined,'bad');
specialize('logic',undefined,'and')({a:true});
for(const op of ['add','sin','clamp','atan2','lerp','smoothstep','divide','modulo'])
  specialize('math','number',op)({a:undefined});
for(const op of ['scale','lerp','clamp','add'])
  specialize('vector','vec2',op)({a:[1,2],b:op==='add'?undefined:[2,3]});
compare(pair('fn.toInteger','run'),{rounding:'floor'},'missing rounding input');
specialize('compare','number','eq')({a:1});
specialize('compare','number','lt')({a:1});
for(const [type,a,b] of [['number',1,2],['integer',-2,-2],['boolean',false,true],['unitScalar',.4,.4],
  ['string','𐀀','\ue000'],['string','abc','abcd'],['vec2',[1,2],[1,2]],['vec3',[1,2,3],[1,2,4]],
  ['vec4',[1,2,3,4],[2,3,4,5]],['srgb',[1,0,1],[1,0,1,0]],['srgb-linear',[1,0,0],[1,0,0]]]){
  for(const op of ['eq','ne','lt','lte','gt','gte'])specialize('compare',type,op)({a,b});
  for(const condition of [true,false]){
    const result=specialize('select',type)({condition,whenTrue:a,whenFalse:b});
    assert.equal(result.value,condition?a:b);
  }
}
specialize('select','other');
for(const op of ['concat','length','contains'])
  for(const [a,b] of [['',''],['🫐 café','fé'],['a\0b','c'],['\ud800','\ud800'],['😀','\ud83d']])
    specialize('text',undefined,op)({a,b});
specialize('text',undefined,'bad');
for(const n of [2,3,4]){
  const type='vec'+n,a=[1,-2,3,4].slice(0,n),b=[3,2,1,2].slice(0,n);
  for(const op of ['compose','splat','component','scale','dot','length','distance','normalize','project','reflect',
    'clamp','lerp','negate','abs','cross']){
    const run=specialize('vector',type,op);
    run({a:op==='splat'?1:a,b,x:1,y:2,z:3,w:4,index:1,min:0,max:2,t:.5,factor:3});
    if(['normalize','project','reflect','distance','length'].includes(op)){
      run({a:a.map(()=>0),b:b.map(()=>0)});
      run({a:a.map(()=>Number.MAX_VALUE),b});
      for(let i=0;i<12;i++)run({a:vec(n,100),b:vec(n,10)});
    }
  }
  for(const op of ['add','subtract','multiply','divide','min','max','modulo','power'])
    for(const operands of [[type,'number'],['number',type],[type,type],['number','number'],[]]){
      specialize('vector',type,op,{operands})({a:operands[0]==='number'?2:a,b:operands[1]==='number'?2:b});
    }
  specialize('vector',type,'append')({a:n===2?2:a.slice(1),b:5});
  specialize('vector',type,'append',{operands:['vec2','vec2']})({a:[1,2],b:[3,4]});
  specialize('vector',type,'component')({a,index:-1});
  specialize('vector',type,'divide')({a,b:a.map(()=>0)});
  for(const pattern of ['r','yx','stst','zz','w','rgba','xr',''])
    specialize('vector',type,'swizzle',{pattern:{value:pattern}})({a});
}
specialize('vector','vec5');
for(const type of ['srgb','srgb-linear']){
  const a=[.3,.5,.7],b=[.1,1,.2,.8];
  for(const op of ['compose','convert','component','luminance','mix',undefined]){
    const run=specialize('color',type,op);
    for(const t of [0,.5,1])run({a,r:0,g:.5,b:op==='compose'?1:b,alpha:.5,t,index:1});
    if(op==='mix')run({a:[0,1,0,0],b:[1,0,0,0],t:.5});
  }
}
specialize('color','rgb');
function run(name,args){return compare(pair(name,'run'),args,name);}
for(const key of ['pixelToUV','uvToPixel']){
  for(const point of [[.5,-1],[1,2],null,[1e308,0]])run('coord.'+key,{point,width:100,height:32});
  run('coord.'+key,{point:[0,0],width:0,height:2});
}
for(const ortho of [true,false]){
  const grid={width:640,height:480,tangent:.5,ortho,clipNear:.1,clipFar:100,
    view:new Float64Array([1,0,0,0,0,1,0,0,0,0,1,0,-2,3,0,1])};
  for(const point of [[2,-3,-1],[2,1,0],[5,3,-8],[1,-4,-101],[2,3]]){
    const out=run('coord.project',{point,grid});
    if(out)run('coord.unproject',{grid,point:out.value,depth:out.depth});
  }
  run('coord.unproject',{grid,point:[2,1],depth:0});
  grid.view[0]=-1;
  run('coord.project',{grid,point:[2,3,-1]});
  run('coord.unproject',{grid:null,point:[1,1],depth:1});
  const rotated={...grid,view:[0,0,1,0,0,1,0,0,-1,0,0,0,0,0,0,1]};
  const out=run('coord.project',{grid:rotated,point:[-3,1,2]});
  run('coord.unproject',{grid:rotated,point:out.value,depth:out.depth});
}
for(const key of ['fromRGB8','toRGB8','toLinear','toDisplay']){
  for(const source of [[.04045,.0031308,1,0],[255,0,127,32],[1,-1,2],[0,0],null,[-0,0,-0,-0],
    ...Array.from({length:16},()=>[random(),random(),random(),random()])])
    run('color.'+key,{source});
  for(const outOfRange of ['error','bad'])run('color.'+key,{source:[2,-1,.5],outOfRange});
}
for(const key of ['rasterToLinear','rasterToDisplay']){
  for(const data of [new Uint8Array([12,235,64,128]),[1,.5,0],new Float32Array([1,0,.5,.2]),[2,0,0,2],[1,2],[0,0,NaN]]){
    run('color.'+key,{source:{width:1,height:1,data,pivot:[3,1]}});
    run('color.'+key,{source:{width:1,height:1,data},outOfRange:'error'});
  }
  run('color.'+key,{source:{width:1,height:1,data:[0,0,0],pivot:[0]}});
}
for(const arraysAlias of [false,true]){
  const f=pair('array.broadcast','run',arraysAlias);
  for(const mode of ['cycle','zip','hold','cartesian','cartesianReverse','bad']){
    for(const arrays of [{z:[1,2],a:['A','B'],x:[{},null]},{j:[1],k:[2,3,4]},{a:[],b:[1]},[],{},null,{a:0}])
      compare(f,{arrays,mode},'broadcast '+mode);
    compare(f,{arrays:{a:[1,2],b:[2,3]},mode,limit:1},'budget');
  }
}
const plane={width:2,height:2,data:[2,3,0,1],pivot:[1,1]};
const rgba={width:2,height:2,data:new Uint8ClampedArray([1,2,3,4,200,11,99,0,109,102,255,252,1,2,3,255])};
for(const color of [undefined,[.5,42,255],[1,0,0,.5],[256,0,0]])run('raster.canvas',{width:2,height:1,color});
run('raster.canvas',{width:8193,height:1});
for(const index of [0,1,2,-1,.5,NaN]){
  const sources=[plane,rgba],out=run('raster.select',{index,sources});
  if(out)assert.equal(out.value,sources[index]);
}
for(const planes of [[1,plane,0,plane],[plane],[rgba],[],[1,2]])run('raster.channels',{planes});
for(const source of [plane,rgba,{...plane,data:[-20,18.5,64,255,19,0,1,300]},
  {...plane,data:new Float32Array([1,2,3,5,6,7,256,-1,.5,.1,.2,.3])}]){
  const before=source.data.slice();
  run('raster.rgba',{source});
  for(const channel of [0,2,'r','g','b','luma','alpha','bad']){
    run('raster.channel',{source,options:{channel}});
    run('raster.mask',{source,mask:rgba,options:{channel,invert:true,scale:100}});
  }
  for(const order of [undefined,['b','g','r'],['alpha',{channel:'luma',gain:2,bias:-4},.5,'r'],[],['bad','g','b']])
    run('color.channels',{source,options:{order}});
  for(const op of ['add','subtract','multiply','divide','min','max','difference','power','greater','less','equal','bad'])
    for(const b of [2,0,rgba,plane])run('raster.math',{a:source,b,op});
  for(const options of [{},{amount:.2,maskMode:'mean',channels:5,keepTransparentRGB:true,invert:true},{amount:2}])
    for(const mask of [null,rgba])run('raster.mix',{source,edited:rgba,mask,options});
  for(const x of [0,1,2])run('raster.crop',{source,options:{x,y:1,width:1,height:1}});
  for(const filter of ['nearest','bilinear','bad'])for(const premultiply of [false,true])
    run('raster.resize',{source,options:{width:5,height:3,filter,premultiply}});
  for(const fill of ['stretch','repeat','bad'])for(const insets of [[1,0,0,1],[0,0,0,0],[2,0,1,1]])
    run('raster.nineSlice',{source,options:{width:5,height:3,insets,fill}});
  assert.deepEqual(source.data,before);
}
for(const source of [{...plane,pivot:[1]},{...plane,data:[Infinity,0,0,0]},null]){
  run('raster.rgba',{source});
  run('color.channels',{source});
}
for(const mode of ['normal','multiply','screen','overlay','hardLight','softLight','darken','lighten',
  'difference','exclusion','add','subtract','invalid']){
  const options={opacity:.74,mode,mask:rgba,maskOptions:{channel:'alpha'},tint:[.3,1,.8]};
  run('raster.blend',{background:plane,foreground:rgba,options});
  for(const order of ['stack','height','depth']){
    const layers=[{source:plane,height:plane,depth:1},{source:rgba,...options,height:1,depth:plane},
      {source:rgba,x:1,y:-1,depth:1,height:.7}];
    for(const softness of [0,1])run('raster.'+order,{width:3,height:2,layers,options:{softness,bias:.25}});
  }
}
for(const order of ['stack','height','depth']){
  for(const layers of [[],[{source:rgba,tint:[1,2,3]}],[{source:plane,mask:rgba,maskOptions:{scale:0}}],null])
    run('raster.'+order,{width:1,height:1,layers});
  run('raster.'+order,{width:1,height:1,layers:[],options:{softness:-1}});
}
for(const [path,[before,after]] of paths){
  if(path.includes('.graphFunctions.operations.')){
    const [originalOp,portedOp]=paths.get(path.replace('.graphFunctions.','.graph.'));
    // These are the same factories on two public branches. Every variant
    // compared above must have the same implementation on both branches.
    assert.equal(before,originalOp);
    assert.equal(after,portedOp);
    used.add(path);
  }
  if(path.endsWith('.arrays.broadcast')){
    for(const options of [undefined,{mode:'cycle'},{mode:'zip'},{mode:'cartesianReverse',limit:5}]){
      compare([before,after].map(fn=>arrays=>fn(arrays,options)),{a:[1,2],b:[3]},path);
    }
    used.add(path);
  }
}
assert.deepEqual(used,new Set(paths.keys()));
assert.equal(paths.size,47);
report();
