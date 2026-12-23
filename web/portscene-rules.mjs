// Keep placement callbacks, transition hooks and mutable event identities
// at the host boundary (p65-load-paths, p64-assembly-damage, p67-weighted-roofs).
import {point,xyz} from './geometry-values.mjs';

export function loadPaths(I,K){
  const P = K.procedural, V = K.V,
    EPS = 1e-8,
    name = s => typeof s === 'string' && s.length > 0 && s.length <= 500,
    finite = n => Number.isFinite(n) && Math.abs(n) <= 1e6,
    positive = n => finite(n) && n > EPS,
    vector = p => Array.isArray(p) && p.length === 3 && p.every(finite),
    integer = (n, a, b) => Number.isSafeInteger(n) && n >= a && n <= b;

  function loadPaths(nodes, spans, {
    ground, clear, maxSpan = 2.6, maxDrop = 7, postStep = maxSpan * 0.2, nominalLoad = 1,
    minHeight = 0.12, braceAfter = 1.6, braceRun = maxSpan * 0.29,
    maxSamples = 12000, maxChecks = 1200000, mergePosts = true
  } = {}) {
    if (
      !Array.isArray(nodes) || nodes.length > 4096 || !Array.isArray(spans) || spans.length > 4096 ||
      typeof ground !== 'function' || (clear !== undefined && typeof clear !== 'function') ||
      ![maxSpan, maxDrop, postStep, nominalLoad, minHeight, braceAfter, braceRun].every(positive) ||
      maxDrop < minHeight || !integer(maxSamples, 1, 120000) || !integer(maxChecks, 1, 10000000) ||
      typeof mergePosts !== 'boolean'
    ) throw new Error('Load paths need bounded sockets, spans and a ground field');
    const anchors = new Map(), spanKeys = new Set(),
      columns = new Map(), beams = [], braces = [], results = [], work = { samples: 0, checks: 0 };
    for (const item of nodes) {
      const { id, point, bearing = false } = item ?? {};
      if (!name(id) || !vector(point) || anchors.has(id) || typeof bearing !== 'boolean')
        throw new Error('Load path sockets need unique IDs, finite points and a bearing flag');
      anchors.set(id, { id, point: point.slice(), bearing });
    }
    const jobs = spans.map(item => {
      const { id, a, b, load = nominalLoad } = item ?? {};
      if (!name(id) || spanKeys.has(id) || a === b || !anchors.has(a) || !anchors.has(b) || !positive(load))
        throw new Error('Load path spans need unique IDs, two sockets and positive line load');
      spanKeys.add(id);
      const from = anchors.get(a), to = anchors.get(b), delta = V.sub(to.point, from.point), run = V.len(delta);
      if (!positive(run)) throw new Error('Load path sockets must have distinct positions');
      return { id, from, to, delta, run, load };
    });
    const permitted = (a, b, info) => !clear || clear(a.slice(), b.slice(), info);
    const socketBases = new Map();
    function support(top, key, bearing, endpoint) {
      if (bearing) return { key, top, base: top, height: 0, column: false, endpoint };
      const y = ground(top[0], top[2]);
      if (y === undefined || y === null) return null;
      if (!finite(y)) throw new Error('Load path height must be finite at support samples');
      const height = top[1] - y, base = [top[0], y, top[2]];
      if (height < -EPS || height > maxDrop || (height > minHeight && !permitted(base, top, { role: 'column', key }))) return null;
      return { key, top, base, height: Math.max(0, height), column: height > minHeight, endpoint };
    }
    function endpoint(socket, job) {
      const key = JSON.stringify(['socket', socket.id, ...(mergePosts ? [] : [job.id])]);
      if (!socketBases.has(key)) socketBases.set(key, support(socket.point, key, socket.bearing, true));
      return socketBases.get(key);
    }
    let status = 'ok';
    for (const job of jobs) {
      const { id, from, to, delta, run, load } = job,
        [limit,intervals]=I.limits(run,load,maxSpan,nominalLoad,postStep);
      if (work.samples + intervals + 1 > maxSamples) {
        status = 'budget';
        results.push({ id, status });
        break;
      }
      const hits = [];
      for (let i = 0; i <= intervals; i++) {
        work.samples++;
        const t = i / intervals,
          candidate = i === 0 ? endpoint(from, job) : i === intervals ? endpoint(to, job)
            : support(V.mad(from.point, delta, t), JSON.stringify(['post', id, i]), false, false);
        if (candidate) hits.push({ t, ...candidate });
      }
      const choice = new Int32Array(hits.length).fill(-1), cost = new Float64Array(hits.length).fill(Infinity);
      if (hits[0]?.t !== 0 || hits.at(-1)?.t !== 1) {
        status = 'unsupported';
        results.push({ id, status: 'unsupported', limit });
        continue;
      }
      cost[0] = 0;
      let exhausted = false;
      search:
      for (let i = 1; i < hits.length; i++) {
        const b = hits[i];
        for (let j = i - 1; j >= 0; j--) {
          const a = hits[j], length = (b.t - a.t) * run;
          if (length > limit + EPS) break;
          if (work.checks >= maxChecks) { exhausted = true; break search; }
          work.checks++;
          const score = I.cost(cost[j],!b.endpoint&&b.column,b.height,maxDrop);
          if (score >= cost[i] || !permitted(a.top, b.top, { role: 'beam', span: id })) continue;
          cost[i] = score;
          choice[i] = j;
        }
      }
      if (exhausted) {
        status = 'budget';
        results.push({ id, status, limit });
        break;
      }
      if (choice.at(-1) < 0) {
        status = 'unsupported';
        results.push({ id, status: 'unsupported', limit });
        continue;
      }
      const path = [];
      for (let i = hits.length - 1; i >= 0; i = choice[i]) path.push(hits[i]);
      path.reverse();
      function note(post, carried) {
        const saved = columns.get(post.key);
        if (saved) {
          saved.load += carried;
          if (saved.spans.at(-1) !== id) saved.spans.push(id);
        } else columns.set(post.key, { key: post.key, top: post.top, base: post.base, height: post.height,
          column: post.column, load: carried, spans: [id] });
      }
      for (let i = 1; i < path.length; i++) {
        const a = path[i - 1], b = path[i], span = (b.t - a.t) * run, weight = load * span,
          key = JSON.stringify(['beam', id, a.key, b.key]);
        note(a, weight * 0.5);
        note(b, weight * 0.5);
        beams.push({ key, span: id, a: a.top, b: b.top, length: span, load: weight, supports: [a.key, b.key] });
        for (const [j, post] of [a, b].entries()) {
          if (!post.column || post.height < braceAfter || span < postStep * 0.4) continue;
          const other=j?a:b;
          const brace=I.brace(point(post.top),point(other.top),post.height,span,braceRun);
          const start=xyz(brace.a),end=xyz(brace.b);
          if (permitted(start, end, { role: 'brace', span: id, post: post.key })) {
            braces.push({ key: JSON.stringify(['brace', key, post.key]), a: start, b: end, beam: key, column: post.key });
          }
        }
      }
      results.push({ id, status: 'ok', limit, supports: path.map(p => p.key) });
    }
    return P.data.freeze({ status, spans: results, bearings: [...columns.values()], beams, braces, work });
  }
  return loadPaths;
}

