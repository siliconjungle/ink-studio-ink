import {point as pack,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const pair=span=>span.valid?[numberValue(span.lo),numberValue(span.hi)]:null;

export function tracer(I,load){
  function interval(volume,from,dir,stop,start){
    let span=I.range(start,stop,volume.near,volume.far??stop);
    if(!span.valid)return null;
    const band=volume.depthBand;
    if(band){
      const axis=pack(band.axis);
      span=I.slab(span.lo,span.hi,I.dot(pack(from),axis),I.dot(pack(dir),axis),band.low,band.high);
      if(!span.valid)return null;
    }
    switch(volume.type){
      case 'fog':
        return pair(I.slab(span.lo,span.hi,from[1],dir[1],volume.bottom??-Infinity,volume.top??Infinity));
      case 'box':
      case 'field':
        return pair(I.clipBox(span.lo,span.hi,pack(from),pack(dir),pack(volume.min),pack(volume.max)));
      case 'sphere':
        return pair(I.sphere(span.lo,span.hi,pack(from),pack(dir),pack(volume.at),volume.radius,true));
      case 'shaft':
        return pair(I.shaft(span.lo,span.hi,pack(from),pack(dir),pack(volume.from),pack(volume.axis),volume.height,volume.radius));
    }
  }
  // Integrate overlapping constant-density media in front-to-back depth order.
  function trace(volumes, origin, direction, stop, result = [0, 0, 0, 1], options) {
    const scale = options?.fogScale ?? 1, counters = options?.counters;
    if (counters) counters.traces++;
    if (scale === 0) {
      result[0] = result[1] = result[2] = 0;
      result[3] = 1;
      return result;
    }
    const hits = [], start = options?.start ?? 0, bounds = options?.rayBounds;
    if (bounds) {
      if (counters) counters.boundsCacheHits++;
      for (const [near,far,volume] of bounds.ranges) {
        const {lo:from,hi:to}=I.range(start,stop,near,far);
        if (to > from) hits.push([from,volume,1],[to,volume,-1]);
      }
    } else {
      if (counters) counters.boundsTests += volumes.length;
      for (const volume of volumes) {
        const range = interval(volume,origin,direction,stop,start);
        if (range) hits.push([range[0],volume,1],[range[1],volume,-1]);
      }
    }
    if (!hits.length) {
      result[0] = result[1] = result[2] = 0;
      result[3] = 1;
      return result;
    }
    const ordered=I.hitOrder(hits.map(row=>row[0])).map(i=>hits[i]);
    if (options?.cloudShadow || options?.flash || options?.exposure?.fog || options?.cutouts?.fog || ordered.some(([, volume]) =>
      volume.type === 'field' || volume.densityField || volume.depthBand?.sample || volume.paletteField ||
      (volume.lit && options?.media)))
      return load('VolumeLight.integrate')(ordered, origin, direction, stop, result, options);
    result[0] = result[1] = result[2] = 0;
    result[3] = 1;
    const extinction=!!options?.extinctionOnly,zero={x:0,y:0,z:0};
    const hit=([time,volume,sign])=>({time,sign,density:volume.density,rgb:extinction?zero:pack(volume.rgb)});
    function write(s){
      result[0]=s.color.x;result[1]=s.color.y;result[2]=s.color.z;result[3]=s.through;
    }
    let state;
    if(ArrayBuffer.isView(result)){
      // Store at each segment boundary to preserve the caller's element precision.
      state=I.integrate([],scale,extinction);
      for(const row of ordered){
        const next=I.segment(state,hit(row),scale,extinction);
        if(next.segments!==state.segments){
          write(next);
          next.color=pack(result);
          next.through=result[3];
        }
        state=next;
      }
    }else{
      state=I.integrate(ordered.map(hit),scale,extinction);
      write(state);
    }
    if(counters&&state.segments)counters.analyticSegments+=state.segments;
    return result;
  }

  return trace;
}

export function cutouts(I,load){
  const brand = Symbol.for('ink-studio.volume-cutouts');
  const vector = (value,name) => {
    if (!Array.isArray(value)||value.length!==3||!Array.from(value).every(Number.isFinite))
      throw new TypeError(name+' needs a finite XYZ position');
    return value.slice();
  };
  const number = (value,min,max,name) => {
    if (!Number.isFinite(value)||value<min||value>max) throw new RangeError(name+' is out of range');
    return value;
  };
  const expand=({min,max},n)=>({min:min.map(x=>I.subtract(x,n)),max:max.map(x=>I.add(x,n))});
  function hitBox({min,max},origin,direction,from,to){
    for(let i=0;i<3;i++){
      const span=I.clip(from,to,origin[i],direction[i],min[i],max[i],0);
      if(!span.valid)return null;
      from=numberValue(span.lo);
      to=numberValue(span.hi);
    }
    return to>from?[from,to]:null;
  }
  const hitSphere=(at,r,o,d,a,b)=>pair(I.sphere(a,b,pack(o),pack(d),pack(at),r,false));
  const outside=({min,max},x,y,z)=>I.outside({x,y,z},pack(min),pack(max));
  function shape(zone, feather, retain) {
    const gain = d => I.cutout(d,retain,feather);
    if (zone.type==='sphere') {
      const radius=number(zone.radius,Number.MIN_VALUE,1e6,'Cutout radius');
      const point=typeof zone.at==='function' ? zone.at : vector(zone.at,'Cutout center');
      const extent=I.add(radius,feather);
      return time => {
        const at=typeof point==='function' ? vector(point(time),'Cutout center') : point;
        const bounds=expand({min:at,max:at},extent);
        return { bounds, gain:(x,y,z)=>gain(I.subtract(Math.hypot(...xyz(I.delta({x,y,z},pack(at)))),radius)),
          ranges(o,d,a,b) {
            const outer=hitSphere(at,extent,o,d,a,b);
            return outer ? [outer,feather && hitSphere(at,radius,o,d,a,b)] : [];
          } };
      };
    }
    if (zone.type==='path') {
      const radius=Array.isArray(zone.radius)?zone.radius:[zone.radius,zone.radius];
      if(radius.length!==2) throw new TypeError('Cutout path radius needs one value or two endpoints');
      const widened=Array.from(radius,r=>number(r,Number.MIN_VALUE,1e6,'Cutout path radius')+feather);
      const field=load('KIT.procedural.density.fromPath')({ path:zone.path, points:zone.points, radius:widened, aspect:zone.aspect, feather });
      const bounds=field.bounds;
      return () => ({ bounds, gain:(x,y,z)=>I.eclipse(1,I.subtract(1,retain),field.sample(x,y,z)),
        ranges(o,d,a,b) {
          if (!hitBox(bounds,o,d,a,b)) return [];
          const spans=[];
          for (const box of field.segmentBounds) {
            const hit=hitBox(box,o,d,a,b);
            if (hit) spans.push(hit);
          }
          return spans;
        } });
    }
    if (zone.type==='box' || zone.type==='sdf') {
      const core=load('VolumeField.bounds')(zone.bounds??zone), bounds=expand(core,feather);
      let distance=(x,y,z)=>Math.hypot(I.axisDistance(x,core.min[0],core.max[0]),
        I.axisDistance(y,core.min[1],core.max[1]),I.axisDistance(z,core.min[2],core.max[2]));
      if (zone.type==='sdf') {
        const sdf=zone.field;
        distance=typeof sdf==='function'?sdf:sdf?.sdf?.bind(sdf)??sdf?.sd?.bind(sdf);
        if (typeof distance!=='function') throw new TypeError('An SDF cutout needs a signed-distance function');
      }
      return time => ({ bounds, gain(x,y,z) {
        return gain(number(distance(x,y,z,time),-Infinity,Infinity,'Cutout distance'));
      },ranges(o,d,a,b) {
        const outer=hitBox(bounds,o,d,a,b);
        return outer ? [outer,feather && hitBox(core,o,d,a,b)] : [];
      } });
    }
    throw new TypeError('Volume cutout needs a sphere, box, path or sdf');
  }

  function channel(zones) {
    if (!zones.length) return null;
    function gain(x,y,z) {
      let value=1;
      for (const zone of zones) {
        if (!outside(zone.bounds,x,y,z)) value=Math.min(value,zone.gain(x,y,z));
        if (!value) break;
      }
      return value;
    }
    function ray(origin, direction, start, end) {
      const knots=[];
      for (const zone of zones) for (const range of zone.ranges(origin,direction,start,end))
        if (range) knots.push(...range);
      if (!knots.length) return null;
      knots.sort((a,b)=>a-b);
      function distance(from,to,baseline) {
        if (!(to>from)) return 0;
        let sum=0, lo=from;
        function span(hi) {
          const size=I.divide(I.subtract(hi,lo),4);
          if (!(size>0)) return;
          for (let i=0;i<4;i++) {
            const d=I.offset(lo,i+.5,size);
            const {x,y,z}=I.rayAt(pack(origin),pack(direction),d);
            const length=baseline ? baseline(I.offset(lo,i,size),I.offset(lo,i+1,size)) : size;
            sum=I.offset(sum,gain(x,y,z),length);
          }
          lo=hi;
        }
        // Outside the cutouts' bounding intervals the original integration is exact.
        const first=knots[0], last=knots.at(-1);
        if (to<=first||from>=last) return baseline?baseline(from,to):Math.max(0,to-from);
        if (from<first) {
          sum+=baseline?baseline(from,first):first-from;
          lo=first;
        }
        const end=Math.min(to,last);
        for (const t of knots) if (t>lo&&t<end) span(t);
        span(end);
        if (to>last) sum+=baseline?baseline(last,to):to-last;
        return sum;
      }
      return { distance };
    }
    return { gain, ray };
  }

  function compile(source) {
    if (source?.[brand]) return source;
    if (!Array.isArray(source?.zones)) throw new TypeError('Volume cutouts need a zones array');
    const all=Array.from(source.zones,(zone,index)=>{
      if (!zone || typeof zone!=='object') throw new TypeError('Invalid volume cutout');
      const { feather=.32, retain=0, affects='both' }=zone;
      number(feather,0,1e6,'Cutout feather');
      number(retain,0,1,'Cutout retained density');
      if (!['fog','cloud','both'].includes(affects)) throw new RangeError('Cutout affects must be fog, cloud or both');
      return { index,id:typeof zone.id==='string' ? zone.id : null,type:zone.type,affects,frame:shape(zone,feather,retain),retain };
    }).filter(zone=>zone.retain<1);
    return Object.freeze({ [brand]:true, frame(time=0) {
      if (!Number.isFinite(time)) throw new RangeError('Volume cutout time must be finite');
      const fog=[], cloud=[];
      const sampled = all.map(({frame,...zone}) => {
        const sample=frame(time);
        if (zone.affects!=='cloud') fog.push(sample);
        if (zone.affects!=='fog') cloud.push(sample);
        return { ...zone,sample };
      });
      const fogChannel=channel(fog), cloudChannel=channel(cloud);
      return { fog:fogChannel, cloud:cloudChannel, inspect(x,y,z) {
        const zones=sampled.flatMap(({sample,...zone}) => {
          if (outside(sample.bounds,x,y,z)) return [];
          const gain=sample.gain(x,y,z);
          return gain>=1 ? [] : [{...zone,gain}];
        });
        return { fog:fogChannel?.gain(x,y,z) ?? 1,cloud:cloudChannel?.gain(x,y,z) ?? 1,zones };
      } };
    } });
  }
  return compile;
}
