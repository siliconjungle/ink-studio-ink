import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portimages/core.mjs';
import {install} from '../web/portimages.mjs';

import {functions as colorInk} from '../build/portcolor/core.mjs';
import {install as installColor} from '../web/portcolor.mjs';
const services=new Map();
installColor({original:key=>key.split('.').reduce((o,k)=>o[k],original),ink:key=>{assert.equal(key,'portcolor_core');return colorInk;},
  provide:(key,fn,{partial=false}={})=>{if(!partial)services.set(key,fn);}});
const {report,near,random}=suite('portimages');
const axis=[.1,.2,.3],unitAxis=original.KIT.V.norm(axis),point=([x,y,z])=>({x,y,z});
near(point(unitAxis),I.normalize(point(axis),point([0,0,1])),'axis',0);
const matrix=I.rotation(point(unitAxis),45);
near(original.KIT.M.rot(unitAxis,Math.PI/4),Object.values(matrix).flatMap(v=>[v.x,v.y,v.z]),'rotation',0);
const ref=original.KIT.procedural.graphImages;
const prefix='KIT.procedural.graphImages.';
const paths=new Map(),seen=new Set();
const get=(root,name)=>name.split('.').reduce((target,key)=>target[key.replaceAll('%2E','.')],root);
install({ink:key=>{assert.equal(key,'portimages_core');return I;},load:key=>{assert.ok(services.has(key),key);return services.get(key);},
  provide(path,fn,{partial=false}={}){
    assert.equal(partial,false);
    assert.ok(path.startsWith(prefix));
    const key=path.slice(prefix.length);
    assert.equal(typeof get(ref,key),'function',key);
    assert.ok(!paths.has(key));
    paths.set(key,fn);
  }
});
function invoke(key,...args){
  seen.add(key);
  return paths.get(key)(...args);
}
function check(key,...args){
  const before=get(ref,key);
  let expected;
  try {expected=before(...args);}
  catch(e){
    assert.throws(()=>invoke(key,...args),{name:e.name,message:e.message},key);
    return;
  }
  const actual=invoke(key,...args);
  near(expected,actual,key,0);
  if(expected===args[0]) assert.equal(actual,args[0]);
  return actual;
}
const op=(key,inputs,ctx)=>check('operations.image%2E'+key+'.run',inputs,ctx);
function special(key,inputs,ctx){
  const path='operations.image%2E'+key+'.specialize';
  const node={inputs:Object.fromEntries(Object.entries(inputs).map(([name,value])=>[name,{value}]))};
  const a=get(ref,path)(node),b=invoke(path,node);
  near(a.inputs,b.inputs,key,0);
  near(a.outputs,b.outputs,key,0);
  near(a.run(inputs,ctx),b.run(inputs,ctx),key,0);
  check(path,{params:{descriptor:{intent:'bad'}}});
}
const grid={width:3,height:2,pivot:[1,-.5]};
const gray={intent:'data',sampling:'linear',tiling:{u:'wrap',v:'mirror'},materialSeed:0,pixelPitchMm:[1,2]};
const raster={...grid,data:new Uint8Array([0,1,44,99,128,255])};
const data=check('declare',raster,gray);
const mask=ref.declare(raster,{...gray,intent:'mask'});
const color={intent:'color',layout:'rgba',sampling:'linear',tiling:{u:'transparent',v:'mirror'}};
const rgba=ref.declare({...grid,data:Uint8ClampedArray.from([255,0,11,0,100,50,9,255,0,0,0,1,2,50,222,222,30,50,88,100,11,99,5,155])},color);
const premul=ref.convert(rgba,{intent:'color',alpha:'premultiplied'});
const rgb=ref.convert(rgba,{intent:'color',layout:'rgb'},{dropAlpha:true});
const hdr=ref.declare({...grid,data:Float64Array.from({length:18},()=>random()*3-.3)},{intent:'color',colorSpace:'srgb-linear'});
const height=ref.toHeight(data,{scale:4,offset:-2,units:'mm'});
const normal=ref.normals.heightToNormal(height,{precision:'float64'});
const raw={...grid,data:new Uint8Array(rgba.raster.data)};
const detail=ref.normals.normalDecode(raw,{orientation:'directx'});
const bad={...mask,raster:{...mask.raster,data:[0,0,0,0,-1,0]}};
for(const source of [null,{},bad,data,rgba,height,mask,premul,normal]){
  for(const key of ['valid','validGray','inspect','toRaster']) check(key,source);
  check('valid',source,'height');
  for(const key of ['inspect','toRaster'])op(key,{source});
}
check('declare',{width:1,height:1,data:[.01,0,0,0]},{...color,alpha:'premultiplied'});
check('declare',{width:1,height:1,data:[-1.01,0,1]},{intent:'normal'});
check('declare',null,gray);
special('declare',{source:raster,descriptor:gray});
for(const [value,descriptor] of [[.1,gray],[[.2,.5,.8,1],{...color,precision:'unorm16'}]]){
  check('uniform',value,3,2,descriptor);
  special('uniform',{value,width:3,height:2,descriptor});
}
check('uniform',1,0,2,gray);
check('uniform',[1,0,0,.5],1,1,{...color,alpha:'premultiplied'});
const channels={a:'alpha',red:0},routes=['b','g','r',1];
check('split',rgba,channels);
check('split',data,{x:'b'});
special('split',{source:rgba,channels});
const packedColor={intent:'color',layout:'rgba'};
check('shuffle',rgba,routes,packedColor);
check('shuffle',rgba,[{}]);
special('shuffle',{source:rgba,routes,descriptor:packedColor});
const packing={sources:{a:data,b:mask},routes:[{source:'a',channel:'r'},.5,{source:'b',channel:0}],descriptor:{intent:'data'}};
check('pack',packing.sources,packing.routes,packing.descriptor);
check('pack',{},[]);
special('pack',packing);
for(const source of [rgba,rgb,premul,hdr,data,mask,normal,height]){
  for(const descriptor of [{intent:'data'},{intent:'color',colorSpace:'display-p3',precision:'unorm16'},
    {intent:source.descriptor.intent,precision:'float32'},{intent:source.descriptor.intent}]){
    check('convert',source,descriptor);
    check('convert',source,descriptor,{outOfRange:'clamp',dropAlpha:true});
  }
  for(const bit of [8,16,7])check('displaySamples',source,bit);
  check('toDisplay',source);
  op('toDisplay',{source,outOfRange:'error'});
  for(const channel of ['alpha','luminance','b']){
    check('toHeight',source,{channel,scale:2,offset:-3});
    op('toHeight',{source,channel,scale:2});
  }
  check('resize',source,5,7);
  op('resize',{source,width:2,height:1});
}
special('convert',{source:hdr,descriptor:{intent:'color',colorSpace:'srgb',precision:'unorm8'},outOfRange:'clamp'},{materialDiagnostics:true});
check('resize',data,-1,5);
check('convert',rgba,{intent:'data'});
const multi=ref.shuffle(data,['r',.4]);
for(const operation of ['add','subtract','multiply','divide','min','max','difference','power','greater','less','equal','bad']){
  check('channelMath',multi,mask,operation);
  op('channelMath',{a:data,b:.25,operation,options:{precision:'unorm16',outOfRange:'clamp'}});
}
for(const mode of ['copy','switch','multiply','screen','overlay','hardLight','softLight','add','subtract','addSub','divide','min','max','difference','exclusion','bad']){
  for(const [background,foreground] of [[premul,rgba],[rgb,premul],[data,data],[hdr,hdr]]){
    const opts={mask,mode,opacity:.77,crop:{left:.2,bottom:.8}};
    check('blend',background,foreground,opts);
    op('blend',{background,foreground,mode,alpha:'ignore',clamp:'output'});
  }
}
check('blend',rgba,rgba,{mode:'add',clamp:'none'});
check('blend',rgba,data);
check('blend',data,data,{crop:{top:1,bottom:0}});