export function damage(I,K){
  const P = K.procedural,
    name = (s, max = 120) => typeof s === 'string' && s.length > 0 && s.length <= max,
    integer = (n, a, b) => Number.isSafeInteger(n) && n >= a && n <= b,
    bounded = (n, a, b) => Number.isFinite(n) && n >= a && n <= b;

  function damage(input, {
    rules, supports = [], pins = [], seed = 0, steps = 1, exposure,
    inactive = ['missing', 'collapsed'], failure = 'collapsed', maxChecks = 2500000
  } = {}) {
    if (
      !Array.isArray(input) || input.length > 24000 || !Array.isArray(rules) || rules.length > 128 ||
      !Array.isArray(supports) || supports.length > input.length || !Array.isArray(pins) || pins.length > input.length ||
      !Number.isSafeInteger(seed) || !integer(steps, 0, 300) || !Array.isArray(inactive) || inactive.length > 64 ||
      !inactive.every(s => name(s)) || !name(failure) || !inactive.includes(failure) ||
      (exposure !== undefined && typeof exposure !== 'function') ||
      !integer(maxChecks, 1, 30000000)
    ) throw new Error('Damage grammar needs bounded parts, named states and seeded rules');
    const source = new Map(), fields = new Map(), stay = new Map(), dependents = new Map(), parents = new Map(),
      allowed = new Set(inactive), transitions = new Map(), events = [];
    for (const entry of input) {
      const { key, role = entry?.module, state = 'intact' } = entry ?? {};
      if (!name(key, 4096) || source.has(key) || !name(role) || !name(state))
        throw new Error('Damage parts need unique keys, roles and valid states');
      source.set(key, { key, role, state, data: P.data.clone(entry.data ?? {}) });
      dependents.set(key, []);
    }
    for (const pin of pins) {
      const { key, state = source.get(pin?.key)?.state } = pin ?? {};
      if (!source.has(key) || stay.has(key) || !name(state)) throw new Error('Damage pins need unique existing part keys');
      stay.set(key, state);
    }
    const ruleIds = new Set();
    for (const entry of rules) {
      const { id, from = 'intact', to, role, chance = 1, weight = 1, when } = entry ?? {};
      if (!name(id) || ruleIds.has(id) || !name(from) || !name(to) || from === to ||
        (role !== undefined && !name(role)) || !bounded(chance, 0, 1) || !bounded(weight, 0, 1e6) ||
        (when !== undefined && typeof when !== 'function')) throw new Error('Invalid damage grammar transition');
      ruleIds.add(id);
      if (!transitions.has(from)) transitions.set(from, []);
      transitions.get(from).push({ id, from, to, role, chance, weight, when });
    }
    const pending = new Map();
    for (const { child, by, required = 1 } of supports.map(entry => entry ?? {})) {
      if (!source.has(child) || parents.has(child) || !Array.isArray(by) || !integer(by.length, 1, 64) ||
        new Set(by).size !== by.length || by.some(p => p === child || !source.has(p)) ||
        !integer(required, 1, by.length)) throw new Error('Invalid damage support dependency');
      parents.set(child, { by: by.slice(), required });
      pending.set(child, by.length);
      for (const supporter of by) dependents.get(supporter).push(child);
    }
    const order = [...source.keys()].filter(key => !pending.has(key));
    for (let i = 0; i < order.length; i++) {
      for (const child of dependents.get(order[i])) {
        const left = pending.get(child) - 1;
        pending.set(child, left);
        if (!left) order.push(child);
      }
    }
    if (order.length !== source.size) throw new Error('Damage supports must form an acyclic graph');
    const overhead = source.size + [...parents.values()].reduce((sum, link) => sum + link.by.length, 0);
    if (overhead > maxChecks) throw new Error('Damage parts exceed the graph budget');
    for (const record of source.values()) {
      const local = exposure ? exposure(P.data.freeze({ ...record })) : 1;
      if (!bounded(local, 0, 1)) throw new Error('Damage exposure must be between zero and one');
      fields.set(record.key, local);
    }
    let state = new Map([...source].map(([key, p]) => [key, stay.get(key) ?? p.state])),
      stepsDone = 0, checks = overhead, status = 'ok';
    const dependencies = (key, states) => {
      const support = parents.get(key);
      if (!support) return true;
      return I.sufficient(support.by.map(p=>!allowed.has(states.get(p))),support.required);
    };
    function failurePass(states, changes, tick) {
      for (const key of order) {
        const from = states.get(key);
        if (stay.has(key) || allowed.has(from) || dependencies(key, states)) continue;
        states.set(key, failure);
        changes.push({ key, from, to: failure, tick, cause: 'support' });
      }
    }
    failurePass(state, events, 0);
    outer:
    for (let tick = 1; tick <= steps; tick++) {
      if (checks + overhead > maxChecks) { status = 'budget'; break; }
      checks += overhead;
      const next = new Map(state), changes = [];
      for (const [key, from] of state) {
        if (stay.has(key)) continue;
        const options = transitions.get(from);
        if (!options?.length) continue;
        const part = source.get(key), local = fields.get(key), context = { tick, exposure: local, from,
          supported: dependencies(key, state) },
          dice = K.grow.dice(P.data.hash(JSON.stringify([key, tick]), seed));
        let chosen, total = 0;
        for (const rule of options) {
          if (checks >= maxChecks) {
            status = 'budget';
            break outer;
          }
          checks++;
          if ((rule.role !== undefined && rule.role !== part.role) || !rule.weight ||
            (rule.when && !rule.when(P.data.freeze({ ...part, state: from }), context)) || !I.allowRule(dice(),rule.chance,local)) continue;
          total += rule.weight;
          if (I.chooseRule(dice(),total,rule.weight)) chosen = rule;
        }
        if (!chosen) continue;
        next.set(key, chosen.to);
        changes.push({ key, from, to: chosen.to, tick, cause: chosen.id });
      }
      failurePass(next, changes, tick);
      events.push(...changes);
      state = next;
      stepsDone++;
    }
    const states = [...source.values()].map(part => {
      const current = state.get(part.key);
      return { ...part, state: current, active: !allowed.has(current), supported: dependencies(part.key, state) };
    });
    return P.data.freeze({ status, states, events, work: { steps: stepsDone, checks } });
  }
  return damage;
}

