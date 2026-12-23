// Studio curve pose callbacks and LOD plans keep their original JS shapes.
import {point as pack,xyz,axes} from './geometry-values.mjs';
export function drivers(I){
  const M={app:(a,p)=>xyz(I.transform(axes(a),pack(p)))};
  const V={add:(a,b)=>xyz(I.add(pack(a),pack(b))),norm:(p,f=[0,1,0])=>xyz(I.unit(pack(p),pack(f)))};
  const vector = v => v?.length === 3 && Array.from(v).every(Number.isFinite);
  const integer = n => Number.isSafeInteger(n) && n >= 0;
  const name = s => typeof s === 'string' && s.length > 0;
  function need(ok, message) {
    if (!ok) throw new RangeError('Curve splat driver: ' + message);
  }
  function match(list, rest) {
    if (list.length === rest.points.length) return list;
    need(I.close(list.length,rest.points.length,!!rest.autoClosed), 'one binding is required per reference knot');
    return [...list, list[0]];
  }

  function bones(weights) {
    need(Array.isArray(weights) && weights.length >= 2, 'bone bindings need a list of influences');
    const joint = value => name(value) || integer(value);
    const influences = weights.map(value => {
      const { bone, second, weight = 0 } = joint(value) ? { bone: value } : value ?? {};
      need(joint(bone) && (second === undefined ? weight === 0 : joint(second)) &&
        Number.isFinite(weight) && weight >= 0 && weight <= 1, 'invalid bone influence or blend weight');
      return { bone, second, weight };
    });
    return (rest, { stage, world, bones: table = world?.anim?.bones } = {}) => {
      const rig = stage?.rig ?? world?.anim?.rig, matrices = new Map();
      function lookup(joint) {
        if (matrices.has(joint)) return matrices.get(joint);
        const useRig = typeof joint === 'string' || !table, data = useRig ? rig?.M : table;
        const index = typeof joint === 'string' ? rig?.names.indexOf(joint) : joint;
        need(data && integer(index) && (index + 1) * 12 <= data.length, 'unknown bone or part ' + joint);
        const matrix = Array.from(data.slice(index * 12, index * 12 + 12));
        need(matrix.every(Number.isFinite), 'bone matrix must be finite');
        matrices.set(joint, matrix);
        return matrix;
      }
      const poses = match(influences, rest).map(({ bone, second, weight }) => {
        const a = lookup(bone);
        if (!weight) return a;
        const b = lookup(second);
        return I.blend(a,b,weight);
      });
      return {
        points: rest.points.map((p, i) => V.add(M.app(poses[i], p), poses[i].slice(9))),
        up: V.norm(M.app(poses[0], rest.up), rest.up),
        ...(rest.normals && { normals: rest.normals.map((n, i) => {
          const basis = poses[i].slice(0, 9);
          return xyz(I.normal(axes(basis),pack(n)));
        }) })
      };
    };
  }

  function sockets(anchors) {
    need(Array.isArray(anchors) && anchors.length >= 2, 'socket bindings need a list of anchors');
    const targets = anchors.map(value => {
      if (vector(value)) return { point: Array.from(value) };
      const { socket, entity, offset = [0,0,0] } = name(value) ? { socket: value } : value ?? {};
      need(name(socket) && (entity === undefined || name(entity)) && vector(offset), 'invalid socket or local offset');
      return { socket, entity, offset: Array.from(offset) };
    });
    return (rest, { stage, query } = {}) => ({
      points: match(targets, rest).map(({ point, socket, entity, offset }) => {
        if (point) return point;
        if (entity) {
          const pose = query?.frame({ entity, socket });
          need(pose && vector(pose.point), 'unknown entity socket ' + entity + '/' + socket);
          return V.add(pose.point, pose.rotation ? M.app(pose.rotation, offset) : offset);
        }
        const anchor = stage?.sockets?.[socket], position = stage?.where?.(socket);
        need(anchor && vector(position), 'unknown stage socket ' + socket);
        return anchor.part && stage.rig?.has(anchor.part) ?
          stage.rig.at(anchor.part, V.add(anchor.p, offset)) : V.add(position, offset);
      })
    });
  }

  function xpbd(solver, indices, { links } = {}) {
    need(solver && Array.isArray(indices) && indices.length >= 2 && indices.every(integer), 'invalid XPBD point indices');
    need(links === undefined || Array.isArray(links) && links.every(value => value === null || integer(value)),
      'invalid XPBD link indices');
    const nodes = indices.slice(), guards = links?.slice();
    return (rest, context) => {
      const state = typeof solver === 'function' ? solver(context) : solver;
      const positions = state?.X ?? state?.positions, count = state?.n ?? positions?.length / 3;
      const ids = match(nodes, rest);
      need(positions && ids.every(i => I.bound(i,count)) && (!guards || guards.length === ids.length - 1),
        'XPBD pose does not contain the bound points and links');
      const read = i => typeof state.broken === 'function' ? state.broken(i) : state.broken?.[i];
      return { points: ids.map(i => Array.from(positions.slice(i * 3, i * 3 + 3))),
        ...(guards && { active: guards.map(i => I.active(i===null,i===null?false:!!read(i))) }) };
    };
  }

  function chart(source) {
    return (rest, context) => {
      const carrier = typeof source === 'function' ? source(context) : source;
      const sample = carrier?.samplePointNormal ?? carrier?.sample;
      need(rest.uvs && typeof sample === 'function', 'a posed chart needs retained UVs and a sampler');
      const stations = rest.uvs.map(uv => sample.call(carrier, uv));
      const normals = stations.map(({ n }) => {
        need(vector(n) && I.nonzero(pack(n)), 'posed chart needs finite nonzero normals');
        return V.norm(n);
      });
      const points = stations.map(({ p }, i) => {
        need(vector(p), 'posed chart needs finite positions');
        return xyz(I.offset(pack(p),pack(normals[i]),rest.offsets?.[i]??0));
      });
      return { points, normals, ...(carrier.intact && { active: rest.uvs.slice(1).map((uv, i) =>
        carrier.intact(rest.uvs[i]) && carrier.intact(uv) && carrier.intact(uv.map((value, k) => I.midpoint(value,rest.uvs[i][k])))) }) };
    };
  }


  return {bones,sockets,xpbd,chart};
}
export function detail(I,load){
  const kernel={stationStride:7,timingStride:8};
  for(const key of ['roundSpan','clipPlanes','hardGroup'])
    kernel[key]=(...args)=>load('KIT.curveSplats.renderKernel.'+key)(...args);
  const length=(a,b)=>I.distance(pack(a),pack(b));
  const lerp=(a,b,t)=>xyz(I.lerp(pack(a),pack(b),t));

  function measureGroup(world, camera, { data, positionAt, scaleAt, alphaAt, forbidden, shadow = false }) {
    const { view, near, ortho, focal, artScale = 1 } = camera;
    const magnification = focal / artScale;
    const stations = world.curveStations;
    const patternStride=16; // CurvePattern.stride
    const viewPoint = p => [0,1,2].map(k=>view[k]*p[0]+view[k+4]*p[1]+view[k+8]*p[2]+view[k+12]);
    const rayStretch=p=>I.stretch(pack(p));
    function span(i) {
      const at = i*16, station = i*kernel.stationStride, total = stations?.[station+3];
      if (!(total > 0) || !(stations[station+2] > stations[station+1])) return;
      const row = kernel.roundSpan(data,at,scaleAt?.(i) ?? 1,positionAt?.(i) ?? data.subarray(at,at+3));
      if (!row) return;
      // Covariance carries an unoriented axis. The station restores path order.
      let { from,to } = row;
      if (from.reduce((sum,v,k)=>sum+(to[k]-v)*stations[station+4+k],0) < 0) [from,to] = [to,from];
      return { from:viewPoint(from),to:viewPoint(to),radius:row.radius*(shadow ? row.support : 1),
        start:stations[station+1]/total,end:stations[station+2]/total };
    }
    return (group, compatible, widthLimit, spacingLimit) => {
      const [first,end] = group.proxy, guide = [];
      let widthPx=0, spacingPx=0;
      for (let i=first; i<end; i++) {
        const section = compatible(i) && span(i);
        if (!section || Math.abs(section.start-(guide.at(-1)?.end ?? 0))>1e-8) return;
        guide.push(section);
      }
      if (!(guide.at(-1)?.end >= 1-1e-8)) return;
      for (const [start,end] of group.detail) {
        let cursor=0, covered=0;
        for (let i=start; i<end; i++) {
          const at = i*16;
          if (!compatible(i) || forbidden?.(i) || world.curveTiming?.[i*kernel.timingStride] ||
              world.curvePattern?.[i*patternStride] || kernel.clipPlanes(world.curveClips,i,[0,0,0],1) ||
              (!shadow && !kernel.hardGroup(data[at+15])) ||
              (alphaAt?.(i) ?? data[at+3]) <= 0) return;
          const fine = span(i);
          if (!fine || Math.abs(fine.start-covered)>1e-8) return;
          covered = fine.end;
          const depth = Math.min(-fine.from[2],-fine.to[2]) - fine.radius;
          if (depth < near) return;
          const widthScale = ortho ? 1 : Math.max(rayStretch(fine.from),rayStretch(fine.to))/depth;
          widthPx = I.width(widthPx,fine.radius,magnification,widthScale);
          if (widthPx >= widthLimit) return;
          while (cursor+1 < guide.length && guide[cursor].end <= fine.start) cursor++;
          // Compare every breakpoint of both piecewise-linear paths. This
          // bounds a local hole by twice the largest offset from the guide.
          for (let j=cursor; j<guide.length; j++) {
            const coarse = guide[j];
            let offset=0, nearDepth=Infinity, stretch=1;
            for (const arc of [Math.max(fine.start,coarse.start),Math.min(fine.end,coarse.end)]) {
              const a = lerp(fine.from,fine.to,(arc-fine.start)/(fine.end-fine.start));
              const b = lerp(coarse.from,coarse.to,(arc-coarse.start)/(coarse.end-coarse.start));
              nearDepth = Math.min(nearDepth,-a[2]-fine.radius,-b[2]-coarse.radius);
              if (nearDepth < near) return;
              offset = Math.max(offset,length(a,b));
              if (!ortho) stretch = Math.max(stretch,rayStretch(a),rayStretch(b));
            }
            const radiusChange = coarse.radius-fine.radius;
            spacingPx=I.spacing(spacingPx,magnification,offset,radiusChange,shadow,ortho?1:stretch/nearDepth);
            if (spacingPx >= spacingLimit) return;
            if (coarse.end >= fine.end-1e-9) break;
          }
        }
        if (covered < 1-1e-8) return;
      }
      return [widthPx,spacingPx];
    };
  }

  function posedParts(world){
    const rig=world.anim?.rig,bones=world.anim?.bones,pose=world.reconstructionPose;
    return [pose,rig,bones,pose][I.detailed(!!rig,!!bones,!!pose)];
  }
  function coverageFrame(world, camera, options) {
    const records = world.curveLod?.filter(row=>row.aggregate?.coverage);
    if (!records?.length || posedParts(world)) return;
    const {keep, partitionAt, report} = options;
    const protection=load('KIT.protectedLOD.active')(world,options.protectedLOD);
    const measure = measureGroup(world,camera,options);
    const hidden = new Set(), opacity = new Map(), codes = new Map();
    const stats = { groups:0, grouped:0, blending:0, individual:0, proxySpans:0, replacedSpans:0 };
    const decisions = report && [];
    for (const { aggregate } of records) {
      const [first,end] = aggregate.proxy;
      if (!aggregate.opacity || !keep(first)) continue;
      stats.groups++;
      const code = partitionAt?.(first) ?? 0, {width,spacing} = aggregate.coverage;
      const measured = measure(aggregate,i=>keep(i) && (partitionAt?.(i) ?? 0) === code,width[1],spacing[1]);
      const requested=measured?I.detail(width[0],width[1],spacing[0],spacing[1],...measured):16;
      const {object,part} = aggregate;
      const features = requested < 16 && protection?.features(object, part, 'strand');
      const step = features ? 16 : requested;
      decisions?.push({object,part,group:first,grouped:1-step/16,
        ...(features && {reason:'protected-feature',features,requestedGrouped:1-requested/16})});
      if (step === 16) { stats.individual++; continue; }
      stats[step ? 'blending' : 'grouped']++;
      stats.proxySpans += end-first;
      for (let i=first; i<end; i++) {
        opacity.set(i,aggregate.opacity);
        if (step) codes.set(i,-step);
      }
      for (const [start,until] of aggregate.detail) {
        if (!step) stats.replacedSpans += until-start;
        for (let i=start; i<until; i++) {
          if (step) codes.set(i,step);
          else hidden.add(i);
        }
      }
    }
    report?.(decisions);
    return { hidden, opacity, codes, stats };
  }


  return {posedParts,measureGroup,coverageFrame};
}
export function installDrivers({ink,load,provide}){
  const I=ink('splats_drivers');
  for(const [key,fn] of Object.entries(drivers(I)))provide('KIT.curveSplats.drivers.'+key,fn);
  for(const [key,fn] of Object.entries(detail(I,load)))
    provide('KIT.curveSplats.strandLod.'+key,fn,{partial:key==='coverageFrame'});
}
