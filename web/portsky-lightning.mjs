import {point,xyz} from './geometry-values.mjs';

export function lightning(I){
  const channel=(rgb,i)=>I.channel(rgb>>(16-i*8)&255);
  const brand = Symbol.for('ink-studio.lightning');
  function finite(value, label, low = -Infinity, high = Infinity, includeLow = true) {
    if (!Number.isFinite(value) || (includeLow ? value < low : value <= low) || value >= high)
      throw new RangeError('Lightning ' + label + ' is out of range');
    return value;
  }

  function compile(source) {
    if (source?.[brand]) return source;
    if (!source || !Array.isArray(source.events)) throw new TypeError('Lightning needs an events array');
    const { events, cues = [] } = source;
    if (!Array.isArray(cues)) throw new TypeError('Lightning cues must be an array');
    const times = new Map();
    for (const cue of cues) {
      const [time, id] = Array.isArray(cue) ? cue : [cue?.time, cue?.id];
      if (cue?.enabled === false || typeof id !== 'string' || !Number.isFinite(time)) continue;
      const matches = times.get(id) ?? [];
      matches.push(time);
      times.set(id, matches);
    }
    const ids = new Set();
    const flashes = events.map(event => {
      if (!event || typeof event.id !== 'string' || !event.id.trim() || ids.has(event.id))
        throw new TypeError('Lightning needs unique event ids');
      const { id, cue, at, color = '#cfe6ff' } = event;
      ids.add(id);
      if (!Array.isArray(at) || at.length !== 3 || !Array.from(at).every(Number.isFinite))
        throw new TypeError('Lightning ' + id + ' needs a finite [x,y,z] position');
      let time = event.time;
      if (cue !== undefined) {
        if (time !== undefined) throw new TypeError('Lightning ' + id + ' must use either time or cue');
        if (typeof cue !== 'string' || !cue.trim()) throw new TypeError('Lightning ' + id + ' needs a cue id');
        const matches = times.get(cue);
        if (!matches?.length) throw new RangeError('Unknown lightning cue: ' + cue);
        if (matches.length !== 1) throw new RangeError('Ambiguous lightning cue: ' + cue);
        time = matches[0];
      }
      time = finite(time, id + ' time');
      const duration = finite(event.duration ?? .35, id + ' duration', 0, Infinity, false);
      const end = I.add(time,duration);
      if (!Number.isFinite(end) || end <= time) throw new RangeError('Lightning ' + id + ' duration cannot be resolved at its start time');
      const radius = finite(event.radius ?? 18, id + ' radius', 0, Infinity, false);
      const falloff = finite(event.falloff ?? 2, id + ' falloff', 0, Infinity, false);
      const intensity = finite(event.intensity ?? 2.5, id + ' intensity', 0);
      const attack = finite(event.attack ?? .08, id + ' attack', 0, 1);
      if (typeof color !== 'string' || !/^#[\da-f]{6}$/i.test(color))
        throw new TypeError('Lightning ' + id + ' needs a #rrggbb color');
      const site = Object.freeze(at.slice());
      const marker = Object.freeze({ id, type: 'lightning', time, duration, at: site, ...(cue === undefined ? {} : { cue }) });
      const rgb = parseInt(color.slice(1), 16);
      const tint = [0, 1, 2].map(i => channel(rgb, i));
      return { marker, end, radius, falloff, intensity, attack, tint };
    }).sort((a, b) => a.marker.time - b.marker.time);
    const markers = Object.freeze(flashes.map(flash => flash.marker));

    function eventsBetween(from, to) {
      finite(from, 'cue range start');
      finite(to, 'cue range end');
      return markers.filter(event => I.inRange(event.time,from,to));
    }

    function frame(time) {
      finite(time, 'sample time');
      const active = [];
      let step = Infinity;
      for (const flash of flashes) {
        if (flash.marker.time > time) break;
        if (time >= flash.end || !flash.intensity) continue;
        const envelope=I.flash(time,flash.marker.time,flash.marker.duration,flash.attack);
        if(envelope>0){
          active.push({...flash,energy:I.multiply(envelope,flash.intensity)});
          step=Math.min(step,I.stepSize(flash.radius));
        }
      }
      if(!active.length)return null;
      // Keep V8's three-argument hypot for exact shell membership.
      function light(x,y,z,normal){
        let rgb;
        for(const f of active){
          const delta=I.delta(point(f.marker.at),{x,y,z});
          const distance=Math.hypot(...xyz(delta));
          if(distance>=f.radius)continue;
          const face=normal&&distance>0?I.facing(delta,point(normal),distance):1;
          const gain=I.gain(f.energy,distance,f.radius,f.falloff,face);
          rgb??=[0,0,0];
          for(let c=0;c<3;c++)rgb[c]=I.illuminate(rgb[c],f.tint[c],gain,false);
        }
        return rgb;
      }
      function sky(origin,direction,out){
        const [ox,oy,oz]=origin,[dx,dy,dz]=direction;
        const ray={x:dx,y:dy,z:dz};
        for(const f of active){
          const d=I.delta(point(f.marker.at),{x:ox,y:oy,z:oz});
          const along=I.dot(d,ray);
          if(along<=0)continue;
          const distance=Math.hypot(...xyz(I.perpendicular(d,ray,along)));
          if(distance>=f.radius)continue;
          const gain=I.halo(f.energy,f.radius,along,distance,f.falloff);
          for(let c=0;c<3;c++)out[c]=I.illuminate(out[c],f.tint[c],gain,true);
        }
        return out;
      }
      return { light, sky, step };
    }
    return Object.freeze({ [brand]: true, markers, eventsBetween, frame });
  }

  function settings(authored, override) {
    const source = override === true ? authored : override ?? authored;
    return !source ? null : compile(source);
  }

  return {compile,settings};
}