for(const [key,options] of Object.entries({
  gaussianBlur:{radius:2,sigma:.7},directionalBlur:{angle:33,radius:1.3},
  anisotropicBlur:{radii:[1,2],angle:-15},radialBlur:{center:[0,1]},variableBlur:{radius:1},
  highPass:{bias:.2},unsharpMask:{threshold:.01},sharpen:{intensity:2},antialias:{threshold:0}
})){
  for(const source of [rgba,data,height,hdr,normal]){
    const args=key==='variableBlur'?[source,mask]:[source];
    check('filters.'+key,...args,{...options,border:'mirror'});
    check('filters.'+key,...args,{intensity:0});
    op(key,{source,radiusMap:mask,options:{border:'transparent'}});
  }
  op(key,{source:data,radiusMap:mask,options:{intensity:-1}});
}
check('filters.radialBlur',height,{mode:'zoom',samples:4});
for(const [key,source,options] of [
  ['normalDecode',raw,{orientation:'directx'}],
  ['normalNormalize',detail,{fallback:[1,0,0]}],
  ['normalInvert',normal,{axes:'xz'}],
  ['normalRotate',normal,{axis:[.1,.2,.3],degrees:45}],
  ['normalOrientation',normal,{orientation:'directx'}],
  ['normalSpace',normal,{frame:{normal:[0,1,0],handedness:-1}}],
  ...['scharr','sobel','central'].map(method=>['heightToNormal',height,{method,border:'wrap'}])
]){
  check('normals.'+key,source,options);
  op(key,{source,options});
  check('normals.'+key,source,{unknown:true});
  op(key,{source});
}
for(const method of ['rnm','whiteout','lerp','bad']){
  for(const base of [[0,0,-1],[0,0,0],[.1,.2,.5]])check('normals.mixVectors',base,[.8,.1,.1],method,.7);
  check('normals.normalCombine',normal,detail,{method},mask);
  op('normalCombine',{base:normal,detail,options:{method,amount:.5},mask});
}
const world=ref.normals.normalSpace(normal);
check('normals.normalSpace',world,{orientation:'directx'});
op('normalSpace',{source:normal,surface:world,tangent:hdr,handedness:mask});
for(const mode of ['mix','height','bad']){
  const layer=ref.toHeight(mask,{scale:3,units:'mm'});
  check('normals.heightBlend',height,layer,{mode,softness:.2},mask);
  op('heightBlend',{base:height,layer,mask,options:{mode,offset:-1}});
}
for(const source of [normal,detail,ref.convert(detail,{intent:'normal',precision:'float64'})]){
  check('normals.reencode',source,'unorm16','clamp');
  check('normals.reencode',source,'invalid');
  const read=ref.normals.reader(source),next=invoke('normals.reader',source);
  for(let p=0;p<6;p++){
    const a=[],b=[];
    const opacity=read(p,a);
    near(opacity,next(p,b),'reader',0);
    near(a,b,'reader vector',0);
    const x=[],y=[];
    ref.normals.encode(source.descriptor,x,p,a,opacity);
    invoke('normals.encode',source.descriptor,y,p,b,opacity);
    near(x,y,'encode',0);
  }
}
check('normals.encode',normal.descriptor,[],0,[2,0,1],1,'error');
const curve={stops:[{at:0,value:.9},{at:1,value:.1}]};
const from=[.1,.2,.3],to=[.9,.8,.7];
for(const [key,options] of Object.entries({
  autoLevels:{percentiles:[.05,.9]},levels:{gamma:1.8,outputRange:[1,.1]},
  histogram:{bins:8,channel:'all',includeTransparent:true},histogramAdjust:{bins:8},
  hsl:{degrees:-210,saturation:.7,lightness:.2,inputRange:'clamp'},
  hsv:{degrees:123,valueFactor:.8,inputRange:'clamp'},exposure:{stops:1.3},
  contrast:{factor:1.5},invert:{pivot:.3},threshold:{softness:.5,invert:true},
  posterize:{steps:7},colorSelect:{metric:'chroma',softness:1},colorReplace:{metric:'rgb',softness:2,amount:.7},
  curve:{precision:'float64'}
})){
  const extra=key==='curve'?[curve]:key==='colorSelect'?[from]:key==='colorReplace'?[from,to]:[];
  for(const source of [rgba,premul,data,hdr,height,normal]){
    check('corrections.'+key,source,...extra,options);
    op(key,{source,color:from,from,to,curve,options});
    op(key,{source,color:from,from,to,curve});
  }
}
for(const mode of ['range','scan','shift','select','equalize','bad'])
  check('corrections.histogramAdjust',hdr,{mode,offset:-.21,softness:.5,range:[-1,3]});
