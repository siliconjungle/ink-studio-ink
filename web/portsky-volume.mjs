import {point,xyz,axes} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function volume(I){
  const number = (value, min, max, name) => {
    if (!Number.isFinite(value) || value < min || value > max) throw new RangeError(name + ' is out of range');
    return value;
  };
  function occluder(field, { bias = .025, step = .035, steps = 24, safety = .75 } = {}) {
    if (typeof field !== 'function' || !Number.isFinite(bias) || bias <= 0 || !Number.isFinite(step) || step <= 0 ||
        !Number.isSafeInteger(steps) || steps < 1 || steps > 256 || !Number.isFinite(safety) || safety <= 0 || safety > 1)
      throw new RangeError('Invalid density occluder settings');
    function hitDistance(x, y, z, direction, stop) {
      let distance = bias;
      for (let i = 0; i < steps && distance < stop; i++) {
        const d = field(...xyz(I.rayAt({x,y,z},point(direction),distance)));
        if (d < 0) return distance;
        distance=numberValue(I.stepRay(distance,step,safety,+d));
      }
      return Infinity;
    }
    const hit = (x,y,z,direction,stop) => hitDistance(x,y,z,direction,stop) !== Infinity;
    hit.hitDistance = hitDistance;
    hit.field=field;
    return hit;
  }

  function history({ weight = .55, depthTolerance = .08, maxGap = .14 } = {}) {
    number(weight, 0, .95, 'Volume history weight');
    number(depthTolerance, 0, 10, 'Volume history depth tolerance');
    number(maxGap, .001, 10, 'Volume history time gap');
    let last;
    return {
      filter(color, depth, time, key, { owners, boundaries, frames, source, lighting, stats } = {}) {
        const ages = frames && new Uint8Array(depth.length).fill(1);
        if (last && last.key === key && frames === last.frames && source === last.source && lighting === last.lighting &&
            time > last.time && time - last.time <= maxGap && last.depth.length === depth.length) {
          for (let p = 0; p < depth.length; p++) {
            if (owners?.[p] !== last.owners?.[p] || boundaries?.[p] || last.boundaries?.[p]) continue;
            const offset=p*4;
            if(!I.historyAccept(depth[p],last.depth[p],color[offset+3],last.color[offset+3],depthTolerance,!!ages))continue;
            const blend=ages?I.blend(ages[p]=I.age(frames,last.ages[p])):weight;
            if (ages && stats && (color[offset + 3] < 1 || last.color[offset + 3] < 1)) {
              stats.historyPixels++;
              stats.historyFrames = Math.max(stats.historyFrames, ages[p]);
            }
            for (let c = 0; c < (ages ? 3 : 4); c++) {
              const i = offset + c;
              color[i]=numberValue(I.mix(color[i],last.color[i],blend));
            }
          }
        }
        last = { time, key, depth: depth.slice(), color: color.slice(), ages, frames, source, lighting,
          owners: owners?.slice(), boundaries: boundaries?.slice() };
        return color;
      },
      clear() { last = undefined; }
    };
  }

  return {history,occluder};
}

export function socketTools(I){
  const up=[0,1,0];
  const V={
    len:v=>I.lengthOf(point(v)),
    norm:v=>{const length=V.len(v);return v.map(x=>I.divide(x,length));},
    lerp:(a,b,t)=>xyz(I.vectorMix(point(a),point(b),t))
  };
  function number(value, lo, hi, label) {
    if (!Number.isFinite(value) || value < lo || value > hi) throw new RangeError(label + ' is out of range');
    return value;
  }
  function vector(value, bound, label) {
    if (!Array.isArray(value) || value.length !== 3) throw new TypeError(label + ' needs XYZ coordinates');
    return Array.from(value, n => number(n, -bound, bound, label));
  }
  function unit(value) {
    const v = vector(value, 1e6, 'Atmosphere socket direction');
    if (V.len(v) < 1e-8) throw new RangeError('Atmosphere socket direction must be nonzero');
    return V.norm(v);
  }
  function pose(value) {
    if (value == null) return null;
    return { p: vector(value.p, 1e8, 'Atmosphere socket position'), dir: unit(value.dir ?? up) };
  }
  const keyOf = target => JSON.stringify([target.entity, target.socket, target.dir]);
  function interpolate(a, b, weight) {
    if (!a || !b) return a;
    const dir = V.lerp(a.dir, b.dir, weight);
    return { p: V.lerp(a.p, b.p, weight), dir: V.len(dir) < 1e-8 ? a.dir : V.norm(dir) };
  }
  function floor(entries, time) {
    let lo = 0, hi = entries.length - 1;
    while (hi - lo > 1) {
      const mid = (lo + hi) >>> 1;
      if (entries[mid].time > time) hi = mid;
      else lo = mid;
    }
    return lo;
  }
  return {up,number,vector,unit,pose,keyOf,interpolate,floor};
}

export function emitters(I){
  const {keyOf,pose,interpolate,floor}=socketTools(I);
  function history(targets, lifetime) {
    const indexed = new Map(targets.map((target,i) => [keyOf(target),i])), frames = [];
    return {
      has: target => indexed.has(keyOf(target)),
      capture(time, read) {
        if (frames.length && time < frames.at(-1).time) frames.length = 0;
        if (time === frames.at(-1)?.time) frames.pop();
        frames.push({ time, poses: targets.map(target => pose(read(target))) });
        while (frames.length > 4096 || frames.length > 1 && frames[1].time < time-lifetime) frames.shift();
      },
      at(target, time) {
        const index = indexed.get(keyOf(target));
        if (index === undefined || !frames.length || time < frames[0].time) return null;
        if (time >= frames.at(-1).time) return frames.at(-1).poses[index];
        const i = floor(frames, time), a = frames[i], b = frames[i+1];
        return interpolate(a.poses[index], b.poses[index], I.progress(time,a.time,b.time));
      }
    };
  }
  function entityPose(query, target) {
    const frame = query?.frame(target);
    return frame && { p:frame.point, dir:frame.rotation ? xyz(I.rotate(axes(frame.rotation),point(target.dir))) : target.dir };
  }
  return {history,entityPose};
}
