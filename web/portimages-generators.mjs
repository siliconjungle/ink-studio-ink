// ABI and service callbacks from paq-graph-images and paq-generator-noise.
export function makeGenerators({P,load,descriptor,wrap,pack,storage,dimensions,fields},{borders}) {
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  function bakeShape(source,width,height,options={}) {
    if (![width,height].every(n=>Number.isSafeInteger(n) && n>0) || !dimensions({width,height}) || width*height>4e6)
      throw new RangeError('Shape bake exceeds its four-million-texel budget');
    if (!fields(options,['bounds','samples','precision'])) throw new TypeError('Unknown shape bake option');
    const {bounds=[0,0,1,1],samples=1,precision='float32'} = options;
    if (!Array.isArray(bounds) || bounds.length!==4 || !Array.from(bounds).every(n=>finite(n) && Math.abs(n)<=1e6) ||
        bounds[0]>=bounds[2] || bounds[1]>=bounds[3] || ![1,2,4].includes(samples) || !['float32','float64'].includes(precision))
      throw new RangeError('Shape bake needs increasing planar bounds, 1, 2 or 4 samples per axis and floating precision');
    const {distance,profile,relief,cost}=load('KIT.procedural.shapeLibrary.compile')(source), count=width*height;
    const gridSpec=P.bake(bounds,width,height,samples),{dx,dy,stride}=gridSpec;
    if (count*cost*stride>160e6) throw new RangeError('Shape bake exceeds its sample budget');
    const Data=storage[precision], coverage=new Data(count), signed=new Data(count), raised=new Data(count);
    const values=profile ? new Data(count) : coverage, units='shape-units';
    let i=0;
    for(let y=0;y<height;y++){
      const hits=P.bakeLine(gridSpec,y,width).map(({x,y,center})=>{
        const d=distance(x,y);
        const h=center&&relief?relief(d):0;
        const value=profile&&(!center||samples===1)&&d<=0?profile(x,y):0;
        return {distance:d,value,height:h};
      });
      for(const q of P.bakePlanes(gridSpec,hits)){
        signed[i]=q.signed;
        raised[i]=q.height;
        coverage[i]=q.coverage;
        if(profile)values[i]=q.value;
        i++;
      }
    }
    const plane=(data,intent,units='unitless')=>{
      const grid={width,height,channels:1,data};
      return wrap(grid,descriptor(grid,{intent,units,precision,sampling:intent==='mask' && samples===1 ? 'nearest' : 'linear'}));
    };
    const mask=plane(coverage,'mask');
    return {value:profile ? plane(values,'data') : mask,mask,distance:plane(signed,'height',units),
      height:plane(raised,'height',units),info:freeze({type:source.type,bounds:bounds.slice(),spacing:[dx,dy],units,samples})};
  }
  const NamedNoiseCells = ['worley','voronoi','cellular'];
  const NamedNoiseStacks = ['fractal','ridged'];
  const NamedNoiseIntegerPeriods = (family, carrier) =>
    ['perlin','white','gaussian',...NamedNoiseCells].includes(family) ||
    NamedNoiseStacks.includes(family) && (carrier ?? 'perlin') === 'perlin';
  const nominal = { perlin:8, simplex:8, worley:7, voronoi:7, cellular:7, fractal:4, ridged:4, anisotropic:8, directional:8 };
  const finite = Number.isFinite, integer = Number.isSafeInteger;
  const range = (n,min,max) => finite(n) && n >= min && n <= max;
  const tuple = (value,size,check) => Array.isArray(value) && value.length === size && Array.from(value).every(check);

  function noise(family, width, height, options = {}, graphSeed = 0, time = 0) {
    if (![width,height].every(n => integer(n) && n > 0) || !dimensions({width,height}) || width*height > 4e6)
      throw new RangeError('Noise image extent exceeds its four-million-texel budget');
    // Field settings are validated by the family after stripping the raster-only controls.
    if (!fields(options,['dimension','seed','output','mean','deviation','rankSize','sigma','density','metric','jitter',
      'carrier','octaves','octaveRange','gain','lacunarity','angle','aspect','wander','disorder','animationSpeed',
      'extent','scale','tileOffset','nonSquareExpansion','tiling','offset','slicePeriods','precision','pixelPitchMm']))
      throw new TypeError('Unknown noise image option');
    const { extent, scale = 1, tileOffset = [0,0], nonSquareExpansion = false,
      tiling = 'wrap', offset, slicePeriods, precision = 'float32', pixelPitchMm, ...fieldOptions } = options;
    const { dimension = 2, seed = graphSeed, output = 'unit' } = fieldOptions;
    if (!integer(dimension) || !range(dimension,2,4) || !Object.hasOwn(storage,precision) ||
        output === 'native' && !['float32','float64'].includes(precision))
      throw new RangeError('Noise image needs two to four field dimensions and floating precision for native samples');
    const edges = borders(tiling, {u:'wrap',v:'wrap'});
    const wrapped = [edges.u === 'wrap',edges.v === 'wrap'];
    const defaultRank = [width,height].map(n=>P.defaultRank(n));
    const rankSize = fieldOptions.rankSize ?? defaultRank;
    const hasNominal = Object.hasOwn(nominal,family);
    let base = hasNominal ? [nominal[family],nominal[family]] : [width,height];
    if (family === 'blue') {
      if (!tuple(rankSize,2,n => integer(n) && range(n,4,96))) throw new RangeError('Invalid noise rank size');
      base = base.map((n,i)=>P.rankExtent(n,rankSize[i]));
      fieldOptions.rankSize = rankSize;
    }
    base = extent === undefined ? base : typeof extent === 'number' ? [extent,extent] : extent;
    const baseOffset = offset ?? Array(dimension).fill(0), tail = slicePeriods ?? Array(dimension-2).fill(null);
    if (!tuple(base,2,n=>range(n,1e-4,1e6)) || !tuple(baseOffset,dimension,n=>range(n,-1e6,1e6)) ||
        !tuple(tail,dimension-2,n=>n===null || range(n,1e-4,1e6)))
      throw new RangeError('Noise image needs positive XY extent, a matching offset and valid slice periods');
    if (!range(scale,1/16,64) || typeof nonSquareExpansion !== 'boolean' ||
        !tuple(tileOffset,2,n=>range(n,-64,64)))
      throw new RangeError('Invalid noise scale, tile offset or non-square expansion');

    // Rank and discrete image defaults already use a rectangular sampling window.
    const expand = nonSquareExpansion && (hasNominal || extent !== undefined);
    const axes=base.map((n,i)=>P.window(n,i?height:width,i?width:height,scale,expand,wrapped[i],
      family==='blue'?rankSize[i]:NamedNoiseIntegerPeriods(family,fieldOptions.carrier)?1:0,baseOffset[i],tileOffset[i]));
    const requestedExtent=axes.map(a=>a.requested), spans=axes.map(a=>a.span);
    if (spans.some(n=>!range(n,1e-4,1e6))) throw new RangeError('Scaled noise extent exceeds its coordinate budget');
    const periods = [...spans.map((n,i)=>wrapped[i] ? n : null), ...tail];
    const origin=[...axes.map(a=>a.origin),...baseOffset.slice(2)];
    if (origin.slice(0,2).some((n,i)=>Math.abs(n)+spans[i] > 5e7))
      throw new RangeError('Noise tile offset exceeds its coordinate budget');
    const field = load('KIT.procedural.namedNoise.create')(family,{...fieldOptions,seed,periods},time);
    if (width*height*field.cost > 160e6) throw new RangeError('Noise image exceeds its family work budget');
    const data = new storage[precision](width*height), grid = {width,height,channels:1,data};
    const spec = descriptor(grid,{intent:'data',precision,units:field.spec.units,tiling:edges,pixelPitchMm,materialSeed:seed,
      sampling:['white','gaussian','blue','voronoi'].includes(family) ? 'nearest' : 'linear'});
    const xs=P.centers(origin[0],spans[0],width),ys=P.centers(origin[1],spans[1],height),slice=origin.slice(2);
    let i=0;
    for(const y of ys)for(const x of xs)data[i++]=pack(field.value(x,y,...slice),spec,false,'error');
    return { value:wrap(grid,spec), info:freeze({ ...field.spec, width,height,extent:spans,offset:origin,
      baseExtent:base.slice(),requestedExtent,scale,tileOffset:tileOffset.slice(),nonSquareExpansion,address:edges,precision }) };
  }
  return {noise,shape:bakeShape};
};