check('corrections.posterize',rgba,{palette:[from,to,[.4,.4,.4]]});
check('corrections.autoLevels',ref.uniform(0,1,1,gray));
check('corrections.histogram',rgba,{bins:1});
check('corrections.levels',data,{gamma:0});
check('corrections.colorSelect',rgba,'#123456',{softness:.5});
// Exercise floating-point paths without the rounding of byte storage.
for(const border of ['wrap','mirror','transparent','clamp']){
  const source=ref.declare({...grid,data:Float64Array.from({length:24},random)},
    {...color,tiling:{u:border,v:border}});
  check('resize',source,7,5);
  check('filters.gaussianBlur',source,{radius:3,sigma:.85});
  check('filters.radialBlur',source,{radius:12,center:[.7,.3],samples:7});
  check('filters.directionalBlur',source,{angle:-27,samples:6});
  check('filters.variableBlur',source,mask,{radius:3,sigma:1.25});
  check('filters.antialias',source,{threshold:.001});
  check('corrections.levels',source,{gamma:2.2});
  check('corrections.hsl',source,{degrees:-445,saturation:1.25});
  check('corrections.colorSelect',source,from,{metric:'perceptual',softness:2});
  check('normals.heightToNormal',height,{precision:'float64',border,method:'scharr'});
  check('normals.normalRotate',normal,{degrees:-552.3,axis:[random(),random(),random()]});
  check('normals.normalCombine',normal,detail,{method:'whiteout',amount:random()});
  check('blend',source,source,{mode:'softLight',mask});
}
for(const invalid of [null,[],new Date(),new DataView(new ArrayBuffer(4)),[0,NaN,1,0,1,0],
    [1,,0,0,1,1],new Uint16Array(7),new BigUint64Array(6)]){
  check('declare',{...grid,data:invalid},gray);
  check('valid',{...data,raster:{...data.raster,data:invalid}});
}
for(const channels of [null,'1',0,2,1.5,Infinity,NaN])check('declare',{...raster,channels},gray);
check('declare',raster,Object.assign(Object.create(null),gray));
check('declare',raster,Object.assign(Object.create({}),gray));
for(const source of [mask,rgba,hdr,normal,ref.uniform(0,3,3,gray),ref.uniform(1,1,3,gray),
    ref.declare({width:5,height:3,data:[1,0,0,0,1,0,0,0,0,0,1,0,0,0,1]},gray)]){
  for(const border of ['wrap','transparent',{u:'mirror',v:'wrap'},'bad']){
    const options={border,units:'normalized',feather:.1,inner:.3,outer:.4,softness:.3,method:'scharr'};
    for(const name of ['distance','signedDistance','outline','erode','dilate','edgeDetect']){
      const result=check('morphology.'+name,source,options);
      op(name,{source,options});
      if(name==='distance'&&result){
        check('morphology.propagate',source,result.nearest);
        op('propagate',{source,nearest:result.nearest});
      }
    }
  }
}
op('propagate',{source:mask,nearest:mask});
check('morphology.propagate',mask,ref.uniform([1.5,0],3,2,{intent:'data',layout:'rg',units:'art-px'}));
check('morphology.distance',rgba,{channel:'luminance',precision:'float32'});
check('morphology.outline',mask,{inner:1,precision:'unorm16'});
const cache=invoke('textureSampling.createCache'),beforeCache=ref.textureSampling.createCache();
assert.ok(cache.entries instanceof WeakMap);
assert.equal(cache.bytes,beforeCache.bytes);
for(const source of [data,mask,rgba,premul,hdr,normal,bad]){
  for(const kind of ['grayImage','colorImage']){
    near(ref.textureSampling.valid(kind,source,beforeCache),invoke('textureSampling.valid',kind,source,cache));
    const method=kind==='grayImage'?'sampleGray':'sampleColor';
    for(const uv of [[.22,.9],[-12.5,4.3],[0,1],[NaN,0]]){
      check('textureSampling.'+method,source,uv,{filter:'linear',mip:.72,wrapU:'mirror',wrapV:'wrap'});
      check('textureSampling.'+method,source,uv);
    }
  }
}
for(const [source,method] of [[data,'sampleGray'],[rgba,'sampleColor']]){
  for(const uv of [[0,0],[.3,.5],[.9,-.1]]){
    const opts={mip:1,filter:'linear'};
    near(ref.textureSampling[method](source,uv,opts,beforeCache),
      invoke('textureSampling.'+method,source,uv,opts,cache),method,0);
    assert.equal(cache.bytes,beforeCache.bytes);
  }
}
for(const [name,options] of [
  ['transform',{rotation:37,offset:[1,-1],scale:[.91,.7],matrix:[[1,.1,0],[0,1,1]]}],
  ['crop',{rect:[-.25,.25,1.5,.5],units:'normalized'}],
  ['polar',{mode:'fromPolar',rotation:20}],['polar',{mode:'toPolar',rotation:-60}],
  ['perspective',{corners:[[.2,.1],[.9,0],[1,.9],[.1,1]]}],
  ['symmetry',{axis:'both',side:'high',pivot:[.3,.9]}]
]){
  for(const source of [rgba,hdr,premul,data,normal]){
    check('spatial.'+name,source);
    check('spatial.'+name,source,{...options,width:5,height:4,filter:'linear',mip:'linear',border:'mirror'});
    op(name,{source,options:{...options,mip:.45}});
    op(name,{source,options:{...options,mip:'nearest',filter:'nearest'}});
  }
  check('spatial.'+name,data,{unknown:true});
}
check('spatial.transform',mask,{matrix:[[0,0,0],[1,2,3]]});
check('spatial.perspective',data,{corners:[[0,0],[0,0],[1,1],[0,1]]});
check('spatial.crop',data,{rect:[0,0,0,1]});
for(const [name,map,opts] of [['directionalWarp',data,{angle:30}],['nonuniformWarp',mask,{directionScale:1.5}],
  ['vectorWarp',multi,{encoding:'unorm',yAxis:'up'}],['slopeWarp',height,{slope:'uphill'}],
  ...['chain','average','min','max'].map(combine=>['multiDirectionalWarp',mask,{axes:2,angle:16,combine}])]){
  const args=name==='nonuniformWarp'?[map,data]:[map];
  for(const source of [rgba,hdr,data]){
    check('warps.'+name,source,...args);
    check('warps.'+name,source,...args,{...opts,mapBorder:'mirror',smooth:1,filter:'linear',mip:'linear'},mask);
    op(name,{source,map,direction:data,intensity:mask,options:{...opts,amount:-1}});
    op(name,{source,map,direction:data,options:{amount:0}});
  }
  op(name,{source:data,map:normal,direction:mask});
}
const material=rows=>Object.fromEntries(Object.entries(rows).map(([key,raster])=>[key,{raster,metadata:{texCoord:0}}]));
const flow=ref.convert(multi,{intent:"data",precision:"float64"});
const base=material({baseColor:rgba,height,normal,roughness:mask,flow});
const layer=material({baseColor:premul,normal:detail,height:ref.toHeight(mask,{scale:2,units:'mm'}),
  emission:hdr,roughness:data,flow,opacity:mask});
