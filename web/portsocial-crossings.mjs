// Host cache, checkpoint and causal reference ABI from pu185-world-signal-crossings.
import {numberValue as num} from './numeric-values.mjs';

export function crossings(I,K){
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  function check(ok,message){if(!ok)throw Error(message);}
  const maxTaps = 1025, maxSourceSlots = 16384, maxTotalSlots = 262144;
  const strideOf=({every,substeps},subdivision)=>num(I.stride({every:+every,substeps:+substeps},+subdivision));

  function compile(edge,schedule,source,target,combinational,filters) {
    const {sample,delay=0,to,filter} = edge, {subdivision,rates,chunks} = schedule;
    check(!chunks?.managed.has(source) && !chunks?.managed.has(target),
      'Sampling '+sample+' needs fixed schedules on '+to);
    check(Number.isFinite(delay) && delay>=0 && delay<=3600 &&
      (sample==='fractional-delay' ? edge.delay!==undefined : Number.isSafeInteger(delay)), 'Invalid connection delay for '+to);
    const sourceStride = strideOf(rates[source],subdivision), targetStride = strideOf(rates[target],subdivision);
    const {offset,immediate}=I.offset(delay,subdivision,sourceStride,sample==='fractional-delay');
    let coefficients,taps,cutoff;
    if (sample==='fractional-delay') {
      check(offset>0 && (!immediate || combinational && I.aligned(sourceStride,targetStride,offset)),
        'Fractional delay needs available bracketing samples for '+to+
        ' (use at least one source interval or an aligned combinational source)');
    }
    if (sample==='decimate') {
      const {ratio,taps:defaultTaps}=I.spec(sourceStride,targetStride);
      check(ratio>1, 'Decimation needs a slower consumer for '+to);
      check(filter===undefined || record(filter) && Object.keys(filter).every(key=>['taps','cutoff'].includes(key)),
        'Invalid decimation filter for '+to);
      taps = filter?.taps === undefined ? defaultTaps : filter.taps;
      cutoff = filter?.cutoff === undefined ? 0.8 : filter.cutoff;
      check(Number.isSafeInteger(taps) && taps%2===1 && taps>=Math.max(7,4*ratio) && taps<=maxTaps &&
        Number.isFinite(cutoff) && cutoff>0 && cutoff<1,
      'Decimation filter needs odd taps covering at least four rate ratios (up to '+maxTaps+
        ') and a cutoff between zero and the receiving Nyquist for '+to);
      coefficients = filters.get(ratio,taps,cutoff,to);
    }
    const {slots,whole,fraction,latencyTicks}=I.layout(offset,sourceStride,subdivision,taps??1);
    check(slots<=maxSourceSlots,'Signal history exceeds '+maxSourceSlots+' samples for '+to);
    return Object.freeze({sourceStride,targetStride,slots,whole,fraction,coefficients,immediate,latencyTicks,
      ...(taps!==undefined && {taps,cutoff})});
  }

  function filterBank() {
    const saved = new Map();
    let used = 0;
    return {get(ratio,taps,cutoff,to) {
      const key = ratio+'/'+taps+'/'+cutoff;
      if (saved.has(key)) return saved.get(key);
      check(used+taps<=maxTotalSlots,'Combined decimation coefficients exceed '+maxTotalSlots+' taps');
      const result=I.coefficients(+ratio,+taps,+cutoff,Math.max(0,Math.trunc(+taps)||0));
      check(result.valid,'Invalid decimation cutoff for '+to);
      const coefficients=Object.freeze(result.weights.map(num));
      saved.set(key,coefficients);
      used+=taps;
      return coefficients;
    }};
  }

  function describe(edge) {
    const {crossing:{sourceStride,targetStride,slots,latencyTicks,taps,cutoff}} = edge;
    const data={sourceStride,targetStride,slots,latencyTicks};
    const summary=Object.values(data).every(Number.isFinite)?I.describe(data):
      {sourceStride,targetStride,historySlots:slots,latencyTicks};
    return {...summary,...(taps!==undefined&&{taps,cutoff})};
  }

  function bind(incoming,ports,subdivision) {
    const sources = new Map();
    for (const edge of incoming.values()) {
      if (!edge.crossing) continue;
      const {sourceStride,slots} = edge.crossing, type = ports.outputs[edge.from].type;
      const existing = sources.get(edge.from);
      sources.set(edge.from,{sourceStride,type,capacity:I.capacity(existing?.capacity??0,slots)});
    }
    if (!sources.size) return null;
    const capacity = num(I.total(Array.from(sources.values(),row=>row.capacity)));
    check(capacity<=maxTotalSlots,'Combined signal histories exceed '+maxTotalSlots+' samples');

    function seed(outputs,causes) {
      return K.procedural.data.freeze(Object.fromEntries(Array.from(sources.keys(),port=>[port,{
        initial:outputs[port],values:[],...(causes && {initialCause:causes[port],causes:[]})
      }])));
    }
    function validate(saved,parse,tick,causal) {
      check(record(saved) && Object.keys(saved).length===sources.size,'Malformed rate-crossing history');
      for (const [port,{sourceStride,capacity}] of sources) {
        const row = saved[port], length = I.savedLength(capacity,tick,subdivision,sourceStride);
        check(record(row) && Array.isArray(row.values) && row.values.length===length &&
          (causal ? Array.isArray(row.causes) && row.causes.length===length &&
            K.world.causality.savedReference(row.initialCause,0) &&
            row.causes.every(ref=>K.world.causality.savedReference(ref,tick)) :
            row.causes===undefined && row.initialCause===undefined),
        'Invalid saved rate-crossing history for '+port);
        parse(ports.outputs[port],row.initial,port);
        for (const value of row.values) parse(ports.outputs[port],value,port);
      }
    }

    function begin(saved,at,causal) {
      const rows = new Map(Array.from(sources,([port,{sourceStride,type,capacity}])=>{
        const before = saved[port], first = I.firstIndex(at,subdivision,sourceStride,before.values.length);
        return [port,{first,type,capacity,initial:before.initial,values:before.values.slice(),
          ...(causal && {initialCause:before.initialCause,causes:before.causes.slice()})}];
      }));
      function publish(port,value) {
        const row = rows.get(port);
        if (!row) return;
        row.values.push(value);
        if (causal) row.causes.push(causal.publication(port));
      }
      function sample(edge,phase,trace) {
        const row = rows.get(edge.from), {sourceStride,whole,fraction,coefficients} = edge.crossing;
        const pos=I.position(+phase,+whole,+sourceStride,+fraction);
        const index=num(pos.index),weight=num(pos.weight);
        const parents = trace ? new Set() : undefined;
        function read(i) {
          const offset = i-row.first;
          if (i<=0) {
            parents?.add(row.initialCause);
            return row.initial;
          }
          check(offset>=0 && offset<row.values.length,'Rate-crossing sample is outside the retained history');
          if (parents) parents.add(row.causes[offset]);
          return row.values[offset];
        }
        const scalar=row.type==='number';
        const pack=value=>scalar?[value]:Array.from(value);
        function unpack(raw){
          const values=raw.map(num);
          check(values.every(Number.isFinite),'Simulation numeric buffer overflow');
          return scalar?values[0]:values;
        }
        function filtered(i) {
          if (!coefficients) return read(i);
          let result=scalar?0:row.type==='vec3'?[0,0,0]:[];
          for(const tap of I.reads(i,coefficients)){
            result=unpack(I.accumulate(pack(result),pack(read(tap.index)),tap.gain));
          }
          return result;
        }
        const a=filtered(index);
        const value=weight===0?a:unpack(I.blend(pack(a),pack(filtered(index+1)),weight));
        return {value,...(parents && {parents:[...parents]})};
      }
      function finish() {
        return Object.fromEntries(Array.from(rows,([port,row])=>[port,{
          initial:row.initial,values:row.values.slice(-row.capacity),
          ...(causal && {initialCause:row.initialCause,causes:row.causes.slice(-row.capacity)})
        }]));
      }
      return {publish,sample,finish};
    }

    return {seed,validate,begin,capacity};
  }

  return {compile,filterBank,describe,bind};
}
