import {hash,xyz} from './portfield-sample.mjs';
import {all,list,fields} from './portgraph-abi.mjs';
const uv=([x,y])=>({x,y});
const alpha=(fill,value)=>fill+value.toString(16).padStart(2,'0');
const turn=Math.PI*2;
const integer = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;
const range = (n, min, max) => Number.isFinite(n) && n >= min && n <= max;
const vector = (value, size) => Array.isArray(value) && value.length === size && Array.from(value).every(Number.isFinite);
const raster = (width, height, data, channels = 1) => ({ width, height, channels, data });
function dimensions({ width = 128, height = 96 } = {}) {
  if (!integer(width, 1, 8192) || !integer(height, 1, 8192) || width * height > 4e6)
    throw new RangeError('Generator dimensions exceed the four-million-pixel budget');
  return { width, height };
}

function clock(time, seed) {
  if (!range(time, -1e9, 1e9) || !Number.isSafeInteger(seed))
    throw new RangeError('Generators need a bounded time and an integer seed');
}

function line(a, b, color, width) {
  return { type: 'path', points: [a, b], color, width };
}

function color(value) {
  if (typeof value !== 'string' || !/^#[0-9a-f]{6}$/i.test(value))
    throw new TypeError('Recipe colors need #rrggbb');
  return value;
}

export function installGenerator({ink,provide,load}){
  const I=ink('portfield_generator'),W=ink('portfield_weather'),S=ink('portfield_sample');
  const draw=(size,commands)=>load('KIT.procedural.drawing2d.render')({...size,commands,edges:'hard'});
  function cellEdges({ spacing = 16, jitter = .68, seed = 0, ...options } = {}) {
    const { width, height } = dimensions(options);
    if (width * height > 262144 || !range(spacing, 2, 512) || !range(jitter, 0, .95) || !Number.isSafeInteger(seed))
      throw new RangeError('Cell edges need a bounded grid, spacing and jitter');
    const sites=I.sites(width,height,spacing,jitter,seed);
    const result=I.cells(sites,width,height);
    return {value:raster(width,height,Float32Array.from(result,p=>p.edge)),
      center:raster(width,height,Float32Array.from(result,p=>p.center)),
      index:raster(width,height,Float64Array.from(result,p=>p.index))};
  }
  function flowPlume({ start, end, widths = [7, 17, 12, 0], period = 2, time = 0, seed = 0,
    turbulence = .28, bands = 0, bandDepth = .22, taper = .3,
    palette = ['#382c55','#96516e','#e77a68','#ffbf85','#fff3cf'],
    ...options } = {}) {
    const { width, height } = dimensions(options);
    start ??= [width * .26, height * .5];
    end ??= [width * .90, height * .5];
    clock(time,seed);
    if (!vector(start,2) || !vector(end,2) || !Array.isArray(widths) || !integer(widths.length,2,32) ||
        !widths.every(w=>range(w,0,512)) || !widths.some(w=>w>0) ||
        !range(period,.02,120) || !range(turbulence,0,2) || !integer(bands,0,32) ||
        !range(bandDepth,0,1) || !range(taper,0,1) || !Array.isArray(palette) || !integer(palette.length,2,32))
      throw new RangeError('Invalid directed plume path, width profile, palette or clock');
    const dx=end[0]-start[0],dy=end[1]-start[1],length=Math.hypot(dx,dy);
    if (!Number.isFinite(length) || length<.001) throw new RangeError('Plume endpoints need a finite, nonzero separation');
    const inks=palette.map(swatch=>{const n=parseInt(color(swatch).slice(1),16);return [n>>16,n>>8&255,n&255];});
    const data=new Uint8Array(width*height*4),heat=new Float32Array(width*height),coverage=heat.slice();
    const config=I.plume(uv(start),uv(end),time,period,seed,widths,turbulence,bands,bandDepth,taper,inks);
    for(let y=0,p=0;y<height;y++)for(const row of I.flowRow(config,width,y)){
      data.set(row.rgba,p*4);
      heat[p]=row.heat;coverage[p]=row.coverage;p++;
    }
    return {value:raster(width,height,data,4),heat:raster(width,height,heat),coverage:raster(width,height,coverage)};
  }
  function sphereMap({ center, radius, yaw = 0, pitch = 0, roll = 0, light = [-.5, .6, .8],
    ambient = .3, steps = 5, rim = .17, ...options } = {}) {
    const { width, height } = dimensions(options), area = width * height;
    center ??= [width / 2, height / 2];
    radius ??= Math.min(width, height) * .43;
    if (!vector(center, 2) || !range(radius, .5, 1e6) || ![yaw, pitch, roll].every(Number.isFinite) ||
        !vector(light, 3) || !(Math.hypot(...light) > 0) || !Number.isFinite(Math.hypot(...light)) ||
        !range(ambient, 0, 1) || !range(rim, 0, 1) || !integer(steps, 1, 64))
      throw new RangeError('Sphere map needs finite rotation, lighting, and a positive radius');
    const normal = new Float32Array(area * 3), uv = new Float32Array(area * 3);
    const depth = new Float32Array(area), illumination = new Float32Array(area);
    const config=I.globe(...center,radius,yaw,pitch,roll,xyz(light),steps,ambient,rim);
    for(let y=0,i=0;y<height;y++)for(const pixel of I.sphereRow(config,width,y)){
      uv.set(pixel.uv,i*3);normal.set(pixel.normal,i*3);
      depth[i]=pixel.depth;illumination[i]=pixel.light;i++;
    }
    return {
      value: raster(width, height, uv, 3),
      normal: raster(width, height, normal, 3),
      depth: raster(width, height, depth),
      illumination: raster(width, height, illumination)
    };
  }

  function projectSphere(source, { filter = 'nearest', ...options } = {}) {
    const projection = sphereMap(options);
    const rgba = load('KIT.procedural.rasterWarp.sample')(source, projection.value, { edgeU: 'wrap', edgeV: 'clamp', filter });
    const { data } = rgba, light = projection.illumination.data;
    for(let i=0;i<light.length;i+=4096)
      data.set(I.shade(Array.from(data.subarray(i*4,(i+4096)*4)),Array.from(light.subarray(i,i+4096))),i*4);
    return {...projection,value:rgba,uv:projection.value};
  }
  function rain({ preset = 'rain', time = 0, seed = 0, count = 120, speed = preset === 'snow' ? 16 : 78,
    wind = preset === 'snow' ? 5 : 24, length = preset === 'snow' ? 1.5 : 5,
    fill = preset === 'snow' ? '#d0e6f0' : '#8bb7ce', opacity = .65, mask, maskOptions, ...options } = {}) {
    const size = dimensions(options), { width, height } = size;
    clock(time, seed);
    if (!['rain', 'snow'].includes(preset) || !integer(count, 0, 4096) || !range(speed, .01, 1e4) ||
        !range(wind, -1e4, 1e4) || !range(length, .25, 128) || !range(opacity, 0, 1))
      throw new RangeError('Invalid precipitation preset, count, speed or appearance');
    color(fill);
    const snow=preset==='snow',key=hash(S,'precipitation:'+preset,seed),commands=[];
    const particles=W.rain({width,height,snow,key,time,speed,wind,size:length,opacity},count)
      .map(({alpha:a,rect,...particle})=>{
        const tint=alpha(fill,a);
        commands.push(snow?{type:'ellipse',rect,fill:tint}:line(particle.tail,particle.point,tint,1));
        return particle;
      });
    const image = draw(size, commands);
    const value = mask === undefined ? image : load('KIT.procedural.raster.stack')({
      ...size, layers: [{ source: image, mask, maskOptions }]
    }).value;
    return { value, particles };
  }

  function sparks({ origin, time = 0, seed = 0, angle = -Math.PI / 2, spread = 1.2, speed = [17, 43], gravity = 24,
    start = 0, end = Infinity, rate = 26, lifetime = [.4, 1.2], tail = .075, size: radius = .8,
    core = '#fff1ab', edge = '#ef6839', ...options } = {}) {
    const size = dimensions(options);
    origin ??= [size.width * .5, size.height * .83];
    clock(time, seed);
    const interval = (value, lo, hi) => vector(value, 2) && range(value[0], lo, hi) && range(value[1], value[0], hi);
    if (!vector(origin, 2) || !Number.isFinite(angle) || !range(spread, 0, turn) || !interval(speed, 0, 1e4) ||
        !range(gravity, -1e4, 1e4) || !range(start, -1e9, 1e9) || (end !== Infinity && (!range(end, start, 1e9) || end <= start)) ||
        !range(rate, .01, 4096) || !interval(lifetime, .001, 24) || rate * lifetime[1] > 4000 ||
        !range(tail, 0, 24) || !range(radius, .25, 128)) throw new RangeError('Invalid spark clock, motion or appearance');
    color(core);
    color(edge);
    const births=load('KIT.splatEffects.births')({rate,start,end,lifetime,seed},time);
    const inputs=Array.from(births,({serial,birth,age,phase,random})=>({id:serial,birth,age,phase,a:random(),b:random(),c:random()}));
    const config={origin:uv(origin),angle,spread,min:speed[0],max:speed[1],gravity,tail,radius};
    const commands=[];
    const particles=W.sparks(config,inputs).map(({rect,trail,core:bright,alpha:a,line:stroke,...particle})=>{
      if(trail)commands.push(line(particle.tail,particle.point,alpha(edge,stroke),1));
      commands.push({type:'ellipse',rect,fill:alpha(bright?core:edge,a)});
      return particle;
    });
    return {value:draw(size,commands),particles};
  }
  const M=ink('portfield_plasma');
  function validRaster(source){
    const {width,height,data,channels}=source??{};
    if(!integer(width,1,Number.MAX_SAFE_INTEGER)||!integer(height,1,Number.MAX_SAFE_INTEGER)||
      !Number.isSafeInteger(width*height)||!list(data))return false;
    const n=channels??data.length/(width*height);
    return integer(n,1,4)&&data.length===width*height*n&&
      (data instanceof Uint8Array||data instanceof Uint8ClampedArray||all(data,Number.isFinite));
  }
  function validPalette(value){
    const colors=list(value)?value:value?.palette;
    return list(colors)&&integer(colors.length,1,256)&&all(colors,c=>
      typeof c==='string'&&/^#[0-9a-f]{6}$/i.test(c)||integer(c,0,0xffffff)||vector(c,3)&&all(c,n=>range(n,0,1)));
  }
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const geometry = Object.freeze([
    Object.freeze({ id: 'cross', type: 'plane', frequency: 2.4, angle: .10, weight: .85 }),
    Object.freeze({ id: 'rings', type: 'radial', frequency: 3.2, center: Object.freeze([.35, .53]) }),
    Object.freeze({ id: 'curl', type: 'spiral', frequency: 1.6, arms: 2, center: Object.freeze([.65, .39]), weight: .6 })
  ]);
  const defaultPalette = ['#181731', '#292347', '#44325d', '#684066', '#90516d', '#b56774',
    '#d3857c', '#e8a787', '#f2c98f', '#f9e7b7'];
  const kinds = { plane: ['angle'], radial: [], spiral: ['arms'] };
  const pair = (values, min, max) => vector(values, 2) && values.every(value => range(value, min, max));

  function oscillator(source, motion) {
    const { id, type = 'plane', frequency = 2, angle = 0, arms = 1, center = [.5, .5], weight = 1, wave = 'sine' } = source;
    if (!Object.hasOwn(kinds, type) || Object.keys(source).some(key =>
      !['id', 'type', 'frequency', 'center', 'weight', 'wave', ...kinds[type]].includes(key)) ||
      !range(frequency, 0, 4096) || !range(angle, -1e6, 1e6) || !integer(arms, -32, 32) ||
      !pair(center, -16, 16) || !range(weight, -64, 64) || !['sine', 'triangle'].includes(wave))
      throw new RangeError('Invalid plasma geometry for field ' + id);
    const { phase = 0, rate = 0, velocity = [0, 0] } = motion;
    if (!range(phase, -1e6, 1e6) || !range(rate, -4096, 4096) || !pair(velocity, -64, 64))
      throw new RangeError('Invalid plasma motion for field ' + id);
    return {type,frequency,angle,arms,center:uv(center),weight,wave,phase,rate,velocity:uv(velocity)};
  }
  function plasma({ geometry: fields = geometry, motion = {}, palette = defaultPalette, range: remap = [-1, 1],
    time = 0, ...size } = {}) {
    const { width, height } = dimensions(size), pixels = width * height;
    clock(time, 0);
    if (!Array.isArray(fields) || !integer(fields.length, 1, 16) || pixels * fields.length > 24e6 ||
        !record(motion) || !validPalette(palette) || !pair(remap, -16, 16) || remap[0] >= remap[1])
      throw new RangeError('Plasma needs a bounded field program, indexed palette and increasing remap range');

    const ids = new Set();
    for (const field of fields) {
      const id = field?.id;
      if (!record(field) || typeof id !== 'string' || !id.trim() || ids.has(id))
        throw new TypeError('Plasma fields need unique names');
      ids.add(id);
    }
    for (const [id, track] of Object.entries(motion)) {
      if (!ids.has(id) || !record(track) || Object.keys(track).some(key => !['phase', 'rate', 'velocity'].includes(key)))
        throw new TypeError('Plasma motion must name an existing field and use phase, rate or velocity');
    }
    const layers=fields.map(source=>oscillator(source,Object.hasOwn(motion,source.id)?motion[source.id]:{}));
    const plan=M.program(layers,width,height,time,...remap,(palette.palette??palette).length);
    if(!plan.scale)throw new RangeError('Plasma needs at least one nonzero field weight');
    const values=new Float32Array(pixels),indices=new Uint8Array(pixels);
    for(let y=0,p=0;y<height;y++)for(const pixel of M.row(plan,width,y)){
      values[p]=pixel.value;indices[p++]=pixel.index;
    }
    const resolved=load('KIT.procedural.pixelEffects.paletteCycle')(raster(width,height,indices),palette);
    return {...resolved,field:raster(width,height,values)};
  }
  function parallax(layers, { camera = [0, 0], time = 0, ...size } = {}) {
    const { width, height } = dimensions(size);
    clock(time, 0);
    if (!Array.isArray(layers) || layers.length > 32 || width * height * layers.length > 16e6 || !vector(camera, 2))
      throw new RangeError('Parallax needs a finite camera offset and a bounded list of layers');
    const shiftedLayers = Array.from(layers, ({ source, factor = 1, offset = [0, 0], velocity = [0, 0],
      repeat = 'none', filter = 'nearest', opacity = 1 }) => {
      const gain = typeof factor === 'number' ? [factor, factor] : factor;
      if (!validRaster(source) || ![gain, offset, velocity].every(p => vector(p, 2)) ||
          !['none', 'x', 'y', 'xy'].includes(repeat) || !range(opacity, 0, 1))
        throw new RangeError('Invalid parallax layer');
      const matrix=M.parallax(width,height,source.width,source.height,uv(offset),uv(gain),uv(camera),uv(velocity),time);
      const field=load('KIT.procedural.rasterWarp.field')({width,height,matrix});
      const image=load('KIT.procedural.rasterWarp.sample')(source,field,{filter,
        edgeU:repeat.includes('x')?'wrap':'transparent',edgeV:repeat.includes('y')?'wrap':'transparent'});
      return {source:image,opacity};
    });
    return load('KIT.procedural.raster.stack')({width,height,layers:shiftedLayers}).value;
  }
  function sampleField(source, x, y, z, time) {
    const result = typeof source === 'function' ? source(x, y, z, time) : source.sample(x, y, z, time);
    const value = typeof result === 'number' ? result : result?.value;
    if (!Number.isFinite(value)) throw new TypeError('Expected a finite scalar field sample');
    return value;
  }

  function scatter({ bounds = { min: [0, 0], max: [1, 1] }, radius = .08, mask, maskChannel, threshold = 0, time = 0,
    seed = 0, reseed, grid, ...options } = {}) {
    clock(time, seed);
    if (!Number.isFinite(threshold) || ![2, 3].includes(bounds?.min?.length) || !vector(bounds.min, bounds.min.length) ||
        !vector(bounds.max, bounds.min.length) || bounds.min.some((n, i) => n >= bounds.max[i]))
      throw new RangeError('Scatter needs increasing planar or spatial bounds and a finite mask threshold');
    const vertical = bounds.min.length - 1;
    let gate;
    if (validRaster(mask)) {
      const {width,height,data}=mask,channels=mask.channels??data.length/(width*height);
      const index=maskChannel??(channels===4?3:0);
      if(!integer(index,0,channels-1))throw new RangeError('Mask channel is outside the raster');
      const flat=p=>({x:p[0],y:p[vertical]});
      gate=p=>M.gate(data[M.maskIndex(flat(p),flat(bounds.min),flat(bounds.max),width,height,channels,index)],threshold);
    }else if(typeof mask==='function'||typeof mask?.sample==='function'){
      gate=([x,y,z=0])=>M.gate(sampleField(mask,x,y,z,time),threshold);
    }else if(mask!==undefined)throw new TypeError('Scatter mask needs a scalar field or raster');
    if(grid!==undefined){
      if(!fields(grid,['id','origin','step','jitter'])||reseed!==undefined||Object.keys(options).length)
        throw new TypeError('Grid scatter uses id, origin, step and jitter without Poisson options');
      const {samples,report}=load('KIT.procedural.sampling.grid')({...grid,bounds,radius,seed,accept:gate});
      return {value:samples.map(row=>row.point),samples,report};
    }
    const {samples,...report}=load('KIT.procedural.sampling.poisson')({...options,bounds,radius,mask:gate,seed,
      reseed:reseed===undefined?(mask===undefined?0:32):reseed});
    return {value:samples.map(row=>row.point),samples:samples.map((row,id)=>({id,...row})),report};
  }
  const root='KIT.procedural.generator.';
  const api={plasma,parallax,scatter,cellEdges,flowPlume,sphereMap,projectSphere,rain,sparks};
  const ops={
    plasma:({geometry,motion,palette,options},{time})=>plasma({time,...options,geometry,motion,palette}),
    parallax:({layers,options},{time})=>({value:parallax(layers,{time,...options})}),
    scatter:({options},{time,seed})=>scatter({time,seed,...options}),
    cellEdges:({options},{seed})=>cellEdges({seed,...options}),
    sphereMap:({options})=>sphereMap(options),
    projectSphere:({source,options})=>projectSphere(source,options)
  };
  for(const [key,fn] of Object.entries({flowPlume,rain,sparks}))
    ops[key]=({options},{time,seed})=>fn({time,seed,...options});
  // These graph operations already run the shared portgraph_assets Ink kernels.
  // Adapt only the public positional arguments and result envelopes.
  const graph=name=>load('KIT.procedural.graph.operations.proc%2E'+name+'.run');
  Object.assign(api,{
    sample:(source,{origin,u,v,time=0,...size}={})=>graph('sample')({source,options:{origin,u,v,...size}},{time}).value,
    pattern:options=>graph('pattern')({options}).value,
    repeat:(source,options)=>graph('repeat')({source,options}).value,
    path:(points,options)=>graph('path')({points,options}),
    tileImage:(layout,images)=>graph('tileImage')({layout,images}).value,
    smpteColorBars:options=>graph('smpteColorBars')({options}).value,
    tvStatic:({preset='snow',...options}={})=>graph('tvStatic')({options:{preset,...options}},{seed:0,time:0}).value
  });
  for(const [key,fn] of Object.entries(api))provide(root+key,fn);
  for(const [key,fn] of Object.entries(ops))provide(root+'operations.proc%2E'+key+'.run',fn);
}