for(const border of ['transparent','mirror','wrap','clamp']){
  for(const maskSpace of ['base','layer']){
    const options={opacity:.75,maskSpace,channels:{baseColor:{mode:'screen'},roughness:{mode:'multiply',opacity:.4},
      normal:{mode:'whiteout'},flow:{mode:'add'}},transform:{scale:[1.1,.7],rotation:23,filter:'linear',border}};
    const result=check('layerMaterials',base,layer,options,mask);
    assert.equal(Object.keys(result.maps).length,7);
    assert.equal(result.metadata.opacity,layer.opacity.metadata);
    assert.ok(check('layerMaterials',base,layer,{...options,height:{offset:1,bias:.1,softness:.6}},null));
  }
}
assert.ok(check('layerMaterials',{},layer,{},null));
check('layerMaterials',base,layer,{defaultMode:'keep',channels:{roughness:{mode:'copy'}}},null);
check('layerMaterials',base,layer,{channels:{unknown:{}}},null);
check('layerMaterials',base,layer,{transform:{scale:0}},null);
check('layerMaterials',base,layer,{},normal);
check('layerMaterials',base,layer,{},null);
check('layerMaterials',base,layer);
check('layerMaterials',base,{normal:{raster:detail,metadata:{texCoord:1}}},{},null);
const larger=ref.declare({width:9,height:7,data:Float64Array.from({length:63},random)},gray);
for(const mip of [1.87,'nearest','linear']){
  assert.ok(check('spatial.transform',larger,{width:2,height:3,rotation:25,mip}));
  assert.ok(check('spatial.perspective',larger,{width:3,height:2,mip,corners:[[0,0],[.81,.1],[1,1],[.2,.9]]}));
  assert.ok(check('warps.multiDirectionalWarp',larger,mask,{width:3,height:2,axes:4,combine:'average',mip}));
}
const owners=ref.morphology.distance(mask).nearest;
check('morphology.propagate',mask,{...owners,raster:{...owners.raster,data:new Float32Array(12).fill(.5)}});
check('textureSampling.sampleGray',larger,[1e20,-2e23],{wrapU:'wrap',wrapV:'mirror',mip:2.2});
check('textureSampling.sampleColor',rgba,[.25,.5],{mip:-1});
check('textureSampling.sampleGray',larger,[.5,.5],{filter:'bad'});
check('spatial.transform',data,{mipBias:1});
check('warps.vectorWarp',rgba,multi,{center:[1,2],encoding:'unorm'});
check('layerMaterials',base,{flow:{raster:multi,metadata:{}}},{},null);
assert.deepEqual([...paths.keys()].filter(p=>!seen.has(p)),[]);
assert.equal(paths.size,136);
report();
