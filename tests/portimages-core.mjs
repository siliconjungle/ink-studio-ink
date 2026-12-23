import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portimages/core.mjs';
import {functions as B} from '../build/portimages/bytes.mjs';
import {functions as P} from '../build/portimages/patterns.mjs';
import {install} from '../web/portimages.mjs';

import {functions as colorInk} from '../build/portcolor/core.mjs';
import {colorSpace} from '../web/portcolor-space.mjs';
import {curves} from '../web/portcolor-curves.mjs';
import {numberValue} from '../web/numeric-values.mjs';

// Mirror the numeric ABI of portcolor.installCore, without loading unrelated
// palette installers. Only the actual compiled color services are available.
const numeric={...colorInk};
for(const key of ['lab','gamut','transform'])
  numeric[key]=(...args)=>colorInk[key](...args).map(numberValue);
for(const key of ['span','fraction','scale','linear','encoded','mix','sat','luminance','rgba','bezier','cycle','premul'])
  numeric[key]=(...args)=>numberValue(colorInk[key](...args));
const space=colorSpace(numeric),curveServices=curves(numeric,space);
const services=new Map();
for(const [group,names] of Object.entries({V:['norm','cross','add','len'],M:['mul','rot','app','tr']}))
  for(const name of names)services.set('KIT.'+group+'.'+name,original.KIT[group][name]);
for(const name of ['sampling.grid','sceneGraph.sdfExtent','sceneGraph.sdfTags','sceneGraph.sdfTagCatalog','sceneGraph.sdfSampler','data.freeze','data.clone','namedNoise.create','shapeLibrary.compile']){
  const [group,fn]=name.split('.');
  services.set('KIT.procedural.'+name,original.KIT.procedural[group][fn]);
}
for(const [name,group] of [['ColorSpace',space],['ColorCurves',curveServices]])
  for(const [key,fn] of Object.entries(group))services.set(name+'.'+key,fn);
