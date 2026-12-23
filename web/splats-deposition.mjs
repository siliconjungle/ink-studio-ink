// Snapshot lifetime and public validation from KIT.deposition.
import {xyz} from './geometry-values.mjs';
const pack=([x,y,z],fallback=0)=>({x,y,z:z??fallback});
export function installDeposition({ink,load,provide}){
  const I=ink('splats_deposition');
  const finite = Number.isFinite;
  const MAX_TIME = 1e6;
  const MAX_SAMPLES = 1 << 20;
  const record = value => value != null && Object.getPrototypeOf(value) === Object.prototype;
  const vector = (value, length) => Array.isArray(value) && value.length === length && Array.from(value).every(finite);
  const integer = (value, min, max) => Number.isSafeInteger(value) && value >= min && value <= max;
  const number = (value, min, max) => finite(value) && value >= min && value <= max;
  const check = (ok, message) => { if (!ok) throw new RangeError('Deposition: ' + message); };

  function create({ bounds, counts, channels, stamps = [], strokes = [],
    maxDeposits = 16384, maxWork = 32000000 } = {}) {
    const dimensions = counts?.length;
    check([2, 3].includes(dimensions) && vector(counts, dimensions) &&
      counts.every(count => integer(count, 1, 1024)), 'expected two or three grid counts');
    counts = Object.freeze(counts.slice());
    const { min, max } = bounds ?? {};
    check(vector(min, dimensions) && vector(max, dimensions) && min.every((lo, axis) =>
      Math.abs(lo) <= 1e6 && Math.abs(max[axis]) <= 1e6 && max[axis] - lo >= 1e-6),
    'grid bounds need finite increasing coordinates');
    const box = Object.freeze({ min: Object.freeze(min.slice()), max: Object.freeze(max.slice()) });
    const grid=I.grid(pack(min),pack(max),pack(counts,1),dimensions===3);
    const {size,minimum:minimumSigma}=grid;

    check(record(channels) && integer(Object.keys(channels).length, 1, 12), 'expected 1–12 named channels');
    const entries = Object.entries(channels);
    const settings = entries.map(([name, spec]) => {
      check(/^[\w-]+$/.test(name) && record(spec) && Object.keys(spec).every(key => ['decay', 'diffusion'].includes(key)),
        'channels need a name and decay or diffusion settings');
      const { decay = 0, diffusion = 0 } = spec;
      check(number(decay, 0, 1000) && number(diffusion, 0, 1e6), 'decay and diffusion must be nonnegative and bounded');
      return { decay, diffusion };
    });
    const names = Object.freeze(entries.map(([name]) => name));
    const indices = new Map(names.map((name, i) => [name, i]));
    check(size * names.length <= MAX_SAMPLES && integer(maxDeposits, 1, 65536) &&
      integer(maxWork, 1, 128000000), 'grid or work budget is out of range');

    let events = [], revision = 0, previous, retainedFrom = -MAX_TIME;
    const inside = point => vector(point, dimensions) &&
      point.every((value, axis) => value >= box.min[axis] && value <= box.max[axis]);
    const validPoint = point => vector(point, dimensions) && point.every(value => Math.abs(value) <= 1e6);
    const validTime = time => number(time, retainedFrom, MAX_TIME);

    function brush({ sigma = Math.max(.1, minimumSigma), lifetime = Infinity, values } = {}) {
      check(number(sigma, minimumSigma, 2e6), 'sigma must be at least one quarter of the largest cell spacing');
      check(lifetime === Infinity || number(lifetime, 1e-6, 2 * MAX_TIME), 'lifetime must be positive');
      check(record(values) && Object.keys(values).length > 0, 'a brush needs channel values');
      const writes = Object.entries(values).map(([name, value]) => {
        const index = indices.get(name);
        check(index !== undefined && number(value, -1e6, 1e6), 'unknown channel or invalid value: ' + name);
        return {index,amount:value,...settings[index]};
      });
      return { sigma, lifetime, writes };
    }

    function invalidate() {
      revision++;
      previous = undefined;
    }

    function append(pending) {
      check(events.length + pending.length <= maxDeposits, 'deposit budget exceeded');
      for (const event of pending) events.push(event);
      invalidate();
    }

    function stamp({ at, time = 0, ...options } = {}) {
      check(validPoint(at) && validTime(time), 'stamp needs finite coordinates and an available time');
      append([{ at: pack(at), time, ...brush(options), duration: 1 }]);
    }

    function stroke({ keys, interval = .05, ...options } = {}) {
      const paint = brush(options);
      check(number(interval, .001, 1e4) && Array.isArray(keys) && integer(keys.length, 2, maxDeposits + 1) &&
        Array.from(keys).every((key, i) => Array.isArray(key) && validTime(key[0]) &&
          validPoint(key.slice(1)) && (!i || key[0] > keys[i - 1][0])),
      'stroke needs increasing [time, ...coordinates] keys and a positive interval');

      const pending = [];
      for (let i = 1; i < keys.length; i++) {
        const [start, ...from] = keys[i - 1], [end, ...to] = keys[i];
        const samples=I.stroke(pack(from),pack(to),start,end,interval,paint.sigma,maxDeposits-events.length-pending.length);
        check(samples.length,'deposit budget exceeded by stroke');
        for(const sample of samples)pending.push({...paint,...sample});
      }
      append(pending);
    }

    const read=(values,p)=>I.read(grid,values,pack(p));
    function capture(time){
      const {values,work}=I.capture(grid,events,time,names.length,maxWork);
      check(work<=maxWork,'frame work budget exceeded');
      return names.map((_,i)=>values.slice(i*size,(i+1)*size));
    }

    function frame(time) {
      check(validTime(time), 'requested time is unavailable');
      if (previous?.time === time) return previous;
      const buffers = capture(time), pickTables = new Map();
      function sample(name, ...point) {
        const index = indices.get(name);
        return index === undefined || !inside(point) ? 0 : read(buffers[index], point);
      }

      function source(name, { bounds: worldBounds, project, units = null } = {}) {
        const channel = indices.get(name);
        check(channel !== undefined && (dimensions === 3 ?
          project === undefined && worldBounds === undefined : worldBounds && typeof project === 'function'),
        'a chart source needs XYZ bounds and a projection; a volume already has XYZ bounds');
        return load('KIT.fieldViews.source')({ type: 'number', units, bounds: worldBounds ?? box, sample(x, y, z) {
          const point = project ? project([x, y, z]) : [x, y, z];
          return inside(point) ? read(buffers[channel], point) : null;
        } });
      }

      function pick(name, random, { threshold = 0 } = {}) {
        const channel = indices.get(name);
        check(channel !== undefined && typeof random === 'function' && finite(threshold) && threshold >= 0,
          'pick needs a known channel, random function and nonnegative threshold');
        const data = buffers[channel];
        let table = pickTables.get(channel);
        if (table?.threshold !== threshold) {
          table=I.table(data,threshold);
          pickTables.set(channel, table);
        }
        if (!table.total) return null;
        const fraction = random();
        check(number(fraction, 0, 1) && fraction < 1, 'random values need to be in [0, 1)');
        const hit=I.pick(grid,table,fraction);
        return {at:xyz(hit.at).slice(0,dimensions),value:data[hit.index]};
      }

      previous = Object.freeze({ time, bounds: box, counts, sample, source, pick,
        data: name => indices.has(name)?Float32Array.from(buffers[indices.get(name)]):undefined
      });
      return previous;
    }

    function prune(time) {
      check(validTime(time), 'retention cutoff must advance within the supported time range');
      if (time === retainedFrom) return 0;
      const count = events.length;
      retainedFrom = time;
      const keep=I.retained(events,time);
      events=events.filter((e,i)=>keep[i]);
      invalidate();
      return count - events.length;
    }

    check(Array.isArray(stamps) && Array.isArray(strokes) && stamps.length + strokes.length <= maxDeposits,
      'expected bounded lists of stamps and strokes');
    for (const item of stamps) stamp(item);
    for (const item of strokes) stroke(item);

    return Object.freeze({ dimensions, bounds: box, counts, channels: names, stamp, stroke, frame, prune,
      get revision() { return revision; },
      get depositCount() { return events.length; },
      clear() {
        events = [];
        retainedFrom = -MAX_TIME;
        invalidate();
      }
    });
  }

  provide('KIT.deposition.create',create);
}
