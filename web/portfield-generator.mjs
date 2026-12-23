import {spriteGenerator} from './portfield-sprite.mjs';
import {hash,xyz,array} from './portfield-sample.mjs';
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

// The generator only retains the recipe. Validate its public camera and band
// arguments without constructing a renderer or duplicating the image buffers.
function validateBands({origin,camera,bands}){
  const rad=Math.PI/180;
  const record = (value, name) => {
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new TypeError(name + ' needs an object');
    return value;
  };
  function number(value, min, max, name) {
    if (!Number.isFinite(value) || value < min || value > max) throw new RangeError(name + ' is out of range');
    return value;
  }
  function vector(value, size, name) {
    if (!Array.isArray(value) || value.length !== size || Array.from(value).some(n => !Number.isFinite(n) || Math.abs(n) > 1e7))
      throw new TypeError(name + ' needs ' + size + ' finite numbers within world bounds');
    return value.slice();
  }
  function range(value, min, max, length, name) {
    const [start, end] = vector(value, 2, name);
    if (start < min || end > max || end <= start || end - start > length)
      throw new RangeError(name + ' needs increasing bounds within ' + min + ' to ' + max + ' and a span of at most ' + length);
    return [start, end - start];
  }
  function channel(value, name) {
    if (value !== undefined && (typeof value !== 'string' || !value.trim())) throw new TypeError(name + ' needs a channel name');
    return value;
  }
  vector(origin,3,'Horizon origin');
  const {yaw,pitch,distance,fade={}}=record(camera,'Horizon camera');
  const yawSpan=range(yaw,-360,720,360,'Camera yaw')[1]*rad;
  const pitchSpan=range(pitch,-90,90,180,'Camera pitch')[1]*rad;
  const distSpan=distance===undefined?0:range(distance,0,1e7,1e7,'Camera distance')[1];
  record(fade,'Horizon camera fade');
  number(fade.yaw??0,0,yawSpan/(2*rad),'Camera yaw fade');
  number(fade.pitch??0,0,pitchSpan/(2*rad),'Camera pitch fade');
  number(fade.distance??0,0,distSpan/2,'Camera distance fade');
  const ids=new Set();
  for(const {id,radius,height,azimuth=[0,360],repeat=1,opacity=1,gain,tint} of bands){
    if(typeof id!=='string'||!id.trim()||ids.has(id))throw new TypeError('Horizon bands need unique names');
    ids.add(id);
    range(height,-1e7,1e7,2e7,id+' height');
    range(azimuth,-360,720,360,id+' azimuth');
    if(!integer(repeat,1,128))throw new RangeError(id+' repeat needs 1 to 128 tiles');
    number(radius,.001,1e7,id+' radius');
    number(opacity,0,1,id+' opacity');
    channel(gain,id+' gain');
    channel(tint,id+' tint');
  }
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
  const E=ink('portfield_effects');
  function discharge({ points, width = 128, height = 96, time = 0, period = 2,
    seed = 0, detail = 6, roughness = .62, amplitude = 12, branches = 3, branchReach = 18,
    core = '#f5ffff', edge = '#6be6ff', halo = '#443dff', coreWidth = 1,
    edgeWidth = 2.5, haloRadius = 5, intensity = 1 } = {}) {
    const size = dimensions({ width, height });
    points ??= [[width*.18, height*.68], [width*.83, height*.24]];
    clock(time, seed);
    if (!Array.isArray(points) || !integer(points.length, 2, 16) || !points.every(p => vector(p, 2)) ||
        !integer(detail, 1, 8) || !integer(branches, 0, 32) || !range(roughness, 0, 1) ||
        !range(amplitude, 0, 192) || !range(branchReach, 0, 192) || !range(period, .02, 120) ||
        !range(coreWidth, .25, 8) || !range(edgeWidth, coreWidth, 16) ||
        !integer(haloRadius, 0, 16) || !range(intensity, 0, 4))
      throw new RangeError('Invalid discharge path, timing or style');
    [core, edge, halo].forEach(color);
    for (let i = 1; i < points.length; i++)
      if (Math.hypot(points[i][0] - points[i-1][0], points[i][1] - points[i-1][1]) < .001)
        throw new RangeError('A discharge path needs distinct consecutive points');

    const rows=E.discharge(points.map(uv),{key:hash(S,'discharge',seed),time,period,detail,roughness,amplitude,
      branches,reach:branchReach,core:coreWidth,edge:edgeWidth});
    const paths=rows.map(({points,width},i)=>({id:i?'fork-'+(i-1):'trunk',points:points.map(({x,y})=>[x,y]),width}));
    const lines=(color,border)=>draw(size,paths.map(({points,width},i)=>({type:'path',points,color,width:border?rows[i].outer:width})));
    const filament=lines(core,false),fringe=lines(edge,true);
    const bloom=haloRadius?load('KIT.procedural.pixelEffects.glow')(fringe,{color:halo,radius:haloRadius,strength:intensity}).glow:
      load('KIT.procedural.raster.canvas')(size);
    const value=load('KIT.procedural.raster.stack')({...size,layers:[{source:bloom},{source:fringe},{source:filament}]}).value;
    return {value,filament,fringe,halo:bloom,paths};
  }
  function vortex({base,tip,radii=[7,16,33,58],layers=26,segments=18,tilt=.18,twist=.52,lean=15,
    breakup=.23,thickness=4,turns=2,period=2,time=0,seed=0,
    palette=['#572842','#99404b','#de6a51','#ffad68','#ffe4ac'], ...options}={}) {
    const size=dimensions(options),{width,height}=size;
    base??=[width*.5,height*.87]; tip??=[width*.5,height*.15];
    clock(time,seed);
    if(!vector(base,2)||!vector(tip,2)||!Array.isArray(radii)||!integer(radii.length,2,32)||
        !radii.every(r=>range(r,.5,1024))||!integer(layers,2,64)||!integer(segments,4,32)||
        !range(tilt,-1,1)||!range(twist,-8,8)||!range(lean,-1024,1024)||!range(breakup,0,1)||
        !range(thickness,.25,24)||!integer(turns,-16,16)||!range(period,.02,120)||
        !Array.isArray(palette)||!integer(palette.length,2,32))
      throw new RangeError('Invalid vortex profile, geometry, motion or palette');
    palette.forEach(color);
    const dx=tip[0]-base[0],dy=tip[1]-base[1],length=Math.hypot(dx,dy);
    if(!range(length,.001,2048))throw new RangeError('Vortex needs distinct bounded endpoints');
    const out=E.vortex({base:uv(base),tip:uv(tip),radii,layers,segments,tilt,twist,lean,breakup,thickness,turns,period,time,
      key:hash(S,'vortex contours',seed),colors:palette.length});
    const paths=out.paths.map(({row,col,points,depth,heat})=>({id:row+'/'+col,points:points.map(({x,y})=>[x,y]),depth,heat}));
    const commands=ids=>ids.map(i=>({type:'ribbon',points:paths[i].points,width:out.paths[i].width,
      fill:alpha(palette[out.paths[i].ink],out.paths[i].alpha)}));
    const back=draw(size,commands(out.back)),front=draw(size,commands(out.front));
    const value=load('KIT.procedural.raster.stack')({...size,layers:[{source:back},{source:front}]}).value;
    return {value,back,front,paths};
  }
  const {fieldMaterial,fieldSprite,shadeFieldSprite}=spriteGenerator({I:ink('portfield_sprite'),load,raster,
    range,integer,vector,dimensions,sampleField,color,validRaster,validPalette});
  const root='KIT.procedural.generator.';
  const O=ink('portfield_objects');
  function projection(size, { origin = [size.width * .5, size.height * .88], pixelsPerUnit = 20 } = {}) {
    if (!vector(origin, 2) || !range(pixelsPerUnit, .0001, 1e6))
      throw new RangeError('Recipe projection needs a pixel origin and positive scale');
    return {x:origin[0],y:origin[1],scale:pixelsPerUnit};
  }
  const forms = {
    pine: { split: 2, spread: .85, taper: .64, leaf: '#597e71', crown: .14 },
    broadleaf: { split: 3, spread: .63, taper: .66, leaf: '#75a37d', crown: .26 },
    bare: { split: 2, spread: .52, taper: .65, leaf: null, crown: 0 }
  };

  function tree({ species = 'pine', seed = 0, root = [0, 0, 0], levels = 4, trunk = 1.05, radius = .075,
    bark = '#63504f', foliage, ...options } = {}) {
    const size = dimensions(options), view = projection(size, options);
    clock(0, seed);
    if (!Object.hasOwn(forms, species) || !vector(root, 3) || !integer(levels, 1, 6) ||
        !range(trunk, .001, 100) || !range(radius, .0001, 10))
      throw new RangeError('Invalid tree species, origin, levels or dimensions');
    const { split, spread, taper, leaf, crown } = forms[species];
    foliage ??= leaf;
    color(bark);
    if (foliage !== null) color(foliage);
    if(root.some(x=>Math.abs(x)>1e6))throw new Error('Growth turtle needs a nondegenerate frame, distances and a stack budget');
    const out=O.tree({split,spread,taper,crown,pine:species==='pine',leaves:foliage!==null,levels,
      key:hash(S,'tree:'+species,seed),trunk,radius,root:xyz(root),view});
    if(out.error)throw new Error('Growth turtle exceeds its coordinate budget');
    const commands=out.branches.map(({from,to,width})=>line(from,to,bark,width));
    for(const rect of out.rects)commands.push({type:'ellipse',rect,fill:foliage});
    const branches=Object.freeze(out.branches.map(({id,a,b,r0,r1,depth})=>Object.freeze({
      id:'tape/'+id,pts:Object.freeze([Object.freeze(array(a)),Object.freeze(array(b))]),r0,r1,depth})));
    return {value:draw(size,commands),branches,leaves:out.leaves.map(p=>Object.freeze(array(p)))};
  }

  function cable(start, end, { sag = .4, gravity, segments = 48, stroke = '#405363', weight = 1, ...options } = {}) {
    const size = dimensions(options), view = projection(size, options);
    if (!integer(segments, 2, 1024) || !range(weight, .1, 128)) throw new RangeError('Invalid cable segments or stroke');
    color(stroke);
    gravity ||= [0,-1,0];
    const errors=['','Flexible spans need distinct finite endpoints','Flexible spans need nonnegative sag and a finite gravity direction','Flexible span sag exceeds twice its chord'];
    if(!vector(start,3)||!vector(end,3))throw new Error(errors[1]);
    const out=O.cable(xyz(start),xyz(end),xyz(vector(gravity,3)?gravity:[0,0,0]),Number.isFinite(sag??0)?sag??0:-1,segments,view);
    if(out.error)throw new Error(errors[out.error]);
    return {value:draw(size,[{type:'path',color:stroke,width:weight,points:out.points}]),path:out.path.map(array),length:out.length};
  }

  function maskReader(source, channel) {
    if (!validRaster(source)) throw new TypeError('Generator mask needs a typed raster');
    const { width, height, data } = source, channels = source.channels ?? data.length / (width * height);
    const index = channel ?? (channels === 4 ? 3 : 0);
    if (!integer(index, 0, channels - 1)) throw new RangeError('Mask channel is outside the raster');
    return (x, y) => data[O.maskPixel(x,y,width,channels,index)];
  }

  function reaction({ width = 64, height = 48, steps = 400, spots, seed = 0, mask, maskChannel, threshold = 0, ...options } = {}) {
    dimensions({ width, height });
    clock(0, seed);
    if (!Number.isFinite(threshold) ||
        (spots !== undefined && (!Array.isArray(spots) || spots.length > width * height ||
          !Array.from(spots).every(i => integer(i, 0, width * height - 1)))))
      throw new RangeError('Reaction needs valid row-major spot indices and mask threshold');
    let gate;
    if (mask !== undefined) {
      const read = maskReader(mask, maskChannel);
      if (mask.width !== width || mask.height !== height) throw new RangeError('Reaction mask must match the grid');
      gate = (x, y) => M.gate(read(x,y),threshold);
    }
    const { u, v, work } = load('KIT.procedural.growth.grayScottGrid')({ ...options, width, height, steps, spots, seed, mask: gate });
    return { value: raster(width, height, v), u: raster(width, height, u), report: work };
  }

  const V=ink('portfield_plume');
  function plume({ preset = 'smoke', id = preset, socket = { p: [0, 0, 0], dir: [0, 1, 0] },
    representation, motion = {}, life = {}, style = {}, time = 0, seed = 0, slices = 10, ...options } = {}) {
    const size = dimensions(options), { width, height } = size, view = projection(size, options);
    clock(time, seed);
    if (!integer(slices, 2, 64)) throw new RangeError('Plume preview needs 2 to 64 depth samples');
    const recipe = { sockets: { source: socket }, emitters: [
      { id, preset, socket: 'source', ...(representation !== undefined && { representation }), motion, life, style, seed }
    ] };
    const frame = load('KIT.atmosphere.emitters.compile')(recipe).frame(time);
    if (frame.count) {
      const rows=frame.write(new Float32Array(frame.count*16));
      const commands=V.splats(Array.from(rows),frame.count,view).map(({rect,rgba})=>({
        type:'ellipse',rect,fill:'#'+rgba.map(v=>v.toString(16).padStart(2,'0')).join('')
      }));
      return {value:draw(size,commands),recipe};
    }
    const data=new Uint8Array(width*height*4),volume=frame.volumes[0];
    if(volume){
      const {min,max,field,density,color:fill}=volume;
      const scan=V.scan(width,height,slices,xyz(min),xyz(max),view);
      if(scan.error)throw new RangeError('Plume preview exceeds one million density samples');
      const rgb=parseInt(fill.slice(1),16);
      let offset=scan.start;
      for(const y of scan.ys){
        const samples=scan.xs.map(x=>scan.zs.map(z=>field.sample(x,y,z)));
        data.set(V.integrate(samples,scan.dz,density,rgb),offset);
        offset+=scan.stride;
      }
    }
    return {value:raster(width,height,data,4),recipe};
  }
  function horizon(bands, { origin = [0, 0, 0], camera = { yaw: [0, 360], pitch: [-90, 90] } } = {}) {
    if (!Array.isArray(bands) || !integer(bands.length, 1, 16)) throw new RangeError('Horizon needs 1 to 16 bands');
    let pixels = 0;
    const recipe = { origin, camera, bands: Array.from(bands, ({ source, ...band }) => {
      if (!validRaster(source) || source.width * source.height > 4194304 ||
          (pixels += source.width * source.height) > 8388608) throw new RangeError('Horizon art exceeds its pixel budget');
      const { width, height, data } = load('KIT.procedural.raster.rgba')(source);
      return { ...band, image: { width, height, pixels: Array.from(data) } };
    }) };
    validateBands(recipe);
    return recipe;
  }
  const api={plume,horizon,tree,cable,reaction,fieldMaterial,fieldSprite,shadeFieldSprite,vortex,discharge,plasma,parallax,scatter,cellEdges,flowPlume,sphereMap,projectSphere,rain,sparks};
  const ops={
    horizon:({bands,options})=>({value:horizon(bands,options)}),
    tree:({options},{seed})=>tree({seed,...options}),
    cable:({start,end,options})=>cable(start,end,options),
    reaction:({steps,options},{seed})=>reaction({seed,...options,steps}),
    fieldMaterial:({texture,mask,maskTexture,ramp,options})=>({value:fieldMaterial({...options,texture,mask,maskTexture,ramp})}),
    fieldSprite:({source,materials,options},{time})=>fieldSprite(source,{time,...options,materials}),
    fieldSpriteShade:({surface,materials,options},{time})=>shadeFieldSprite(surface,materials,{time,...options}),
    plasma:({geometry,motion,palette,options},{time})=>plasma({time,...options,geometry,motion,palette}),
    parallax:({layers,options},{time})=>({value:parallax(layers,{time,...options})}),
    scatter:({options},{time,seed})=>scatter({time,seed,...options}),
    cellEdges:({options},{seed})=>cellEdges({seed,...options}),
    sphereMap:({options})=>sphereMap(options),
    projectSphere:({source,options})=>projectSphere(source,options)
  };
  for(const [key,fn] of Object.entries({flowPlume,rain,sparks,vortex,discharge,plume}))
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
