// Surface validation, host branding and color callbacks from paq-def-scatter-mappers.
export function makeScatter({P,I,load,requireImage,alignedGrid,descriptor,wrap,pack,storage,integerMax,convertColor,
  fields,axis,ColorSpace,ColorCurves,chunk,slice},{sampler,borders}) {
  const clone=v=>load('KIT.procedural.data.clone')(v),freeze=v=>load('KIT.procedural.data.freeze')(v);
  const format='ink-studio/scatter-surface', selectionFormat='ink-studio/scatter-selection';
  const known=new WeakSet(), empty=Object.freeze({}), validId=n=>Number.isSafeInteger(n)&&n>0&&n<=4096;
  const range=(n,a,b)=>Number.isFinite(n)&&n>=a&&n<=b;
  const tuple=(p,n,check)=>Array.isArray(p)&&p.length===n&&Array.from(p).every(check);
  const unit=I.unit;
  const scalar=spec=>['data','mask'].includes(spec.intent)&&spec.units==='unitless'&&spec.layout==='r';
  const idPlane=spec=>spec.intent==='data'&&spec.units==='unitless'&&spec.layout==='r'&&
    spec.sampling==='nearest'&&['float32','float64'].includes(spec.precision);
  function surface({instanceId,shapeId,uv,coverage,height=null,normal=null,layout=null}) {
    const core={instanceId,shapeId,uv,coverage}, first=requireImage(instanceId).raster;
    if(first.width*first.height>1e6) throw new RangeError('Scatter surface exceeds its texel budget');
    for(const source of [...Object.values(core),...[height,normal].filter(source=>source!==null)]){
      const image=requireImage(source);
      if(!alignedGrid(instanceId,image)||image.descriptor.tiling.u!==instanceId.descriptor.tiling.u||
        image.descriptor.tiling.v!==instanceId.descriptor.tiling.v)
        throw new RangeError('Scatter maps must have aligned grids and addressing');
    }
    if(!idPlane(instanceId.descriptor)||!idPlane(shapeId.descriptor)||
      uv.descriptor.intent!=='data'||uv.descriptor.layout!=='rg'||uv.descriptor.units!=='uv'||
      !['float32','float64'].includes(uv.descriptor.precision)||coverage.descriptor.intent!=='mask'||
      height!==null&&height.descriptor.intent!=='height'||normal!==null&&normal.descriptor.intent!=='normal')
      throw new TypeError('Scatter surface needs discrete IDs, planar RG UVs, coverage and optional height and normal');
    const a=first.data,b=shapeId.raster.data,c=coverage.raster.data, divisor=integerMax(coverage.descriptor.precision)||1;
    const relations=P.associations(a,b,c,divisor);
    if(!relations.valid)throw new RangeError('Scatter IDs and coverage must identify the same visible instance');
    const shapes=new Map(relations.visible.map(({id,shapeId})=>[id,shapeId]));
    if(layout!==null){
      if(!fields(layout,Object.keys(layout))||!Array.isArray(layout.placements)||layout.placements.length>4096)
        throw new TypeError('Scatter layout needs a bounded placement list');
      const ids=new Set();
      for(const row of layout.placements){
        if(!validId(row?.id)||!validId(row?.shapeId)||ids.has(row.id)||
          shapes.has(row.id)&&shapes.get(row.id)!==row.shapeId)
          throw new RangeError('Scatter layout is inconsistent with the visible instance IDs');
        ids.add(row.id);
      }
      if([...shapes.keys()].some(id=>!ids.has(id))) throw new RangeError('Scatter layout omits a visible instance');
    }
    const packet=Object.freeze({format,version:1,...core,height,normal,layout:layout===null?null:freeze(clone(layout))});
    known.add(packet);
    return packet;
  }
  function read(source) {
    if(known.has(source)) return source;
    if(source?.format!==format||source.version!==1) throw new TypeError('Expected a version 1 scatter surface');
    return surface(source);
  }
  function valid(source) {
    try { read(source);return true; } catch { return false; }
  }

  function idList(list) {
    return Array.isArray(list)&&list.length<=4096&&Array.from(list).every(validId)&&new Set(list).size===list.length;
  }
  function isSelection(value) {
    return value?.format===selectionFormat&&value.version===1&&idList(value.ids);
  }
  function selector(options,seed) {
    if(isSelection(options))return selector({instanceIds:options.ids},0);
    if(!fields(options,['instanceIds','shapeIds','instanceRange','shapeRange','fraction','invert','seed']))
      throw new TypeError('Unknown scatter selection option');
    const {instanceIds,shapeIds,instanceRange,shapeRange,fraction=1,invert=false,seed:key=seed}=options;
    if(![instanceIds,shapeIds].every(ids=>ids===undefined||idList(ids))||
      ![instanceRange,shapeRange].every(r=>r===undefined||tuple(r,2,validId)&&r[0]<=r[1])||
      !range(fraction,0,1)||typeof invert!=='boolean'||!Number.isSafeInteger(key))
      throw new RangeError('Invalid scatter selection IDs, fraction or seed');
    const [first,last]=instanceRange??[1,4096], [low,high]=shapeRange??[1,4096];
    return {first,last,low,high,fraction,invert,key:'scatter subset/'+key,ids:instanceIds??[],types:shapeIds??[],
      all:!instanceIds,anyType:!shapeIds};
  }
  function meta(source) {
    const {tiling,pixelPitchMm,materialSeed}=source.coverage.descriptor;
    return {tiling,pixelPitchMm,materialSeed};
  }
  function selection(source,choose) {
    const {width,height,pivot,data:ids}=source.instanceId.raster, shapes=source.shapeId.raster.data;
    const coverage=source.coverage.raster.data, divisor=integerMax(source.coverage.descriptor.precision)||1;
    const result=P.select(ids,shapes,coverage,divisor,choose);
    const data=Float32Array.from(result.data);
    const grid={width,height,pivot,channels:1,data};
    const value=wrap(grid,descriptor(grid,{intent:'mask',precision:'float32',...meta(source)}));
    return {value,selection:freeze({format:selectionFormat,version:1,ids:result.ids})};
  }
  function mask(surface,options={},seed=0) {return selection(read(surface),selector(options,seed));}
  function inspect(input,options={}) {
    const source=read(input);
    if(!fields(options,['pixel','instanceId'])||Object.hasOwn(options,'pixel')&&Object.hasOwn(options,'instanceId'))
      throw new TypeError('Scatter inspection takes one pixel or one instance ID');
    const {pixel=[0,0],instanceId}=options, {width,height,data:ids}=source.instanceId.raster;
    if(instanceId===undefined&&!tuple(pixel,2,n=>Number.isSafeInteger(n)&&n>=0)||
      instanceId===undefined&&(pixel[0]>=width||pixel[1]>=height)||instanceId!==undefined&&!validId(instanceId))
      throw new RangeError('Scatter inspection needs an in-bounds pixel or a positive instance ID');
    const p=instanceId===undefined?pixel[1]*width+pixel[0]:ids.indexOf(instanceId), id=instanceId??ids[p];
    const stamp=selection(source,selector({instanceIds:id?[id]:[]},0)).value, {data}=stamp.raster;
    const {visiblePixels,coverageSum,firstX,firstY,lastX,lastY}=P.inspect(data,width,height);
    const placement=source.layout?.placements.find(row=>row.id===id)??null;
    const status=!id?'background':visiblePixels?'visible':placement?'occluded':'missing';
    const normalAt=()=>{
      if(!source.normal)return null;
      const {raster:{data,channels},descriptor:spec}=source.normal, i=p*channels;
      const max=integerMax(spec.precision);
      return P.normal(data.slice(i,i+channels),max||0,spec.alpha==='premultiplied');
    };
    const sample=p<0?null:{texel:[p%width,Math.floor(p/width)],coverage:data[p],
      uv:id?Array.from(source.uv.raster.data.slice(p*2,p*2+2)):null,height:source.height?.raster.data[p]??null,
      normal:normalAt()};
    return {value:freeze({status,instanceId:id,shapeId:p>=0?source.shapeId.raster.data[p]:placement?.shapeId??0,
      visiblePixels,coverageSum,bounds:visiblePixels?[firstX,firstY,lastX,lastY]:null,placement,sample}),mask:stamp};
  }

  function edit(selection,options={}) {
    if(!isSelection(selection)||!fields(options,['action','shapeId'])) throw new TypeError('Scatter edit needs a valid selection and edit options');
    const {action='hide',shapeId}=options;
    if(!['hide','replace'].includes(action)||action==='replace'&&!range(shapeId,1,32)||
      action==='replace'&&!Number.isSafeInteger(shapeId)||action==='hide'&&shapeId!==undefined)
      throw new RangeError('Scatter edit needs hide or a replacement library shape ID');
    return freeze(action==='hide'?{hide:selection.ids.slice()}:{replace:P.replacements(selection.ids,shapeId)});
  }

  function optionsFor(options,seed) {
    if(!fields(options,['mode','value','opacity','textureBy','uvScale','uvOffset','uvAngle','filter','border','seed']))
      throw new TypeError('Unknown scatter mapper option');
    const {mode='replace',value,opacity=1,textureBy='shape',uvScale=[1,1],uvOffset=[0,0],uvAngle=0,
      filter='image',border,seed:key=seed}=options;
    if(!['replace','tint'].includes(mode)||!range(opacity,0,1)||!['shape','instance','random'].includes(textureBy)||
      !tuple(uvScale,2,n=>range(n,-64,64)&&n!==0)||!tuple(uvOffset,2,n=>range(n,-64,64))||
      !Number.isFinite(uvAngle)||!['image','nearest','linear'].includes(filter)||!Number.isSafeInteger(key))
      throw new RangeError('Invalid scatter mapping mode, opacity, UV transform or texture picking');
    if(border!==undefined)borders(border,{u:'clamp',v:'clamp'});
    return {mode,value,opacity,textureBy,uvScale,uvOffset,uvAngle,filter,border,key};
  }
  function color(value) {
    const rgba=tuple(value,4,n=>range(n,0,1))?value:[...ColorCurves.color(value),1];
    return [...ColorSpace.convert(rgba,'srgb','srgb-linear'),rgba[3]];
  }
  function reader(source,kind,config) {
    const {raster:{width,height,channels,data},descriptor:spec}=requireImage(source);
    if(kind==='color'?spec.intent!=='color':!scalar(spec)) throw new TypeError('Scatter '+kind+' texture has an incompatible image type');
    const edges=config.border===undefined?spec.tiling:borders(config.border,spec.tiling);
    const filter=config.filter==='image'?spec.sampling:config.filter, divisor=integerMax(spec.precision)||1;
    const values=new Float64Array(kind==='color'?4:1), rgba=[0,0,0], decode=kind==='color'&&convertColor(spec,'srgb-linear');
    const accumulate=kind==='color'?(i,out,w)=>{
      const a=I.mul(decode(data,i,rgba),w);
      if(!a)return;
      for(let c=0;c<3;c++)out[c]=I.accumulate(out[c],a,rgba[c],1);
      out[3]=I.accumulate(out[3],1,a,1);
    }:(i,out,w)=>{out[0]=I.accumulate(out[0],w,unit(I.decode(data[i],divisor)),1);};
    const at=sampler({width,height,accumulate},channels,filter,axis(edges.u),axis(edges.v));
    return (u,v)=>{
      values.fill(0);at(u,v,1,values);
      if(kind==='color'&&values[3])for(let c=0;c<3;c++) values[c]=I.decode(values[c],values[3]);
      return values;
    };
  }
  function map(input,base,textures=[],select=empty,options=empty,seed=0,kind='color') {
    const source=read(input), config=optionsFor(options,seed);
    const {mode,value:solid,opacity,textureBy,uvScale,uvOffset,uvAngle,key}=config;
    if(!Array.isArray(textures)||textures.length>32) throw new RangeError('Scatter mapper supports up to 32 textures');
    if(!base&&mode==='tint') throw new TypeError('Scatter tint needs a base image');
    const colored=kind==='color', frame=source.instanceId.raster;
    if(base){
      const {descriptor:spec}=requireImage(base);
      if(!alignedGrid(source.instanceId,base)||(colored?spec.intent!=='color':!scalar(spec)))
        throw new TypeError('Scatter mapper needs an aligned '+kind+' base image');
    }
    const selected=mask(source,select,seed).value;
    const readers=Array.from(textures,img=>reader(img,kind,config));
    const ink=colored?color(solid??'#ffffff'):[solid??1];
    if(!colored&&!range(ink[0],0,1))throw new RangeError('Scatter grayscale value must be in [0,1]');
    const {width,height,pivot}=frame, channels=base?.raster.channels??(colored?4:1);
    const grid={width,height,pivot,channels}, spec=base?.descriptor??descriptor(grid,{
      intent:colored?'color':'data',precision:colored?'unorm8':'float32',...meta(source)});
    const Data=storage[spec.precision], out=base?Data.from(base.raster.data):new Data(width*height*channels);
    const {data:weights}=selected.raster, {data:uv}=source.uv.raster;
    const ids=source.instanceId.raster.data, shapes=source.shapeId.raster.data;
    const rgb=[0,0,0], encoded=[0,0,0], divisor=integerMax(spec.precision)||1;
    const decode=colored&&base&&convertColor(spec,'srgb-linear');
    const encode=colored&&ColorSpace.prepare('srgb-linear',{space:spec.colorSpace,outOfRange:spec.domain==='unit'?'clamp':'preserve'});
    const transform={angle:uvAngle,scale:uvScale,offset:uvOffset,opacity,by:['shape','instance','random'].indexOf(textureBy),
      textures:readers.length,key:'scatter texture/'+key};
    for(let start=0;start<weights.length;start+=chunk){
      const batch=P.scatter(slice(ids,start,chunk),slice(shapes,start,chunk),slice(uv,start*2,chunk*2),slice(weights,start,chunk),transform);
      let offset=start*channels;
      for(const {weight,index,u,v} of batch){
        const i=offset;
        offset+=channels;
        if(!weight) continue;
        const sample=readers.length?readers[index](u,v):null;
        if(!colored){
          out[i]=pack(P.gray(out[i],divisor,ink[0],sample?.[0]??1,mode==='tint',weight),spec,false,'clamp');
          continue;
        }
        const amount=P.amount(weight,ink[3],sample?.[3]??1);
        if(!amount)continue;
        const was=decode?decode(base.raster.data,i,rgb):0;
        const alpha=P.opacity(amount,was,mode==='tint');
        // Keep zero-alpha tint texels byte-for-byte intact.
        if(!alpha) continue;
        for(let c=0;c<3;c++){
          rgb[c]=P.blend(rgb[c],ink[c],sample?.[c]??1,amount,was,alpha,mode==='tint');
        }
        encode(rgb,encoded);
        const gain=spec.alpha==='premultiplied'?alpha:1;
        for(let c=0;c<3;c++)out[i+c]=pack(I.mul(encoded[c],gain),spec,false,'clamp');
        if(channels===4)out[i+3]=pack(alpha,spec,true,'clamp');
      }
    }
    return {value:wrap({...grid,data:out},spec),mask:selected};
  }
  return Object.freeze({surface,valid,mask,inspect,edit,
    color:(src,base,textures,select,options,seed)=>map(src,base,textures,select,options,seed,'color'),
    grayscale:(src,base,textures,select,options,seed)=>map(src,base,textures,select,options,seed,'gray')});
};
