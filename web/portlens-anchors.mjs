import {point} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

// Studio's custom provider owns the private WeakSet used by bind and anchors.is.
export function anchorGeometry(I,load){
  const sample=()=>load('KIT.materialisation.sample')();
  const vector = (p, n) => {
    if ((!Array.isArray(p) && !ArrayBuffer.isView(p)) || p.length !== n) return false;
    for (let i = 0; i < n; i++) if (!Number.isFinite(p[i])) return false;
    return true;
  };
  const copy = (out, row) => {
    for (const key of ['position', 'normal', 'covariance'])
      if (row[key]) {
        if (row[key].length !== out[key].length) throw new RangeError('Invalid anchor dimensions');
        for (let a = 0; a < out[key].length; a++) out[key][a] = row[key][a];
      }
    if (row.color !== undefined) out.color = load('KIT.materialisation.color')(row.color);
    if (row.alpha !== undefined) out.alpha = row.alpha;
    out.velocity = row.velocity ? Array.from(row.velocity) : null;
    return out;
  };
  function points(input, { size = 0.02, alpha = 2.4, color = 0xffffff, pose } = {}) {
    if (
      !Array.isArray(input) ||
      !input.length ||
      !Number.isFinite(size) ||
      size <= 0 ||
      size > 10 ||
      (pose !== undefined && typeof pose !== 'function')
    )
      throw new TypeError('Point anchors need samples and a positive size');
    const rows = input.map(p => {
      const row = sample();
      copy(row, Array.isArray(p) ? { position: p } : p);
      if (Array.isArray(p) || p.color === undefined) row.color = load('KIT.materialisation.color')(color);
      if (Array.isArray(p) || p.alpha === undefined) row.alpha = alpha;
      if (Array.isArray(p) || p.covariance === undefined)
        row.covariance = I.covariance(size,size,{x:0,y:1,z:0});
      return load('KIT.materialisation.anchors.validate')(row);
    });
    return load('KIT.materialisation.anchors.custom')({
      count: rows.length,
      sample(i, t, out) {
        copy(out, rows[i]);
        if (pose) pose(out, t, i);
        return out;
      }
    });
  }
  function chart(carrier, seeds, { size = 0.02, thin = 0.004, color = 0xffffff, alpha = 2.4 } = {}) {
    if (
      !Array.isArray(seeds) ||
      !seeds.length ||
      seeds.some(p => !vector(p, 2)) ||
      !(size > 0) ||
      !(thin > 0) ||
      !Number.isFinite(size + thin) ||
      !(typeof carrier === 'function' || typeof carrier?.sample === 'function')
    )
      throw new TypeError('Chart anchors need UV seeds, a chart and positive splat dimensions');
    const uv = seeds.map(p => Array.from(p));
    let current;
    return load('KIT.materialisation.anchors.custom')({
      count: uv.length,
      begin(t) {
        current = typeof carrier === 'function' ? carrier(t) : carrier;
      },
      sample(i, t, out) {
        const raw = current.points && current.uvs ? current.sample(...uv[i]) : current.sample(uv[i], t);
        const row = { p: raw.p ?? raw.point, n: raw.n ?? raw.normal },
          n = load('KIT.V.norm')(row.n);
        for (let a = 0; a < 3; a++) {
          out.position[a] = row.p[a];
          out.normal[a] = n[a];
        }
        out.covariance.splice(0,6,...I.covariance(size,thin,point(n)).map(numberValue));
        out.color = load('KIT.materialisation.color')(color);
        out.alpha = alpha;
        return out;
      }
    });
  }
  function providersSample(provider, time) {
    provider.begin(time);
    const rows = Array.from({ length: provider.count }, () => sample());
    rows.forEach((row, i) => provider.sample(i, time, row));
    return rows;
  }
  function spatialOrder(samples) {
    return I.spatial(samples.map(row=>point(row.position))).map((code,i)=>({code,i}))
      .sort((a,b)=>a.code-b.code || a.i-b.i).map(row=>row.i);
  }
  function correspondence(source, target, { mapping = 'spatial', links = 4, transport } = {}, time = 0) {
    const n = source.count,
      m = target.count;
    if (!Number.isInteger(links) || links < 1 || links > 16)
      throw new RangeError('Correspondence links must be in [1,16]');
    if (Array.isArray(mapping) || ArrayBuffer.isView(mapping)) {
      const values = Array.from(mapping);
      if (values.length !== n || values.some(i => !Number.isInteger(i) || i < 0 || i >= m))
        throw new RangeError('Explicit mapping must address every source anchor');
      return values.map(i => [[i, 1]]);
    }
    if (!['index', 'spatial', 'transport'].includes(mapping))
      throw new RangeError('Unknown materialisation correspondence');
    if (mapping === 'index')
      return I.indices(n,m).map(index=>[[index,1]]);
    const a = providersSample(source, time),
      b = providersSample(target, time);
    if (mapping === 'spatial') {
      const first = spatialOrder(a),
        second = spatialOrder(b),
        result = new Array(n), indices=I.indices(n,m);
      first.forEach((id, k) => {
        result[id] = [[second[indices[k]], 1]];
      });
      return result;
    }
    const samples = rows =>
      rows.map((s, i) => ({ id: String(i), position: s.position, normal: s.normal, color: I.rgb(s.color) }));
    const result = load('KIT.procedural.motion.transportSplats')(samples(a), samples(b), { normalize: 'bounds', ...transport });
    return Array.from({ length: n }, (_, i) => {
      const candidates = Array.from({ length: m }, (_, j) => [j, result.mass[i * m + j]])
          .sort((a, b) => b[1] - a[1] || a[0] - b[0])
          .slice(0, links),
        weights=I.normalize(candidates.map(pair=>pair[1]));
      return weights.length ? candidates.map(([j],k)=>[j,weights[k]]) : [[i % m, 1]];
    });
  }
  return {'anchors.points':points,'anchors.chart':chart,correspondence};
}
