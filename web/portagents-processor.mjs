// Host typed arrays, process hooks and rollback buffers from puh and puh5.
export function processor(I){
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
  const id=x=>typeof x==='string'&&I.identifier(x);
  const integer=(x,min,max)=>typeof x==='number'&&I.integer(x,min,max);
  const format='ink-studio/kernel-state',version=1;
  const arrays = {Int8Array,Uint8Array,Uint8ClampedArray,Int16Array,Uint16Array,Int32Array,Uint32Array,Float32Array,Float64Array};
  const littleEndian = new Uint8Array(Uint16Array.of(1).buffer)[0] === 1;
  const isFloat = type => type === 'Float32Array' || type === 'Float64Array';
  function swap(bytes, stride) {
    if (!littleEndian && stride > 1) {
      for (let i=0; i<bytes.length; i+=stride) bytes.subarray(i,i+stride).reverse();
    }
    return bytes;
  }

  function unpack(encoded, {type,length}, name) {
    const Type = arrays[type], size = I.size(length,Type.BYTES_PER_ELEMENT);
    check(typeof encoded === 'string' && encoded.length === I.encodedSize(size) &&
      /^[A-Za-z0-9+/]*={0,2}$/.test(encoded), 'Invalid encoded kernel buffer ' + name);
    const binary = atob(encoded);
    check(binary.length === size && btoa(binary) === encoded, 'Invalid encoded kernel buffer ' + name);
    const bytes = Uint8Array.from(binary, char => char.charCodeAt(0));
    const value = new Type(swap(bytes,Type.BYTES_PER_ELEMENT).buffer);
    check(!isFloat(type) || value.every(Number.isFinite), 'Kernel float buffers must be finite');
    return value;
  }

  function inspectBuffers(saved) {
    check(saved?.format===format && saved.version===version && record(saved.buffers) &&
      Object.keys(saved.buffers).length<=64,'Invalid kernel state for buffer inspection');
    let bytes=0;
    return Object.fromEntries(Object.entries(saved.buffers).map(([name,row])=>{
      check(id(name) && record(row) && own(arrays,row.type) && Number.isSafeInteger(row.length) && row.length>=0,
        'Invalid kernel buffer layout for '+name);
      bytes=I.budget(bytes,I.size(row.length,arrays[row.type].BYTES_PER_ELEMENT));
      check(I.fits(bytes),'Kernel snapshot exceeds its typed buffer budget');
      return [name,unpack(row.base64,row,name)];
    }));
  }

  function stateBytes(saved){
    return I.stateBytes(Object.values(saved.buffers).map(({type,length})=>({
      stride:arrays[type].BYTES_PER_ELEMENT,count:+length
    })));
  }

  const finite = (type,value) => type==='number' ? Number.isFinite(value) : typeof value==='boolean';
  const maxBytes = 64*1024*1024, maxWorkingBuffers = 128;
  const roles = ['state','table','scratch','input','output'];

  function limits(raw,maxBlockSize) {
    check(record(raw) && Object.keys(raw).every(key=>['maxSamples','maxWork','maxBytes','deadlineMs'].includes(key)) &&
      [raw.maxSamples,raw.maxWork,raw.maxBytes,raw.deadlineMs===undefined?1:raw.deadlineMs].every(Number.isFinite) &&
      I.limits(raw.maxSamples,raw.maxWork,raw.maxBytes,+maxBlockSize,raw.deadlineMs??1),
    'Invalid prepared kernel capacity');
    return Object.freeze({...raw});
  }

  function create(spec,settings,{arrays,clock,maxStateBytes}) {
    const capacity=spec.processing, {dt,seed,id:instance}=settings;
    const randomKey=I.hashInstance(Array.from({length:instance.length},(_,i)=>instance.charCodeAt(i)),seed===undefined?2166136261:+seed);
    check(clock===undefined || typeof clock==='function','Prepared kernel clock must be a function');
    const now=clock ?? (typeof performance!=='undefined' && typeof performance.now==='function' ?
      performance.now.bind(performance) : undefined);
    const inputPorts=Object.entries(spec.inputs), outputPorts=Object.entries(spec.outputs);
    const input=Object.fromEntries(inputPorts.map(([name,port])=>[name,port.default]));
    const published=Object.fromEntries(outputPorts.map(([name,port])=>[name,port.default]));
    const staged={...published}, previous={...published}, state={}, publicBuffers={}, layout={}, backups=[];
    let allocatedBytes=0, stateBytes=0, rollbackBytes=0, allocating=true, running=false;
    function allocate(name,type,length,role='scratch') {
      check(allocating && id(name) && !own(layout,name) && own(arrays,type) &&
        integer(length,0,maxBytes) && roles.includes(role) && Object.keys(layout).length<maxWorkingBuffers,
      'Invalid or late prepared kernel buffer allocation: '+name);
      const Type=arrays[type];
      const {bytes,retained,rollback,charge,within,portable}=I.allocation(length,Type.BYTES_PER_ELEMENT,role,
        allocatedBytes,capacity.maxBytes,stateBytes,+maxStateBytes,Object.keys(state).length);
      check(within,'Prepared kernel byte capacity exceeded by '+name);
      check(portable,
        'Prepared kernel state exceeds the portable buffer budget');
      const buffer=new Type(length);
      allocatedBytes=I.budget(allocatedBytes,charge);
      layout[name]={type,length,role,bytes};
      if (retained) {
        stateBytes=I.budget(stateBytes,bytes);
        state[name]=buffer;
      } else if (role==='input' || role==='output') publicBuffers[name]=buffer;
      if (rollback) {
        rollbackBytes=I.budget(rollbackBytes,bytes);
        backups.push([buffer,new Type(length)]);
      }
      return buffer;
    }
    const prepared=spec.prepare(settings.config,{id:instance,seed,dt,allocate,capacity});
    allocating=false;
    const synchronous=hook=>typeof hook==='function' && Object.prototype.toString.call(hook)==='[object Function]';
    check(record(prepared) && synchronous(prepared.process) &&
      (prepared.reset===undefined || synchronous(prepared.reset)) &&
      integer(prepared.workPerSample,0,capacity.maxWork) && integer(prepared.workPerBlock??0,0,capacity.maxWork),
    'Prepared kernel needs synchronous hooks and bounded work counts');
    const {workPerSample,workPerBlock=0}=prepared;
    const effectiveMaxSamples=I.effective(capacity.maxSamples,capacity.maxWork,+workPerBlock,workPerSample);
    check(effectiveMaxSamples>=1,'Prepared kernel work capacity cannot process one sample');

    Object.seal(input);
    Object.seal(staged);
    const levels=Object.freeze(Object.defineProperties({},Object.fromEntries(outputPorts.map(([name])=>[name,
      {get:()=>published[name],enumerable:true}]))));
    let position=0, end=0, requests=0, completed=0, processedSamples=0,
      sampleOverruns=0, workOverruns=0, deadlines=0, faults=0,
      peakSamples=0,peakWork=0,peakMs=null,lastMs=null,timedBlocks=0,totalMs=0,firstDeadline=null,
      status='ready', work=0, refused=false, lastRequestedSamples=0, lastWork=null, undoCount=0;
    const context=Object.freeze({get start(){return position;},get end(){return end;},dt,input,output:staged,
      charge(units) {
        check(running && Number.isSafeInteger(units) && units>=0,'Invalid prepared work charge');
        if (!I.charge(refused,units,capacity.maxWork,work)) {
          refused=true;
          return false;
        }
        work=I.budget(work,units);
        return true;
      },
      randomAt(sample,stream=0) {
        return I.randomAt(+sample,+stream,randomKey);
      }});
    function readClock() {
      try { return now?.(); } catch { return undefined; }
    }

    function publish() {
      for (let i=0;i<outputPorts.length;i++) {
        const port=outputPorts[i];
        if (!finite(port[1].type,staged[port[0]])) throw Error('Invalid prepared output '+port[0]);
      }
      for (let i=0;i<outputPorts.length;i++) {
        const name=outputPorts[i][0];
        published[name]=staged[name];
      }
    }
    function reset() {
      check(!running,'Prepared kernel is already processing');
      for (const [buffer] of backups) buffer.fill(0);
      for (const [name,port] of outputPorts) staged[name]=port.default;
      prepared.reset?.(staged);
      publish();
      position=0;
      undoCount=0;
    }
    function install(buffers,outputs,at) {
      check(!running,'Prepared kernel is already processing');
      for (const name of Object.keys(state)) state[name].set(buffers[name]);
      for (const [name] of outputPorts) published[name]=outputs[name];
      position=at;
      undoCount=0;
    }
    function restoreWorkingBuffers() {
      for (let i=0;i<backups.length;i++) backups[i][0].set(backups[i][1]);
    }
    function progress(count,rollback){
      const stats=I.progress({position,processed:processedSamples,completed,peakSamples,peakWork},count,work,rollback);
      ({position,processed:processedSamples,completed,peakSamples,peakWork}=stats);
    }
    function rollbackLast() {
      check(!running && undoCount>0,'No prepared block to roll back');
      restoreWorkingBuffers();
      for (let i=0;i<outputPorts.length;i++) {
        const name=outputPorts[i][0];
        published[name]=previous[name];
      }
      progress(undoCount,true);
      undoCount=0;
      status='rolled-back';
    }
    function process(count,forPair=false) {
      const plan=typeof count==='number'&&I.request(position,count,+workPerBlock,workPerSample,capacity.maxSamples,effectiveMaxSamples);
      check(!running && plan.valid,
        'Invalid prepared process range');
      undoCount=0;
      requests++;
      lastRequestedSamples=count;
      lastWork=plan.representable?plan.work:null;
      lastMs=null;
      if(plan.status!=='run'){
        if(plan.status==='sample-capacity')sampleOverruns++;
        if(plan.status==='work-capacity')workOverruns++;
        return status=plan.status;
      }
      const start=readClock();
      for (let i=0;i<inputPorts.length;i++) {
        const port=inputPorts[i];
        if (!finite(port[1].type,input[port[0]])) throw Error('Invalid prepared input '+port[0]);
      }
      for (let i=0;i<backups.length;i++) backups[i][1].set(backups[i][0]);
      for (let i=0;i<outputPorts.length;i++) {
        const name=outputPorts[i][0];
        if (forPair) previous[name]=published[name];
        staged[name]=undefined;
      }
      end=plan.end;
      work=plan.work;
      refused=false;
      running=true;
      try {
        const returned=prepared.process(context);
        check(returned===undefined,'Prepared process must write to provided outputs and return undefined');
        if (refused) {
          restoreWorkingBuffers();
          lastWork=work;
          workOverruns++;
          return status='work-capacity';
        }
        publish();
      } catch(error) {
        restoreWorkingBuffers();
        faults++;
        status='fault';
        throw error;
      } finally {
        running=false;
      }
      if (forPair) undoCount=count;
      progress(count,false);
      lastWork=work;
      const finish=readClock();
      const timing=I.timing(+start,+finish,peakMs??0,totalMs,capacity.deadlineMs??Infinity);
      if(timing.valid){
        const {elapsed}=timing;
        lastMs=elapsed;
        peakMs=timing.peak;
        timedBlocks++;
        totalMs=timing.total;
        if(timing.late){
          deadlines++;
          firstDeadline??=Object.freeze({startSample:position-count,endSample:position,elapsedMs:elapsed,deadlineMs:capacity.deadlineMs});
          return status='deadline';
        }
      }
      return status='ok';
    }

    const memory=Object.freeze({allocatedBytes,stateBytes,rollbackBytes,
      buffers:Object.freeze(Object.fromEntries(Object.entries(layout).map(([name,row])=>[name,Object.freeze(row)])))});
    const planned=Object.freeze({...capacity,effectiveMaxSamples,workPerSample,workPerBlock,clockAvailable:now!==undefined});
    const report=()=>({capacity:planned,memory,
      observed:{requests,completed,cursor:position,processedSamples,peakSamples,peakWork,peakMs,
        lastMs,timedBlocks,totalMs,meanMs:timedBlocks?I.mean(totalMs,timedBlocks):null,firstDeadline,
        lastRequestedSamples,lastWork,status,overruns:{samples:sampleOverruns,work:workOverruns,deadline:deadlines},faults}});
    return Object.freeze({process,rollbackLast,reset,install,input,output:levels,buffers:Object.freeze(publicBuffers),state:Object.freeze(state),
      report,capacity:planned,position:()=>position});
  }

  return {kernelProcessing:{limits,create},kernels:{stateBytes,inspectBuffers}};
}
