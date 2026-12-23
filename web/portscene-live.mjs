// Live node maps, snapshots and renderer bindings retain their JS identity.
// Adapted from p24-live-scene-graph and p24-scene-bindings.
import {point as vec,xyz as unpack,axes,rows} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function hierarchy(I,load){
  const frameOf=f=>({axes:axes(f.matrix),offset:vec(f.position)});
  const matrixOf=m=>rows(m).map(numberValue);
  const {V,M}=load('KIT'),freeze=load('KIT.procedural.data.freeze');
  const check = (ok, message) => {
    if (!ok) throw new TypeError('Scene hierarchy: ' + message);
  };
  const record = o =>
    o && typeof o === 'object' && !Array.isArray(o) && [Object.prototype, null].includes(Object.getPrototypeOf(o));
  const fields = (o, allowed) => record(o) && Object.keys(o).every(k => allowed.includes(k));
  const name = s =>
    typeof s === 'string' &&
    s.length<=128 && I.validId(s.split('').map(c=>c.charCodeAt(0))) &&
    !['__proto__', 'prototype', 'constructor'].includes(s);
  const vector = (v, n) =>
    v &&
    v.length === n &&
    (Array.isArray(v) || ArrayBuffer.isView(v)) &&
    Array.from(v).every(x => Number.isFinite(x) && Math.abs(x) <= 1e8);
  function transform(raw = {}) {
    check(fields(raw, ['position', 'rotation', 'scale', 'matrix']), 'unknown transform field');
    const position = raw.position ?? [0, 0, 0];
    check(vector(position, 3), 'invalid position');
    let matrix;
    if (raw.matrix !== undefined) {
      check(
        raw.rotation === undefined && raw.scale === undefined && vector(raw.matrix, 9),
        'matrix replaces rotation and scale'
      );
      matrix = Array.from(raw.matrix);
    } else {
      const rotation = raw.rotation ?? [0,0,0,1],
        scale = raw.scale ?? 1,
        s = typeof scale === 'number' ? [scale, scale, scale] : scale;
      check(
        vector(s, 3) && Array.from(s).every(v => Math.abs(v) >= 1e-6 && Math.abs(v) <= 1e6),
        'scale must be finite and nonzero'
      );
      if(rotation?.length!==4||!(Array.isArray(rotation)||ArrayBuffer.isView(rotation))||
          !Array.from(rotation).every(Number.isFinite))
        throw new TypeError('Quaternion: expected four finite components');
      const n=numberValue(I.rotationLength(...rotation));
      if(!(n>1e-12&&Number.isFinite(n)))throw new TypeError('Quaternion: rotation must have nonzero finite norm');
      matrix=matrixOf(I.rotationAxes(vec(rotation),rotation[3],n,vec(s)));
    }
    check(I.invertible(axes(matrix)), 'transform is singular or ill-conditioned');
    return Object.freeze({position:Object.freeze(Array.from(position)),matrix:Object.freeze(matrix)});
  }
  const identity = () => ({ position: [0, 0, 0], matrix: M.id() });
  const point=(frame,p)=>unpack(I.point(frameOf(frame),vec(p))).map(numberValue);
  function compose(a,b){
    const result=I.compose(frameOf(a),frameOf(b));
    return transform({position:unpack(result.offset).map(numberValue),matrix:matrixOf(result.axes)});
  }
  function inverse(frame){
    const determinant=numberValue(I.determinant(axes(frame.matrix)));
    check(Number.isFinite(determinant) && determinant !== 0, 'frame cannot be inverted at numeric precision');
    const result=I.inverse(frameOf(frame)),matrix=matrixOf(result.axes),position=unpack(result.offset).map(numberValue);
    check([...matrix, ...position].every(Number.isFinite), 'inverse exceeds numeric precision');
    return Object.freeze({matrix:Object.freeze(matrix),position:Object.freeze(position)});
  }
  function reference(raw) {
    if (raw === null || raw === undefined) return null;
    if (typeof raw === 'string') {
      check(name(raw), 'invalid node ID');
      return { node: raw };
    }
    check(
      fields(raw, ['node', 'socket']) && name(raw.node) && (raw.socket === undefined || name(raw.socket)),
      'invalid node/socket reference'
    );
    return { ...raw };
  }
  const same = (a, b) =>
    a.visible === b.visible &&
    a.position.every((v, i) => v === b.position[i]) &&
    a.matrix.every((v, i) => v === b.matrix[i]);
  function create(definition = { nodes: {} }) {
    check(
      fields(definition, ['nodes']) && record(definition.nodes) && Object.keys(definition.nodes).length <= 4096,
      'expected at most 4096 nodes'
    );
    const nodes = new Map(),
      worlds = new Map(),
      dirty = new Set();
    let childrenIndex = new Map();
    const reindex = () => {
      childrenIndex = new Map();
      for (const [id, row] of nodes) {
        const key = row.parent?.node ?? null;
        if (!childrenIndex.has(key)) childrenIndex.set(key, []);
        childrenIndex.get(key).push(id);
      }
    };
    let revision = 0,
      worldVersion = 0,
      order = [];
    function parse(id, row) {
      check(
        name(id) && fields(row, ['parent', 'transform', 'visible', 'sockets', 'kind', 'label']),
        'invalid node ' + id
      );
      const { visible = true, sockets = {}, kind = 'group', label = id } = row;
      check(
        typeof visible === 'boolean' &&
          record(sockets) &&
          Object.keys(sockets).length <= 128 &&
          name(kind) &&
          typeof label === 'string' &&
          label.length <= 256,
        'invalid node settings ' + id
      );
      return {
        parent: reference(row.parent),
        local: transform(row.transform),
        visible,
        kind,
        label,
        sockets: new Map(
          Object.entries(sockets).map(([key, value]) => {
            check(name(key), 'invalid socket ID');
            return [key, transform(value)];
          })
        )
      };
    }
    for (const [id, row] of Object.entries(definition.nodes)) nodes.set(id, parse(id, row));
    function topology(candidate = nodes) {
      const ids=Array.from(candidate.keys()),slots=new Map(ids.map((id,i)=>[id,i]));
      const parents=ids.map(id=>candidate.get(id).parent);
      const result=I.hierarchy(parents.map((ref,index)=>({
        index,parent:slots.get(ref?.node)??ids.length,
        missing:!!ref&&!slots.has(ref.node),
        missingSocket:ref?.socket!==undefined&&!candidate.get(ref.node)?.sockets.has(ref.socket)
      })),ids.length);
      const ref=parents[result.id];
      check(result.error!==1,'maximum parent depth is 128');
      check(result.error!==2,'parent cycle at '+ids[result.id]);
      check(result.error!==3,'missing parent '+ref?.node);
      check(result.error!==4,'missing parent socket '+ref?.socket);
      return result.order.map(i=>ids[i]);
    }
    order = topology();
    reindex();
    for (const id of nodes.keys()) dirty.add(id);
    const requireNode = id => {
      check(nodes.has(id), 'unknown node ' + id);
      return nodes.get(id);
    };
    function subtreeIds(id){
      const slots=new Map(order.map((key,i)=>[key,i]));
      const parents=order.map(key=>slots.get(nodes.get(key).parent?.node)??order.length);
      return I.descendants(parents,slots.get(id)).map(i=>order[i]);
    }
    function invalidate(id) {
      for(const key of subtreeIds(id))dirty.add(key);
      revision++;
    }
    function update() {
      const changed = [];
      for (const id of order) {
        if (!dirty.has(id)) continue;
        const row = nodes.get(id);
        let base = identity(),
          visible = row.visible;
        if (row.parent) {
          const p = worlds.get(row.parent.node);
          base = p;
          if (row.parent.socket) base = compose(p, nodes.get(row.parent.node).sockets.get(row.parent.socket));
          visible = visible && p.visible;
        }
        const next = { ...compose(base, row.local), visible };
        if (!worlds.has(id) || !same(worlds.get(id), next)) {
          worlds.set(id, freeze({ ...next, version: ++worldVersion }));
          changed.push(id);
        }
        dirty.delete(id);
      }
      return { revision, changed };
    }
    function frame(raw) {
      const ref = reference(raw);
      check(ref, 'a node reference is required');
      const row = requireNode(ref.node);
      update();
      const world = worlds.get(ref.node);
      if (!ref.socket) return world;
      check(row.sockets.has(ref.socket), 'unknown socket ' + ref.socket);
      return freeze({ ...compose(world, row.sockets.get(ref.socket)), visible: world.visible, version: world.version });
    }
    function setLocal(id, raw) {
      const row = requireNode(id),
        next = transform(raw);
      if (
        row.local.position.every((v, i) => v === next.position[i]) &&
        row.local.matrix.every((v, i) => v === next.matrix[i])
      )
        return api;
      row.local = next;
      invalidate(id);
      return api;
    }
    function snapshot() {
      return {
        nodes: Object.fromEntries(
          [...nodes].map(([id, row]) => [
            id,
            {
              parent: row.parent ? { ...row.parent } : null,
              transform: { position: row.local.position.slice(), matrix: row.local.matrix.slice() },
              visible: row.visible,
              kind: row.kind,
              label: row.label,
              sockets: Object.fromEntries(
                [...row.sockets].map(([key, value]) => [
                  key,
                  { position: value.position.slice(), matrix: value.matrix.slice() }
                ])
              )
            }
          ])
        )
      };
    }
    const baseline = snapshot();
    const api = {
      get revision() {
        return revision;
      },
      get size() {
        return nodes.size;
      },
      update,
      frame,
      world: frame,
      has: id => nodes.has(id),
      ids: () => Array.from(nodes.keys()),
      local(id) {
        const f = requireNode(id).local;
        return freeze({ position: f.position.slice(), matrix: f.matrix.slice() });
      },
      node(id) {
        const row = requireNode(id);
        return freeze({
          id,
          parent: row.parent ? { ...row.parent } : null,
          kind: row.kind,
          label: row.label,
          visible: row.visible,
          transform: api.local(id),
          sockets: Array.from(row.sockets.keys())
        });
      },
      children(id = null) {
        if (id !== null) requireNode(id);
        return [...(childrenIndex.get(id) ?? [])];
      },
      setLocal,
      setWorld(id, raw) {
        const row = requireNode(id),
          world = transform(raw),
          base = row.parent ? frame(row.parent) : identity();
        return setLocal(id, compose(inverse(base), world));
      },
      setVisible(id, visible) {
        const row = requireNode(id);
        check(typeof visible === 'boolean', 'visibility must be boolean');
        if (row.visible !== visible) {
          row.visible = visible;
          invalidate(id);
        }
        return api;
      },
      reparent(id, parent, { keepWorld = true } = {}) {
        const row = requireNode(id),
          next = reference(parent);
        check(typeof keepWorld === 'boolean', 'keepWorld must be boolean');
        const candidate = new Map(nodes);
        candidate.set(id, { ...row, parent: next });
        const nextOrder = topology(candidate),
          world = keepWorld ? frame(id) : null,
          local = keepWorld ? compose(inverse(next ? frame(next) : identity()), world) : row.local;
        row.parent = next;
        row.local = local;
        order = nextOrder;
        reindex();
        invalidate(id);
        return api;
      },
      setSocket(id, key, raw) {
        const row = requireNode(id);
        check(
          (name(key) && row.sockets.size < 128) || row.sockets.has(key),
          'invalid socket or socket budget exceeded'
        );
        const next = transform(raw);
        row.sockets.set(key, next);
        worlds.delete(id);
        invalidate(id);
        return api;
      },
      removeSocket(id, key) {
        const row = requireNode(id);
        check(row.sockets.has(key), 'unknown socket ' + key);
        check(
          ![...nodes.values()].some(n => n.parent?.node === id && n.parent.socket === key),
          'socket still has children'
        );
        row.sockets.delete(key);
        worlds.delete(id);
        invalidate(id);
        return api;
      },
      add(id, row = {}) {
        check(!nodes.has(id) && nodes.size < 4096, 'duplicate node or node budget exceeded');
        const parsed = parse(id, row),
          candidate = new Map(nodes);
        candidate.set(id, parsed);
        const nextOrder = topology(candidate);
        nodes.set(id, parsed);
        order = nextOrder;
        reindex();
        invalidate(id);
        return api;
      },
      remove(id, { subtree = false } = {}) {
        requireNode(id);
        check(typeof subtree === 'boolean', 'subtree must be boolean');
        const remove = new Set(subtreeIds(id));
        check(subtree || remove.size === 1, 'node still has children');
        for (const key of remove) {
          nodes.delete(key);
          worlds.delete(key);
          dirty.delete(key);
        }
        order = topology();
        reindex();
        revision++;
        return api;
      },
      toWorld(raw, p) {
        check(vector(p, 3), 'invalid point');
        return point(frame(raw), p);
      },
      toLocal(raw, p) {
        check(vector(p, 3), 'invalid point');
        return point(inverse(frame(raw)), p);
      },
      direction(raw, v) {
        check(vector(v, 3), 'invalid direction');
        return M.app(frame(raw).matrix, v);
      },
      normal(raw, v) {
        check(vector(v, 3) && V.len(v) > 0, 'invalid normal');
        const n = M.app(M.tr(inverse(frame(raw)).matrix), v),
          l = V.len(n);
        check(Number.isFinite(l) && l > 0, 'normal exceeds numeric precision');
        return V.mul(n, 1 / l);
      },
      snapshot,
      reset() {
        const restored = create(baseline);
        nodes.clear();
        for (const [id, row] of Object.entries(restored.snapshot().nodes)) nodes.set(id, parse(id, row));
        worlds.clear();
        order = topology();
        reindex();
        dirty.clear();
        for (const id of nodes.keys()) dirty.add(id);
        revision++;
        return api;
      }
    };
    return Object.freeze(api);
  }
  const G={create,transform,compose,inverse,point,reference};
  return {...G,...bindings(I,load,G)};
}

