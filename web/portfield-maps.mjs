import {numberValue} from './numeric-values.mjs';

export function installMaps({ink,provide}){
  const I=ink('portfield_maps'),R=ink('portfield_mapped');
  const matrices=new WeakMap(),
    axes = { xy: [0, 1], xz: [0, 2], yz: [1, 2] },
    limit = 1e12, pixelBudget = 4096 * 4096,
    finite = (n, cap = limit) => Number.isFinite(n) && Math.abs(n) <= cap,
    integer = (n, lo, hi) => Number.isSafeInteger(n) && n >= lo && n <= hi,
    pair = value => (Array.isArray(value) || ArrayBuffer.isView(value)) && value.length === 2 &&
      finite(value[0]) && finite(value[1]);
  function complex(value) {
    if (finite(value)) return [value, 0];
    if (pair(value)) return Array.from(value);
    throw new RangeError('Expected a real number or a finite complex pair');
  }

  const point=v=>v.length?v.map(numberValue):null;
  function make(pair){
    const {direct,back,pole,inversePole}=pair;
    if(direct.error===1)throw new RangeError('A coordinate matrix needs finite nonzero coefficients');
    if(direct.error===2)throw new RangeError('Coordinate map is singular or numerically ill-conditioned');
    const evaluator=q=>(x,y)=>finite(x)&&finite(y)?point(I.evaluate(q,[x,y])):null;
    const map=Object.freeze({orientation:direct.mirror?-1:1,pole:Object.freeze(point(pole)),
      inversePole:Object.freeze(point(inversePole)),forward:evaluator(direct),inverse:evaluator(back)});
    matrices.set(map,pair);
    return map;
  }
  function mobius({ a = 1, b = 0, c = 0, d = 1 } = {}) {
    return make(I.mobius([a,b,c,d].map(complex)));
  }

  function inversion({ center = [0, 0], radius = 1 } = {}) {
    if (!pair(center) || !finite(radius, 1e6) || radius <= 0)
      throw new RangeError('Circle inversion needs a finite center and a positive radius up to 1e6');
    return make(I.inversion(...center,radius));
  }
  function compiled(map) {
    const value = matrices.get(map);
    if (!value) throw new TypeError('Expected a compiled coordinate map');
    return value;
  }

  function compose(...maps) {
    if (maps.length > 64) throw new RangeError('At most 64 coordinate maps may be composed');
    return make(I.compose(maps.map(m=>compiled(m).direct)));
  }
  function repeat(map, count) {
    const source = compiled(map);
    if (!integer(count, 0, 64)) throw new RangeError('Coordinate repeat count must be 0–64');
    return make(I.power(source.direct,count));
  }
  function droste({ center = [0, 0], radius = 1, ratio = .48, angle = 0, twist = 0, depth = 6 } = {}) {
    if (!pair(center) || !finite(radius, 1e6) || radius < 1e-6 || !finite(ratio) || ratio < .125 || ratio > .95 ||
      !finite(angle, 100 * Math.PI) || !finite(twist, 64) || !integer(depth, 0, 16))
      throw new RangeError('Invalid Droste center, radius, ratio, twist or depth');
    const config={center:Array.from(center),radius,ratio,angle,twist,depth};
    const levels=I.levels(config).map(({index,map,...row})=>Object.freeze({
      id:'droste/'+index,index,...row,map:make(map)
    }));
    function resolve(x,y){
      if(!finite(x)||!finite(y))return null;
      const hit=I.resolve(config,[x,y]);
      return hit.point.length?{id:levels[hit.level].id,level:hit.level,point:point(hit.point)}:null;
    }
    return Object.freeze({levels:Object.freeze(levels),resolve,pullback:(x,y)=>resolve(x,y)?.point??null});
  }
  function mesh(source, map, { target = 'geometry', plane = 'xy', direction, outside = 'drop', maxCoordinate = 1e6 } = {}) {
    const pair=compiled(map);
    const uv = target === 'uv', motion = direction ?? (uv ? 'inverse' : 'forward');
    if ((!uv && target !== 'geometry') || typeof plane !== 'string' || !Object.hasOwn(axes, plane) ||
      !['forward', 'inverse'].includes(motion) || !['drop', 'clamp'].includes(outside) || (!uv && outside !== 'drop') ||
      !finite(maxCoordinate) || maxCoordinate <= 0 || source?.points?.length > 750000 || source?.triangles?.length > 1500000)
      throw new RangeError('Invalid coordinate mesh options or mesh budget');
    const pole = motion === 'forward' ? map.pole : map.inversePole, [i, j] = uv ? [0, 1] : axes[plane];

    const {points,uvs,triangles}=source||{};
    if(!points||points.length%3||!uvs||uvs.length!==points.length/3*2||!triangles||triangles.length%3||
      !Array.from(points).every(Number.isFinite)||!Array.from(uvs).every(n=>Number.isFinite(n)&&n>=0&&n<=1)||
      !Array.from(triangles).every(n=>Number.isSafeInteger(n)&&n>=0&&n<points.length/3))
      throw new RangeError('Textured surface needs finite XYZ points, normalized UVs and valid triangle indices');
    const result=R.mesh({matrix:motion==='forward'?pair.direct:pair.back,pole:pole??[],i,j,uv,
      clamp:outside==='clamp',limit:maxCoordinate},Array.from(points),Array.from(uvs),Array.from(triangles),
      points.length/3,triangles.length/3);
    return {points:Float64Array.from(result.points,numberValue),uvs:Float64Array.from(result.uvs,numberValue),
      triangles:Uint32Array.from(result.triangles),dropped:result.dropped};
  }
  function bounds(box) {
    if (!pair(box?.min) || !pair(box?.max) || box.min.some((v, i) => v >= box.max[i]))
      throw new RangeError('Warp raster needs finite ordered XY bounds');
    return {lo:Array.from(box.min),hi:Array.from(box.max)};
  }
  const byte=data=>data instanceof Uint8Array||data instanceof Uint8ClampedArray;
  const positive=n=>Number.isSafeInteger(n)&&n>0;
  function validateImage(source){
    const { w, h, rgba, rgb, alpha } = source ?? {};
    if (!positive(w) || !positive(h)) throw new RangeError('A composite source needs positive integer dimensions');
    const length = w * h;
    if (rgba !== undefined ? !byte(rgba) || rgba.length !== length * 4 :
      !byte(rgb) || rgb.length !== length * 3 || alpha !== undefined && (!byte(alpha) || alpha.length !== length))
      throw new TypeError('A composite source needs top-down RGBA bytes, or RGB and optional alpha bytes');
  }
  const unit = { min: [0, 0], max: [1, 1] };
  function image(source, { map, w = source?.w, h = source?.h, extent = unit, sourceExtent = unit,
    filter = 'nearest', background = [0, 0, 0, 0] } = {}) {
    const pull = typeof map === 'function' ? map : map?.pullback ?? map?.inverse;
    validateImage(source);
    if (typeof pull !== 'function' || !integer(w, 1, 4096) || !integer(h, 1, 4096) ||
        source.w * source.h > pixelBudget || !['nearest', 'linear'].includes(filter) ||
        !Array.isArray(background) || background.length !== 4 || !Array.from(background).every(n => integer(n, 0, 255)))
      throw new RangeError('Invalid raster warp map, dimensions, filter or background');
    const dst={...bounds(extent),w,h},src={...bounds(sourceExtent),w:source.w,h:source.h};
    const {rgba,rgb,alpha}=source,out=new Uint8Array(w*h*4);
    const read=rgba?i=>Array.from(rgba.subarray(i*4,i*4+4)):
      i=>[rgb[i*3],rgb[i*3+1],rgb[i*3+2],alpha?.[i]??255];
    for(let row=0;row<h;row++){
      const coords=R.scan(dst,row).map(([x,y])=>{
        const q=pull(numberValue(x),numberValue(y));
        return pair(q)?Array.from(q):[];
      });
      const taps=R.taps(src,coords,filter==='linear');
      const pixels=R.pixels(taps,taps.map(t=>t.indices.map(read)),background);
      out.set(pixels.flat(),row*w*4);
    }
    return {w,h,rgba:out};
  }
  for(const [key,fn] of Object.entries({mobius,inversion,compose,repeat,droste,mesh,image}))
    provide('KIT.procedural.coordinateTransforms.'+key,fn);
}
