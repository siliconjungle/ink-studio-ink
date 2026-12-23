import {integer as int,all} from './portgraph-abi.mjs';
import {plain as record,keyTracks} from './portgraph-tracks.mjs';
import {native,pair,timeServices} from './portgraph-exact.mjs';
import {transforms} from './portgraph-transforms.mjs';
import {visualSample} from './portgraph-visual.mjs';

const range=(n,a,b)=>Number.isFinite(n)&&n>=a&&n<=b;
const vector=(v,n)=>Array.isArray(v)&&v.length===n&&all(v,k=>range(k,-1e6,1e6));
export function installTimeline({ink,provide,load}) {
  const K=Object.fromEntries(Object.entries(ink('portgraph_timeline')).filter(([key])=>key.startsWith('graph_'))
    .map(([key,fn])=>[key.slice(6),fn]));
  const expose=(name,fn,partial=false)=>provide('KIT.procedural.animationGraph.'+name,fn,{partial});
  const operation=(name,kind,fn,partial=false)=>provide('KIT.procedural.graph.operations.anim%2E'+name+'.'+kind,fn,{partial});
  const {create,track,cueTrack,orientation}=keyTracks(K);
  provide('KIT.anim.keyframeTrack.create',create,{partial:false});
  provide('KIT.anim.keyframeTrack.orientation',orientation,{partial:false});
  const T=timeServices(load);
  const validRate = rate => rate === 0 || range(rate, 1e-5, 1e5);
  function compileCues(cues,phase,rate,delay) {
    function authoredTime(value) {
      const point=T.read(value);
      if (!range(T.seconds(point),-1e9,1e9)) throw new RangeError('Layer clock cue or phase exceeds its time budget');
      return native(point);
    }
    if (!Array.isArray(cues) || cues.length>4096) throw new RangeError('Expected up to 4096 layer clock cues');
    const rows=Array.from(cues,cue=>{
      if (!record(cue)||Object.keys(cue).some(key=>!['time','rate','seek'].includes(key)) ||
          (cue.rate===undefined&&cue.seek===undefined)||(cue.rate!==undefined&&!validRate(cue.rate)))
        throw new TypeError('Layer clock cues need a time and a valid rate or seek');
      const {time,rate,seek}=cue;
      return {at:authoredTime(time),rate:rate===undefined?delay:native(T.read(rate)),change:rate!==undefined,
        seek:seek===undefined||seek==='parent'?delay:authoredTime(seek),jump:seek!==undefined,parent:seek==='parent'};
    });
    const first={at:delay,rate:native(rate),phase:authoredTime(phase),cut:0};
    let prior=first;
    const segments=K.timeOrder(rows.map(row=>row.at)).map((id,i)=>{
      const {segment,duplicate,roundPhase}=K.segment(prior,delay,rows[id],i);
      if(duplicate)throw new RangeError('Layer clock cue times must be unique');
      // Unrelated timebases may exceed the public schedule precision limit.
      if(roundPhase)segment.phase=native(T.read(T.seconds(pair(segment.phase))));
      prior=segment;
      return segment;
    });
    return {first,segments};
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

    const source=native(T.read(start)),stop=native(exactEnd??T.read(end)),delayTime=native(T.read(delay));
    const {first,segments}=compileCues(cues===undefined?[]:cues,phase===undefined?0:phase,exactRate??T.read(rate),delayTime);
    const schedule=K.schedule(source,stop,first,mode,reverse);
    return (time,exact=T.read(time))=>{
      const {value,progress,direction,active,cut}=K.at(schedule,segments,native(exact));
      return {value:T.seconds(pair(value)),progress:T.seconds(pair(progress)),direction,active,cut};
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
          const plan=K.sequence(parentSequence!==sequence,segment??-1,cut,sequence!==undefined);
          if (plan.replace) {
            localSequence = plan.local ? Object.freeze({}) : sequence;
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
  });
  operation('stagger', 'run', function ({ count, options }, { time, take }) {
        return stagger(options.time ?? time, { ...options, count }, exactStart(take, options.time));
  });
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
  });
  operation('retime','specialize',groupOp);
  operation('visualSample','instantiate',visualSample(K,T,frameIndex));
  // Identity and enumerable keys belong to the host object ABI. Walk only
  // compatible records, preserving the reference shortcut for shared keys.
  function equal(a,b){
    const same=a===b,left=a!==null&&typeof a==='object',right=b!==null&&typeof b==='object';
    const arrays=Array.isArray(a)===Array.isArray(b),inspect=!same&&left&&right&&arrays;
    const keys=inspect?Object.keys(a):[];
    const step=K.cueIdentity({same,left,right,arrays,a:keys.length,b:inspect?Object.keys(b).length:0});
    return step===1||step===2&&keys.every(key=>Object.hasOwn(b,key)&&equal(a[key],b[key]));
  }
  operation('cueTrack','instantiate',()=>{
    let prior,lane;
    return (inputs,{time})=>{
      const same=prior&&inputs.duration===prior.duration;
      const named=!!same&&equal(inputs.cues,prior.cues);
      if (!K.cueCache(!!same,named,named&&equal(inputs.keys,prior.keys))) {
        lane=cueTrack(inputs);
        prior=inputs;
      }
      return {value:lane.sample(time)};
    };
  });
  for(const [name,fn] of Object.entries({clock,compileClock,stagger,frameIndex}))expose(name,fn);
  expose('track',track);
  expose('cueTrack',cueTrack);
  transforms(K,orientation,operation,expose);
}