export function weightedRoof(I,K,compileProfile){
  const P = K.procedural,
    EPS = 1e-9,
    det=I.det,dot=I.dot,sub=I.sub,distance=I.distance,area=I.area,
    integer = (n, low, high) => Number.isSafeInteger(n) && n >= low && n <= high;

  function weightedRoof(rings, {
    pitch = Math.PI / 5, pitches, maxEvents = 720, maxChecks = 3500000, maxFaces = 22000
  } = {}) {
    const profile = compileProfile(rings),
      count = profile.edges.length, bounds = profile.bounds;
    if (count > 240 || !integer(maxEvents, 1, 3000) || !integer(maxChecks, 1, 30000000) ||
      !integer(maxFaces, 1, 120000) || (pitches !== undefined && (
        !Array.isArray(pitches) || pitches.length !== profile.rings.length ||
        pitches.some((ring, i) => !Array.isArray(ring) || ring.length !== profile.rings[i].length)
      ))) throw new Error('Weighted roofs need bounded rings and one pitch per source edge');
    const origin = bounds.min.map((v, i) => v + (bounds.max[i] - v) * 0.5),
      extent = Math.max(1, ...bounds.max.map((v, i) => v - bounds.min[i])), tolerance = extent * 1e-8,
      local = p => sub(p, origin), world = p => [p[0] + origin[0], p[1] + origin[1]],
      atY = (p, h) => [p[0] + origin[0], h, p[1] + origin[1]],
      work = { checks: 0, events: 0 },
      faces = [], arcs = [], panels = [], events = [], flatRidges = new Set(), slots = profile.rings.map(() => []);
    let token = 0;
    for (const edge of profile.edges) {
      const angle = pitches?.[edge.ring][edge.source] ?? pitch;
      if (!Number.isFinite(angle) || angle < 0.035 || angle > 1.52)
        throw new Error('Roof pitches are radians between 0.035 and 1.52');
      const delta = sub(edge.b, edge.a), l = Math.hypot(...delta),
        dir = [delta[0] / l, delta[1] / l], normal = [-dir[1], dir[0]],
        speed = I.speed(angle), c = dot(normal, local(edge.a));
      slots[edge.ring].push({ token: token++, key: edge.ring + '/' + edge.source, normal, dir, speed, c, pitch: angle });
    }
    const scale = Math.max(...slots.flat().map(e => e.speed)),
      timeTolerance = tolerance / scale, loopArea = profile.rings.reduce((sum, ring) => sum + area(ring), 0);
    const rhs = (edge, time) => edge.c + edge.speed * time;
    function meet(a, b, time) {
      const d = det(a.normal, b.normal);
      if (Math.abs(d) < EPS) return null;
      const from = rhs(a, time), to = rhs(b, time);
      return I.meet(a.normal,b.normal,from,to,d);
    }
    function velocity(a, b) {
      const d = det(a.normal, b.normal);
      return I.meet(a.normal,b.normal,a.speed,b.speed,d);
    }
    function vertex(a, b, time) {
      const p = meet(a, b, time);
      return p ? { p, v: velocity(a, b), reflex: det(a.dir, b.dir) < -EPS } : null;
    }
    const shift = (p, dt) => [p.p[0] + p.v[0] * dt, p.p[1] + p.v[1] * dt],
      nextIndex = (i, n) => (i + 1) % n, prevIndex = (i, n) => (i + n - 1) % n;
    for (const ring of slots) {
      for (let i = ring.length - 1; i >= 0 && ring.length > 2; i--) {
        const a = ring[i], b = ring[nextIndex(i, ring.length)];
        if (Math.abs(det(a.normal, b.normal)) > EPS) continue;
        if (dot(a.normal, b.normal) < 0 || Math.abs(a.c - b.c) > tolerance ||
          Math.abs(a.speed - b.speed) > EPS)
          throw new Error('Consecutive parallel roof edges need compatible pitches');
        ring.splice(nextIndex(i, ring.length), 1);
        if (i >= ring.length) i = ring.length - 1;
      }
    }
    let active = slots, time = 0, status = 'ok', reason = '';

    function normalize(ring, time, snapshot) {
      while (ring.length >= 3) {
        let adjusted = false;
        for (const [i, a] of ring.entries()) {
          const j = nextIndex(i, ring.length), b = ring[j];
          if (Math.abs(det(a.normal, b.normal)) >= EPS) continue;
          if (dot(a.normal, b.normal) > 0) {
            const keepA = rhs(a, time + 4 * timeTolerance) >= rhs(b, time + 4 * timeTolerance);
            ring.splice(keepA ? j : i, 1);
          } else {
            if (Math.abs(rhs(a, time) + rhs(b, time)) > 8 * tolerance) return null;
            const start = meet(ring[prevIndex(i, ring.length)], a, time) ?? snapshot.get(a.token)?.a,
              end = meet(b, ring[nextIndex(j, ring.length)], time) ?? snapshot.get(b.token)?.b;
            if (!start || !end) return null;
            const difference = dot(a.dir, sub(end, start));
            if (Math.abs(difference) <= tolerance) {
              ring.splice(Math.max(i, j), 1);
              ring.splice(Math.min(i, j), 1);
            } else ring.splice(difference > 0 ? j : i, 1);
          }
          adjusted = true;
          break;
        }
        if (adjusted) continue;
        const points = ring.map((e, i) => vertex(ring[prevIndex(i, ring.length)], e, time)),
          kept = ring.filter((edge, i) => {
            const a = points[i], b = points[nextIndex(i, ring.length)],
              length = dot(edge.dir, sub(b.p, a.p)), rate = dot(edge.dir, sub(b.v, a.v));
            return length > tolerance || (length >= -tolerance && rate > EPS);
          });
        if (kept.length === ring.length) return ring;
        ring = kept;
      }
      return [];
    }

    function strip(edge, a, b, c, d, low, high) {
      const shape = [[a,low],[b,low],[c,high],[d,high]], filtered = [];
      for (const passage of shape)
        if (!filtered.length || distance(filtered.at(-1)[0], passage[0]) > tolerance) filtered.push(passage);
      if (filtered.length > 1 && distance(filtered[0][0], filtered.at(-1)[0]) <= tolerance) filtered.pop();
      const flat = filtered.map(([p]) => p), measure = flat.length >= 3 ? area(flat) : 0;
      if (measure <= tolerance * tolerance) return;
      const planar = flat.map(world), sd = P.geometry.profileDistance(planar),
        rect = {
          min: [0,1].map(i => Math.min(...planar.map(p => p[i]))),
          max: [0,1].map(i => Math.max(...planar.map(p => p[i])))
        };
      panels.push({ edge, sd, bounds: rect, measure });
      faces.push({ key: edge.key + '/' + faces.length, edge: edge.key, pitch: edge.pitch,
        points: filtered.map(([p,h]) => atY(p,h)), planar, rise: [low, high] });
    }

    trace:
    while (active.length) {
      if (work.events >= maxEvents) { status = 'budget'; reason = 'event limit'; break; }
      const wave = active.map(ring => ({
        ring, points: ring.map((edge, i) => vertex(ring[prevIndex(i, ring.length)], edge, time))
      }));
      if (wave.some(({ points }) => points.some(p => !p))) { status = 'degenerate'; reason = 'parallel wavefront'; break; }
      let best = null;
      function take(event) {
        if (event.dt < -timeTolerance || !Number.isFinite(event.dt)) return;
        event.dt = Math.max(0, event.dt);
        if (!best || event.dt < best.dt - timeTolerance ||
          (Math.abs(best.dt - event.dt) <= timeTolerance && best.kind === 'edge' && event.kind !== 'edge')) best = event;
      }
      for (const [w, region] of wave.entries()) {
        const { ring, points } = region;
        for (const [i, edge] of ring.entries()) {
          if (work.checks >= maxChecks) { status = 'budget'; reason = 'event search'; break trace; }
          work.checks++;
          const j = nextIndex(i, ring.length), rate = dot(edge.dir, sub(points[j].v, points[i].v)),
            run = dot(edge.dir, sub(points[j].p, points[i].p));
          if (rate < -EPS) take({ kind: 'edge', w, i, dt: -run / rate });
          if (!points[i].reflex) continue;
          for (const [other, front] of wave.entries()) for (const [slot, face] of front.ring.entries()) {
            if (work.checks >= maxChecks) { status = 'budget'; reason = 'event search'; break trace; }
            work.checks++;
            if (w === other && (slot === i || slot === prevIndex(i, ring.length))) continue;
            const rate = dot(points[i].v, face.normal) - face.speed;
            if (rate >= -EPS) continue;
            const dt = (rhs(face, time) - dot(points[i].p, face.normal)) / rate;
            if (dt < -timeTolerance || (best && dt > best.dt + timeTolerance)) continue;
            const p = shift(points[i], dt), a = shift(front.points[slot], dt),
              b = shift(front.points[nextIndex(slot, front.ring.length)], dt),
              along = dot(face.dir, sub(p, a)), span = dot(face.dir, sub(b, a));
            if (along < -tolerance || along > span + tolerance || span <= tolerance) continue;
            // Just-created reflex vertices may start on a nonadjacent continuation of their own edge.
            if (dt <= timeTolerance && w === other && ring[prevIndex(i, ring.length)].key === face.key) continue;
            take({ kind: w === other ? 'split' : 'join', w, i, other, slot, dt });
          }
        }
      }
      if (!best) { status = 'degenerate'; reason = 'wavefront did not close'; break; }
      const high = time + best.dt, snapshot = new Map(),
        { w, i } = best, source = active[w], vertexPoint = shift(wave[w].points[i], best.dt),
        edges = active.flat(), pairChecks = edges.length * (edges.length - 1) * 0.5;
      if (faces.length + edges.length > maxFaces) {
        status = 'budget'; reason = 'face limit'; break;
      }
      if (work.checks + pairChecks > maxChecks) { status = 'budget'; reason = 'ridge search'; break; }
      work.checks += pairChecks;
      for (const { ring, points } of wave) for (const [j, edge] of ring.entries()) {
        const start = points[j], end = points[nextIndex(j, ring.length)],
          a = shift(start, best.dt), b = shift(end, best.dt);
        snapshot.set(edge.token, { a, b });
        if (best.dt <= timeTolerance) continue;
        strip(edge, start.p, end.p, b, a, time, high);
        if (distance(a, start.p) > tolerance)
          arcs.push({ a: atY(start.p, time), b: atY(a, high), kind: start.reflex ? 'valley' : 'ridge',
            edges: [ring[prevIndex(j, ring.length)].key, edge.key] });
      }
      for (const [i, a] of edges.entries()) for (let j = i + 1; j < edges.length; j++) {
        const b = edges[j];
        if (dot(a.normal, b.normal) > -1 + EPS || Math.abs(det(a.normal,b.normal)) >= EPS ||
          Math.abs(rhs(a,high) + rhs(b,high)) > tolerance) continue;
        const front = snapshot.get(a.token), back = snapshot.get(b.token), first = dot(a.dir, front.a),
          lo = Math.max(first, dot(a.dir, back.b)), hi = Math.min(dot(a.dir,front.b), dot(a.dir,back.a));
        if (hi - lo <= tolerance) continue;
        const start = front.a.map((v, k) => v + (lo - first) * a.dir[k]),
          end = front.a.map((v, k) => v + (hi - first) * a.dir[k]),
          names = [a.key,b.key].sort(), coords = [start,end].map(p => p.map(v => Math.round(v / tolerance)).join(',')).sort(),
          key = JSON.stringify([names,coords,Math.round(high / timeTolerance)]);
        if (flatRidges.has(key)) continue;
        flatRidges.add(key);
        arcs.push({ a: atY(start,high), b: atY(end,high), kind: 'ridge', edges: names });
      }
      events.push({ kind: best.kind, at: atY(vertexPoint, high), time: high });
      work.events++;
      if (best.kind === 'split' || best.kind === 'join') {
        const target = active[best.other], hit = target[best.slot], copy = { ...hit, token: token++ },
          rotate = (array, start) => array.slice(start).concat(array.slice(0, start)),
          around = rotate(source, i);
        snapshot.set(copy.token, snapshot.get(hit.token));
        if (best.kind === 'split') {
          const split = around.indexOf(hit);
          active.splice(w, 1, around.slice(0, split + 1), [copy, ...around.slice(split + 1)]);
        } else {
          const other = rotate(target, best.slot);
          active = active.filter((_, i) => i !== w && i !== best.other);
          active.push([...around, copy, ...other.slice(1), hit]);
        }
      } else source.splice(i,1);
      time = high;
      active = active.map(ring => normalize(ring, time, snapshot));
      if (active.some(ring => ring === null)) { status = 'degenerate'; reason = 'unresolved simultaneous event'; break; }
      active = active.filter(ring => ring.length >= 3);
    }

    const coverage = panels.reduce((sum, p) => sum + p.measure, 0);
    if (status === 'ok' && Math.abs(coverage - loopArea) > Math.max(1e-7 * loopArea, 12 * tolerance * tolerance)) {
      status = 'degenerate';
      reason = 'roof faces do not cover the footprint';
    }
    function query(x, z) {
      if (!Number.isFinite(x) || !Number.isFinite(z)) throw new Error('Roof coordinates must be finite');
      const here = local([x,z]);
      for (const { edge, bounds: rect, sd } of panels) {
        if (x < rect.min[0] - tolerance || x > rect.max[0] + tolerance ||
          z < rect.min[1] - tolerance || z > rect.max[1] + tolerance || sd(x,z) > tolerance) continue;
        return { height: I.roofHeight(edge.normal,here,edge.c,edge.speed), edge: edge.key, pitch: edge.pitch };
      }
      return null;
    }
    function solid({ base = 0, thickness = 0.11 } = {}) {
      if (status !== 'ok' || !Number.isFinite(base) || !Number.isFinite(thickness) || thickness <= 0)
        throw new Error('A roof solid needs a complete roof and positive thickness');
      return P.data.freeze({
        bounds: { min: [bounds.min[0], base - thickness, bounds.min[1]], max: [bounds.max[0], base + time, bounds.max[1]] },
        cost: panels.length + profile.cost,
        sd(x, y, z) {
          const local = query(x,z), top = base + (local?.height ?? 0);
          return I.roofDistance(profile.sd(x,z),y,top,thickness);
        }
      });
    }
    return P.data.freeze({ status, reason, profile, faces, arcs, events, height: time,
      coverage, area: loopArea, work, query, solid });
  }
  return weightedRoof;
}
