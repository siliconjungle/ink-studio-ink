import {point as pack,xyz} from './geometry-values.mjs';
import {pair as edgeKey,record} from './portmesh-subdivision.mjs';
import {freeze} from './portmesh-health.mjs';

export function remeshAPI(I,topology,meshImportRepair,{incidence,prepareTriangleJoin},spatial){
  function mirrorPairs(vertices, { axis, plane = 0, tolerance = .000001 }, maxChecks) {
    const k = ['x', 'y', 'z'].indexOf(axis);
    if (k < 0 || !Number.isFinite(plane) || !Number.isFinite(tolerance) || tolerance <= 0)
      throw new TypeError('Symmetry needs an XYZ axis, finite plane and positive tolerance');
    const tree = spatial.pointIndex(vertices.map(row => ({ row, bounds: spatial.boxOf([row.position]) })));
    const nearest = new Map();
    let checks = 0, complete = true;
    const reflected=I.reflected(vertices.map(v=>pack(v.position)),k,plane);
    for(const [i,row] of vertices.entries()){
      const point=xyz(reflected[i]);
      let best = tolerance, name = null, tied = false;
      complete = tree.box(spatial.expand(spatial.boxOf([point]), tolerance), ({ row: candidate }) => {
        if (checks >= maxChecks) return false;
        checks++;
        const distance = I.distance(pack(point),pack(candidate.position));
        if (distance > tolerance) return;
        if (name === null || distance < best - 1e-12) { best = distance; name = candidate.id; tied = false; }
        else if (Math.abs(best - distance) <= 1e-12 && candidate.id !== name) tied = true;
      });
      if (!complete) break;
      if (name && !tied) nearest.set(row.id, name);
    }
    return { matches: new Map([...nearest].filter(([a, b]) => nearest.get(b) === a)), checks, complete };
  }

  function planPairs(doc, features, symmetry, featureAngle, maxEdgeRatio, maxChecks) {
    const g = incidence(doc), accepted = new Map(), retainedFeatures = [], unavailable = {};
    const retain = (edge, reason) => retainedFeatures.push({ id: edge.id, vertices: edge.vertices, reason });
    const skip = reason => { unavailable[reason] = (unavailable[reason] ?? 0) + 1; };
    const polygon=f=>f?.corners.map(c=>pack(g.vertices.get(c.vertex).position))??[];
    const reasons=[null,'protected-edge','boundary','protected-face','material-boundary','authored-crease',null,'feature-angle'];
    const eligible=I.eligible(g.edges.map(edge=>{
      const [a,b]=edge.uses.map(u=>g.faces.get(u.face));
      return {first:polygon(a),second:polygon(b),boundary:edge.uses.length!==2,
        protectedEdge:features.edges.has(edgeKey(...edge.vertices)),protectedFace:features.faces.has(a?.id)||features.faces.has(b?.id),
        material:a?.material!==b?.material,crease:edge.smooth===false||edge.crease>0||a?.smoothingGroup!==b?.smoothingGroup};
    }),featureAngle);
    for(const [i,edge] of g.edges.entries()){
      const {reason,alignment}=eligible[i];
      if(reason){if(reasons[reason])retain(edge,reasons[reason]);continue;}
      const key=edgeKey(...edge.vertices),faces=edge.uses.map(u=>g.faces.get(u.face));
      let joined;
      try { joined = prepareTriangleJoin(doc, g, edge, {}, 'match'); }
      catch (error) {
        if (!(error instanceof RangeError)) throw error;
        retain(edge, 'corner-channel-or-topology'); continue;
      }
      if (joined.blockers) { retain(edge, 'uv-seam'); continue; }
      const {ok,score,ratio}=I.rating(polygon(joined.quad),eligible[i],maxEdgeRatio);
      if(!ok){skip('quad-shape');continue;}
      accepted.set(key,{...joined,key,score,alignment,ratio,
        faceIds: faces.map(row => row.id), vertices: edge.vertices });
    }
    const mirrored = symmetry && mirrorPairs(doc.vertices, symmetry, maxChecks), matching = mirrored?.matches;
    const triangleKey = corners => JSON.stringify(corners.slice().sort());
    function reflected(candidate) {
      const endpoints = candidate.vertices.map(id => matching.get(id));
      if (endpoints.some(id => !id)) return;
      const partner = accepted.get(edgeKey(...endpoints));
      if (!partner) return;
      const named = (row, reflect) => row.faceIds.map(id => triangleKey(g.faces.get(id).corners.map(corner =>
        reflect ? matching.get(corner.vertex) : corner.vertex))).sort();
      if (JSON.stringify(named(candidate, true)) === JSON.stringify(named(partner, false))) return partner;
    }
    const selected=[];
    const order = [...accepted.values()].sort((a, b) => b.score - a.score || (a.key < b.key ? -1 : 1));
    const slots=new Map(doc.faces.map((f,i)=>[f.id,i])),indices=new Map(order.map((row,i)=>[row.key,i]));
    const pairs=order.map((row,i)=>({faces:row.faceIds.map(id=>slots.get(id)),
      partner:symmetry?(indices.get(reflected(row)?.key)??order.length):i}));
    for(const {i,reason} of I.choosePairs(pairs,slots.size)){
      if(reason){skip(reason===1?'no-mirrored-quad':'overlapping-pair');continue;}
      const row=order[i];
      selected.push({...row,...(symmetry&&{mirror:order[pairs[i].partner].effect.keep})});
    }
    return { selected, retainedFeatures, unavailable, candidates: accepted.size,
      ...(matching && { symmetry: { ...symmetry, maxChecks, checks: mirrored.checks, complete: mirrored.complete,
        matchedVertices: matching.size,
        unmatchedVertices: doc.vertices.filter(row => !matching.has(row.id)).map(row => row.id) } }) };
  }

  function remeshImported(source, options = {}) {
    if (!record(options, ['weld', 'protected', 'quads', 'symmetry', 'featureAngle', 'maxEdgeRatio',
      'materials', 'transfer', 'maxChecks'])) throw new TypeError('Use imported mesh retopology settings');
    const { quads = true, symmetry, featureAngle = 22, maxEdgeRatio = 5, materials = [], transfer, maxChecks = 250000 } = options;
    if (typeof quads !== 'boolean' || symmetry !== undefined && !record(symmetry, ['axis', 'plane', 'tolerance']) ||
        !Number.isFinite(featureAngle) || featureAngle < 0 || featureAngle > 85 ||
        !Number.isFinite(maxEdgeRatio) || maxEdgeRatio < 1 || maxEdgeRatio > 100 ||
        !Number.isSafeInteger(maxChecks) || maxChecks < 1 || maxChecks > 2000000)
      throw new RangeError('Use valid mesh feature, symmetry and checking limits');
    const imported = source?.format !== 'ink-studio/mesh-topology';
    const cleaned = imported ? topology.repairImported(source, { weld: options.weld, protected: options.protected }) : null;
    const before = imported ? cleaned.document : topology.create(source);
    const issues = [...(cleaned?.report.issues ?? [])];
    const report = { format: 'ink-studio/imported-mesh-retopology', version: 1,
      repair: cleaned?.report ?? null, issues, canCommit: false };
    if (!before || issues.length) return freeze({ repaired: before, document: null, report });
    const features = meshImportRepair.featureIds(options.protected, new Set(before.vertices.map(row => row.id)),
      new Set(before.faces.map(row => row.id)));
    const available = new Set(before.edges.map(row => edgeKey(...row.vertices)));
    for (const key of features.edges) if (!available.has(key)) throw new RangeError('Protected edge is not a mesh boundary');
    const pairs = quads ? planPairs(before, features, symmetry, featureAngle, maxEdgeRatio, maxChecks) :
      { selected: [], retainedFeatures: [], unavailable: {}, candidates: 0 };
    if (pairs.symmetry?.complete === false) issues.push({ kind: 'symmetry-check-budget' });
    const { selected, ...checks } = pairs;
    const lineage = { faces: selected.flatMap(row => row.links.faces), corners: selected.flatMap(row => row.links.corners) };
    const candidate = selected.length ? topology.edit(before, { faces: selected.map(row => row.quad),
      removeFaces: selected.map(row => row.effect.removedFace) }) : before;
    const health = topology.health(candidate, { maxPairs: maxChecks, duplicateDistance: 0, sliverQuality: 0, limit: 64 });
    for (const kind of ['nonManifold', 'winding', 'selfIntersections'])
      if (health.counts[kind]) issues.push({ kind, count: health.counts[kind] });
    if (!health.work.intersectionsComplete) issues.push({ kind: 'intersection-check-budget' });
    const correspondence = topology.correspond(before, candidate, { lineage });
    let materialTransfer, attachmentTransfer;
    if (!issues.length) {
      materialTransfer = topology.transferMaterials(before, candidate, correspondence, { materials });
      if (!materialTransfer.report.complete) issues.push({ kind: 'material-transfer', count: materialTransfer.report.issues.length });
      if (transfer !== undefined) {
        attachmentTransfer = topology.transferAttachments(before, candidate, correspondence, transfer);
        if (!attachmentTransfer.report.canCommit)
          issues.push({ kind: 'attachment-transfer', count: attachmentTransfer.report.issues.length });
      }
    }
    const weights = before.vertices.filter(row => row.weights).length;
    if (attachmentTransfer && candidate.skin) {
      const effective = new Map(topology.skin.inspect(candidate).vertices.map(row => [row.id, row.effective]));
      for (const { id, after } of attachmentTransfer.report.weights) {
        const retained = effective.get(id);
        if (!retained || [...new Set([...Object.keys(retained), ...Object.keys(after)])]
          .some(joint => Math.abs((retained[joint] ?? 0) - (after[joint] ?? 0)) > 1e-8))
          issues.push({ kind: 'retained-weights-differ-from-tested-weights', vertex: id });
      }
    }
    Object.assign(report, { beforeRevision: topology.revision(before), afterRevision: topology.revision(candidate),
      quads: candidate.faces.filter(row => row.corners.length === 4).length,
      triangles: candidate.faces.filter(row => row.corners.length === 3).length,
      facesBefore: before.faces.length, facesAfter: candidate.faces.length, ...checks,
      pairs: selected.map(row => ({ edge: row.effect.edge, from: row.faceIds, to: row.effect.keep, diagonal: row.effect.diagonal,
        normalDot: row.alignment, edgeRatio: row.ratio, ...(row.mirror && { mirror: row.mirror }) })),
      health, preservation: { retainedVertexIds: candidate.vertices.length, authoredWeightRows: weights,
        pigmentCorners: candidate.faces.reduce((count, row) => count + row.corners.filter(corner => corner.attributes?.pigmentRgb).length, 0),
        material: materialTransfer?.report ?? null, attachments: attachmentTransfer?.report ?? null },
      canCommit: !issues.length });
    return freeze({ repaired: before, document: report.canCommit ? candidate : null, correspondence, report,
      ...(report.canCommit && { materials: materialTransfer?.materials ?? [], attachments: attachmentTransfer ?
        topology.attachments.create(candidate, attachmentTransfer.attachments.attachments) : null }) });
  }

  return remeshImported;
}
