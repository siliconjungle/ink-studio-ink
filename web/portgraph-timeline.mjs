import {integer as int,all} from './portgraph-abi.mjs';
import {plain as record,keyTracks} from './portgraph-tracks.mjs';
import {mediaTimecode} from './portmedia-time.mjs';
import {transforms} from './portgraph-transforms.mjs';

const range=(n,a,b)=>Number.isFinite(n)&&n>=a&&n<=b;
const vector=(v,n)=>Array.isArray(v)&&v.length===n&&all(v,k=>range(k,-1e6,1e6));
export function installTimeline({ink,provide,load}) {
  const K=Object.fromEntries(Object.entries(ink('portgraph_timeline')).filter(([key])=>key.startsWith('graph_'))
    .map(([key,fn])=>[key.slice(6),fn]));
  const expose=(name,fn,partial=false)=>provide('KIT.procedural.animationGraph.'+name,fn,{partial});
  const operation=(name,kind,fn,partial=false)=>provide('KIT.procedural.graph.operations.anim%2E'+name+'.'+kind,fn,{partial});
  const {track,cueTrack,orientation}=keyTracks(K);
  // Exact cue arithmetic stays in the BigInt timecode adapter. Only issued
  // take frames require the linked Studio frame registry.
  const T=mediaTimecode(K,load);
  const validRate = rate => rate === 0 || range(rate, 1e-5, 1e5);
  const zero = T.read(0);
  const max = (a, b) => T.compare(a, b) < 0 ? b : a;

  // Each segment stores its source position at the cue, so holds, seeks and
  // rate changes have the same result in playback and in a direct seek.
  function compileCues(cues, phase, rate, delay) {
    function authoredTime(value) {
      const point = T.read(value);
      if (!range(T.seconds(point), -1e9, 1e9)) throw new RangeError('Layer clock cue or phase exceeds its time budget');
      return point;
    }
    if (!Array.isArray(cues) || cues.length > 4096) throw new RangeError('Expected up to 4096 layer clock cues');
    const rows = Array.from(cues, cue => {
      if (!record(cue) || Object.keys(cue).some(key => !['time', 'rate', 'seek'].includes(key)) ||
          (cue.rate === undefined && cue.seek === undefined) || (cue.rate !== undefined && !validRate(cue.rate)))
        throw new TypeError('Layer clock cues need a time and a valid rate or seek');
      const { time, rate, seek } = cue;
      return { at: authoredTime(time), rate: rate === undefined ? undefined : T.read(rate),
        seek: seek === 'parent' ? 'parent' : seek === undefined ? undefined : authoredTime(seek) };
    }).sort((a, b) => T.compare(a.at, b.at));
    const advance = (segment, time) =>
      T.add(segment.phase, T.mul(T.sub(max(time, delay), max(segment.at, delay)), segment.rate));
    const initial = { at: delay, phase: authoredTime(phase), rate, cut: 0 };
    let prior = initial;
    const segments = rows.map(({ at, rate, seek }, i) => {
      if (i && T.compare(at, prior.at) === 0) throw new RangeError('Layer clock cue times must be unique');
      const position = seek === 'parent' ? at : seek ?? advance(prior, at);
      // Keep unusual mixtures of unrelated timebases bounded. Cue comparisons remain exact.
      const phase = position[1] > (1n << 128n) ? T.read(T.seconds(position)) : position;
      prior = { at, phase, rate: rate ?? prior.rate, cut: seek === undefined ? prior.cut : i + 1 };
      return prior;
    });
    return time => {
      let low = 0, high = segments.length;
      while (low < high) {
        const middle = (low + high) >>> 1;
        if (T.compare(segments[middle].at, time) <= 0) low = middle + 1;
        else high = middle;
      }
      const segment = segments[low - 1] ?? initial;
      return { elapsed: advance(segment, time), cut: segment.cut };
    };
  }

  function compile(spanOptions = {}, { end: exactEnd, rate: exactRate } = {}) {
    const { range: span = [0, 1], rate = 1, delay = 0, reverse = false, mode = 'hold', phase, cues } = spanOptions;
    if (!vector(span, 2) || span[1] <= span[0] || !validRate(rate) || !range(delay, -1e6, 1e6) ||
        typeof reverse !== 'boolean' || !['hold', 'loop', 'pingpong'].includes(mode))
      throw new RangeError('Invalid animation clock range, delay, rate or playback');
    const [start, end] = span, duration = K.duration(start,end);
    if (phase === undefined && cues === undefined) return time => {
      if (!Number.isFinite(time)) throw new RangeError('Animation clock time must be finite');
      const elapsed=K.elapsed(time,delay,rate);
      if (!Number.isFinite(elapsed)) throw new RangeError('Animation clock overflows its playback range');
      return {...K.tick(start,duration,elapsed,mode,reverse,time>=delay),cut:0};
    };

    const source = T.read(start), spanTime = T.sub(exactEnd ?? T.read(end), source), delayTime = T.read(delay);
    const period = mode === 'pingpong' ? T.add(spanTime, spanTime) : spanTime;
    const schedule = compileCues(cues === undefined ? [] : cues, phase === undefined ? 0 : phase,
      exactRate ?? T.read(rate), delayTime);
    return (time, exact = T.read(time)) => {
      const { elapsed, cut } = schedule(exact);
      const within=T.compare(elapsed,spanTime)<=0;
      let amount = mode === 'hold' ? max(zero, T.compare(elapsed, spanTime) > 0 ? spanTime : elapsed)
        : T.sub(elapsed, T.mul(period, [T.roundDown(T.div(elapsed, period)), 1n]));
      const bounced=mode === 'pingpong' && T.compare(amount,spanTime)>=0;
      if (bounced) {
        amount = T.sub(period, amount);
      }
      if (reverse) amount=T.sub(spanTime,amount);
      return { value:T.seconds(T.add(source,amount)),progress:T.seconds(T.div(amount,spanTime)),
        ...K.status(mode,reverse,bounced,T.compare(exact,delayTime)>=0,within),cut };
    };
  }
  function publicSample({ cut, ...sample }) { return sample; }
  function compileClock(options, exact) {
    const at = compile(options, exact);
    return Object.freeze({
      sample(time) {
        if (Number.isFinite(time)) return publicSample(at(time));
        const exact = T.read(time);
        return publicSample(at(T.seconds(exact), exact));
      },
      forTake: take => publicSample(at(take.start, T.requireFrame(take).start))
    });
  }
  function clock(time, options) { return publicSample(compile(options)(time)); }
  function exactStart(take, override) {
    return take !== undefined && override == null ? T.requireFrame(take).start : undefined;
  }

  function stagger(time, { count, interval = .1, offset = 0, reverseOrder = false, ...timing } = {}, exact) {
    if (!int(count, 0, 8192) || !range(interval, 0, 1200) || !range(offset, 0, 1e6) || typeof reverseOrder !== 'boolean')
      throw new RangeError('Invalid animation stagger count, interval or order');
    if (count * (timing.cues?.length ?? 0) > 32768) throw new RangeError('Stagger exceeds its layer clock cue budget');
    const clocks = Array.from({ length: count }, (_, i) => {
      const delay = K.delayed(i,count,offset,timing.delay ?? 0,interval,reverseOrder);
      return publicSample(compile({ ...timing, delay })(time, exact));
    });
    return { value: clocks.map(entry => entry.value), clocks };
  }

  function frameIndex(length, time, { fps = 12, mode = 'hold', first = 0, end = length, ...timing } = {}, exact) {
    const rate = typeof fps === 'object' ? T.seconds(T.read(fps)) : fps;
    if (!int(length, 1, 8192) || !range(rate, .01, 1000) || !int(first, 0, length - 1) || !int(end, first + 1, length))
      throw new RangeError('Invalid raster frame range or rate');
    const authored = timing.phase !== undefined || timing.cues !== undefined || typeof fps === 'object';
    const exactEnd = authored ? T.div(T.read(K.duration(first,end)), T.read(fps)) : undefined;
    const sampled = compile({ ...timing, ...(authored && { phase: timing.phase === undefined ? 0 : timing.phase }),
      range: [0, K.frameEnd(first,end,rate)], mode }, { end: exactEnd })(time, exact);
    return {index:K.frameAt(sampled.value,sampled.direction,rate,first,end),time:sampled.value};
  }

  const options = { type: 'record', default: {} };
  function groupOp(spec, groups) {
    const group = Object.hasOwn(groups, spec.group) && groups[spec.group];
    if (!group?.instantiate || Object.hasOwn(group.inputs, 'timing'))
      throw new TypeError('anim.retime needs a reusable group without an input named timing');
    return { inputs: { ...group.inputs, timing: options }, outputs: group.outputs, time: true, system: group.system, workerGroup: true,
      instantiate() {
        const evaluate = group.instantiate();
        let priorTiming, at, parentSequence, localSequence, segment;
        const run = ({ timing, ...inputs }, { time, take, sequence, functionExecution, textureCache, ...ctx }, workers) => {
          if (timing !== priorTiming) { at = compile(timing); priorTiming = timing; }
          const { value, cut } = at(timing.time ?? time, exactStart(take, timing.time));
          if (parentSequence !== sequence || segment !== cut) {
            localSequence = sequence !== undefined && cut ? Object.freeze({}) : sequence;
            parentSequence = sequence;
            segment = cut;
          }
          const flow = functionExecution && { ...functionExecution, system: Object.freeze({ ...functionExecution.system, time: value }) };
          return evaluate(inputs, { ...ctx, time: value, sequence: localSequence, textureCache, functionExecution: flow }, workers);
        };
        run.clear = () => {
          priorTiming = parentSequence = localSequence = segment = undefined;
          evaluate.clear?.();
        };
        run.inspect = () => evaluate.inspect?.();
        return run;
      }
    };
  }

  operation('clock', 'instantiate', function () {
        let prior, at;
        return ({ options }, { time, take }) => {
          if (options !== prior) { at = compile(options); prior = options; }
          return publicSample(at(options.time ?? time, exactStart(take, options.time)));
        };
  }, true);
  operation('stagger', 'run', function ({ count, options }, { time, take }) {
        return stagger(options.time ?? time, { ...options, count }, exactStart(take, options.time));
  }, true);
  operation('keyframes', 'instantiate', function () {
        let compiled, priorKeys, priorChannels;
        return ({ channels, keys, options }, { time }) => {
          if (keys !== priorKeys || channels !== priorChannels) {
            compiled = track(channels, keys);
            priorKeys = keys;
            priorChannels = channels;
          }
          return { value: compiled.sample(options.time ?? time), duration: compiled.duration };
        };
  });
  operation('frame', 'run', function ({ frames, options }, { time, take }) {
        const sample = frameIndex(frames.length, options.time ?? time, options, exactStart(take, options.time));
        return { index: sample.index, time: sample.time, value: frames[sample.index] };
  }, true);
  operation('retime','specialize',groupOp,true);
  operation('cueTrack','instantiate',()=>{
    let prior,lane;
    return (inputs,{time})=>{
      const equal=load('KIT.world.data.equal');
      if (!prior || inputs.duration!==prior.duration || !equal(inputs.cues,prior.cues) || !equal(inputs.keys,prior.keys)) {
        lane=cueTrack(inputs);
        prior=inputs;
      }
      return {value:lane.sample(time)};
    };
  },true);
  for(const [name,fn] of Object.entries({clock,compileClock,stagger,frameIndex}))expose(name,fn,true);
  expose('track',track);
  expose('cueTrack',cueTrack);
  transforms(K,orientation,operation,expose);
}
