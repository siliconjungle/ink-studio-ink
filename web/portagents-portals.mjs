import {numberValue} from './numeric-values.mjs';

export function portals(I,load){
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  const clone=value=>load('KIT.procedural.data.clone')(value);
  const vector=([x,y,z])=>({x,y,z});
  const coords=({x,y,z})=>[x,y,z].map(numberValue);
  const finite = Number.isFinite;
  const xyz = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(finite);
  const positive = value => finite(value) && value > 0;
  const point = value => {
    if (!xyz(value)) throw new TypeError('Expected finite XYZ coordinates');
    return value.slice();
  };
  function anchor({ origin, normal = [0, 0, 1], up = [0, 1, 0] } = {}) {
    const basis=I.anchor(vector(point(normal)),vector(point(up)));
    if(!basis.valid)
      throw new RangeError('Portal anchor axes must be nonzero and independent');
    return freeze({ origin: point(origin), normal: coords(basis.normal), right: coords(basis.right), up: coords(basis.up) });
  }

  function paintMask(source, threshold) {
    if (!Number.isFinite(threshold) || threshold <= 0 || threshold > 255)
      throw new RangeError('Portal mask threshold must be above 0 and at most 255');
    if (!Number.isSafeInteger(source?.width) || !Number.isSafeInteger(source?.height) ||
        source.width < 1 || source.height < 1 || source.width > 1024 || source.height > 1024)
      throw new RangeError('A portal mask needs a raster up to 1024 × 1024 art pixels');
    const { width, height, channels = source.data?.length / (width * height) } = source;
    const key=I.channel(Number(channels));
    const {data}=load('KIT.procedural.raster.channel')(source,{channel:key==='zero'?0:key});
    return freeze({width,height,channels:1,data:I.paint(Array.from(data),threshold)});
  }

  function frame({origin,normal,right,up}){
    return {origin:vector(origin),basis:{normal:vector(normal),right:vector(right),up:vector(up),valid:true}};
  }

  function doorway({ from, to, halfWidth, halfHeight, shape = 'rect', mask, maskThreshold = 128 } = {}) {
    if (!positive(halfWidth) || !positive(halfHeight) || !['rect', 'ellipse'].includes(shape))
      throw new RangeError('A doorway needs positive half extents and a rectangular or elliptical aperture');
    const a = anchor(from), b = anchor(to);
    const painted = mask === undefined ? undefined : paintMask(mask, maskThreshold);
    const source=frame(a),target=frame(b),door={w:halfWidth,h:halfHeight,ellipse:shape==='ellipse'};
    const image=painted?{width:painted.width,height:painted.height,data:painted.data}:{width:0,height:0,data:[]};
    const direction=value=>coords(I.direction(source.basis,target.basis,vector(point(value))));
    const transformPoint=value=>coords(I.point(source,target,vector(point(value))));
    function mapCamera(camera) {
      if (camera == null) return null;
      return freeze({ ...clone(camera), eye: transformPoint(camera.eye), right: direction(camera.right),
        up: direction(camera.up), back: direction(camera.back),
        ...(camera.target === undefined ? {} : { target: transformPoint(camera.target) }) });
    }
    function hit(previous, next, { radius = 0 } = {}) {
      if (!finite(radius) || radius < 0) throw new RangeError('Crossing radius must be nonnegative');
      const result=I.hit(source,door,image,vector(point(previous)),vector(point(next)),radius);
      return result.valid?freeze({fraction:result.fraction,point:coords(result.point)}):null;
    }
    return Object.freeze({ from: a, to: b, halfWidth, halfHeight, shape, ...(painted && { mask: painted }),
      point: transformPoint, direction, camera: mapCamera, hit });
  }
  return {anchor,doorway};
}
