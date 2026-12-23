// Creator callbacks, registry publication, typed-array storage and snapshot
// encoding stay on the host. Runtime state and sample decisions are in Ink.
export function kernelSessions(I,load,original){
  const native=()=>original('KIT.world.kernels');
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const id=name=>typeof name==='string'&&I.id(name);
  const equal=(a,b)=>load('KIT.world.data.equal')(a,b);
  const clone=x=>load('KIT.procedural.data.clone')(x);
  const freeze=x=>load('KIT.procedural.data.freeze')(x);
  const num=n=>typeof n==='number'?n:NaN;
  const draw=(text,seed)=>I.random(Array.from({length:text.length},(_,i)=>text.charCodeAt(i)),seed);
  const format = 'ink-studio/kernel-state', version = 1;
  const maxBytes = 8 * 1024 * 1024, maxBlockSize = 65536;
  const types = {number:'number', bool:'boolean', vec3:'vec3', record:'record', event:'array'};
  const defaults = {number:0, bool:false, vec3:[0,0,0], record:{}, event:[]};
  const arrays = {Int8Array,Uint8Array,Uint8ClampedArray,Int16Array,Uint16Array,Int32Array,Uint32Array,Float32Array,Float64Array};
  const littleEndian = new Uint8Array(Uint16Array.of(1).buffer)[0] === 1;
  const kernels = new Map(), operations = new Map(), processors = new WeakMap();
  const storageType = value => ArrayBuffer.isView(value) && Object.prototype.toString.call(value).slice(8,-1);
  const isFloat = type => type === 'Float32Array' || type === 'Float64Array';
  const keys = (value, allowed) => record(value) && Object.keys(value).every(key => allowed.includes(key));

  function layout(buffers) {
    check(record(buffers) && Object.keys(buffers).length <= 64, 'Kernel snapshot needs named typed buffers');
    let bytes = 0;
    const result = Object.fromEntries(Object.entries(buffers).map(([name, value]) => {
      const type = storageType(value);
      check(id(name) && own(arrays,type), 'Invalid typed kernel buffer ' + name);
      bytes += value.byteLength;
      return [name,{type,length:value.length}];
    }));
    check(bytes <= maxBytes, 'Kernel snapshot exceeds its typed buffer budget');
    return result;
  }

  function swap(bytes, stride) {
    if (!littleEndian && stride > 1) {
      for (let i=0; i<bytes.length; i+=stride) bytes.subarray(i,i+stride).reverse();
    }
    return bytes;
  }

  function pack(array, type) {
    check(!isFloat(type) || array.every(Number.isFinite), 'Kernel float buffers must be finite');
    const view = new Uint8Array(array.buffer,array.byteOffset,array.byteLength);
    const bytes = littleEndian ? view : swap(view.slice(),array.BYTES_PER_ELEMENT);
    let binary = '';
    for (let i=0; i<bytes.length; i+=8192) binary += String.fromCharCode(...bytes.subarray(i,i+8192));
    return btoa(binary);
  }

  function values(schema, source, requireAll) {
    check(record(source) && Object.keys(source).every(key => own(schema,key)), 'Unknown or malformed kernel port value');
    return freeze(Object.fromEntries(Object.entries(schema).map(([name, spec]) => {
      const present = own(source,name), value = present ? source[name] : spec.default;
      check((!requireAll || present) && load('KIT.procedural.graphTypes.validator')(types[spec.type])(value),
        'Invalid or missing kernel port value ' + name);
      return [name,clone(value)];
    })));
  }

  // Studio owns the original provider registry. Operators registered through
  // this bridge also retain their normalized creator hooks for Ink sessions.
  function prepare(kind,revision,config={},options={}){
    const spec=kernels.get(kind)?.get(revision);
    if(!spec)return native().prepare(kind,revision,config,options);
    const {id:instance='solver',seed=1,dt=1/60,clock}=options;
    check(record(config)&&id(instance)&&I.settings(num(seed),num(dt)),'Invalid kernel configuration or fixed timestep');
    const settings = freeze({config:clone(config),id:instance,seed,dt});
    const processing=spec.processing ? load('KIT.world.kernelProcessing.create')(spec,settings,{arrays,clock,maxStateBytes:maxBytes}) : undefined;
    function runPrepared(count,input) {
      Object.assign(processing.input,input);
      const status=processing.process(count);
      check(I.ready(status),'Prepared kernel '+status+' exceeded');
      return processing.output;
    }
    const kernel = processing ? {
      reset(){ processing.reset(); return processing.output; },
      advance(context){ check(context.dt===dt && context.tick===I.next(processing.position()),'Prepared kernel needs its fixed sample clock');
        return runPrepared(1,context.input); },
      advanceBlock({start,end,input}){
        check(start===processing.position(),'Prepared block needs its fixed sample clock');
        return runPrepared(I.samples(start,end),input);
      },
      snapshot:()=>({buffers:processing.state})
    } : spec.prepare(settings.config,{id:instance,seed,dt});
    check(record(kernel) && ['advance','reset','snapshot'].every(key => typeof kernel[key] === 'function') &&
      (processing || typeof kernel.restore==='function'),
      'Kernel prepare must return advance, reset, snapshot and restore');
    check(!spec.block || typeof kernel.advanceBlock === 'function', 'Block kernel prepare must return advanceBlock');
    const reactive = Object.values(spec.inputs).some(port=>port.timing==='split');
    check(!reactive || typeof kernel.react==='function','Timed kernel inputs need a react hook');
    let current, shape, dirty=false;

    function state(outputs, steps) {
      const snap = kernel.snapshot();
      check(keys(snap,['buffers','data']), 'Kernel snapshot needs buffers and optional JSON data');
      const actual = layout(snap.buffers);
      check(shape === undefined || equal(shape,actual), 'Kernel snapshot changed its typed buffer layout');
      shape ??= freeze(actual);
      const buffers = Object.fromEntries(Object.entries(shape).map(([name,{type,length}]) =>
        [name,{type,length,base64:pack(snap.buffers[name],type)}]));
      return freeze({format,version,kind,revision,settings,steps,outputs,buffers,
        ...(snap.data !== undefined && {data:clone(snap.data)})});
    }

    function decode(saved) {
      check(saved?.format === format && saved.version === version && saved.kind === kind &&
        saved.revision === revision && equal(saved.settings,settings) &&
        Number.isSafeInteger(saved.steps) && saved.steps >= 0 && record(saved.buffers) &&
        equal(Object.keys(saved.buffers).sort(),Object.keys(shape).sort()), 'Snapshot does not match this prepared kernel');
      const outputs = values(spec.outputs,saved.outputs,true);
      for(const [name,expected] of Object.entries(shape)){
        const row = saved.buffers[name];
        check(keys(row,['type','length','base64']) && row.type === expected.type && row.length === expected.length,
          'Invalid kernel buffer layout for ' + name);
      }
      const buffers=load('KIT.world.kernels.inspectBuffers')(saved);
      return {outputs, payload:{buffers,...(saved.data !== undefined && {data:clone(saved.data)})}};
    }

    function snapshot() {
      if (processing && current && I.refreshed(dirty,current.steps,processing.position())) {
        current=state(values(spec.outputs,processing.output,true),processing.position());
        dirty=false;
      }
      return current;
    }
    function install(saved,{outputs,payload}) {
      if (processing) processing.install(payload.buffers,outputs,saved.steps);
      else kernel.restore(payload);
    }
    function transact(action) {
      const before = snapshot();
      try { return action(); }
      catch (error) {
        if (before) {
          try { install(before,decode(before)); }
          catch (cause) { throw Error('Kernel rollback failed after: ' + error.message,{cause}); }
        }
        throw error;
      }
    }

    function reset() {
      return transact(() => current = state(values(spec.outputs,kernel.reset(),true),0));
    }
    function advance(context = {}) {
      const steps = I.next(snapshot().steps), {tick = steps, time = I.time(num(tick),dt), dt:step = dt} = context;
      check(I.validClock(steps,num(tick),num(time),num(step)), 'Invalid kernel advance time');
      const input = values(spec.inputs,context.input ?? {},false);
      const random = context.random ?? (key => draw(instance+'/'+tick+'/'+String(key),seed));
      return transact(() => {
        const outputs = values(spec.outputs,kernel.advance({...context,tick,time,dt:step,input,random}),true);
        current = state(outputs,steps);
        return outputs;
      });
    }
    function react(context) {
      check(Number.isFinite(context?.time) && context.time>=0,'Invalid kernel reaction time');
      const input = values(spec.inputs,context.input??{},false);
      return transact(() => {
        const outputs = values(spec.outputs,kernel.react({...context,dt:0,input}),true);
        current = state(outputs,current.steps);
        return outputs;
      });
    }
    const eventPorts = Object.keys(spec.outputs).filter(port=>spec.outputs[port].type==='event');
    function advanceBlock({start = snapshot().steps, end, input:source = {}} = {}) {
      check(I.block(num(start),num(end),snapshot().steps),
        'Kernel block needs a contiguous integer range of at most '+maxBlockSize+' samples');
      if (end === start) return eventPorts.length ? freeze({...current.outputs,
        ...Object.fromEntries(eventPorts.map(port=>[port,[]]))}) : current.outputs;
      const input = values(spec.inputs,source,false);
      const randomAt = (sample,key) => draw(instance+'/'+I.next(num(sample))+'/'+String(key),seed);
      return transact(() => {
        function eventAt(sample,fraction,event) {
          const mark=I.stamp(num(sample),start,end,dt);
          check(mark.valid,'Event sample is outside the block');
          return load('KIT.world.timedEvents.within')(mark.from,mark.to,fraction,event,{sample,fraction});
        }
        const outputs = values(spec.outputs,kernel.advanceBlock({start,end,dt,input,randomAt,eventAt}),true);
        const endpoint = {...outputs};
        for (const port of eventPorts) {
          check(outputs[port].length<=load('KIT.world.rates.maxEvents'),'Kernel block event budget exceeded');
          let previousSample=start, previousFraction=0;
          endpoint[port]=[];
          for (const event of outputs[port]) {
            const {sample,fraction} = event?.timing??{};
            const mark=I.stamp(num(sample),start,end,dt);
            check(mark.valid&&I.ordered(sample,num(fraction),previousSample,previousFraction)&&
              load('KIT.world.timedEvents.timeOf')(event)===load('KIT.world.timedEvents.withinTime')(mark.from,mark.to,fraction),
            'Block events need ordered enclosing samples and fractions');
            previousSample=sample;
            previousFraction=fraction;
            if (mark.endpoint) endpoint[port].push(event);
          }
        }
        current = state(freeze(endpoint),end);
        return outputs;
      });
    }
    function restore(saved) {
      if (saved === snapshot()) return current;
      const decoded = decode(saved);
      return transact(() => {
        install(saved,decoded);
        const after = state(decoded.outputs,saved.steps);
        check(equal(after.buffers,saved.buffers) && equal(after.data,saved.data), 'Kernel restore did not reproduce its snapshot');
        return current = after;
      });
    }
    reset();
    const processor=processing && Object.freeze({process:count=>processing.process(count),input:processing.input,
      output:processing.output,buffers:processing.buffers,capacity:processing.capacity,report:processing.report,
      snapshot,reset,restore});
    if (processor) processors.set(processor,{processing,markDirty:()=>{dirty=true;}});
    return Object.freeze({advance,reset,snapshot,restore,...(spec.block && {advanceBlock}),...(reactive && {react}),
      ...(processor && {processor})});
  }

  function prepareStateTransfer(source,target,mapping) {
    const from=processors.get(source), to=processors.get(target);
    if(!from&&!to)return native().prepareStateTransfer(source,target,mapping);
    const targets=[];
    check(from && to && from!==to && Array.isArray(mapping) && mapping.length>0 && mapping.length<=64,
      'State remapping needs two prepared kernels and 1–64 spans');
    const spans=mapping.map(row=>{
      check(keys(row,['from','to','source','target','count']) && id(row.from) && id(row.to),
        'Invalid state remap span');
      const src=from.processing.state[row.from], dst=to.processing.state[row.to];
      const {source:a=0,target:b=0,count}=row;
      if(!targets.includes(dst))targets.push(dst);
      const plan=I.span(num(a),num(b),num(count),src?.length??0,dst?.length??0,targets.indexOf(dst));
      check(src&&dst&&src.constructor===dst.constructor&&plan.valid,
        'State remap type or range mismatch for '+row.from+' → '+row.to);
      return {source:src.subarray(a,plan.srcEnd),dst,start:b,plan};
    });
    const elements=I.transfer(spans.map(s=>s.plan));
    check(elements>=0,'State remap target ranges overlap');
    return Object.freeze({copy() {
      for (let i=0;i<spans.length;i++) {
        const {source,dst,start}=spans[i];
        dst.set(source,start);
      }
      to.markDirty();
    }, elements});
  }

  function processPair(source,target,count) {
    const first=processors.get(source)?.processing, second=processors.get(target)?.processing;
    if(!first&&!second)return native().processPair(source,target,count);
    check(first && second && first!==second && Number.isSafeInteger(count) && count>0,
      'Paired processing needs two prepared kernels and a positive block size');
    const firstStatus=first.process(count,true);
    if (!I.accepted(firstStatus)) return firstStatus;
    let secondStatus;
    try { secondStatus=second.process(count); }
    catch(error) {
      first.rollbackLast();
      throw error;
    }
    const result=I.pair(firstStatus,secondStatus);
    if(result.rollback)first.rollbackLast();
    return result.status;
  }

  function operation(name){
    const op=native().operation(name);
    if(!op)return op;
    if(operations.has(name))return operations.get(name);
    const revision=op.cacheVersion,kind=name.slice(7,name.lastIndexOf('.v'));
    const inputs=op.inputs.commands.properties,block=own(op.inputs.clock.properties,'blockSize');
    const outputKeys=Object.keys(op.outputs).filter(key=>key!=='checkpoint');
    const result={...op,instantiate() {
        const W=load('KIT.world'),T=load('KIT.procedural.takeTime');
        let run, prior;
        return ({config,commands,clock,checkpoint},{time,take}) => {
          const {tick,dt=1/60,seed=1,blockSize} = clock;
          const allowed = block ? ['tick','dt','seed','blockSize'] : ['tick','dt','seed'];
          check(keys(clock,allowed), 'Invalid kernel graph clock settings');
          const request = [config,commands,dt,seed,blockSize,checkpoint];
          if (!prior || I.changed(request.map((value,i)=>value!==prior[i]))) {
            const alias = names => Object.fromEntries(names.map(key=>[key,I.alias(key)]));
            const model = {format:W.models.format,version:1,id:kind,revision,seed,numerics:{dt,...(blockSize !== undefined && {blockSize})},
              domain:{},parameters:{},initial:{},boundaries:{},operators:{solver:{kind,revision,config}},
              inputs:alias(Object.keys(inputs)),outputs:alias(outputKeys),commands,probes:{}};
            run = W.models.session(model,{...(Object.keys(checkpoint).length && {checkpoint})});
            prior = request;
          }
          const at = tick === undefined ? (take === undefined ? I.graphTick(num(time),num(dt)) :
            T.index(T.roundDown(T.div(T.requireFrame(take).start,T.period(dt))))) : tick;
          run.seek(at);
          const {outputs} = W.models.sample(run);
          return {...outputs,checkpoint:run.checkpoint()};
        };
      }
    };

    operations.set(name,Object.freeze(result));
    return result;
  }
  function graphOperations(){
    return Object.fromEntries(Object.keys(native().graphOperations()).map(name=>[name,operation(name)]));
  }

  function register(kind,spec){
    const {revision=1,description='Creator simulation kernel.',block=spec?.processing!==undefined}=spec??{};
    const name=I.name(String(kind),String(revision));
    check(typeof kind==='string'&&I.validRegistration(kind,num(revision),name.length)&&typeof description==='string'&&
      keys(spec,['revision','description','inputs','outputs','prepare','example','estimate','block','processing'])&&
      typeof spec.prepare==='function'&&typeof block==='boolean'&&
      (spec.estimate===undefined||typeof spec.estimate==='function')&&
      (spec.example===undefined||keys(spec.example,['config','commands','clock'])),'Invalid simulation kernel registration '+name);
    // Native registration validates ports and publishes to the shared world runtime.
    native().register(kind,spec);
    const inputs=native().operation(name).inputs.commands.properties;
    const normalize=table=>Object.fromEntries(Object.entries(table??{}).map(([key,raw])=>{
      const port=typeof raw==='string'?{type:raw}:raw;
      return [key,{...clone(port),default:clone(port.default??defaults[port.type])}];
    }));
    const ports=normalize(spec.inputs);
    for(const [key,port] of Object.entries(ports))port.default=inputs[key].default;
    const versions=kernels.get(kind)??new Map();
    versions.set(revision,freeze({kind,revision,inputs:ports,outputs:normalize(spec.outputs),block,prepare:spec.prepare,
      processing:spec.processing&&{...spec.processing}}));
    kernels.set(kind,versions);
    return name;
  }
  return {register,operation,graphOperations,prepare,prepareStateTransfer,processPair};
}