function bindings(I,load,G){
  const K=load('KIT'),{M,V}=K;
  const TargetSelectors=load('TargetSelectors');
  const check = (ok, message) => {
    if (!ok) throw new TypeError('Scene bindings: ' + message);
  };
  const xyz = p => p && p.length === 3 && Array.from(p).every(Number.isFinite);
  const unit = v => V.mul(v, 1 / V.len(v));
  const owned = new WeakMap();
  function attach(world, graph, definition = {}) {
    check(
      world?.data instanceof Float32Array && world.count * 16 <= world.data.length && graph?.frame && graph?.snapshot,
      'expected a baked world and scene graph'
    );
    check(
      definition &&
        Object.keys(definition).every(k => ['geometry', 'sprites', 'lights', 'sockets', 'adapters'].includes(k)),
      'unknown binding table'
    );
    check(!owned.has(world), 'world already has hierarchy bindings');
    const stage = world.anim ?? K.stage(world),
      priorGraph = world.sceneGraph,
      priorRig = stage.rig,
      geometry = definition.geometry ?? [],
      sprites = definition.sprites ?? [],
      lights = definition.lights ?? [],
      sockets = definition.sockets ?? [],
      adapters = definition.adapters ?? [];
    for (const rows of [geometry, sprites, lights, sockets, adapters])
      check(Array.isArray(rows) && rows.length <= 4096, 'binding table exceeds budget');
    const ref = row => {
      const r = G.reference(row.socket === undefined ? row.node : { node: row.node, socket: row.socket });
      check(r && graph.has(r.node), 'unknown binding node');
      graph.frame(r);
      return r;
    };
    const generatedParts = new Set();
    const generatedPart = i => {
      let name = 'hierarchy.' + i;
      while (generatedParts.has(name) || (priorRig?.has(name) && priorRig.list[priorRig.names.indexOf(name)].length))
        name += '.';
      generatedParts.add(name);
      return name;
    };
    const claims = new Set(),
      prepared = geometry.map((row, i) => {
        check(
          row && Object.keys(row).every(k => ['node', 'socket', 'part', 'indices', 'selector'].includes(k)),
          'invalid geometry binding'
        );
        const reference = ref(row);
        check(
          [row.part, row.indices, row.selector].filter(v => v !== undefined).length === 1,
          'geometry needs part, indices or selector'
        );
        let indices;
        if (row.part !== undefined) {
          check(priorRig?.has(row.part), 'unknown rig part ' + row.part);
          indices = Array.from(priorRig.list[priorRig.names.indexOf(row.part)]);
        } else if (row.selector) {
          const selector = TargetSelectors.prepare(row.selector),
            metadata = TargetSelectors.index(world);
          indices = [];
          for (let j = 0; j < world.count; j++) if (TargetSelectors.matches(selector, metadata.row(j))) indices.push(j);
        } else {
          check(Array.isArray(row.indices) || ArrayBuffer.isView(row.indices), 'expected splat indices');
          indices = Array.from(row.indices);
        }
        check(
          indices.length &&
            new Set(indices).size === indices.length &&
            indices.every(j => Number.isSafeInteger(j) && j >= 0 && j < world.count && !claims.has(j)),
          'invalid or overlapping geometry ownership'
        );
        for (const j of indices) {
          check(row.part !== undefined || !priorRig?.bid[j], 'use an existing rig part binding for owned geometry');
          const kind = Math.round(world.data[j * 16 + 11]) % 16;
          check(kind !== 12 && kind !== 13, 'use a skeletal adapter for skinned geometry');
          claims.add(j);
        }
        return {
          ref: reference,
          indices,
          part: row.part ?? generatedPart(i),
          created: row.part === undefined,
          rest: G.inverse(graph.frame(reference))
        };
      });
    const ranges = new Map(),
      surfaceRows = sprites.map(row => {
        check(
          row && Object.keys(row).every(k => ['node', 'socket', 'atlas', 'first', 'count'].includes(k)),
          'invalid sprite binding'
        );
        const reference = ref(row),
          atlas = row.atlas ?? world.spriteSurfaces,
          { first = 0, count = atlas?.vertices?.length / 5 } = row;
        check(
          Object.isExtensible(atlas) &&
            atlas?.vertices instanceof Float32Array &&
            atlas.vertices.length % 15 === 0 &&
            Number.isSafeInteger(first) &&
            Number.isSafeInteger(count) &&
            first >= 0 &&
            count > 0 &&
            first % 3 === 0 &&
            count % 3 === 0 &&
            (first + count) * 5 <= atlas.vertices.length,
          'sprite binding needs a triangle-aligned vertex range'
        );
        const rows = ranges.get(atlas) ?? [];
        check(!rows.some(r => first < r.first + r.count && r.first < first + count), 'overlapping sprite ownership');
        rows.push({ first, count });
        ranges.set(atlas, rows);
        return {
          ref: reference,
          atlas,
          first,
          count,
          base: atlas.vertices.slice(first * 5, (first + count) * 5),
          rest: G.inverse(graph.frame(reference))
        };
      });
    const usedLights = new Set(),
      lightRows = lights.map(row => {
        check(
          row &&
            Object.keys(row).every(k =>
              ['node', 'socket', 'light', 'source', 'offset', 'direction', 'scaleRange', 'touch'].includes(k)
            ),
          'invalid light binding'
        );
        const reference = ref(row),
          light = row.light,
          source = row.source ?? { ...light };
        check(
          light && typeof light === 'object' && Object.isExtensible(light) && !usedLights.has(light),
          'expected a unique mutable light'
        );
        usedLights.add(light);
        const lamp = 'r' in light || 's' in light;
        check(!('shape' in light), 'area emitters need an adapter for their authored surface');
        const offset = row.offset ?? [0, 0, 0],
          direction = row.direction ?? [0, 0, 1],
          range = lamp ? source.r : source.radius;
        check(
          xyz(offset) &&
            xyz(direction) &&
            V.len(direction) > 0 &&
            Number.isFinite(range) &&
            range > 0 &&
            (row.scaleRange === undefined || typeof row.scaleRange === 'boolean') &&
            (row.touch === undefined || typeof row.touch === 'function'),
          'invalid light offset, direction or range'
        );
        check(Number.isFinite(lamp ? source.s : source.intensity), 'light needs finite strength');
        return {
          ref: reference,
          light,
          source,
          lamp,
          offset: Array.from(offset),
          direction: Array.from(direction),
          scaleRange: row.scaleRange ?? true,
          touch: row.touch,
          saved: { ...light, p: light.p?.slice(), dir: light.dir?.slice() }
        };
      });
    const socketNames = new Set();
    const socketRows = sockets.map(row => {
      check(
        row &&
          Object.keys(row).every(k => ['node', 'socket', 'name', 'direction'].includes(k)) &&
          typeof row.name === 'string' &&
          row.name.length,
        'invalid exported socket'
      );
      check(
        !socketNames.has(row.name) && xyz(row.direction ?? [0, 1, 0]) && V.len(row.direction ?? [0, 1, 0]) > 0,
        'invalid or duplicate exported socket'
      );
      socketNames.add(row.name);
      return {
        ref: ref(row),
        name: row.name,
        direction: row.direction ?? [0, 1, 0],
        previous: stage.sockets[row.name]
      };
    });
    const custom = adapters.map(row => {
      check(
        row &&
          Object.keys(row).every(k => ['node', 'socket', 'apply', 'restore'].includes(k)) &&
          typeof row.apply === 'function' &&
          (row.restore === undefined || typeof row.restore === 'function'),
        'invalid custom adapter'
      );
      return { ...row, ref: ref(row) };
    });
    let rig = priorRig,
      createdRig = false,
      disposed = false;
    if (prepared.length) {
      if (!rig) {
        rig = K.rig.fromGroups(stage, Object.fromEntries(prepared.map(r => [r.part, r.indices])));
        createdRig = true;
      } else for (const row of prepared) if (row.created) rig.assign(row.part, row.indices);
      for (const row of prepared) {
        const i = rig.names.indexOf(row.part),
          k = i * 12;
        row.initial = {
          matrix: Array.from(rig.M.subarray(k, k + 9)),
          position: Array.from(rig.M.subarray(k + 9, k + 12))
        };
      }
    }
    const controlled = Int32Array.from(claims),
      density = Float32Array.from(controlled, i => stage.D[i * 16 + 3]),
      lastAlpha = Float32Array.from(density),
      masked = new Uint8Array(controlled.length),
      rowByIndex = new Map();

    for (let j = 0; j < controlled.length; j++) rowByIndex.set(controlled[j], j);
    const resolve = row => {
      if (!graph.has(row.ref.node) || (row.ref.socket && !graph.node(row.ref.node).sockets.includes(row.ref.socket)))
        return row.last
          ? { ...row.last, visible: false, version: 'missing' }
          : { position: [0, 0, 0], matrix: M.id(), visible: false, version: 'missing' };
      return graph.frame(row.ref);
    };
    function pre() {
      if (disposed) return;
      for (let j = 0; j < controlled.length; j++) if (masked[j]) stage.D[controlled[j] * 16 + 3] = density[j];
    }
    function update() {
      if (disposed) return;
      graph.update();
      let moved = false;
      for (const row of prepared) {
        const frame = resolve(row);
        const part = rig.names.indexOf(row.part),
          actual = rig.M.subarray(part * 12, part * 12 + 12),
          changed = row.last?.version !== frame.version;
        if (changed) row.pose = G.compose(G.compose(frame, row.rest), row.initial);
        if (changed || row.applied?.some((v, i) => v !== actual[i])) {
          rig.set(row.part, row.pose.matrix, [0, 0, 0], row.pose.position);
          row.applied = rig.M.slice(part * 12, part * 12 + 12);
          moved = true;
        }
        row.last = frame;
      }
      if (moved) rig.apply();
      const changed = new Map();
      for (const row of surfaceRows) {
        const frame = resolve(row);
        if (row.last?.version !== frame.version || row.last?.visible !== frame.visible) {
          const delta = G.compose(frame, row.rest);
          for (let i = 0; i < row.count; i++) {
            const n = i * 5,
              target = (row.first + i) * 5,
              p = frame.visible ? G.point(delta, Array.from(row.base.subarray(n, n + 3))) : frame.position;
            row.atlas.vertices.set(p, target);
          }
          const prior = changed.get(row.atlas);
          changed.set(row.atlas, {
            first: Math.min(prior?.first ?? row.first, row.first),
            end: Math.max(prior?.end ?? row.first + row.count, row.first + row.count)
          });
        }
        row.last = frame;
      }
      for (const [atlas, range] of changed)
        load('SpriteSurface.markGeometryDirty')(atlas, { first: range.first, count: range.end - range.first });
      for (const row of lightRows) {
        const frame = resolve(row),
          p = G.point(frame, row.offset),
          dir = unit(M.app(frame.matrix, row.direction)),
          scale = row.scaleRange
            ? I.rangeScale(axes(frame.matrix))
            : 1,
          { light, source, lamp } = row;
        const before = JSON.stringify([light.p, light.dir, light.off, light.r, light.radius, light.s, light.intensity]);
        light.p = p;
        light.dir = dir;
        if (lamp) {
          light.r = source.r * scale;
          light.s = source.s;
          light.off = !!source.off || !frame.visible;
        } else {
          light.radius = source.radius * scale;
          light.intensity = frame.visible && source.off !== true ? source.intensity : 0;
        }
        if (before !== JSON.stringify([light.p, light.dir, light.off, light.r, light.radius, light.s, light.intensity]))
          row.touch?.();
        row.last = frame;
      }
      for (const row of custom) {
        const frame = resolve(row);
        if (row.last?.version !== frame.version || row.last?.visible !== frame.visible)
          row.apply(frame, { world, graph, stage });
        row.last = frame;
      }
      for (const row of socketRows) {
        const frame = resolve(row);
        if (frame.visible) stage.socket(row.name, frame.position, null, unit(M.app(frame.matrix, row.direction)));
        else delete stage.sockets[row.name];
      }
    }
    function post() {
      if (disposed) return;
      for (const row of prepared) {
        const visible = row.last?.visible ?? false;
        for (const i of row.indices) {
          const j = rowByIndex.get(i),
            offset = i * 16 + 3,
            free = rig.free[i] || stage.physicsOwned?.[i];
          density[j] = stage.D[offset];
          const value = visible || free ? density[j] : 0;
          masked[j] = !visible && !free ? 1 : 0;
          stage.D[offset] = value;
          if (value !== lastAlpha[j]) stage.touch(i);
          lastAlpha[j] = value;
        }
      }
    }
    const binding = {
      pre,
      update,
      post,
      apply() {
        pre();
        update();
        post();
        return binding;
      },
      dispose() {
        if (disposed) return;
        pre();
        if (rig) {
          for (const row of prepared) {
            rig.set(row.part, row.initial.matrix, [0, 0, 0], row.initial.position);
          }
          rig.apply();
          for (const row of prepared) if (row.created) rig.assign(0, row.indices);
          if (createdRig) {
            stage.rig = priorRig;
            stage.parts = null;
          }
        }
        for (const row of surfaceRows) {
          row.atlas.vertices.set(row.base, row.first * 5);
          load('SpriteSurface.markGeometryDirty')(row.atlas, { first: row.first, count: row.count });
        }
        for (const row of lightRows) {
          for (const key of ['p', 'dir', 'r', 's', 'off', 'radius', 'intensity'])
            if (row.saved[key] === undefined) delete row.light[key];
            else row.light[key] = Array.isArray(row.saved[key]) ? row.saved[key].slice() : row.saved[key];
          row.touch?.();
        }
        for (const row of socketRows)
          if (row.previous) stage.sockets[row.name] = row.previous;
          else delete stage.sockets[row.name];
        for (const i of controlled) stage.touch(i);
        world.sceneGraph = priorGraph;
        owned.delete(world);
        stage.systems = stage.systems.filter(system => system !== binding);
        disposed = true;
        const errors = [];
        for (const row of custom)
          try {
            row.restore?.();
          } catch (error) {
            errors.push(error);
          }
        if (errors.length) throw new AggregateError(errors, 'Scene adapter restoration failed');
      },
      get disposed() {
        return disposed;
      }
    };
    world.sceneGraph = graph;
    owned.set(world, binding);
    stage.add(binding);
    try {
      binding.apply();
    } catch (error) {
      try {
        binding.dispose();
      } catch {}
      throw error;
    }
    return binding;
  }
  function fromRig(rig, { parts = {} } = {}) {
    check(rig?.M && rig?.names, 'bind the rig before importing it');
    const nodes = {};
    for (let i = 1; i < rig.names.length; i++) {
      const id = rig.names[i],
        joint = parts[id]?.joint ?? [0, 0, 0];
      nodes[id] = {
        kind: 'geometry',
        transform: { matrix: Array.from(rig.M.subarray(i*12,i*12+9)), position: rig.at(id, joint) }
      };
    }
    const graph = G.create({ nodes });
    for (const id of graph.ids()) if (parts[id]?.parent) graph.reparent(id, parts[id].parent);
    return {
      graph: G.create(graph.snapshot()),
      geometry: graph
        .ids()
        .filter(id => rig.list[rig.names.indexOf(id)].length)
        .map(id => ({ node: id, part: id }))
    };
  }
  function fromDiorama(world, env = {}) {
    check(world.spec, 'expected a built diorama');
    const billboardFrames = K.authoring.prefabBillboards.frames(world);
    const expanded = K.authoring.scenePrefabs.expand(world.spec, billboardFrames ? { ...env, billboardFrames } : env),
      rig = world.anim?.rig;
    const partSpecs = Object.fromEntries(
      (rig?.names.slice(1) ?? []).map(id => {
        const box = rig.box(id),
          source = expanded.spec.parts?.[id] ?? {};
        return [id, { ...source, joint: source.joint ?? (box.n ? unpack(I.jointCenter(vec(box.c),vec(box.lo))) : [0, 0, 0]) }];
      })
    );
    const imported = rig ? fromRig(rig, { parts: partSpecs }) : { graph: G.create(), geometry: [] },
      graph = imported.graph;
    const rigNodes = graph.ids(), prefabRoots = [];
    for (const [key, link] of expanded.instances) {
      const id = 'prefab.' + key;
      const localOrigin = link.instance.origin;
      const sockets = K.authoring.objectPoints.socketFrames(link.resolved.points);
      if (localOrigin) for (const socket of Object.values(sockets)) socket.position = V.sub(socket.position,localOrigin);
      graph.add(id, { kind: 'prefab', label: key,
        transform:localOrigin ? {...link.frame,position:link.origin} : link.frame,sockets });
      prefabRoots.push({ key, id });
    }
    for (const [key,{instance}] of expanded.instances)
      if (instance.parent !== undefined) graph.reparent('prefab.'+key,'prefab.'+instance.parent);
    const meshOwners = new Map([...expanded.instances].flatMap(([id,link]) =>
      Array.from(link.meshes.values(),row=>[row.object,'prefab.'+id])));
    for (const [object,row] of Object.entries(expanded.spec.topologyMeshes ?? {})) {
      if (!Object.keys(row.points ?? {}).length) continue;
      let id = 'mesh.'+object;
      while (graph.has(id)) id += '.';
      graph.add(id,{kind:'geometry',label:object,transform:expanded.meshPlacements.get(object),
        sockets:K.authoring.objectPoints.socketFrames(row.points)});
      const owner = graph.has(row.part) ? row.part : meshOwners.get(object);
      if (owner) graph.reparent(id,owner);
    }
    prefabRoots.sort((a, b) => b.key.length - a.key.length);
    for (const id of rigNodes)
      if (graph.node(id).kind === 'geometry' && !graph.node(id).parent) {
        const prefab = prefabRoots.find(p => id.startsWith(p.key + '.'));
        if (prefab) graph.reparent(id, prefab.id);
      }
    const metadata = TargetSelectors.index(world),
      groups = new Map();
    for (let i = 0; i < world.count; i++)
      if (!rig?.bid[i] && world.data[i * 16 + 3] > 0) {
        const key = String(metadata.row(i).entity ?? 'static');
        if (!groups.has(key)) groups.set(key, []);
        groups.get(key).push(i);
      }
    for (const [key, indices] of groups) {
      let id = 'geometry.' + key;
      while (graph.has(id)) id += '.';
      const center=unpack(I.centroid(indices.map(i=>vec(world.data.subarray(i*16,i*16+3))),indices.length));
      graph.add(id, { kind: 'geometry', label: key, transform: { position: center } });
      const prefab = prefabRoots.find(p => key.startsWith(p.key + '.'));
      if (prefab) graph.reparent(id, prefab.id);
      imported.geometry.push({ node: id, indices });
    }
    imported.graph = G.create(graph.snapshot());
    return imported;
  }
  return {attach,fromRig,fromDiorama};
}
