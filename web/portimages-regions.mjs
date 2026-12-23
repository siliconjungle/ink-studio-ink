// Region-field schema and graph ABI from paq-flood-region-images.
export function makeRegions({P,integerMax,valid:validImage,descriptor,wrap,fields,alignedGrid},measure,{borders,resample}) {
  const format = 'ink-studio/region-field', version = 1, maxPixels = 4e6;
  const finite = Number.isFinite, integer = Number.isSafeInteger;
  const pair = (values, valid) => Array.isArray(values) && values.length === 2 && Array.from(values).every(valid);
  const shapes = {
    id: ['r', 'region-id'], area: ['r', 'texels'], orientation: ['r', 'radians'],
    center: ['rg', 'art-px'], bounds: ['rgba', 'art-px'], position: ['rg', 'art-px'],
    localUV: ['rg', 'unitless'], randomValue: ['r', 'unitless'], randomColor: ['rgba', 'unitless'],
    gradient: ['r', 'unitless']
  };

  function mapImage(grid, source, data, layout, units, color = false) {
    const { width, height, pivot } = grid;
    const out = { width, height, pivot, data, channels: layout.length };
    const precision = color ? 'unorm8' : data instanceof Float32Array ? 'float32' : 'float64';
    return wrap(out, descriptor(out, {
      intent: color ? 'color' : 'data', layout, units, precision, tiling: source.tiling,
      pixelPitchMm: source.pixelPitchMm, materialSeed: source.materialSeed
    }));
  }

  function packet(row) {
    const {id,area,bounds,angle,seedX,seedY,u,v,centerX,centerY,wx,wy,crossX,crossY}=row;
    return Object.freeze({id,area,seed:Object.freeze([seedX,seedY]),bounds:Object.freeze(bounds),
      center:Object.freeze([centerX,centerY]),chartCenter:Object.freeze([u,v]),angle,
      crosses:Object.freeze([crossX,crossY]),winding:Object.freeze([wx,wy])});
  }

  function floodRegions(source, options = {}, graphSeed = 0) {
    if (!fields(options, ['connectivity', 'channel', 'threshold', 'invert', 'minArea', 'border', 'seed']))
      throw new TypeError('Unknown flood region option');
    const { grid, spec, width, height, sample } = measure(source, options, maxPixels);
    const { connectivity = 4, threshold = .5, invert = false, minArea = 1, border = {},
      seed = spec.materialSeed ?? graphSeed } = options;
    if (width * height > maxPixels || ![4, 8].includes(connectivity) || !finite(threshold) ||
        typeof invert !== 'boolean' || !integer(minArea) || minArea < 1 || !integer(seed))
      throw new RangeError('Flood regions need a bounded grid, valid connectivity, threshold, area and seed');
    const tiling = borders(border, spec.tiling), { u, v } = tiling;
    const wrapX = u === 'wrap', wrapY = v === 'wrap', count = width * height;
    const scalar=spec.intent!=='color';
    const samples=scalar?grid.data:new Float64Array(count);
    if(!scalar)for(let p=0;p<count;p++){
      samples[p]=sample(p);
      if(!finite(samples[p]))throw new RangeError('Flood regions need finite decoded samples');
    }
    const split=P.flood(samples,{width,height,wrapX,wrapY,minimum:minArea},connectivity===8,threshold,invert,scalar?integerMax(spec.precision)||1:1);
    if(split.rows.length>32768)throw new RangeError('Raster exceeds its connected-component budget');
    const positions=new Float32Array(count*2);
    for(let p=0;p<count;p++){
      positions[2*p]=split.xs[p];
      positions[2*p+1]=split.ys[p];
    }
    const target = { ...spec, tiling };
    return Object.freeze({ format, version, seed, regions: Object.freeze(split.rows.map(packet)),
      labels: mapImage(grid, target, Float32Array.from(split.labels), 'r', 'region-id'),
      positions: mapImage(grid, target, positions, 'rg', 'art-px') });
  }

  function valid(value) {
    if (!fields(value, ['format', 'version', 'seed', 'regions', 'labels', 'positions']) ||
        value.format !== format || value.version !== version || !integer(value.seed) ||
        !Array.isArray(value.regions) || value.regions.length > 32768 ||
        !validImage(value.labels, 'data') || !validImage(value.positions, 'data') ||
        !alignedGrid(value.labels, value.positions) || value.labels.descriptor.layout !== 'r' ||
        value.labels.descriptor.units !== 'region-id' || value.positions.descriptor.layout !== 'rg' ||
        value.positions.descriptor.units !== 'art-px') return false;
    const { width, height, data } = value.labels.raster, count = width * height;
    const xy = value.positions.raster.data;
    if (count > maxPixels) return false;
    const rows = new Map();
    let previous = 0;
    for (const row of value.regions) {
      if (!fields(row, ['id', 'area', 'seed', 'bounds', 'center', 'chartCenter', 'angle', 'crosses', 'winding']) ||
          !integer(row.id) || row.id <= previous || row.id > count || !integer(row.area) || row.area < 1 || row.area > count ||
          !pair(row.seed, integer) || row.seed[0] !== (row.id - 1) % width || row.seed[1] !== Math.floor((row.id - 1) / width) ||
          !pair(row.center, finite) || !pair(row.chartCenter, finite) || !finite(row.angle) || Math.abs(row.angle) > Math.fround(Math.PI / 2) ||
          !pair(row.crosses, x => typeof x === 'boolean') || !pair(row.winding, x => typeof x === 'boolean') ||
          !fields(row.bounds, ['x', 'y', 'width', 'height'])) return false;
      const { x, y, width: w, height: h } = row.bounds;
      if (![x, y, w, h].every(integer) || x < 0 || x >= width || y < 0 || y >= height ||
          w < 1 || h < 1 || w > count || h > count || data[row.id - 1] !== row.id ||
          row.center[0] < 0 || row.center[0] >= width || row.center[1] < 0 || row.center[1] >= height ||
          row.chartCenter[0] <= x || row.chartCenter[0] >= x + w ||
          row.chartCenter[1] <= y || row.chartCenter[1] >= y + h) return false;
      previous = row.id;
      rows.set(row.id, row.bounds);
    }
    for (let p = 0; p < count; p++) {
      const id = data[p];
      if (!id) continue;
      const box = rows.get(id);
      if (!box || p < id - 1 || xy[p * 2] <= box.x || xy[p * 2] >= box.x + box.width ||
          xy[p * 2 + 1] <= box.y || xy[p * 2 + 1] >= box.y + box.height) return false;
    }
    return true;
  }

  function requireRegion(source) {
    if (!valid(source)) throw new TypeError('Expected a versioned flood region field');
    const { labels, positions, regions } = source;
    return { grid: labels.raster, spec: labels.descriptor, xy: positions.raster.data,
      rows: new Map(regions.map(row => [row.id, row])) };
  }

  function color(entry){
    if(!/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(entry))throw new TypeError('Drawing color must be #rrggbb or #rrggbbaa');
    const c=entry.slice(1).match(/../g).map(s=>parseInt(s,16));
    return c.length===3?[...c,255]:c;
  }
  function values(grid,xy,rows,kind,angle,align,norm,seed,palette) {
    const kinds=['area','orientation','center','bounds','position','localUV','gradient','randomValue','randomColor','seed'];
    const regions=Array.from(rows.values(),r=>({key:'region/'+seed+'/'+r.id+'/',id:r.id,area:r.area,angle:r.angle,bounds:r.bounds,
      u:r.chartCenter[0],v:r.chartCenter[1],x:r.center[0],y:r.center[1],seedX:r.seed[0],seedY:r.seed[1]}));
    return P.mapRegions(grid.data,xy,regions,{width:grid.width,height:grid.height,kind:kinds.indexOf(kind),
      degrees:angle,align:align==='orientation',norm},palette?.flatMap(color)??[]);
  }

  function regionMap(source, kind, options = {}) {
    const field = requireRegion(source), { grid, spec, xy, rows } = field;
    if (!Object.hasOwn(shapes, kind) || !fields(options, ['units', 'angle', 'align', 'seed', 'palette']))
      throw new TypeError('Unknown flood region map kind or option');
    const { units = 'pixels', angle = 0, align = 'tile', seed = source.seed, palette } = options;
    if (!['pixels', 'normalized'].includes(units) || !finite(angle) || !['tile', 'orientation'].includes(align) || !integer(seed) ||
        palette !== undefined && (!Array.isArray(palette) || palette.length < 1 || palette.length > 256 ||
          !Array.from(palette).every(entry => typeof entry === 'string')))
      throw new RangeError('Invalid region map units, angle, alignment, seed or palette');
    if (kind === 'id') return source.labels;
    if (kind === 'position' && units === 'pixels') return source.positions;
    const [layout, unit] = shapes[kind], { width, height, data: labels } = grid;
    const { length: channels } = layout, color = kind === 'randomColor';
    const data = new (color ? Uint8Array : kind === 'randomValue' ? Float64Array : Float32Array)(labels.length * channels);
    const norm=units==='normalized';
    data.set(values(grid,xy,rows,kind,angle,align,norm,seed,palette));
    return mapImage(grid, spec, data, layout, norm && unit === 'art-px' ? 'unitless' : unit, color);
  }

  function regionLookup(source, texture, options = {}) {
    const { grid, spec, xy, rows } = requireRegion(source), { width, height, data, pivot } = grid;
    if (!fields(options, ['coordinates', 'filter', 'border'])) throw new TypeError('Unknown region lookup option');
    const { coordinates = 'localUV', ...sampling } = options;
    if (!['localUV', 'center', 'seed', 'position'].includes(coordinates)) throw new RangeError('Unknown region lookup coordinates');
    const mapped=values(grid,xy,rows,coordinates,0,'tile',true,0);
    const result=resample(texture,{...sampling,width,height},'region lookup',[],()=>({map(u,v,out) {
      const p=P.texel(u,v,width,height);
      if(!data[p])return false;
      out[0]=mapped[p*2];
      out[1]=mapped[p*2+1];
      return true;
    }}));
    const output = { ...result.raster, pivot };
    return wrap(output, descriptor(output, { ...result.descriptor, tiling: spec.tiling, pixelPitchMm: spec.pixelPitchMm }));
  }

  return Object.freeze({ valid, floodRegions, regionMap, regionLookup });
};
