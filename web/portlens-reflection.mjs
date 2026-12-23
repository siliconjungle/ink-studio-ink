// Host APIs adapted from the pinned Studio reflection and scene optics modules.
import {point as p,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const unpack=v=>xyz(v).map(numberValue);
export function reflections(I,selectors,shadows,colors,detail){
  const dot=(a,b)=>numberValue(I.dot(p(a),p(b)));
  const cross=(a,b)=>unpack(I.cross(p(a),p(b)));
  const point = (value, name) => {
    if (!Array.isArray(value) || value.length !== 3 || !value.every(Number.isFinite))
      throw new TypeError(name + ' must be a finite XYZ vector');
    return value.slice();
  };
  function unit(value, name) {
    const v = point(value, name),
      size = Math.hypot(...v);
    if (!(size > 1e-9)) throw new RangeError(name + ' must be nonzero');
    return unpack(I.normal(p(v)));
  }
  const nonnegative = (n, name) => {
    if (!(Number.isFinite(n) && n >= 0)) throw new RangeError(name + ' must be nonnegative');
    return n;
  };

  function plane({ id, at = [0, 0, 0], normal = [0, 1, 0], bias = 0.001, select, tags } = {}) {
    if (typeof id !== 'string' || !id.trim()) throw new TypeError('A reflection plane needs an ID');
    if (select !== undefined && typeof select !== 'function')
      throw new TypeError('Reflection selection must be a function');
    return {
      id,
      at: point(at, 'Reflection origin'),
      normal: unit(normal, 'Reflection normal'),
      bias: nonnegative(bias, 'Reflection bias'),
      select,
      ...(tags !== undefined && { tags })
    };
  }

  function planeDistance({ at, normal }, x, y, z) {
    return numberValue(I.distance({x,y,z},p(at),p(normal)));
  }

  // Multiply the column-major world-to-view matrix by a world-space mirror.
  function reflectedView(matrix, { at, normal }) {
    const out = matrix.slice(), offset = dot(at, normal);
    for (let row = 0; row < 3; row++) {
      const {axis,offset:shift}=I.mirror({x:matrix[row],y:matrix[4+row],z:matrix[8+row]},matrix[12+row],p(normal),offset);
      [out[row],out[4+row],out[8+row]]=unpack(axis);
      out[12+row]=numberValue(shift);
    }
    return out;
  }

  function captureView(matrix, plane, eye) {
    const { at, normal, bias } = plane;
    if (planeDistance(plane, ...eye) <= bias) return null;
    return { view: reflectedView(matrix, plane), equation: [...normal, -dot(at, normal)], bias };
  }

  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const vector = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);
  const faces = [
    [[1,0,0],[0,1,0]], [[-1,0,0],[0,1,0]], [[0,1,0],[0,0,-1]],
    [[0,-1,0],[0,0,1]], [[0,0,1],[0,1,0]], [[0,0,-1],[0,1,0]]
  ].map(([forward,up]) => ({ forward, up, right:cross(forward,up) }));

  function probe(value) {
    if (!record(value) || Object.keys(value).some(key => !['id','at','size','near','bounds','capture'].includes(key)))
      throw new TypeError('Invalid reflection probe settings');
    const { id, at, size = 64, near = 0.05, bounds, capture } = value;
    if (!selectors.name(id) || !vector(at) || ![32,64,128,256].includes(size) ||
        !Number.isFinite(near) || near < .005 || near > 10)
      throw new RangeError('Reflection probes need an ID, an XYZ position, a size of 32, 64, 128 or 256, and near in .005–10');
    let region;
    if (bounds !== undefined) {
      if (!record(bounds) || Object.keys(bounds).some(key=>!['min','max','feather'].includes(key)) ||
          !vector(bounds.min) || !vector(bounds.max) ||
          !I.inside(p(at),p(bounds.min),p(bounds.max)) ||
          !Number.isFinite(bounds.feather ?? 0) || (bounds.feather ?? 0) < 0)
        throw new RangeError('Reflection probe bounds must enclose the capture position and have a nonnegative feather');
      region = { min:bounds.min.slice(), max:bounds.max.slice(), feather:bounds.feather ?? 0 };
    }
    const cast = shadows.prepare({ cast:capture })?.cast;
    return { id, at:at.slice(), size, near, ...(region && { bounds:region }), ...(cast && { capture:cast }) };
  }

  function prepare(value) {
    if (value === undefined || value === false) return [];
    if (!Array.isArray(value) || value.length > 8) throw new TypeError('Use a list of up to eight reflection probes');
    const ids = new Set();
    return Array.from(value, row => {
      const result = probe(row);
      if (ids.has(result.id)) throw new RangeError('Duplicate reflection probe ' + result.id);
      ids.add(result.id);
      return result;
    });
  }

  function view(at, face) {
    const { right, up, forward } = faces[face], back = forward.map(n=>-n);
    return [
      right[0],up[0],back[0],0, right[1],up[1],back[1],0, right[2],up[2],back[2],0,
      -dot(right,at),-dot(up,at),-dot(back,at),1
    ];
  }

  const centerTap = [[0, 1]];
  const linear = colors.prepare('srgb', 'srgb-linear');
  const srgb = colors.prepare('srgb-linear', 'srgb');
  const clamp=(x,lo,hi)=>Math.max(lo,Math.min(hi,x));
  function directionFor(face, x, y, size) {
    const { right, up, forward } = faces[face];
    return unpack(I.direction(p(forward),p(right),p(up),x,y,size));
  }

  function coordinates(direction,size){
    const face=I.face(p(direction));
    const {forward,right,up}=faces[face];
    const {x,y}=I.uv(p(direction),p(forward),p(right),p(up),size);
    return [face,numberValue(x),numberValue(y)];
  }

  function levels(frames, size) {
    const temp = [0,0,0], rgb = [0,0,0];
    const result = [{ size, faces:frames.map(frame=>{
      if (frame.w !== size || frame.h !== size || frame.coverage?.length !== size*size ||
          frame.rgb?.length !== size*size*3) throw new RangeError('Invalid reflection probe face');
      const packed = new Float32Array(size*size*4);
      for (let i=0;i<size*size;i++) {
        const alpha=frame.coverage[i];
        if (alpha <= 0) continue;
        for(let c=0;c<3;c++) rgb[c]=frame.rgb[i*3+c]/alpha;
        linear(rgb,temp);
        for(let c=0;c<3;c++) packed[i*4+c]=temp[c]*alpha;
        packed[i*4+3]=alpha;
      }
      return packed;
    }) }];
    while (size>1) {
      const prior = result.at(-1).faces, from = size;
      size /= 2;
      result.push({ size, faces:prior.map(face=>{
        const packed=new Float32Array(size*size*4);
        for(let y=0;y<size;y++) for(let x=0;x<size;x++) {
          const i=(y*size+x)*4, p=(y*from+x)*8;
          for(let c=0;c<4;c++)
            packed[i+c]=I.down(face[p+c],face[p+c+4],face[p+c+from*4],face[p+c+from*4+4]);
        }
        return packed;
      }) });
    }
    return result;
  }

  function bilinear(level, direction, gain, out) {
    const { size, faces:images } = level;
    const [face, x, y] = coordinates(direction,size), ix=Math.floor(x), iy=Math.floor(y);
    const rx=x-ix, ry=y-iy;
    for(let j=0;j<2;j++) for(let i=0;i<2;i++) {
      let row=face, X=ix+i, Y=iy+j;
      const amount=I.bilinear(gain,rx,ry,!!i,!!j);
      if (!amount) continue;
      if (X<0 || X>=size || Y<0 || Y>=size) {
        [row,X,Y]=coordinates(directionFor(face,X,Y,size),size);
        X=clamp(Math.round(X),0,size-1);
        Y=clamp(Math.round(Y),0,size-1);
      }
      const offset=(Y*size+X)*4, pixels=images[row];
      for(let c=0;c<4;c++) out[c]=I.product(out[c],pixels[offset+c],amount);
    }
  }

  function block(level, direction, gain, out) {
    const { size, faces } = level;
    const [face,x,y] = coordinates(direction,size);
    const offset = (clamp(Math.round(y),0,size-1)*size+clamp(Math.round(x),0,size-1))*4;
    for (let c=0;c<4;c++) out[c]=I.product(out[c],faces[face][offset+c],gain);
  }

  function parallax(probe, point, ray) {
    if (!probe.bounds) return ray;
    const { min, max } = probe.bounds;
    let exit=Infinity;
    for(let i=0;i<3;i++) {
      exit=numberValue(I.exitDistance(exit,ray[i],point[i],min[i],max[i]));
    }
    const q=unpack(I.parallax(p(point),p(ray),exit,p(probe.at)));
    const result=point.map((_,i)=>q[i]);
    return Math.hypot(...result)>1e-8 ? result : ray;
  }

  function sampler(definitions, capture, cache = new Map()) {
    const byId = new Map(definitions.map(entry=>[entry.id,entry]));
    const filtered = [0,0,0,0], rgb = [0,0,0], sample = { rgb, coverage:0 };
    const taps = [[-1,.12],[-.5,.23],[0,.30],[.5,.23],[1,.12]];
    function read(id, point, ray, roughness, axis, captureDetail, sizeLimit) {
      const probe=byId.get(id);
      if (!probe) return null;
      const size=sizeLimit<probe.size ? sizeLimit : probe.size;
      let influence=1;
      if(probe.bounds) {
        const { min,max,feather }=probe.bounds;
        influence=I.influence(p(point),p(min),p(max),feather||0);
        if(!influence)return null;
      }
      const key=JSON.stringify([probe.id,size]);
      if(!cache.has(key)){
        const captureProbe=size===probe.size ? probe : {...probe,size};
        cache.set(key,levels(faces.map((_,i)=>capture(captureProbe,i)),size));
      }
      const mip=cache.get(key), [along,across]=roughness;
      const [spread,low,fraction]=unpack(I.levels(along,across,size,mip.length-1));
      const high=Math.min(low+1,mip.length-1);
      filtered.fill(0);
      const tap = (direction, weight) => {
        const sample=parallax(probe,point,direction);
        bilinear(mip[low],sample,weight*(1-fraction),filtered);
        if(fraction) bilinear(mip[high],sample,weight*fraction,filtered);
      };
      if (captureDetail) {
        const {settings,depth,pixelAngle,axis:grain,sharp} = captureDetail;
        const [core,tail,far]=unpack(I.mix(settings.core,detail.weight(settings,depth)));
        if (core) bilinear(mip[0],parallax(probe,point,sharp),core,filtered);
        if (tail) {
          const n=unpack(I.normal(p(ray)));
          const normal=ray.map((_,i)=>n[i]);
          const projected=unpack(I.tangent(p(grain),p(normal)));
          let u=grain.map((_,i)=>projected[i]);
          if (Math.hypot(...u)<1e-8) u = cross(normal, Math.abs(normal[1])<.8 ? [0,1,0] : [1,0,0]);
          const unit=unpack(I.normal(p(u)));
          u=u.map((_,i)=>unit[i]);
          const v=cross(normal,u);
          detail.streak(Math.hypot(spread,settings.stretch[0]*pixelAngle),settings.stretch[1]*pixelAngle,tail,
            (a,b,gain)=>{
              const shifted=unpack(I.offset(p(ray),p(u),p(v),a,b));
              tap(ray.map((_,i)=>shifted[i]),gain);
            });
        }
        if (far) {
          const count=I.cluster(size,pixelAngle,settings.cluster,mip.length-1);
          const level=Math.floor(count), blend=count-level, direction=parallax(probe,point,sharp);
          block(mip[level],direction,far*(1-blend),filtered);
          if (blend) block(mip[level+1],direction,far*blend,filtered);
        }
      } else for (const [offset,weight] of spread && axis ? taps : centerTap) {
        const shifted=offset&&unpack(I.shift(p(ray),p(axis),offset,spread));
        tap(offset ? ray.map((_,i)=>shifted[i]) : ray,weight);
      }
      const alpha=filtered[3];
      if(alpha<=1e-6) return null;
      for(let c=0;c<3;c++) rgb[c]=filtered[c]/alpha;
      srgb(rgb,rgb);
      sample.coverage=clamp(alpha*influence,0,1);
      return sample;
    }
    read.has=id=>byId.has(id);
    return read;
  }

  return {plane,planeDistance,reflectedView,captureView,probe,prepare,view,sampler};
}