const {report,near,random}=suite('portimages');
const axis=[.1,.2,.3],unitAxis=original.KIT.V.norm(axis),point=([x,y,z])=>({x,y,z});
near(point(unitAxis),I.normalize(point(axis),point([0,0,1])),'axis',0);
const matrix=I.rotation(point(unitAxis),45);
near(original.KIT.M.rot(unitAxis,Math.PI/4),Object.values(matrix).flatMap(v=>[v.x,v.y,v.z]),'rotation',0);
const ref=original.KIT.procedural.graphImages;
const prefix='KIT.procedural.graphImages.';
const paths=new Map(),seen=new Set(),partialPaths=new Set();
const get=(root,name)=>name.split('.').reduce((target,key)=>target[key.replaceAll('%2E','.')],root);
install({ink:key=>{if(key==='portimages_patterns')return P;if(key==='portimages_bytes')return B;assert.equal(key,'portimages_core');return I;},load:key=>{assert.ok(services.has(key),key);return services.get(key);},
  provide(path,fn,{partial=false}={}){
    if(partial)partialPaths.add(path.slice(prefix.length));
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
for(const [name,options] of [
  ['bevel',{side:'both',width:2.5,profile:'smooth'}],
  ['bevel',{side:'outside',width:1,profile:'linear'}],
  ['emboss',{azimuth:43,elevation:65,strength:2,method:'central'}],
  ['heightShadow',{azimuth:90,elevation:12,softness:10,reach:2.8,step:.4}],
  ['heightShadow',{filter:'nearest',opacity:0}],
  ['heightFrequency',{fineRadius:1,coarseRadius:3,fineGain:1.2,midGain:-.2,coarseGain:.6}],
  ['edgeWear',{edge:'both',radius:1,depth:1.2,softness:.1}],
  ['edgeWear',{edge:'concave',softness:0}]
]){
  const key='advancedHeight.'+name;
  for(const border of ['wrap','transparent','mirror','clamp']){
    const source=name==='bevel'?mask:height;
    assert.ok(check(key,source,{...options,border},mask));
    op(name,{source,options:{...options,border},mask});
  }
  op(name,{source:height});
  check(key,height,{unknown:true});
  op(name,{source:normal});
}
check('advancedHeight.heightFrequency',height,{fineRadius:3,coarseRadius:2});
check('advancedHeight.heightShadow',height,{spacing:[1e308,1e308],elevation:89});
check('advancedHeight.edgeWear',height,{},ref.uniform(1,1,1,{intent:'mask'}));
for(const name of ['linear','soft-contrast','lifted-ink','copper-tide','silver-mist','night-signal','bad']){
  check('transfers.preset',name);
  op('transferPreset',{name});
}
for(const ramp of [ref.transfers.preset('copper-tide').value,
    {...ref.transfers.preset('silver-mist').value,interpolationSpace:'linear'},
    {stops:[{at:0,value:[.3,.2,.1,0]},{at:1,value:[.8,.4,.2,1]}]}]){
  const a=ref.transfers.ramp(ramp),b=invoke('transfers.ramp',ramp);
  assert.equal(a.colorSpace,b.colorSpace);
  for(const t of [-.1,0,.35,.65,1,2])near(a.sample(t),b.sample(t),'ramp',0);
  assert.ok(check('transfers.gradient',ramp,7,3,{from:[.1,.8],to:[.8,.2]}));
  op('gradient',{ramp,width:4,height:1,options:{precision:'unorm16'}});
  for(const source of [mask,height,rgba,premul,hdr,normal]){
    check('transfers.gradientMap',source,ramp);
    op('gradientMap',{source,ramp,options:{channel:'alpha'}});
  }
}
for(const source of [rgb,rgba,premul,hdr,data]){
  check('transfers.gradientFromImage',source);
  op('gradientFromImage',{source,options:{count:5,path:[[0,0],[.1,.7],[1,1]],filter:'linear'}});
}
check('transfers.gradientFromImage',rgba,{path:[[0,0],[0,0]]});
check('transfers.ramp',{stops:[]});
check('transfers.gradient',{},1,1,{from:[0,0],to:[0,0]});
const spot=ref.declare({width:3,height:3,data:[.1,.1,.1,.1,1,.1,.1,.1,.1]},gray);
const flat=ref.uniform(0,2,3,{intent:'height',units:'mm'});
for(const source of [spot,rgba,premul,normal,mask,hdr,height,larger]){
  for(const mode of ['min','max','average']){
    const options={distance:-2.5,samples:4,mode,border:'transparent',mapBorder:'mirror'};
    assert.ok(check('advancedTexture.slopeBlur',source,height,options));
    op('slopeBlur',{source,slope:height,options:{mode,filter:'nearest'}});
  }
  check('advancedTexture.slopeBlur',source,flat);
  op('slopeBlur',{source,slope:mask});
  for(const axes of ['u','v','both']){
    check('advancedTexture.seamRepair',source,{axes,width:[1,2],strength:.72});
    op('seamRepair',{source,options:{axes}});
  }
  check('advancedTexture.scanCleanup',source);
  op('scanCleanup',{source,options:{threshold:.01,radius:2,border:'wrap',support:.55}});
}
const illumination=ref.declare({...grid,data:[1,1.5,2,.45,.85,.1]},gray);
assert.ok(check('advancedTexture.scanCleanup',rgba,{illuminationStrength:.7,reference:1.2},mask,illumination));
op('scanCleanup',{source:rgba,illumination:mask});
check('advancedTexture.scanCleanup',spot,{radius:0});
check('advancedTexture.seamRepair',spot,{strength:2});
check('advancedTexture.slopeBlur',spot,height,{samples:1});
check('advancedTexture.seamRepair',mask,{strength:0});
// Verify prepared color services accept aliased typed output, including
// per-channel scaling. These contracts are used in workingSamples and ramps.
for(const [fromSpace,toSpace] of [
  ['srgb','display-p3-linear'],['display-p3','srgb-linear'],
  ['srgb-linear',{space:'srgb',range:[0,65535],outOfRange:'clamp'}]
]){
  const a=original.ColorSpace.prepare(fromSpace,toSpace);
  const b=services.get('ColorSpace.prepare')(fromSpace,toSpace);
  const x=new Float64Array([.05,.4,.8]),y=x.slice();
  assert.equal(b(y,y),y);
  near(a(x,x),y,'bound ColorSpace.prepare',0);
}
near(original.ColorSpace.toOKLab([.3,.25,.7]),services.get('ColorSpace.toOKLab')([.3,.25,.7]),'bound OKLab',0);
for(const source of [data,rgba,hdr,height]){
  check('filters.gaussianBlur',source,{radius:1,intensity:.55});
  check('filters.anisotropicBlur',source,{radii:[0,2],angle:45,intensity:.25});
  check('filters.variableBlur',source,mask,{intensity:.75});
  check('filters.highPass',source,{intensity:0,bias:.3});
}
const raw16=ref.convert(premul,{intent:'color',precision:'unorm16'});
check('blend',raw16,raw16,{mode:'divide',mask,opacity:.001});
check('blend',rgba,premul,{alpha:'ignore',mode:'softLight',clamp:'none'});
for(const border of ['transparent','wrap','clamp','mirror']){
  const options={border,threshold:.65};
  const seeds=check('morphology.distance',larger,options);
  check('morphology.propagate',larger,seeds.nearest);
  check('morphology.signedDistance',larger,options);
  check('morphology.outline',larger,{...options,inner:2,feather:1.5});
  check('advancedTexture.scanCleanup',larger,{border,radius:3,amount:.5,threshold:.05,support:.51});
}
assert.equal(partialPaths.size,45);
for(const key of paths.keys()){
  if(!key.startsWith('operations.'))continue;
  const name=key.split('%2E')[1].split('.')[0];
  const direct=[...paths.keys()].find(p=>!p.startsWith('operations.')&&p.split('.').at(-1)===name);
  if(direct)assert.equal(partialPaths.has(key),partialPaths.has(direct),key);
}
for(const key of ['filters.gaussianBlur','morphology.distance','normals.normalCombine','blend',
  'transfers.gradientMap','advancedTexture.scanCleanup','advancedHeight.heightShadow'])
  assert.ok(!partialPaths.has(key),key);
const islands=ref.declare({width:5,height:3,data:Uint8Array.from([255,0,0,0,255,0,255,0,0,0,0,0,0,255,255])},gray);
for(const source of [mask,islands,rgba,larger,ref.declare({width:1,height:1,data:new Uint8Array([255])},gray)]){
  for(const options of [{},{border:'wrap',connectivity:8},{border:'transparent',minArea:2},{invert:true,threshold:.1}]){
    const field=check('regions.floodRegions',source,options,-37);
    assert.equal(check('regions.valid',field),true);
    for(const kind of ['id','area','orientation','center','bounds','position','localUV','gradient','randomValue','randomColor'])
      for(const settings of [{},{units:'normalized',angle:37,align:'orientation',seed:42,palette:['#123456','#fafafa33']}] )
        check('regions.regionMap',field,kind,settings);
  }
}
const islandField=op('floodRegions',{source:islands},{seed:23}).value;
op('regionMap',{source:islandField,kind:'gradient',options:{angle:90}});
for(const coordinates of ['localUV','center','seed','position','invalid']){
  check('regions.regionLookup',islandField,rgba,{coordinates});
  op('regionLookup',{regions:islandField,source:mask,options:{coordinates,filter:'nearest'}});
}
check('regions.valid',{...islandField,regions:[]});
check('regions.regionMap',islandField,'randomColor',{palette:['red']});
check('regions.floodRegions',islands,{connectivity:6});
check('regions.regionLookup',null,islands);
for(const source of [{type:'disc'},{type:'spot',falloff:'linear'},{type:'rectangle',size:[1,1]}]){
  for(const samples of [1,2,4]){
    const options={bounds:[-.2,.1,1,1.3],samples,precision:'float64'};
    const bake=check('shape',source,7,3,options);
    assert.ok(bake);
    if(source.type==='disc')assert.equal(bake.value,bake.mask);
    op('shape',{source,width:3,height:2,options});
  }
}
check('shape',{},2,2,{samples:3});
for(const family of ['perlin','simplex','blue','fractal','white','voronoi','ridged','gaussian','directional']){
  const options={scale:1.2,tileOffset:[-.4,1.2],nonSquareExpansion:true,tiling:{u:'wrap',v:'mirror'}};
  check('noise',family,5,4,options,97,.3);
  assert.ok(op('noise',{family,width:6,height:5,options:{precision:'float64'},time:.1},{seed:3}));
}
check('noise','perlin',4,4,{dimension:3,offset:[.1,.2,.3],slicePeriods:[7],precision:'unorm8'});
check('noise','blue',4,4,{rankSize:[-1,3]});
check('noise','white',4,4,{extent:1e6,scale:64});
const stampPlane=(values,layout='r')=>ref.declare({...grid,data:Float32Array.from(values)},
  {...gray,sampling:'nearest',layout,units:layout==='rg'?'uv':'unitless'});
const stamps={
  instanceId:stampPlane([0,2,7,2,31,4096]),shapeId:stampPlane([0,3,1,3,1,2]),
  uv:stampPlane([0,0,.9,.3,.1,.4,.2,.8,1,1,.5,.5],'rg'),
  coverage:mask,height,normal,layout:{placements:[{id:7,shapeId:1},{id:2,shapeId:3},{id:31,shapeId:1},{id:4096,shapeId:2},{id:8,shapeId:3}]}
};
const scatter=(key,...args)=>check('scatterMappers.'+key,...args);
const surface=scatter('surface',stamps);
assert.ok(surface);
op('scatterSurface',stamps);
scatter('surface',{...stamps,layout:{placements:[]}});
scatter('surface',{...stamps,coverage:rgba});
scatter('surface',{...stamps,shapeId:stampPlane([0,3,1,7,1,2])});
scatter('surface',{...stamps,instanceId:stampPlane([0,2,7,2,31,4097])});
scatter('surface',{...stamps,instanceId:stampPlane([0,2,7,2,31,4.5])});
scatter('valid',surface);
scatter('valid',{...surface,layout:null});
scatter('valid',null);
const subset=op('scatterMask',{source:surface,options:{fraction:.5}},{seed:-71}).selection;
for(const options of [subset,{}, {fraction:.45,seed:17},{instanceIds:[2,7],shapeRange:[1,2],invert:true},
  {shapeIds:[1],instanceRange:[2,90]},{instanceIds:[1,1]}])scatter('mask',surface,options,321);
for(const options of [{pixel:[0,0]},{pixel:[1,0]},{instanceId:31},{instanceId:2},{instanceId:8},{instanceId:9},{pixel:[3,4]}]){
  scatter('inspect',surface,options);
  op('scatterInspect',{source:surface,options});
}
for(const options of [{},{action:'replace',shapeId:3},{action:'replace',shapeId:0}]){
  scatter('edit',subset,options);
  op('scatterEdit',{selection:subset,options});
}
for(const [kind,base,textures] of [['color',ref.declare(premul.raster,{...premul.descriptor,pixelPitchMm:[1,2]}),[rgba,premul,rgb]],['grayscale',mask,[mask,data]]]){
  const alias=kind==='color'?'scatterColor':'scatterGrayscale';
  for(const textureBy of ['shape','instance','random']){
    const options={textureBy,uvAngle:-14.2,uvOffset:[.2,-.4],opacity:.8,filter:'linear',value:kind==='color'?'#811acd':.6};
    assert.ok(scatter(kind,surface,base,textures,{},options,42));
    scatter(kind,surface,base,textures,subset,{...options,mode:'tint'},-83);
    scatter(kind,surface,null,[],{},{});
    op(alias,{source:surface,base,textures,selection:{},options},{seed:19});
  }
  scatter(kind,surface,null,[],{},{mode:'tint'});
}
const tileStamps=[{type:'disc'},{type:'spot',falloff:'linear'}];
assert.ok(check('tileGenerator',5,4));
assert.ok(check('tileSampler',5,4));
for(const pattern of ['grid','brick','column-stagger','checker']){
  const options={pattern,samples:2,rotation:35,size:[1.6,1.2],palette:['#124597',[.85,.1,.3,.75]],
    jitter:{size:[.3,.2],position:[.7,.2],rotation:28,color:.7},precision:'float64',crop:[-.2,-.3,1.1,1.2]};
  const controls={density:.86,rotationAmount:36,seeds:{color:92,density:2}};
  const maps={selection:mask,density:data,priority:mask,rotation:data,color:rgba,scale:data,visibility:mask};
  const inputs={width:7,height:5,columns:4,rows:2,options};
  assert.ok(check('tileGenerator',7,5,4,2,tileStamps[0],options,-12));
  assert.ok(check('tileSampler',7,5,4,2,tileStamps,maps,options,controls,7));
  op('tileSampler',{...inputs,...maps,stamps:tileStamps,controls},{seed:-93});
  op('tileGenerator',{...inputs,stamp:tileStamps[1]},{seed:19});
}
check('tileGenerator',4,5,3,4,undefined,{pattern:'checker'});
check('tileSampler',4,5,3,4,tileStamps,{density:rgba});
check('tileGenerator',5,3,1,1,tileStamps[1],{samples:4,size:[3,3],background:[.3,.6,.2,.5]});
assert.ok(check('shapeSplatter',6,5,2,2));
for(const mode of ['planar','spherical','cylindrical']){
  const options={scale:.48,samples:2,rotation:[20,4,10],uv:{mode,angle:17,address:'wrap'},orientation:'directx'};
  const edits={hide:[1],replace:[{id:2,shapeId:1}]};
  const result=check('shapeSplatter',9,7,2,2,tileStamps,[],{},options,7,.25,edits);
  assert.ok(result.coverage.raster.data.some(x=>x>0));
  assert.ok(op('shapeSplatter',{width:6,height:5,columns:3,rows:2,shapes:tileStamps,options,background:height,
    clip:mask,edits,density:data,time:.3},{seed:17}));
}
check('shapeSplatter',2,3,2,2,[],[],{},{samples:3});
check('shapeSplatter',2,3,2,2,[],[],{},{} ,1,0,{hide:[0]});
// Non-power-of-two mips span several batches. The low-alpha samples
// exercise the order of area weighting and linear-light association.
const odd=ref.declare({width:129,height:131,data:Uint8Array.from({length:129*131*4},(_,i)=>(i*17+(i>>5))&255)},color);
for(const source of [odd,ref.convert(odd,{intent:'color',alpha:'premultiplied'}),
    ref.convert(odd,{intent:'color',colorSpace:'srgb-linear',precision:'float64'})]){
  assert.ok(check('spatial.transform',source,{width:3,height:2,rotation:18,mip:3.5}));
  check('textureSampling.sampleColor',source,[.6,.9],{mip:4.2});
}
const streamed=ref.declare({width:129,height:131,data:Float64Array.from({length:129*131},(_,i)=>(i%557)/257-.2)},gray);
assert.ok(check('corrections.histogram',streamed,{bins:128,range:[.1,.8]}));
assert.ok(check('corrections.autoLevels',streamed,{percentiles:[0,1]}));
assert.ok(check('corrections.histogramAdjust',streamed,{bins:512,range:[.05,.95]}));
for(const image of [ref.uniform(.3,3,2,gray),ref.uniform(2,3,2,{...gray,precision:'float64'})])
  check('corrections.histogramAdjust',image,{bins:2});
const sceneFields=original.KIT.procedural.sceneGraph;
const orb=sceneFields.tagSDF(sceneFields.shape('sphere',{radius:.5}),{objectId:'orb',materialId:'mica',color:'#204060'});
const bakedOrb=check('shapeSplatter',9,8,2,2,[],[orb],{},{scale:.6,rotation:[25,13,7],samples:4,
  wrap:[false,true],uv:{mode:'spherical',address:'clamp'}},41);
assert.ok(bakedOrb.pigment.raster.data.some(x=>x>0));
scatter('inspect',bakedOrb.surface,{instanceId:1});
for(let k=0;k<12;k++){
  const randomGrid=ref.declare({width:11,height:7,data:Uint8Array.from({length:77},()=>random()<.45?255:0)},gray);
  const field=check('regions.floodRegions',randomGrid,{border:{u:'wrap',v:k%3?'wrap':'transparent'},connectivity:k%2?4:8,minArea:1+k%4});
  check('regions.regionMap',field,'gradient',{align:'orientation',angle:-30});
}
for(const key of ['regions.valid','regions.floodRegions','regions.regionMap','operations.image%2EfloodRegions.run','operations.image%2EregionMap.run'])
  assert.ok(!partialPaths.has(key),key);
for(const key of ['shape','noise','regions.regionLookup','tileGenerator','tileSampler','shapeSplatter','scatterMappers.valid',
  'scatterMappers.surface','scatterMappers.color','operations.image%2EscatterMask.run'])
  assert.ok(partialPaths.has(key),key);
// After the last site pops two parabolas, the stale third border at
// 1.5 must not displace the final site. At x=0 the earlier site wins.
for(const costs of [[9,9,9,0],[16,16,16,16,0],[25,16,16,16,9,0],[1,4,9,16,25,0],[0,4,4,0]]){
  const owners=costs.map((_,i)=>100+i);
  for(const wrap of [false,true]){
    const n=costs.length,expected={costs:[],owners:[]};
    for(let x=0;x<n;x++){
      let best=Infinity,owner;
      for(let y=wrap?-n:0;y<(wrap?2*n:n);y++){
        const i=(y+n)%n,d=costs[i]+(y-x)**2;
        if(d<best){best=d;owner=owners[i];}
      }
      expected.costs.push(best);
      expected.owners.push(owner);
    }
    assert.deepEqual(I.sweep(costs,owners,n,wrap),expected);
  }
}
for(const n of [4,5,8]){
  const corner=ref.declare({width:n,height:n,data:Uint8Array.from({length:n*n},(_,p)=>
    (p%n===n-1&&p<n*(n-1))||p===n*(n-1)?255:0)},gray);
  for(const border of ['transparent','clamp','mirror','wrap',{u:'clamp',v:'wrap'}]){
    const options={border};
    const {nearest}=check('morphology.distance',corner,options);
    check('morphology.propagate',corner,nearest);
    check('morphology.signedDistance',corner,options);
    check('morphology.outline',corner,{...options,outer:1.5,inner:1});
  }
}
const obsolete=I.sweep([0,4,9,0,Infinity,Infinity],[0,6,10,12,-1,-1],6,false);
assert.equal(obsolete.costs[5],4);
assert.equal(obsolete.owners[5],12);
const staleMask=ref.declare({width:4,height:6,data:Uint8Array.from({length:24},(_,i)=>[0,6,11,12].includes(i)?255:0)},gray);
const nearestStale=check('morphology.distance',staleMask,{border:'clamp'});
assert.equal(nearestStale.value.raster.data[20],2);
check('morphology.propagate',staleMask,nearestStale.nearest);
// Frame samples are validated only at covered pixels.
const xyz=values=>ref.declare({...grid,data:Float64Array.from(values.flat())},{...gray,layout:'xyz'});
const frameN=xyz(Array(6).fill([.1,.2,1]));
const frameT=xyz(Array(6).fill([.9,.2,-.1]));
const signs=ref.declare({...grid,data:new Float32Array([-1,1,1,-1,1,-1])},gray);
const invalidSigns=ref.declare({...grid,data:new Float32Array([0,1,1,-1,1,-1])},gray);
const translucent=ref.declare({...grid,data:Float64Array.from(Array.from({length:6},(_,i)=>[0,.1,1,i?1:0]).flat())},
  {intent:'normal',normalSpace:'tangent',pixelPitchMm:[1,2]});
for(const hand of [mask,signs,invalidSigns,null]){
  const result=check('normals.normalSpace',translucent,{precision:'float64'},frameN,frameT,hand);
  assert.ok(result);
  check('normals.normalSpace',result,{orientation:'directx'},frameN,frameT,hand);
  check('normals.normalSpace',normal,{},frameN,frameT,hand);
  op('normalSpace',{source:translucent,surface:frameN,tangent:frameT,handedness:hand});
}
check('normals.normalSpace',normal,{},frameN,frameN);
check('normals.normalSpace',normal,{},xyz(Array(6).fill([2e6,0,0])),frameT);
check('normals.normalSpace',normal,{},frameN,xyz(Array(6).fill([2e6,0,0])));
check('normals.normalSpace',translucent,{frame:{normal:[0,0,0]}});
check('normals.normalSpace',normal,{to:'tangent',orientation:'directx',precision:'unorm8'});
const transparentFrame=ref.declare(translucent.raster,{...translucent.descriptor,normalSpace:'world'});
check('normals.normalSpace',normal,{},transparentFrame,frameT);
check('normals.normalSpace',normal,{},frameN,transparentFrame);
for(const source of [premul,rgba,raw16,hdr]){
  for(const channel of ['alpha','luminance','r','g','b']){
    for(const useAlpha of [true,false]){
      const options={channel,precision:'unorm16',level:.34,softness:.18,invert:true,useAlpha};
      check('corrections.threshold',source,options);
      check('corrections.histogram',source,{channel,bins:13,includeTransparent:!useAlpha});
      check('corrections.autoLevels',source,{channel,percentiles:[.125,.99]});
    }
  }
  for(const metric of ['perceptual','rgb','chroma']){
    const options={metric,precision:'float32',tolerance:.25,softness:.4,useAlpha:false,invert:true};
    check('corrections.colorSelect',source,to,options);
    check('corrections.colorReplace',source,from,to,options);
  }
  check('corrections.curve',source,curve,{channel:'r'});
  check('corrections.hsv',source,{precision:'float64',inputRange:'clamp',degrees:123,saturation:.5});
}
const signedPlane=ref.declare({...grid,data:new Float64Array([-9,1.234,-1.25,-.5,0,5.125])},gray);
assert.ok(check('corrections.autoLevels',signedPlane,{percentiles:[.2,.7]}));
for(const mode of ['copy','divide','overlay','screen','darken','difference','add','min','max','subtract']){
  for(const filter of ['linear','nearest']){
    const options={channels:{roughness:{mode},baseColor:{mode},flow:{mode}},maskSpace:'layer',
      transform:{scale:[.65,-.93],rotation:31,offset:[.35,-.16],filter,border:{u:'mirror',v:'transparent'}}};
    check('layerMaterials',base,layer,options,larger);
    check('layerMaterials',material({baseColor:raw16}),material({baseColor:rgb}),{...options,channels:{baseColor:{mode}}},null);
    check('layerMaterials',material({normal:world}),material({normal:world}),{channels:{normal:{mode:'lerp'}},transform:options.transform},mask);
  }
}
assert.ok(check('layerMaterials',material({baseColor:raw16}),material({baseColor:odd}),
  {opacity:.67,transform:{border:'wrap',filter:'linear'}},mask));
check('layerMaterials',base,material({roughness:signedPlane}),{},null);
check('layerMaterials',base,material({roughness:signedPlane}),{transform:{offset:[10,10],border:'transparent'}},null);
check('layerMaterials',base,layer,{},signedPlane);
for(const [source,target] of [[signedPlane,{intent:'mask',precision:'unorm8'}],
  [signedPlane,{intent:'color',colorSpace:'srgb',precision:'unorm16'}],
  [hdr,{intent:'color',colorSpace:'srgb',precision:'unorm8'}],[hdr,{intent:'mask',precision:'unorm16'}]]){
  const actual=[],expected=[];
  const a=ref.convert(source,target,{outOfRange:'clamp',onClip:(...v)=>expected.push(v)});
  const b=invoke('convert',source,target,{outOfRange:'clamp',onClip:(...v)=>actual.push(v)});
  near(a,b,'clip conversion',0);
  assert.deepEqual(actual,expected);
}
function clipMutation(convert){
  const source=ref.declare({width:4,height:1,data:new Float64Array([-1,.5,2,3])},gray);
  const indices=[];
  const image=convert(source,{intent:'color',precision:'unorm8'},{outOfRange:'clamp',onClip(i){
    indices.push(i);
    source.raster.data[i]=.3;
    source.raster.data[i+1]=.7;
  }});
  return {image,indices};
}
near(clipMutation(ref.convert),clipMutation(paths.get('convert')),'observable clipping order',0);
for(const a of [0,.00002,.05,.6,1]){
  const image=ref.declare({width:1,height:1,data:new Float64Array([.5,.45,.75,a])},color);
  check('convert',image,{intent:'color',alpha:'premultiplied',precision:'unorm8'});
  check('convert',image,{intent:'color',layout:'rgb',precision:'unorm16'},{dropAlpha:false});
}
for(const mipFilter of ['linear','nearest'])for(const filter of ['linear','nearest']){
  for(const mip of [0,.4,1.5,2.25,6]){
    const options={filter,mip,mipFilter,wrapU:'mirror',wrapV:'transparent'};
    for(const uv of [[.45,.53],[-1.22,.075],[1e14,.98],[0,2]]){
      check('textureSampling.sampleColor',raw16,uv,options);
      check('textureSampling.sampleColor',rgb,uv,options);
      check('textureSampling.sampleGray',larger,uv,options);
    }
  }
}
for(const key of ['convert','layerMaterials','textureSampling.sampleColor','textureSampling.sampleGray',
  'normals.normalSpace',...[...paths.keys()].filter(key=>key.startsWith('corrections.'))]){
  assert.ok(!partialPaths.has(key),key);
}
// The same cache can pass from the reference host into Ink and back.
for(const [image,key] of [[larger,'sampleGray'],[rgba,'sampleColor']]){
  const method='textureSampling.'+key;
  const uv=[.37,.72],opts={filter:'linear',mip:.68};
  const expected=ref.textureSampling[key](image,uv,opts);
  const refs=ref.textureSampling.createCache(),ours=invoke('textureSampling.createCache');
  ref.textureSampling[key](image,uv,opts,refs);
  invoke(method,image,uv,opts,ours);
  near(expected,invoke(method,image,uv,opts,refs),'reading host cache',0);
  near(expected,ref.textureSampling[key](image,uv,opts,ours),'reading Ink cache',0);
  assert.equal(ours.bytes,refs.bytes);
}
// Check both sides of every byte rounding boundary against the original
// color service, including the narrow direct-transfer fallback.
{
  const cuts=B.cuts(),encode=original.ColorSpace.prepare('srgb-linear','srgb');
  const offsets=[-1e-6,-1.1e-10,-1e-13,-Number.EPSILON,0,Number.EPSILON,1e-13,1.1e-10,1e-6];
  for(const edge of cuts)for(const delta of offsets){
    const x=edge+delta;
    near(Math.round(255*encode([x,x,x])[0]),B.displayByte(x,cuts),'display byte boundary',0);
  }
}
// Compare the byte fast paths on periodic, mirrored and unequal axes.
// Reuse storage after mutation to catch any stale decoded image cache.
{
  const width=64,height=48,n=width*height;
  const mask=ref.declare({width,height,data:Uint8Array.from({length:n},(_,i)=>(17*i+(i>>6)*39+(i>>3)*11)&255)},
    {intent:'mask',tiling:{u:'wrap',v:'mirror'},sampling:'linear'});
  const elevation=ref.toHeight(mask,{scale:2,offset:-1});
  const options={opacity:.7,transform:{rotation:25,filter:'linear',border:'mirror'},height:{softness:.25}};
  const source=ref.declare({width,height,data:Uint8Array.from({length:n*4},(_,i)=>(i*71+13)&255)},
    {intent:'color',alpha:'straight',sampling:'linear'});
  const layer=material({baseColor:source,height:elevation});
  assert.ok(check('layerMaterials',layer,layer,options,mask));
  assert.ok(check('corrections.threshold',source,{level:.35,softness:.2}));
  assert.ok(check('regions.floodRegions',mask,{connectivity:8,threshold:.7}));
  source.raster.data.fill(255,0,17);
  assert.ok(check('layerMaterials',layer,layer,options,mask));
  for(const colorSpace of ['srgb','srgb-linear','display-p3','display-p3-linear']){
    for(const channels of [3,4]){
      const image=ref.declare({width:7,height:5,channels,data:Uint8Array.from({length:35*channels},(_,i)=>i*93)},
        {intent:'color',colorSpace});
      for(const channel of ['r','g','b','alpha','luminance'])
        check('corrections.threshold',image,{channel,softness:.83,invert:true,useAlpha:false,precision:'unorm16'});
      const pair=material({baseColor:image});
      check('layerMaterials',pair,pair,{transform:options.transform},null);
    }
  }
  for(const [w,h] of [[1,1],[1,13],[9,1],[15,7]]){
    const plane=ref.declare({width:w,height:h,data:Uint16Array.from({length:w*h},(_,i)=>i*17317)},
      {intent:'mask',tiling:{u:'wrap',v:'wrap'}});
    for(const connectivity of [4,8])check('regions.floodRegions',plane,{connectivity,threshold:.38,invert:true});
  }
}
// Exercise the scanline boundary without retaining benchmark artifacts.
const unormScalar=ref.declare({width:129,height:131,data:Uint8Array.from(streamed.raster.data,(_,i)=>i%256)},gray);
const graded=check('layerMaterials',material({roughness:unormScalar}),material({roughness:mask}),
  {transform:{rotation:25,filter:'linear',border:'mirror'}},larger);
assert.ok(graded.maps.roughness);
assert.ok(check('corrections.threshold',odd,{level:.35,softness:.2}));
{
  const heights=data=>material({height:ref.declare({width:data.length,height:1,data},{intent:'height',units:'mm'})});
  const base32=heights(new Float32Array([0,1,-2]));
  const shifted=heights(new Float64Array([2,-1,3,4]));
  assert.ok(check('layerMaterials',base32,shifted,{height:{softness:.75},transform:{filter:'linear',border:'mirror'}},null));
  const huge=heights(new Float64Array([1e40]));
  assert.throws(()=>ref.layerMaterials(base32,huge,{},null),/float32 range/);
  check('layerMaterials',base32,huge,{},null);
}
const relief=material({baseColor:premul,height});
assert.ok(check('layerMaterials',relief,relief,
  {opacity:.7,transform:{rotation:25,filter:'linear',border:'mirror'},height:{softness:.25}},mask));
for(const source of [translucent,detail,normal]){
  for(const mode of ['lerp','rnm','whiteout']){
    const result=check('layerMaterials',material({normal:source}),material({normal:detail}),
      {channels:{normal:{mode}},transform:{rotation:25,filter:'linear',border:'mirror'}},mask);
    assert.ok(result);
  }
}
for(const channel of ['all','value','luminance']){
  const levels=check('corrections.autoLevels',signedPlane,{channel,percentiles:[.11,.83]});
  assert.ok(levels);
}
check('corrections.histogram',translucent,{channel:'alpha'});
check('corrections.threshold',data,{useAlpha:'yes'});
check('corrections.curve',rgba,curve,{channel:'value'});
check('corrections.colorReplace',rgba,from,to,{amount:-1});
assert.deepEqual([...paths.keys()].filter(p=>!seen.has(p)),[]);
assert.equal(paths.size,191);
report();
