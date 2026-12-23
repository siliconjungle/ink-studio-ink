// Host promises, abort signals and opaque payloads stay in the browser.
// Numeric request rankings, admission, accounting and readiness run in Ink.
export function installScheduler({ink,provide}){
  const I=ink('portfield_scheduler');
  const integer=Number.isSafeInteger,finite=Number.isFinite;
  const name=value=>typeof value==='string'&&value.length>0;
  const matching=(a,b)=>I.matching({revision:1,bytes:a?.bytes??0},{revision:a?.revision===b?.revision?1:2,bytes:b?.bytes??0});
  function requests(rows,base,ranked){
    const names=[...new Set(rows.map(([key])=>key))];
    if(ranked)names.sort();
    const ids=new Map(names.map((key,i)=>[key,i]));
    return I.requests(rows.map(([key,priority])=>({id:ids.get(key),priority})),names.length,base,ranked)
      .map(({id,priority})=>[names[id],priority]);
  }
  function createScheduler({
    budgetBytes, concurrency = 2, describe, load, release, sizeOf, startsPerFrame, canStart
  } = {}) {
    if (!integer(budgetBytes) || budgetBytes < 1 || !integer(concurrency) || concurrency < 1)
      throw new RangeError('Chunk scheduling needs a positive byte budget and concurrency');
    if (startsPerFrame !== undefined && (!integer(startsPerFrame) || startsPerFrame < 1))
      throw new RangeError('Chunk starts per frame must be a positive integer');
    if (typeof describe !== 'function' || typeof load !== 'function' ||
        [release, sizeOf, canStart].some(fn => fn !== undefined && typeof fn !== 'function'))
      throw new TypeError('Chunk scheduling needs describe and load callbacks');

    const interests = new Map(), residents = new Map(), loading = new Map(), failures = new Map(), waiters = new Set();
    let demand = new Map(), admitted = new Map(), descriptions = new Map();
    let dirty = true, refreshAll = false, scheduled = false, disposed = false;
    let published,releaseError=null,ledger={used:0,reserved:0,sequence:0,starts:startsPerFrame===undefined?-1:0};
    const transition=(event,size)=>{ledger=I.transition(ledger,event,size);};
    let completed = [];

    function schedule(replan = false) {
      dirty ||= replan;
      if (scheduled) return;
      scheduled = true;
      queueMicrotask(pump);
    }
    function guard() {
      if (disposed) throw new Error('The chunk scheduler has been disposed');
    }
    function reclaim(value, descriptor) {
      try {
        const result = release?.(value, descriptor);
        if (typeof result?.then === 'function') Promise.resolve(result).catch(error => { releaseError = error; });
      } catch (error) {
        releaseError = error;
      }
    }
    function evict(key, entry) {
      residents.delete(key);
      transition('evict',entry.bytes);
      published = undefined;
      reclaim(entry.value, entry.descriptor);
    }
    function described(key) {
      try {
        const raw = describe(key);
        if (raw == null) return { descriptor: null };
        if (!(integer(raw.revision) || name(raw.revision)) || !integer(raw.bytes) || raw.bytes < 1)
          throw new TypeError('A chunk description needs a revision and a positive byte reservation');
        return { descriptor: Object.freeze({ key, revision: raw.revision, bytes: raw.bytes, input: raw.input }) };
      } catch (error) {
        return { error };
      }
    }
    function plan() {
      dirty = false;
      const ranked=requests([...interests.values()].flatMap(s=>[...s.requests]),0,true);
      const next=new Map(ranked),known=new Map(),selected=new Map();
      const refresh=refreshAll;
      refreshAll=false;
      const versions=new Map();
      function descriptor(d){
        if(!d)return {revision:0,bytes:0};
        if(!versions.has(d.revision))versions.set(d.revision,versions.size+1);
        return {revision:versions.get(d.revision),bytes:d.bytes};
      }
      const slots=ranked.map(([key])=>{
        const info=(!refresh&&descriptions.get(key))||described(key);
        known.set(key,info);
        const resident=residents.get(key);
        return {descriptor:descriptor(info.descriptor),resident:descriptor(resident?.descriptor),
          used:resident?.bytes??0,failed:descriptor(failures.get(key)?.descriptor)};
      });
      I.plan(slots,budgetBytes,refresh).forEach(({forget,selected:keep},i)=>{
        const key=ranked[i][0];
        if(forget)failures.delete(key);
        if(keep)selected.set(key,known.get(key).descriptor);
      });
      for (const key of failures.keys()) if (!next.has(key)) failures.delete(key);
      demand = next;
      descriptions = known;
      admitted = selected;
      for (const [key, entry] of residents) if (!matching(entry.descriptor, admitted.get(key))) evict(key, entry);
      for (const [key, job] of loading)
        if (!matching(job.descriptor, admitted.get(key))) job.controller.abort();
    }
    function settle(job, succeeded, result) {
      completed.push({ job, succeeded, result });
      schedule();
    }
    function publish({ job: { descriptor, controller }, succeeded, result }) {
      const { key } = descriptor;
      loading.delete(key);
      transition('settle',descriptor.bytes);
      const current = !disposed && !controller.signal.aborted && matching(descriptor, admitted.get(key));
      if (!current) {
        if (succeeded) reclaim(result, descriptor);
        return;
      }
      if (!succeeded) {
        failures.set(key, { descriptor, error: result });
        dirty = true;
        return;
      }
      try {
        const used = sizeOf ? sizeOf(result, descriptor) : descriptor.bytes;
        if (!integer(used) || used < 0 || used > descriptor.bytes)
          throw new RangeError('Loaded chunk exceeds its byte reservation or has an invalid size');
        residents.set(key, Object.freeze({ key, descriptor, bytes: used, value: result }));
        transition('publish',used);
        published = undefined;
        if (used < descriptor.bytes) dirty = true;
      } catch (error) {
        failures.set(key, { descriptor, error });
        reclaim(result, descriptor);
        dirty = true;
      }
    }
    function status(key){
      const info=descriptions.get(key),descriptor=info?.descriptor,job=loading.get(key);
      const state=I.state({known:!!info,error:!!info&&'error' in info,available:!!descriptor,
        failed:failures.has(key),admitted:admitted.has(key),ready:residents.has(key),loading:!!job&&!job.controller.signal.aborted});
      return Object.freeze({state,...(descriptor&&{descriptor}),
        ...(state==='failed'&&{error:descriptor?failures.get(key)?.error:info.error})});
    }
    function notify() {
      for (const waiter of waiters) {
        const { interest, keys, finish } = waiter;
        if (disposed || interest.closed || keys.some(key => !interest.requests.has(key))) {
          finish(null);
          continue;
        }
        const rows=keys.map(status),index=I.waiter(rows.map(row=>row.state));
        if(index===keys.length)finish(Object.freeze(keys.map(key=>residents.get(key))));
        if(index<keys.length){
          const {state,error}=rows[index];
          finish(null,true,state==='failed'?error:new RangeError('Chunk '+keys[index]+' is '+
            (state==='budget'?'outside the active byte budget':'unavailable')));
        }
      }
    }
    function pump() {
      scheduled = false;
      if (dirty && !disposed) plan();
      const finished = completed;
      completed = [];
      for (const job of finished) publish(job);
      if (dirty && !disposed) plan();
      if (!disposed) for (const [key, descriptor] of admitted) {
        if (!I.capacity(ledger,budgetBytes,loading.size,concurrency,0)) break;
        if (residents.has(key) || loading.has(key) || failures.has(key)) continue;
        if (canStart && !canStart(key)) continue;
        // A superseded job keeps its reservation until it settles.
        if (!I.capacity(ledger,budgetBytes,loading.size,concurrency,descriptor.bytes)) break;
        const controller = new AbortController(), job = { controller, descriptor };
        loading.set(key, job);
        transition('reserve',descriptor.bytes);
        Promise.resolve().then(() => {
          if (controller.signal.aborted) throw controller.signal.reason;
          return load(descriptor, { signal: controller.signal });
        }).then(
          result => settle(job, true, result), error => settle(job, false, error));
      }
      notify();
    }
    function interest(id, { priority = 0 } = {}) {
      guard();
      if (!name(id) || interests.has(id) || !finite(priority))
        throw new TypeError('A chunk interest needs a unique ID and finite priority');
      const state = { requests: new Map(), closed: false };
      interests.set(id, state);
      return Object.freeze({
        update(inputs, { priority: next = priority } = {}) {
          guard();
          if (state.closed) throw new Error('The chunk interest has closed');
          if (!Array.isArray(inputs) || !finite(next)) throw new TypeError('Expected chunk requests and a finite priority');
          const rows=[];
          for (const request of inputs) {
            const key = typeof request === 'string' ? request : request?.key;
            const offset = typeof request === 'string' ? 0 : request?.priority ?? 0;
            if (!name(key) || !finite(offset) || !finite(next + offset))
              throw new TypeError('Chunk requests need a key and finite priority');
            rows.push([key,offset]);
          }
          const list=new Map(requests(rows,next,false));
          priority = next;
          if (list.size === state.requests.size && [...list].every(([key, weight]) => state.requests.get(key) === weight)) return;
          state.requests = list;
          schedule(true);
        },
        ready({ keys = [...state.requests.keys()], signal } = {}) {
          guard();
          if (state.closed || signal?.aborted) return Promise.resolve(null);
          if (!Array.isArray(keys) || !Array.from(keys).every(key => state.requests.has(key)))
            throw new TypeError('Wait keys must belong to this chunk interest');
          return new Promise((resolve, reject) => {
            const waiter = { interest: state, keys: [...new Set(keys)], finish(value, failed, error) {
              waiters.delete(waiter);
              signal?.removeEventListener('abort', abort);
              if (failed) reject(error);
              else resolve(value);
            } };
            const abort = () => waiter.finish(null);
            signal?.addEventListener('abort', abort, { once: true });
            waiters.add(waiter);
            schedule();
          });
        },
        close() {
          if (state.closed) return false;
          state.closed = true;
          interests.delete(id);
          schedule(true);
          return true;
        }
      });
    }
    return Object.freeze({
      interest, status,
      advance() {
        guard();
        transition('frame',startsPerFrame??-1);
        schedule();
      },
      refresh() { guard(); refreshAll = true; schedule(true); },
      get: key => residents.get(key) ?? null,
      snapshot() {
        const {sequence}=ledger;
        if (published?.sequence !== sequence) published = Object.freeze({ sequence,
          entries: Object.freeze([...residents.keys()].sort().map(key=>residents.get(key))) });
        return published;
      },
      stats: () => Object.freeze({
        budgetBytes, bytes:ledger.used, reservedBytes:ledger.reserved, requested: demand.size, admitted: admitted.size,
        loaded: residents.size, loading: loading.size, interests: interests.size, releaseError
      }),
      dispose() {
        if (disposed) return;
        disposed = true;
        for (const interest of interests.values()) interest.closed = true;
        interests.clear();
        demand.clear();
        admitted.clear();
        descriptions.clear();
        failures.clear();
        for (const job of loading.values()) job.controller.abort();
        for (const [key, entry] of residents) evict(key, entry);
        notify();
      }
    });
  };
  provide('KIT.procedural.chunks.createScheduler',createScheduler);
}