export function detail(I){
  const cross=(a,b)=>unpack(I.cross(p(a),p(b)));
  const number = (n,a,b) => Number.isFinite(n) && I.within(n,a,b);
  const pair = (v,a,b) => Array.isArray(v) && v.length===2 && Array.from(v).every(n=>number(n,a,b));

  function prepare(value) {
    if (value === undefined || value === false) return undefined;
    if (value === true) value = {};
    if (!value || Object.getPrototypeOf(value)!==Object.prototype ||
        Object.keys(value).some(key=>!['core','stretch','direction','rotation','distance','cluster'].includes(key)))
      throw new TypeError('Invalid reflection detail settings');
    const {core=.6,stretch=[2,.55],direction='ripple',rotation=0,distance,cluster=3} = value;
    if (!number(core,0,1) || !pair(stretch,0,64) || !['ripple','surface'].includes(direction) ||
        !Number.isFinite(rotation) || !Number.isFinite(Math.fround(rotation)) ||
        !Number.isInteger(cluster) || !number(cluster,1,16) ||
        distance!==undefined && (!pair(distance,0,1e6) || !I.distinct(...distance)))
      throw new RangeError('Reflection detail needs core in [0,1], stretch in [0,64], a direction, an increasing distance and cluster in [1,16]');
    return {core,stretch:stretch.slice(),direction,rotation,cluster,...(distance && {distance:distance.slice()})};
  }

  function weight(detail, depth = 0) {
    if (!detail.distance) return 0;
    const [near,far] = detail.distance;
    return numberValue(I.weight(depth,near,far));
  }

  function axis(detail, normal, perturbed, tangent) {
    const crest = detail.direction==='ripple' && cross(normal,perturbed);
    const length = crest && Math.hypot(...crest);
    const u = length>1e-8 ? unpack(I.normal(p(crest))) : tangent;
    if (!detail.rotation) return u;
    const rotated=unpack(I.rotate(p(u),p(normal),detail.rotation));
    return u.map((_,i)=>rotated[i]);
  }

  // Seven taps with fixed weights so nearby streaks do not flicker between sample counts.
  function streak(along, across, gain, tap) {
    if (!along && !across) return tap(0,0,gain);
    for(const sign of [0,-1,-.5,-2,1,.5,2])tap(...unpack(I.taps(along,across,gain,sign)));
  }

  function planar(detail, {x,y,dx,dy,u,v,depth,blur,scale}, tap, block) {
    const [core,tail,far]=unpack(I.mix(detail.core,weight(detail,depth)));
    if (core) tap(x,y,core);
    if (tail) {
      streak(I.spread(detail.stretch[0],scale,blur),I.spread(detail.stretch[1],scale,blur),tail,
        (along,across,weight)=>{
          const q=I.tap(x,y,dx,dy,u,v,along,across);
          return tap(numberValue(q.x),numberValue(q.y),weight);
        });
    }
    if (far) {
      const cell = detail.cluster*scale;
      if (cell<=1) tap(x,y,far);
      else block(x,y,cell,far);
    }
  }

  return {prepare,weight,axis,streak,planar};
}

