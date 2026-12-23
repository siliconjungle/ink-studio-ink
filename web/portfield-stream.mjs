import {numberValue} from './numeric-values.mjs';
const cap=v=>v===Infinity?{F64Bits:'9218868437227405312'}:v;
const metrics=({selected,distance,scale,limit})=>({selected,distance,scale,limit:cap(limit)});
export function installStream({ink,load:lookup,provide}){
  const I=ink('portfield_stream'),S=ink('portfield_scheduler');
  const integer = Number.isSafeInteger, name = value => typeof value === 'string' && value.length > 0;
  const order = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  const empty = Object.freeze([]);

  function createSceneStream({
    budgetBytes, maxSplats, startsPerFrame = 2, concurrency = 2, maxPortals = 1, maxCandidates = 4096,
    query, load, release, sizeOf, splatsOf, projectedError, layers = {}, guardPixels = 0,
    coarseFirst = false, retainDetail = false
  } = {}) {
    if (!integer(budgetBytes) || budgetBytes < 1 || !integer(maxSplats) || maxSplats < 1 ||
        !integer(maxPortals) || maxPortals < 0 || maxPortals > 16 || !integer(maxCandidates) || maxCandidates < 1 || !integer(guardPixels) || guardPixels < 0 || guardPixels > 4096)
      throw new RangeError('Scene streaming limits are invalid');
    if (typeof query !== 'function' || typeof load !== 'function' ||
        [sizeOf, splatsOf, release].some(fn => fn !== undefined && typeof fn !== 'function'))
      throw new TypeError('Scene streaming needs chunk query and load callbacks');
    if (typeof coarseFirst !== 'boolean') throw new TypeError('coarseFirst must be a boolean');
    if (typeof retainDetail !== 'boolean') throw new TypeError('retainDetail must be a boolean');
    const { targetPx = 2, hysteresis = .2 } = projectedError ?? {};
    if (projectedError != null && (typeof projectedError !== 'object' || Array.isArray(projectedError) ||
        !Number.isFinite(targetPx) || targetPx <= 0 || !Number.isFinite(hysteresis) || hysteresis < 0 || hysteresis >= 1))
      throw new RangeError('Projected chunk error needs a positive pixel target and hysteresis in [0, 1)');
    if (!layers || typeof layers !== 'object' || Array.isArray(layers)) throw new TypeError('Expected named chunk layer budgets');
    const layerLimits = new Map(Object.entries(layers).map(([id, value]) => {
      const { maxSplats = Infinity, splatsPerPixel = Infinity } = value ?? {};
      if (!name(id) || !value || typeof value !== 'object' || Array.isArray(value) || maxSplats !== Infinity && (!integer(maxSplats) || maxSplats < 0) ||
          typeof splatsPerPixel !== 'number' || !(splatsPerPixel >= 0))
        throw new RangeError('Chunk layer budgets need nonnegative splat and pixel-density caps');
      return [id, { maxSplats, splatsPerPixel }];
    }));
    const errorHistory = new Map();
    const chunks=lookup('KIT.procedural.chunks'),{visibility}=chunks;
    let descriptions = new Map(), plan, published, disposed = false;
    const scheduler = chunks.createScheduler({
      budgetBytes, concurrency, startsPerFrame,
      describe: key => descriptions.get(key),
      canStart: coarseFirst ? key => {
        const preview = descriptions.get(key)?.after;
        return !preview || resident(preview) || scheduler.status(preview.key).state === 'failed';
      } : undefined,
      load: ({ input }, context) => load(input, context),
      release: release && ((value, descriptor) => release(value, descriptor.input)),
      sizeOf(value, { input }) {
        const count = splatsOf ? splatsOf(value, input) : value?.splats?.count ?? value?.count ?? input.splats;
        if (!integer(count) || count < 0 || count > input.splats)
          throw new RangeError('Loaded chunk exceeds its frame splat reservation or has an invalid count');
        return sizeOf ? sizeOf(value, input) : input.bytes;
      }
    });
    const interest = scheduler.interest('scene-stream');
    function guard() {
      if (disposed) throw new Error('The scene stream has been disposed');
    }
    function levels(place, row) {
      if (!Array.isArray(row.levels) || !row.levels.length || row.levels.length > 16)
        throw new RangeError('Streaming chunks need one to sixteen levels');
      const ids = new Set();
      let prior = { bytes: 0, splats: 0 };
      const usesError = row.levels.some(level => level?.error !== undefined);
      return Array.from(row.levels, raw => {
        const { id, bytes, splats, revision, maxDistance = Infinity, error, input } = raw ?? {};
        if (!name(id) || ids.has(id) || !integer(bytes) || bytes < 1 || bytes < prior.bytes ||
            !integer(splats) || splats < 0 || splats < prior.splats || !(integer(revision) || name(revision)) ||
            !(maxDistance > 0) || typeof maxDistance !== 'number' ||
            usesError && (!Number.isFinite(error) || error < 0 || error > (prior.error ?? Infinity)))
          throw new TypeError('Chunk levels need unique IDs, a revision and increasing byte and splat reservations');
        const key = JSON.stringify([place, row.id, id]);
        const descriptor = Object.freeze({ key, place, chunk: row.id, level: id, bytes, splats, revision, error, layer: row.layer, input });
        ids.add(id);
        prior = descriptor;
        return { key, id, bytes, splats, maxDistance, error, revision: JSON.stringify([revision, splats]), input: descriptor };
      });
    }

    function viewsFor(place, camera, portals, limit) {
      if (!Array.isArray(portals) || portals.length > maxCandidates) throw new TypeError('Expected a bounded portal list');
      const ids = new Set();
      const options = [];
      for (const portal of portals) {
        const { id, to, opening } = portal ?? {};
        if (!name(id) || ids.has(id) || !name(to?.place)) throw new TypeError('Streaming portals need unique IDs and a destination place');
        ids.add(id);
        if (!limit || portal.active === false || opening == null || portal.from && portal.from.place !== place) continue;
        const projected = visibility.aperture(camera, opening);
        if (projected) options.push({ id: 'portal/' + id, portalId: id, place: to.place, opening, ...projected });
      }
      options.sort((a,b)=>order(a.id,b.id));
      const ranked=S.requests(options.map(({area},id)=>({id,priority:area})),options.length,0,true);
      return [{ id: 'main', place, camera, window: visibility.screen },
        ...ranked.slice(0,limit).map(({id})=>{
          const portal=options[id];
          const { opening } = portal;
          return { ...portal, camera: visibility.camera({ ...camera, ...opening.camera(camera),
            observer: opening.point(camera.observer) }) };
        })].map(view => Object.freeze(view));
    }

    function discover(views, selected) {
      const candidates = new Map(), guarded = new Map();
      let count = 0;
      for (const view of views) {
        const { camera, window, opening, place } = view;
        const planes = visibility.frustum(camera, window, opening?.to);
        let guard;
        if (guardPixels) {
          if (!camera.pixelHeight) throw new TypeError('Chunk guard bands need camera.pixelHeight');
          guard=visibility.frustum(camera,I.guard(window,guardPixels,camera.pixelHeight,camera.aspect),opening?.to);
        }
        const rows = query(view, planes, guard);
        if (!Array.isArray(rows) || (count += rows.length) > maxCandidates)
          throw new RangeError('Scene stream query exceeds its candidate budget');
        const seen = new Set();
        for (const row of rows) {
          if (!name(row?.id) || seen.has(row.id) || row.layer !== undefined && !name(row.layer) || row.subjects !== undefined &&
              (!Array.isArray(row.subjects) || !Array.from(row.subjects).every(name)))
            throw new TypeError('Streaming chunks need unique IDs per view and optional subject IDs');
          seen.add(row.id);
          const box = visibility.bounds(row.bounds);
          const key = JSON.stringify([place, row.id]);
          if (!visibility.visible(box, planes)) {
            if (guard && visibility.visible(box, guard)) {
              for (const level of levels(place, row).reverse()) {
                const before = plan?.requests.get(level.key);
                if (before?.bytes === level.bytes && before.revision === level.revision &&
                    (resident(level) || scheduler.status(level.key).state === 'loading')) {
                  if (!guarded.has(key)) guarded.set(key, level);
                  break;
                }
              }
            }
            continue;
          }
          const variants = levels(place, row);
          const distance = visibility.distance(box, camera.observer);
          const density = layerLimits.get(row.layer)?.splatsPerPixel ?? Infinity;
          const screen = (projectedError && variants[0].error !== undefined) || density !== Infinity
            ? visibility.projected(box, camera, window) : undefined;
          const limit=density===Infinity?Infinity:I.drawLimit(density,screen.pixels);
          const chosen = selected.has(row.id) || Boolean(row.subjects?.some(id => selected.has(id)));
          const previous = candidates.get(key);
          if (previous) {
            if (previous.layer !== row.layer || previous.levels.length !== variants.length || variants.some((v, i) => {
              const old = previous.levels[i];
              return v.id !== old.id || v.bytes !== old.bytes || v.revision !== old.revision ||
                v.maxDistance !== old.maxDistance || v.error !== old.error;
            })) throw new Error('A visible chunk must describe the same levels in every view');
            previous.views.push(view.id);
            const merged=I.merge(metrics(previous),metrics({distance,selected:chosen,scale:screen?.scale??0,limit}));
            Object.assign(previous,merged,{limit:numberValue(merged.limit)});
          }else{
            candidates.set(key,{key,place,id:row.id,levels:variants,distance,selected:chosen,
              layer:row.layer,scale:screen?.scale??0,limit,views:[view.id]});
          }
        }
      }
      for(const key of candidates.keys())guarded.delete(key);
      const lexical=[...candidates.values()].sort((a,b)=>order(a.key,b.key));
      return {guarded,candidates:I.rank(lexical.map(metrics)).map(i=>lexical[i])};
    }

    function projectLevels(candidates, guarded) {
      const next = new Map();
      for (const key of guarded.keys()) if (errorHistory.has(key)) next.set(key, errorHistory.get(key));
      for (const candidate of candidates) {
        const { key, levels, scale } = candidate;
        if (!projectedError || levels[0].error === undefined) continue;
        const schema = JSON.stringify(levels.map(({ id, error, revision }) => [id, error, revision]));
        const old = errorHistory.get(key);
        const same=old?.schema===schema;
        const level=I.project(levels.map(v=>v.error),scale,same?old.level:0,targetPx,same?hysteresis:0);
        next.set(key, { schema, level });
        candidate.projectedLevel = level;
      }
      errorHistory.clear();
      for (const [key, value] of next) errorHistory.set(key, value);
    }

    function allocate(candidates, views, guarded, visibleDetail) {
      const layerIds=new Map(),viewIds=new Map(views.map((view,i)=>[view.id,i]));
      const rows=candidates.map(candidate=>{
        const {levels,views,layer,selected,id,distance,limit,projectedLevel}=candidate;
        if(!layerIds.has(layer))layerIds.set(layer,layerIds.size);
        return {views:views.map(v=>viewIds.get(v)),layer:layerIds.get(layer),selected,distance,limit:cap(limit),
          layerLimit:cap(layerLimits.get(layer)?.maxSplats??Infinity),projected:projectedLevel??16,
          detail:Number(visibleDetail?.get(id)??0),visible:visibleDetail?.has(id)??true,
          levels:levels.map(l=>({bytes:l.bytes,splats:l.splats,maxDistance:cap(l.maxDistance),ready:!!resident(l),loading:loading(l)}))};
      });
      const limits={bytes:budgetBytes,splats:maxSplats,count:views.length,layers:layerIds.size,
        coarse:coarseFirst,retain:retainDetail,detail:!!visibleDetail};
      const primary=I.allocate(rows,limits),outside=[...guarded.values()];
      const extra=I.extras(rows,limits,primary,outside.map(l=>l.bytes));
      const admitted=new Map(),requests=new Map();
      for(const i of primary.order){
        const candidate=candidates[i],level=candidate.levels[primary.levels[i]];
        admitted.set(candidate.key,{candidate,level,fallback:candidate.levels[extra.backup[i]]});
      }
      for(const {i,j,wait} of extra.requests){
        const levels=candidates[i].levels,level=levels[j];
        requests.set(level.key,wait?{...level,after:levels[0]}:level);
      }
      for(const i of extra.guards)requests.set(outside[i].key,outside[i]);
      const layerSplats=new Map([...layerIds].map(([key,i])=>[key,primary.used[i]]));
      return {admitted,requests,bytes:primary.bytes,splats:primary.splats,layerIds,layerSplats,
        fallbackBytes:extra.bytes,guardedBytes:extra.guarded,retained:extra.guards.length};
    }
    function resident(level) {
      const entry = scheduler.get(level.key);
      return entry?.descriptor.revision === level.revision && entry.descriptor.bytes === level.bytes ? entry : null;
    }
    function loading(level) {
      const { state, descriptor } = scheduler.status(level.key);
      return state === 'loading' && descriptor.revision === level.revision && descriptor.bytes === level.bytes;
    }

    function advance({ place, camera, portals = [], selected = [], portalLimit = maxPortals, visibleDetail } = {}) {
      guard();
      if (!name(place) || !Array.isArray(selected) || !Array.from(selected).every(name) ||
          !integer(portalLimit) || portalLimit < 0 || visibleDetail !== undefined && !(visibleDetail instanceof Map))
        throw new TypeError('Scene streaming needs a place, optional selected subject IDs, and optional detail coverage');
      const views = viewsFor(place, visibility.camera(camera), portals, Math.min(portalLimit, maxPortals));
      const { candidates, guarded } = discover(views, new Set(selected));
      projectLevels(candidates, guarded);
      const allocation = allocate(candidates, views, guarded, visibleDetail);
      const { requests } = allocation;
      const refresh = [...requests].some(([key, row]) => {
        const old = descriptions.get(key);
        return old && (old.bytes !== row.bytes || old.revision !== row.revision);
      });
      descriptions = requests;
      interest.update([...requests.keys()].map((key, i) => ({ key, priority: -i })));
      if (refresh) scheduler.refresh();
      scheduler.advance();
      plan = { views, visible: candidates.length, ...allocation };
      published = undefined;
      return snapshot();
    }

    function snapshot() {
      const state = scheduler.snapshot();
      if (published?.state === state && published.plan === plan) return published.result;
      const byView = new Map(plan?.views.map(view => [view.id, []]));
      const draws=[];
      for(const {candidate,level,fallback:backup} of plan?.admitted.values()??empty){
        const current=resident(level),entry=current??(backup&&resident(backup));
        if(entry)draws.push({candidate,descriptor:(current?level:backup).input,value:entry.value,backup:!current});
      }
      const {ready,fallback,drawSplats,layers:totals,errors}=I.summary(draws.map(({candidate,descriptor,backup})=>({
        layer:plan.layerIds.get(candidate.layer),views:candidate.views.length,splats:descriptor.splats,
        scale:candidate.scale,error:descriptor.error??0,backup
      })),plan?.layerIds.size??0);
      const drawsByLayer=new Map([...(plan?.layerIds??[])].map(([key,i])=>[key,totals[i]]));
      draws.forEach(({candidate,descriptor,value,backup},i)=>{
        const row=Object.freeze({...descriptor,value,fallback:backup,
          ...(candidate.projectedLevel!==undefined&&{errorPx:errors[i]})});
        for(const id of candidate.views)byView.get(id).push(row);
      });
      const result = Object.freeze({ sequence: state.sequence, views: Object.freeze((plan?.views ?? empty).map(view =>
        Object.freeze({ ...view, entries: Object.freeze(byView.get(view.id)) }))),
        budget: Object.freeze({ maxSplats, budgetBytes, startsPerFrame, drawSplats, ready, fallback,
          visible: plan?.visible ?? 0, admitted: plan?.admitted.size ?? 0, plannedSplats: plan?.splats ?? 0,
          plannedBytes: plan?.bytes ?? 0, fallbackBytes: plan?.fallbackBytes ?? 0, guardedBytes: plan?.guardedBytes ?? 0, retained: plan?.retained ?? 0,
          layers: Object.freeze(Object.fromEntries([...layerLimits].map(([id, limits]) => [id, Object.freeze({
            ...limits, plannedSplats: plan?.layerSplats.get(id) ?? 0, drawSplats: drawsByLayer.get(id) ?? 0
          })]))) })
      });
      published = { state, plan, result };
      return result;
    }

    return Object.freeze({ advance, snapshot, stats: scheduler.stats,
      status: scheduler.status,
      failures() {
        return [...(plan?.admitted.values() ?? empty)].flatMap(({ level }) => {
          const { state, error } = scheduler.status(level.key);
          return state === 'failed' ? [{ chunk: level.input.chunk, level: level.id, message: error?.message ?? String(error) }] : [];
        });
      },
      ready(options) { guard(); return interest.ready({ ...options, keys: [...(plan?.admitted.values() ?? empty)].map(entry => entry.level.key) }); },
      retry() { guard(); scheduler.refresh(); },
      dispose() {
        if (disposed) return;
        disposed = true;
        scheduler.dispose();
        descriptions.clear();
        errorHistory.clear();
        plan = published = undefined;
      }
    });
  };
  provide('KIT.procedural.chunks.createSceneStream',createSceneStream);
}
