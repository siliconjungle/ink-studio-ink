import {all, integer, record} from './portgraph-abi.mjs';
import {numberValue} from './numeric-values.mjs';

export const plain = value => record(value) && [Object.prototype,null].includes(Object.getPrototypeOf(value));
export function keyTracks(K) {
  const check = (ok,message) => { if (!ok) throw new RangeError('Cue track: '+message); };
  const namedEase = name => typeof name === 'string' && K.easeName(name);
  const usableEase = ease => namedEase(ease) || Array.isArray(ease) && ease.length === 4 &&
    Array.from(ease).every((v,i) => Number.isFinite(v) && (i%2 ? Math.abs(v)<=16 : v>=0 && v<=1));
  const orientation = v => Array.isArray(v) && v.length === 9 && all(v,Number.isFinite) && K.orientation(v);
  function normalize(q) {
    if (q?.length !== 4 || !all(q,Number.isFinite)) throw new TypeError('Quaternion: expected four finite components');
    const values=Array.from(q);
    const n=numberValue(K.magnitude(values));
    if (!(n>1e-12 && Number.isFinite(n))) throw new TypeError('Quaternion: rotation must have nonzero finite norm');
    return K.unit(values);
  }
  function track(schema,keys) {
    if (!plain(schema) || !integer(Object.keys(schema).length,1,64) || !Array.isArray(keys) || !integer(keys.length,1,8192))
      throw new RangeError('Expected named channels and a bounded key array');
    return create(schema,keys);
  }
  function create(schema, input = []) {
    if (!record(schema) || !Array.isArray(input)) throw Error('Expected channel modes and a keyframe array');
    const entries = Object.entries(schema);
    if (!entries.length || entries.some(([name, mode]) => !name || typeof mode !== 'string' || !K.mode(mode)))
      throw Error('Invalid keyframe channel schema');
    const lengths = new Map();
    const snapshots = Array.from(input, key => {
      if (!record(key) || !Number.isFinite(key.time) || key.time < 0 || !record(key.value) ||
          Object.keys(key.value).length !== entries.length)
        throw Error('Each keyframe needs a nonnegative time and every channel');
      const ease = key.ease ?? 'smooth';
      if (!usableEase(ease)) throw Error('Unknown keyframe easing');
      const pairs = entries.map(([name, mode]) => {
        const value = Object.hasOwn(key.value, name) ? key.value[name] : undefined;
        if (mode === 'quaternion') return [name, Object.freeze(normalize(value))];
        if (mode === 'vector' || mode === 'orientation') {
          if (mode === 'orientation' && !orientation(value)) throw Error('Invalid orientation channel: ' + name);
          if (!Array.isArray(value) || !value.length || !Array.from(value).every(Number.isFinite) ||
              (lengths.has(name) && lengths.get(name) !== value.length))
            throw Error('Invalid vector channel: ' + name);
          lengths.set(name, value.length);
          return [name, Object.freeze(value.slice())];
        }
        if (!Number.isFinite(value) || (mode === 'positive' && value <= 0))
          throw Error('Invalid keyframe channel: ' + name);
        return [name, value];
      });
      return Object.freeze({ time: key.time, value: Object.freeze(Object.fromEntries(pairs)),
        ease:Array.isArray(ease) ? Object.freeze(ease.slice()) : ease });
    });
    const keys=K.keyOrder(snapshots.map(key=>key.time)).map(i=>snapshots[i]);
    if (keys.some((key, i) => i > 0 && keys[i - 1].time === key.time))
      throw Error('Keyframe times must be unique');

    const columns = entries.map(([name, mode]) => {
      const values = keys.map(key => key.value[name]);
      return { name, mode, values: mode === 'radians' ? K.unwrap(values) : values };
    });
    const times = keys.map(key => key.time);
    const duration = times.at(-1) ?? 0;
    function sample(time) {
      if (!Number.isFinite(time)) throw Error('Sample time must be finite');
      if (!keys.length) return null;
      const {a:low, b:high, progress} = K.interval(times, time);
      const ease = keys[low].ease;
      const u = progress === 0 || progress === 1 ? progress :
        Array.isArray(ease) ? K.cubic(ease, progress) : K.ease(progress, ease);
      return Object.fromEntries(columns.map(({name, mode, values}) => {
        const start = values[low], end = values[high];
        if (mode === 'quaternion') return [name, K.slerp(start, end, u)];
        if (mode === 'vector') return [name, K.mix(start, end, u).map(numberValue)];
        if (mode === 'orientation') return [name, K.pose(start, end, u).slice()];
        return [name, numberValue(K.scalarValue(start, end, u, mode === 'positive'))];
      }));
    }
    return Object.freeze({ keys: Object.freeze(keys), duration, sample });
  }

  function cueTrack({ cues, keys, duration }) {
    check(plain(cues) && Object.keys(cues).length <= 64, 'expected a bounded table of named cue times');
    check(Number.isFinite(duration) && duration > 0 && duration <= 600, 'duration must be in (0, 600] seconds');
    check(Object.values(cues).every(time => Number.isFinite(time) && time >= 0 && time <= duration),
      'cue times must be within the clip');
    check(Array.isArray(keys) && keys.length > 0 && keys.length <= 128, 'expected one to 128 keys');
    const resolved = Array.from(keys, key => {
      check(plain(key) && Object.keys(key).every(name=>['at','cue','offset','value','ease'].includes(name)),
        'a key needs an absolute time or a cue and optional offset');
      const { at, cue, offset=0, value, ease='smooth' } = key;
      check(Number.isFinite(value) && namedEase(ease), 'key value or ease is invalid');
      check(cue === undefined ? Number.isFinite(at) && key.offset === undefined :
        at === undefined && typeof cue === 'string' && Object.hasOwn(cues,cue) && Number.isFinite(offset),
      'a key needs an absolute time or an existing cue and optional offset');
      const {time,valid} = K.cue(cue === undefined ? at : cues[cue], offset, duration);
      check(valid, 'key falls outside the clip');
      return {time, value:{level:value}, ease};
    });
    check(resolved.every((key,i)=>!i || K.ordered(resolved[i-1].time,key.time)),
      'resolved key times must increase in lane order');
    const track = create({ level:'number' },resolved);
    return Object.freeze({
      keys:track.keys,
      sample:time=>track.sample(time).level
    });
  }

  return {create,track,cueTrack,orientation};
}