export function proxy(I){
  const record=value=>value&&Object.getPrototypeOf(value)===Object.prototype;
  const range=(n,lo,hi)=>Number.isFinite(n)&&I.within(n,lo,hi);
  function band(value,limit,label) {
    if(value===false)return false;
    if(!Array.isArray(value)||value.length!==2||!Array.from(value).every(n=>range(n,0,limit))||value[0]>value[1])
      throw new RangeError('Reflection proxy '+label+' needs an ordered pair');
    return value.slice();
  }
  function prepare(value, roughness=0) {
    if(value===undefined||value===false)return;
    if(!record(value)||Object.keys(value).some(key=>!['distance','roughness','roughnessRange','probe','probeSize'].includes(key)))
      throw new TypeError('Invalid reflection proxy settings');
    const {distance=[7,12],roughnessRange=[.5,.85],roughness:surface=roughness,probe,probeSize=32}=value;
    if(!range(surface,0,1)||probe!==undefined&&(typeof probe!=='string'||!probe.trim()||probe.length>256)||
        ![16,32,64].includes(probeSize))
      throw new RangeError('Reflection proxy needs roughness in [0,1] and an optional named 16, 32 or 64 pixel probe');
    return {distance:band(distance,10000,'distance'),roughnessRange:band(roughnessRange,1,'roughness'),
      roughness:surface,...(probe!==undefined&&{probe,probeSize})};
  }
  function keep(value, pair) {
    return pair?numberValue(I.keep(value,pair[0],pair[1])):1;
  }
  const planarWeight=(proxy,depth)=>keep(depth,proxy.distance)*keep(proxy.roughness,proxy.roughnessRange);
  const reflected=(toward,normal)=>{
    const total=toward.reduce((sum,n,i)=>I.product(sum,n,normal[i]),0);
    return toward.map((n,i)=>numberValue(I.reflect(normal[i],total,n)));
  };
  return {prepare,keep,planarWeight,reflected};
}
