// ColorClusters and ClusterCoherence use typed label buffers, Map keys and
// reference identity for history. Keep those host objects stable across frames.
export function tracking(T,selectors){
  const directions = [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, -1], [-1, 1], [1, 1]];
  function history() {
    let last;
    return Object.freeze({ previous: () => last, store: value => { last = value; }, clear: () => { last = undefined; } });
  }

  function adjacent(p, w, size, visit) {
    const x = p % w;
    if (x) visit(p - 1);
    if (x < w - 1) visit(p + 1);
    if (p >= w) visit(p - w);
    if (p < size - w) visit(p + w);
  }

  function segment(pixels, domain, profiles, w) {
    const labels = new Uint32Array(pixels.length), parts = [null];
    for (let p = 0; p < pixels.length; p++) {
      if (!domain[p] || labels[p]) continue;
      const slot = domain[p], color = pixels[p], policy = profiles[slot].rule.coherence.get(color);
      if (!policy) continue;
      const label = parts.length, cells = [p];
      labels[p] = label;
      for (let i = 0; i < cells.length; i++) adjacent(cells[i], w, pixels.length, q => {
        if (labels[q] || domain[q] !== slot || pixels[q] !== color) return;
        labels[q] = label;
        cells.push(q);
      });
      parts.push({ slot, color, policy, cells, area:cells.length });
    }
    return { labels, parts };
  }

  function link(current, previous, address) {
    const parents = [null], children = previous.parts.map(() => []);
    for (let label = 1; label < current.parts.length; label++) {
      const { cells, color, area, policy } = current.parts[label], counts = new Map();
      for (const p of cells) {
        const before = previous.labels[address[p]];
        if (before && previous.parts[before].color === color) counts.set(before, (counts.get(before) ?? 0) + 1);
      }
      parents[label] = [];
      for (const [before, hits] of counts) {
        if (!T.connected(hits,policy.overlap,area,previous.parts[before].area)) continue;
        parents[label].push({ before, hits });
        children[before].push(label);
      }
    }
    return { parents, children };
  }

  function reproject(frame, owners, slots, profiles, previous, project, maxMotion) {
    const { w, h } = frame, address = new Int32Array(w * h).fill(-1), centers = new Map();
    for (let p = 0; p < slots.length; p++) {
      if (!slots[p]) continue;
      const owner = owners[p], x = p % w, y = Math.floor(p / w);
      let u = x, v = y, priorCenter;
      if (project) {
        if (!centers.has(owner)) centers.set(owner, project(owner - 1, w, h));
        const center = centers.get(owner);
        if (!center || !previous) continue;
        priorCenter = previous.centers.get(owner);
        if (!priorCenter) continue;
        const point=T.reproject(x,y,center[0],center[1],center[2],priorCenter[0],priorCenter[1],priorCenter[2],maxMotion);
        if(!point.length)continue;
        [u,v]=point;
      }
      if (!previous || u < 0 || u >= w || v < 0 || v >= h) continue;
      const q = v * w + u, priorSlot = previous.domain[q];
      if (!priorSlot || previous.keys[priorSlot] !== profiles[slots[p]].key) continue;
      if (priorCenter) {
        const surface = previous.centers.get(previous.owners[q]);
        if (!surface || T.occluded(surface[3],priorCenter[3])) continue;
      }
      address[p] = q;
    }
    return { address, centers };
  }

  function donor(part, pixels, domain, profiles, w) {
    const votes = new Map(), colors = profiles[part.slot].rule.coherence;
    for (const p of part.cells) adjacent(p, w, pixels.length, q => {
      const color = pixels[q];
      if (domain[q] === part.slot && !colors.has(color)) votes.set(color, (votes.get(color) ?? 0) + 1);
    });
    let best, support = 0;
    for (const [color, count] of votes) if (T.donor(count,support,color,best??0)) {
      best = color;
      support = count;
    }
    return best;
  }

  function sustain(raw, pixels, domain, profiles, previous, address, w) {
    const pending = new Map(), missed = new Map(), held = new Set();
    const report = { heldPixels:0, editedPixels:0, deferredBirths:0, deferredSplits:0, deferredMerges:0 };
    if (!previous) {
      for (const part of raw.parts.slice(1)) part.age = part.policy.birthFrames;
      return { pending, missed, report, colors:pixels };
    }

    const observed = link(raw, previous.raw, address);
    const visible = link(raw, previous.shown, address);
    const colors = pixels.slice(), bridges = new Set();
    function waiting(key, frames) {
      const n = T.age(previous.pending.get(key)??0);
      pending.set(key, n);
      return n < frames;
    }
    for (let i = 1; i < visible.children.length; i++) {
      const part = previous.shown.parts[i], { id, misses } = part;
      const children = visible.children[i];
      const policy = children.length ? raw.parts[children[0]].policy : part.policy;
      if (children.length > 1 && waiting('split/' + id, policy.splitFrames)) {
        bridges.add(i);
        report.deferredSplits++;
      }
      const count = children.length ? 0 : misses + 1;
      missed.set(id, count);
      if (count && count <= policy.holdFrames) held.add(i);
    }
    // Ensure a reused background swatch still belongs to the current palette domain.
    const present = new Map();
    function available(slot) {
      if (!present.size) for (let p = 0; p < pixels.length; p++) {
        const key = domain[p];
        if (!key) continue;
        if (!present.has(key)) present.set(key, new Set());
        present.get(key).add(pixels[p]);
      }
      return present.get(slot);
    }
    for (let i = 1; i < raw.parts.length; i++) {
      const part = raw.parts[i], matches = visible.parents[i], { birthFrames, mergeFrames } = part.policy;
      part.age = T.age(observed.parents[i].reduce((age, { before }) =>
        Math.max(age, previous.raw.parts[before].age), 0));
      const birth = !matches.length && part.age < birthFrames;
      const ids = matches.map(({ before }) => previous.shown.parts[before].id).sort((a, b) => a - b);
      const merge = ids.length > 1 && waiting('merge/' + ids.join(','), mergeFrames);
      if (!birth && !merge) continue;
      const chosen = donor(part, pixels, domain, profiles, w);
      if (chosen === undefined) continue;
      if (birth) report.deferredBirths++;
      if (merge) report.deferredMerges++;
      const parents = new Set(matches.map(({ before }) => before));
      const policyColors = profiles[part.slot].rule.coherence;
      for (const p of part.cells) {
        const q = address[p];
        if (merge && parents.has(previous.shown.labels[q])) continue;
        if (merge && q < 0) continue;
        const prior = previous.colors[q];
        colors[p] = merge && !policyColors.has(prior) && available(part.slot)?.has(prior) ? prior : chosen;
      }
    }
    for (let p = 0; p < pixels.length; p++) {
      // A retained footprint only fills currently untracked tones.
      if (raw.labels[p]) continue;
      const before = previous.shown.labels[address[p]];
      if (!held.has(before) && !bridges.has(before)) continue;
      colors[p] = previous.shown.parts[before].color;
      if (held.has(before)) report.heldPixels++;
    }
    for (let p = 0; p < pixels.length; p++) if (colors[p] !== pixels[p]) report.editedPixels++;
    return { pending, missed, report, colors };
  }

  function track(shown, previous, address, missed, w, profiles, nextId) {
    const events = [], assigned = new Set();
    const ancestry = previous && link(shown, previous.shown, address);
    if (ancestry) {
      const pairs = [];
      ancestry.parents.forEach((parents, label) => {
        for (const { before, hits } of parents ?? []) pairs.push({ label, before, hits });
      });
      pairs.sort((a, b) => b.hits - a.hits || previous.shown.parts[a.before].id - previous.shown.parts[b.before].id ||
        a.label - b.label);
      for (const { label, before } of pairs) {
        const part = shown.parts[label], id = previous.shown.parts[before].id;
        if (part.id || assigned.has(id)) continue;
        part.id = id;
        part.misses = missed.get(id) ?? 0;
        assigned.add(id);
      }
    }
    const clusters = [];
    for (const part of shown.parts.slice(1)) {
      part.id ??= nextId++;
      part.misses ??= 0;
      if (part.id > 0xffffffff) throw new RangeError('Cluster coherence exhausted its label IDs');
      let extent=[];
      for(let i=0;i<part.cells.length;i+=1024)extent=T.extent(part.cells.slice(i,i+1024),w,extent);
      const dimensions=T.measure(...extent,part.area);
      clusters.push({ id:part.id, target:profiles[part.slot].target, swatch:'#' + part.color.toString(16).padStart(6,'0'),
        area:part.area, bounds:dimensions.slice(0,4), center:dimensions.slice(4), held:part.misses > 0 });
    }
    if (ancestry) {
      const prior = previous.shown.parts;
      ancestry.children.forEach((children, before) => {
        if (!before) return;
        const from = [prior[before].id], to = children.map(i => shown.parts[i].id).sort((a,b)=>a-b);
        if (to.length > 1) events.push({ type:'split', from, to });
        if (!to.length) events.push({ type:'disappear', from, to });
      });
      ancestry.parents.forEach((parents, label) => {
        if (!label) return;
        const from = parents.map(({before}) => prior[before].id).sort((a,b)=>a-b), to = [shown.parts[label].id];
        if (from.length > 1) events.push({ type:'merge', from, to });
        if (!from.length) events.push({ type:'appear', from, to });
      });
    }
    return { clusters:clusters.sort((a,b)=>a.id-b.id), events, nextId };
  }

  const compact = ({labels, parts}) => ({ labels, parts:parts.map(part => {
    if (!part) return null;
    const { color, area, age, id, misses, policy } = part;
    return { color, area, age, id, misses, policy };
  }) });

  function temporal(frame, rgb, { owners, domain, locked, profiles, plan }, {
    history, source, time = 0, reset = false, project, projection, captureLabels = false
  } = {}) {
    const { w, h } = frame, size = w * h;
    if (size > 1048576) throw new RangeError('Cluster coherence exceeds its art pixel budget');
    const last = history?.previous();
    const previous = !reset && last?.source === source && last?.w === w && last.h === h &&
      last.key === plan.key && last.projection === projection && last.time <= time &&
      Boolean(last.projected) === Boolean(project) ? last : null;
    const slots = new Uint32Array(size), pixels = new Uint32Array(size);
    for (let p = 0, q = 0; p < size; p++, q += 3) {
      if (locked[p] || !profiles[domain[p]]?.rule.coherence.size) continue;
      slots[p] = domain[p];
      pixels[p] = rgb[q] << 16 | rgb[q+1] << 8 | rgb[q+2];
    }
    const { address, centers } = reproject(frame, owners, slots, profiles, previous, project, plan.maxMotion);
    const raw = segment(pixels, slots, profiles, w);
    const { pending, missed, report, colors } = sustain(raw, pixels, slots, profiles, previous, address, w);
    const shown = report.editedPixels ? segment(colors, slots, profiles, w) : raw;
    const { clusters, events, nextId } = track(shown, previous, address, missed, w, profiles, previous?.nextId ?? 1);
    const output = report.editedPixels ? rgb.slice() : rgb;
    if (report.editedPixels) for (let p = 0, q = 0; p < size; p++, q += 3) {
      if (colors[p] === pixels[p]) continue;
      output[q] = colors[p] >> 16;
      output[q+1] = colors[p] >> 8 & 255;
      output[q+2] = colors[p] & 255;
    }
    if (history) {
      const recorded = compact(raw);
      history.store({ source, time, projection, projected:Boolean(project), w, h, key:plan.key, nextId, pending, centers,
        domain:slots, keys:profiles.map(profile=>profile?.key), ...(project && { owners:owners.slice() }),
        colors, raw:recorded, shown:shown === raw ? recorded : compact(shown) });
    }
    const labels = captureLabels && Uint32Array.from(shown.labels, label => shown.parts[label]?.id ?? 0);
    return { rgb:output, tracking:{ w, h, ...report, clusters, events, ...(labels && { labels }) } };
  }

  function apply(frame, passes, plan, world, options) {
    const { w, h, rgb, alpha, inkMask, effectsMask } = frame, count = w * h;
    const owners = passes?.splatId;
    const empty = { rgb, changedPixels: 0, mergedClusters: 0 };
    if (!owners || !plan) return empty;
    const { rules } = plan, targetAt = selectors.index(world).row;
    const { protected: protectedPixels, paletteOwner, paletteOwners, emission } = passes;
    const byTarget = new Map(), bySplat = new Map(), profiles = [null];
    const domain = new Uint32Array(count), locked = new Uint8Array(count);
    const colorAt = p => (rgb[3 * p] << 16) | (rgb[3 * p + 1] << 8) | rgb[3 * p + 2];
    function domainOf(owner, palette) {
      const i = owner - 1, key = palette ? i + ':' + palette : i;
      if (bySplat.has(key)) return bySplat.get(key);
      const target = targetAt(i);
      let choices = byTarget.get(target);
      if (!choices) {
        const rule = rules.findLast(rule => selectors.matches(rule.select, target));
        const blocked = rule && rule.targets.some(filter => selectors.matches(filter, target));
        byTarget.set(target, choices = { rule: rule && (rule.minPixels > 1 || rule.coherence.size) &&
          !target.mediumKind ? rule : null, blocked, slots: new Map() });
      }
      let id = 0;
      if (choices.rule) {
        id = choices.slots.get(palette);
        if (id === undefined) {
          id = profiles.length;
          choices.slots.set(palette, id);
          const key = choices.rule.coherence.size ? JSON.stringify([
            Object.entries(target).sort(([a], [b]) => a.localeCompare(b)),
            paletteOwners?.[palette] ?? [palette, options?.palette]
          ]) : undefined;
          profiles.push({ ...choices, target, key });
        }
      }
      bySplat.set(key, id);
      return id;
    }

    let eligible = false;
    for (let p = 0; p < count; p++) {
      const owner = owners[p];
      if (!owner || owner > world.count || alpha?.[p] === 0) continue;
      const slot = domainOf(owner, paletteOwner?.[p] ?? 0);
      if (!slot) continue;
      const { rule, blocked } = profiles[slot], i = p * 3;
      domain[p] = slot;
      locked[p] = Number(blocked || rule.swatches.has(colorAt(p)) || rule.details &&
        Boolean(protectedPixels?.[p] || inkMask?.[p] || effectsMask?.[p] ||
          (world.data[(owner - 1) * 16 + 11] & 32) ||
          (emission && T.emissive(emission[i],emission[i+1],emission[i+2]))));
      eligible ||= !locked[p];
    }
    function finish(result) {
      if (!plan.coherent) return result;
      const coherent = temporal(frame, result.rgb, { owners, domain, locked, profiles, plan },
        { ...options, source:options?.source ?? world });
      let changedPixels = result.changedPixels;
      if (coherent.rgb !== result.rgb) {
        changedPixels = 0;
        for (let q = 0; q < rgb.length; q += 3)
          changedPixels += Number(rgb[q] !== coherent.rgb[q] || rgb[q+1] !== coherent.rgb[q+1] || rgb[q+2] !== coherent.rgb[q+2]);
      }
      return { ...result, ...coherent, changedPixels };
    }
    if (!eligible) return finish(empty);
    for (let p = 0; p < count; p++) {
      if (!domain[p] || locked[p] || !profiles[domain[p]].rule.boundaries) continue;
      if (T.border(p,w,count) ||
          domain[p - 1] !== domain[p] || domain[p + 1] !== domain[p] ||
          domain[p - w] !== domain[p] || domain[p + w] !== domain[p]) locked[p] = 1;
    }

    function adjacent(p, limit, visit) {
      const x = p % w, y = Math.floor(p / w), source = domain[p];
      for (let d = 0; d < limit; d++) {
        const [dx, dy] = directions[d];
        if (x + dx < 0 || x + dx >= w || y + dy < 0 || y + dy >= h) continue;
        const q = p + dx + dy * w;
        if (domain[q] !== source || locked[q]) continue;
        if (dx && dy && (domain[p + dx] !== source || locked[p + dx]) &&
            (domain[p + dy * w] !== source || locked[p + dy * w])) continue;
        visit(q, d);
      }
    }
    const spatial = rules.some(rule => rule.minPixels > 1);
    if (!spatial) return finish(empty);
    const labels = new Uint32Array(count), next = new Int32Array(count).fill(-1), components = [null];
    for (let p = 0; p < count; p++) {
      if (!domain[p] || locked[p] || labels[p] || profiles[domain[p]].rule.minPixels === 1) continue;
      const id = components.length, color = colorAt(p);
      const component = { parent: id, color, start: p, end: p, size: 1, rule: profiles[domain[p]].rule };
      labels[p] = id;
      for (let q = p; q >= 0; q = next[q]) adjacent(q, 4, neighbor => {
        if (labels[neighbor] || colorAt(neighbor) !== color) return;
        labels[neighbor] = id;
        next[component.end] = neighbor;
        component.end = neighbor;
        component.size++;
      });
      components.push(component);
    }

    function root(id) {
      while (id !== components[id].parent) {
        const direct = components[id].parent;
        id = components[id].parent = components[direct].parent;
      }
      return id;
    }
    let mergedClusters = 0;
    for (let id = 1; id < components.length; id++) {
      if (components[id].parent !== id) continue;
      let active = id;
      while (components[active].size < components[active].rule.minPixels) {
        const source = components[active], votes = new Map();
        for (let p = source.start; p >= 0; p = next[p]) adjacent(p, directions.length, (q, d) => {
          const other = root(labels[q]);
          if (other === active) return;
          let vote = votes.get(other);
          if (!vote) votes.set(other, vote = { support: 0, edge: false });
          vote.support += source.rule.weights[d];
          vote.edge ||= d < 4;
        });
        let best = 0, score = -1;
        for (const [other, { support, edge }] of votes) {
          if (!edge) continue;
          const candidate = components[other];
          const value = source.color === candidate.color ? Infinity : T.support(source.color,candidate.color,support);
          if (T.wins(value,score,candidate.size,components[best]?.size??0,other,best)) {
            best = other;
            score = value;
          }
        }
        if (!best) break;
        const target = components[best];
        source.parent = best;
        next[target.end] = source.start;
        target.end = source.end;
        target.size += source.size;
        active = best;
        mergedClusters++;
      }
    }
    if (!mergedClusters) return finish(empty);
    const output = rgb.slice();
    let changedPixels = 0;
    for (let p = 0; p < count; p++) {
      if (!labels[p]) continue;
      const color = components[root(labels[p])].color;
      if (color === colorAt(p)) continue;
      output[3 * p] = color >> 16;
      output[3 * p + 1] = color >> 8 & 255;
      output[3 * p + 2] = color & 255;
      changedPixels++;
    }
    return finish({ rgb: output, changedPixels, mergedClusters });
  }

  return {apply,history};
}
