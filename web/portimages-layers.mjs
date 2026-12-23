// Material channel and metadata contracts from paq-graph-image-layering.
import {numberValue} from './numeric-values.mjs';
import {makeMaps} from './portimages-maps.mjs';
export function makeLayers({I,bytes,byteTable,slice,field,chunk,fields,record,valid,validGray,descriptor,wrap,storage,pack,integerMax,
  convertColor,ColorSpace,RasterBlendModes},normals,{borders}) {
  let displayCuts;
  const TypedImageSpatialGeometry=makeMaps(I);
  const unit = n => Number.isFinite(n) && n >= 0 && n <= 1;
  const normalSpace = spec => spec.normalSpace ?? 'tangent';
  const unitChannel = name => !['baseColor', 'emission', 'height', 'normal', 'flow'].includes(name);
  const neutral = name => ['roughness', 'ao', 'opacity'].includes(name) ? 1 : 0;

  function settings(options) {
    if (!fields(options, ['opacity', 'defaultMode', 'channels', 'transform', 'maskSpace', 'height']))
      throw new TypeError('Unknown material layer option');
    const { opacity = 1, defaultMode = 'blend', channels = {}, transform = {}, maskSpace = 'layer', height = null } = options;
    if (!unit(opacity) || !['blend', 'keep'].includes(defaultMode) || !['layer', 'base'].includes(maskSpace) ||
        !record(channels) ||
        !fields(transform, ['matrix', 'rotation', 'scale', 'offset', 'pivot', 'filter', 'border']))
      throw new TypeError('Invalid material layer opacity, channel rules, mask space or UV transform');
    const { filter, border, ...affine } = transform;
    if (filter !== undefined && !['linear', 'nearest'].includes(filter))
      throw new RangeError('Material layer filter must be nearest or linear');
    if (border !== undefined) borders(border, { u: 'clamp', v: 'clamp' });
    const geometry = TypedImageSpatialGeometry.transform({ width: 1, height: 1 }, { ...affine, units: 'normalized' });
    const [a, b, c, d] = geometry.linear, determinant = I.determinant(a,b,c,d);
    if (!Number.isFinite(determinant) || !determinant) throw new RangeError('Degenerate material UV transform');
    return { opacity, defaultMode, channels, maskSpace, sampling: { filter, border }, geometry,
      inverse:I.inverseLinear(a,b,c,d,determinant).map(numberValue), height };
  }

  function typed(image, name) {
    if (!valid(image)) throw new TypeError('Material layer map ' + name + ' needs a typed image. Use image.declare.');
    return image;
  }

  function ruleFor(name, overrides, fallback, space) {
    if (!fields(overrides, ['mode', 'opacity'])) throw new TypeError('Invalid material rule for ' + name);
    const normal = name === 'normal';
    const { mode = fallback === 'keep' ? 'keep' : normal ? space === 'world' ? 'lerp' : 'rnm' : 'copy',
      opacity = 1 } = overrides;
    const validMode = normal ? ['rnm', 'whiteout', 'lerp'].includes(mode) && (space !== 'world' || mode === 'lerp') :
      Object.hasOwn(RasterBlendModes, mode);
    if (mode !== 'keep' && !validMode || !unit(opacity)) throw new RangeError('Invalid material blend mode or opacity for ' + name);
    return { mode, opacity };
  }

  // Decoding the color space is a bound callback. Other planes keep their
  // native representation until the Ink sampler actually visits a texel.
  const empty={grid:{width:0,height:0,channels:1,u:0,v:0},linear:false,kind:0,
    samples:{data:[],stride:1,scale:1,sign:1,premul:false,alpha:false}};
  function plane(image,name,space,{filter,border={}}={},reuse) {
    if(!image)return empty;
    const {raster:grid,descriptor:spec}=image;
    const color=spec.intent==='color',normal=name==='normal';
    const kind=color?5:normal?(normalSpace(spec)==='world'?4:3):name==='flow'?2:unitChannel(name)?1:0;
    if(!color&&!normal&&((unitChannel(name)||name==='flow')&&(spec.units!=='unitless'||spec.alpha!=='none')||
        name==='flow'&&integerMax(spec.precision)))
      throw new TypeError('Material layer '+name+' needs unitless data with the expected encoding');
    const stride=color?4:grid.channels;
    const data=reuse??(color?new Float64Array(grid.width*grid.height*4):grid.data);
    if(color&&!reuse&&spec.precision==='unorm8'&&spec.alpha!=='premultiplied'&&
       spec.colorSpace.startsWith('display-p3')===space.startsWith('display-p3')){
      const table=byteTable(!spec.colorSpace.endsWith('-linear'));
      for(let p=0;p<grid.width*grid.height;p+=chunk)
        data.set(bytes.bytePlane(slice(grid.data,p*grid.channels,chunk*grid.channels),grid.channels,table),p*4);
    }else if(color&&!reuse){
      const read=convertColor(spec,space),rgb=[0,0,0];
      for(let i=0,j=0;i<grid.data.length;i+=grid.channels,j+=4){
        data[j+3]=read(grid.data,i,rgb);
        data.set(rgb,j);
      }
    }
    return {grid:field({...grid,channels:stride},borders(border,spec.tiling)),linear:(filter??spec.sampling)==='linear',kind,
      samples:{data,stride,scale:color?1:integerMax(spec.precision)||1,sign:spec.normalOrientation==='directx'?-1:1,
        premul:spec.alpha==='premultiplied',alpha:spec.alpha!=='none'}};
  }

  function heightGate(options, base, layer, sampling) {
    if (options === null) return null;
    if (!fields(options, ['bias', 'offset', 'softness'])) throw new TypeError('Unknown material height option');
    const { bias = 0, offset = 0, softness = 0 } = options;
    if (![bias, offset, softness].every(Number.isFinite) || softness < 0)
      throw new RangeError('Material height needs finite bias and offset and nonnegative softness');
    const back = typed(base.height?.raster, 'base height');
    const front = typed(layer.height?.raster, 'layer height');
    if (back.descriptor.units !== front.descriptor.units) throw new TypeError('Material heights must use matching units');
    const below=plane(back,'height',null,{border:'clamp'});
    const above=plane(front,'height',null,sampling);
    return {offset,bias,softness,above,below};
  }

  function composite(name, back, front, rule, settings, mask, height) {
    const reference = back ?? front, { raster: grid, descriptor: from } = reference;
    const normal = name === 'normal', color = from.intent === 'color';
    const frontSpec = front.descriptor;
    if (from.units !== frontSpec.units || normal && normalSpace(from) !== normalSpace(frontSpec))
      throw new TypeError('Material layer ' + name + ' needs matching units or normal space');
    const spec=descriptor(grid,from),stride=grid.channels,rgba=spec.alpha!=='none';
    const linear=color&&(from.colorSpace.endsWith('-linear')?from.colorSpace:from.colorSpace+'-linear');
    const byteOutput=color&&spec.precision==='unorm8'&&spec.alpha!=='premultiplied';
    const heightOutput=name==='height'&&stride===1&&spec.domain==='finite';
    const encode=color&&!byteOutput&&ColorSpace.prepare(linear,spec.colorSpace);
    const below=plane(back,name,linear);
    const stack={back:below,front:plane(front,name,linear,settings.sampling,back===front?below.samples.data:undefined),
      mask:mask??empty,below:height?.below??empty,above:height?.above??empty};
    const mode=normal?['rnm','whiteout','lerp'].indexOf(rule.mode):RasterBlendModes[rule.mode];
    const plan={matrix:settings.geometry.projection,vector:normal?settings.inverse:settings.geometry.linear,
      mode,opacity:settings.opacity,amount:rule.opacity,local:settings.maskSpace==='layer',limited:spec.domain==='unit',
      height:name==='height',offset:height?.offset??0,bias:height?.bias??0,softness:height?.softness??0,neutral:neutral(name),rgba};
    const data=new storage[spec.precision](grid.data.length);
    const lanes=[0,0,0,0],rgb=[0,0,0];
    const size=grid.width*grid.height;
    for(let start=0;start<size;start+=chunk){
      if(byteOutput||heightOutput){
        const source=slice(grid.data,start*stride,chunk*stride);
        const block=heightOutput?bytes.heightLayer(stack,plan,start,source,spec.precision==='float32'):
          bytes.byteLayer(stack,plan,start,source,stride,spec.colorSpace.endsWith('-linear')?[]:(displayCuts??=bytes.cuts()));
        if(block.error===6)throw new RangeError('Image sample exceeds float32 range');
        if(block.error===5)throw new RangeError(heightOutput?'Image conversion needs finite samples':'Color conversion needs finite RGB components');
        if(block.error===4)throw new RangeError('Material height difference exceeds its numeric range');
        if(block.error)throw new RangeError('Material layer mask.layer samples must be in [0, 1]');
        data.set(block.values,start*stride);
        continue;
      }
      const pixels=I.materials(stack,plan,start,Math.min(chunk,size-start));
      for(let j=0;j<pixels.length;j++){
        const pixel=pixels[j],p=start+j,i=p*stride;
        if(pixel.error===2)throw new RangeError('Normal unassociation exceeds its numeric range');
        if(pixel.error===4)throw new RangeError('Material height difference exceeds its numeric range');
        if(pixel.error)throw new RangeError('Material layer '+(pixel.error===3?'mask.layer':name)+' samples must be in [0, 1]');
        if(pixel.bounds===-1){
          for(let c=0;c<stride;c++)data[i+c]=grid.data[i+c];
          continue;
        }
        lanes[0]=numberValue(pixel.x);
        lanes[1]=numberValue(pixel.y);
        lanes[2]=numberValue(pixel.z);
        lanes[3]=numberValue(pixel.w);
        if(normal)normals.encode(spec,data,p,lanes,lanes[3]);
        else if(color){
          encode(lanes,rgb);
          if(rgba)data[i+3]=pack(pixel.a,spec,true,'clamp');
          for(let c=0;c<3;c++)data[i+c]=pack(I.encodedLane(rgb[c],spec.alpha==='premultiplied',rgba?data[i+3]:1,pixel.a),spec,false,'clamp');
        }else for(let c=0;c<stride;c++)data[i+c]=pack(lanes[c],spec,false,'error');
      }
    }
    return wrap({ ...grid, data }, spec);
  }

  return (base, layer, options, mask) => {
    const config = settings(options);
    for (const name of Object.keys(config.channels)) {
      if (!Object.hasOwn(layer, name) && !Object.hasOwn(base, name))
        throw new RangeError('Material rule names an unknown map ' + name);
    }
    let sampleMask = null;
    if (mask !== null) {
      if (!validGray(mask) || mask.descriptor.alpha !== 'none')
        throw new TypeError('Material layer mask needs a typed unitless grayscale image');
      sampleMask = plane(mask, 'mask.layer', null, config.maskSpace === 'layer' ? config.sampling : {});
    }
    const gate = heightGate(config.height, base, layer, config.sampling);
    const maps = {}, metadata = {};
    for (const [name, row] of Object.entries(layer)) {
      const primary = base[name]?.raster;
      const normalSpace = (primary ?? row.raster).descriptor?.normalSpace;
      const explicit = Object.hasOwn(config.channels, name);
      const rule = ruleFor(name, explicit ? config.channels[name] : {}, explicit ? 'blend' : config.defaultMode, normalSpace);
      if (!I.materialActive(rule.mode==='keep',config.opacity,rule.opacity)) continue;
      if (base[name]?.metadata.texCoord !== undefined && row.metadata.texCoord !== undefined &&
          base[name].metadata.texCoord !== row.metadata.texCoord)
        throw new TypeError('Material layer map ' + name + ' uses different UV sets');
      const back = primary && typed(primary, name);
      const front = typed(row.raster, name);
      maps[name] = composite(name, back, front, rule, config, sampleMask, gate);
      if (!back) metadata[name] = row.metadata;
    }
    // Validate explicit rules for base-only channels even though no foreground can modify those maps.
    for (const name of Object.keys(config.channels)) if (!Object.hasOwn(layer, name))
      ruleFor(name, config.channels[name], 'blend', base[name].raster.descriptor?.normalSpace);
    return { maps, metadata };
  };
};
