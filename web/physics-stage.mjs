import {point,xyz,axes} from './geometry-values.mjs';
import {draw,splat} from './physics-matter.mjs';

const read=(a,i)=>({x:a[i],y:a[i+1],z:a[i+2]});
const validPose=(values,n)=>(Array.isArray(values)||ArrayBuffer.isView(values))&&
  values.length===n&&Array.from(values).every(Number.isFinite);

export function stageAttachments(I,matter,K,sampleTime){
  const norm=v=>xyz(I.norm(point(v)));
  const {cross,dot}=K.V;
  const pack=(B,c)=>B.P[c][0]+B.P[c][1]*256+B.P[c][2]*65536;
  function put(st,i,x,y,z,nv,r,thin,col,ax,len){
    const cov=I.covariance(point(ax||nv),r,ax?len:thin);
    draw(st,i,{position:{x,y,z},cov});
    if(col!==undefined)st.D[i*16+7]=st.base[i*16+7]=col;
  }
  function hide(st,i){st.D[i*16+1]=-99;st.rows[i>>9]=1;}
  function dice(seed){
    let state=I.blade_seed(seed);
    return ()=>((state=I.blade_next(state))-1)/2147483646;
  }
  const cloth = (B, o) => {
    o = o || {};
    const sceneWind = o.wind === 'scene';
    if (sceneWind) o = { ...o, wind: undefined };
    const nu = o.nu || 22,
      nv = o.nv || 14,
      at = o.at || [0, 2, 0],
      U = o.u || [2, 0, 0],
      Vv = o.v || [0, -1.3, 0],
      per = o.dabs || 2,
      sim = o.sim || K.xpbd.sim(o),
      pins = o.pins || ((i, j) => i === 0),
      pattern = o.pattern || (() => [1, 2, 3]),
      sun = norm(o.sun || [-0.5, 0.7, 0.5]),
      cell = Math.max(Math.hypot(...U) / (nu - 1), Math.hypot(...Vv) / (nv - 1)),
      // what each point weighs: its share of the cloth, by o.density (kg a square metre: 0.25 a light flag, 0.6 a heavy blanket)
      mass =
        o.mass !== undefined
          ? o.mass
          : ((o.density === undefined ? 0.25 : o.density) * Math.hypot(...U) * Math.hypot(...Vv)) / (nu * nv);
    if (!sim.wind && o.wind) sim.wind = o.wind;
    const grid = tear => K.xpbd.clothGrid({...o,nu,nv,at,u:U,v:Vv,tear:tear||0});
    const topology=grid(o.tear), {points:rest}=topology;
    function linkGrid(solver, anchors, anchorAt, layout) {
      const base0 = solver.n;
      for (const p of rest) solver.point(p, 1 / mass, cell * 0.35);
      for (let j = 0; j < nv; j++)
        for (let i = 0; i < nu; i++) {
          if (anchors(i, j)) {
            const p0 = rest[j * nu + i];
            solver.pin(base0+j*nu+i, anchorAt ? t => anchorAt(i, j, p0, t) : () => p0);
          }
        }
      const indices=layout.links.map(({a,b,compliance,ratio})=>solver.link(base0+a,base0+b,compliance,ratio));
      for(const {nodes:[a,b,c]} of layout.faces)solver.face(base0+a,base0+b,base0+c,o.air??1.2);
      return {base0,EH:layout.horizontal.map(i=>indices[i]),EV:layout.vertical.map(i=>indices[i])};
    }
    const { base0, EH, EV } = linkGrid(sim, pins, o.pinAt, topology);
    // its dabs: per x per in every cell, each knowing where in the cell it sits and what colours it takes
    const first = B.count(),
      dabs = [];
    for (let j = 0; j < nv - 1; j++)
      for (let i = 0; i < nu - 1; i++)
        for (let b = 0; b < per; b++)
          for (let a = 0; a < per; a++) {
            const fu = (a + 0.5) / per,
              fv = (b + 0.5) / per,
              ramp = pattern((i + fu) / (nu - 1), (j + fv) / (nv - 1));
            if (!ramp) continue;
            const corner = (j * nu + i) * 3;
            const weights = [(1 - fu) * (1 - fv), fu * (1 - fv), (1 - fu) * fv, fu * fv];
            dabs.push({ i, j, corner, weights, own: (fu < 0.5 ? 0 : 1) + (fv < 0.5 ? 0 : 2),
              colors: ramp.map(c => pack(B, c)) });
            B.iso(0, -99, 0, 0.05, B.P[ramp[0]], 3, { nd: true });
          }
    const R = (cell / per) * 0.72,
      thin = Math.min(0.015, R * 0.3),
      amb = o.amb === undefined ? 0.3 : o.amb,
      k = o.sunK === undefined ? 0.75 : o.sunK,
      NRM = new Float32Array(nu * nv * 3);
    const across = nu * 3;
    function draw(st, X, offset, torn) {
      const start = offset * 3;
      // At every grid point the centered tangents supply the cloth normal.
      for (let j = 0; j < nv; j++) {
        const row = j * across, back = j > 0 ? across : 0, forward = j + 1 < nv ? across : 0;
        for (let i = 0; i < nu; i++) {
          const q = row + i * 3, p = start + q;
          const a = i > 0 ? p - 3 : p, b = i + 1 < nu ? p + 3 : p;
          const c = p - back, d = p + forward;
          const normal=I.grid_normal(read(X,a),read(X,b),read(X,c),read(X,d));
          NRM[q]=normal.x;NRM[q+1]=normal.y;NRM[q+2]=normal.z;
        }
      }
      // A renderer with a fixed binding can consume the grid while the stage keeps
      // the exact centers needed by its CPU depth sorter.
      const gridOnly = !o.tear && !strokes.length && !st.painters?.length &&
        st.poseClothGrid?.(sys, X, start, NRM);
      for (let m = 0; m < dabs.length; m++) {
        const { i, j, corner: n00, weights, own, colors: cols } = dabs[m];
        const n10 = n00 + 3, n01 = n00 + across, n11 = n01 + 3;
        const c00 = start + n00, c10 = start + n10, c01 = start + n01, c11 = start + n11;
        let w={a:weights[0],b:weights[1],c:weights[2],d:weights[3]};
        if(torn)w=I.tear(w,own,sim.broken(EH[j*nu+i]),sim.broken(EH[(j+1)*nu+i]),
          sim.broken(EV[j*nu+i]),sim.broken(EV[j*nu+i+1]));
        const p=I.interpolate(read(X,c00),read(X,c10),read(X,c01),read(X,c11),w);
        if(gridOnly){
          const row=(first+m)*16;
          st.D[row]=p.x;st.D[row+1]=p.y;st.D[row+2]=p.z;
          continue;
        }
        const normal=I.interpolate(read(NRM,n00),read(NRM,n10),read(NRM,n01),read(NRM,n11),w);
        const light=I.shade(normal,point(sun),amb,k,cols.length);
        put(st,first+m,p.x,p.y,p.z,xyz(light.normal),R,thin,cols[light.slot]);
      }
    }
    const strokes = [];
    function strokeChart(position, torn = false) {
      function cell([u, v]) {
        const x = u * (nu - 1), y = v * (nv - 1);
        return [Math.min(nu - 2, Math.floor(x)), Math.min(nv - 2, Math.floor(y)), x, y];
      }
      return {
        sample(uv) {
          const [i, j, x, y] = cell(uv), k = j * nu + i, fu = x - i, fv = y - j;
          const a = position(k), b = position(k + 1), c = position(k + nu), d = position(k + nu + 1);
          const top = K.V.lerp(a, b, fu), bottom = K.V.lerp(c, d, fu);
          const du = K.V.lerp(K.V.sub(b, a), K.V.sub(d, c), fv), dv = K.V.sub(bottom, top);
          return { p: K.V.lerp(top, bottom, fv), n: K.V.norm(cross(du, dv), norm(cross(U, Vv))),
            tangent:du,bitangent:dv };
        },
        ...(torn && { intact(uv) {
          const [i, j] = cell(uv), k = j * nu + i;
          return ![EH[k], EH[k + nu], EV[k], EV[k + 1]].some(sim.broken);
        } })
      };
    }
    function present(st, positions, offset, torn, time) {
      draw(st, positions, offset, torn);
      if (!strokes.length) return;
      const chart = strokeChart(i => positions.slice((offset + i) * 3, (offset + i + 1) * 3), torn);
      for (const binding of strokes) binding.pose(st.W, { stage: st, chart, time });
    }
    let presented, windOptions, hasSceneWind;
    const sys = {
      sim,
      first,
      nu,
      nv,
      shared: !!o.sim,
      independentCloth: !o.sim,
      count: dabs.length,
      restPose: () => Float32Array.from(rest.flat()),
      splatBinding() {
        if (o.tear) throw new Error('A fixed cloth splat binding needs a panel without tearing');
        return { nu, nv, radius: R, thickness: thin, sun: sun.slice(), ambient: amb, sunGain: k,
          dabs: dabs.map(({ corner, weights, colors }) =>
            ({ corner: corner / 3, weights: weights.slice(), colors: colors.slice() })) };
      },
      bindStroke(source, appearance) {
        const stroke = { ...source, kind: 'surface', chart: strokeChart(i => rest[i]) };
        const binding = K.curveSplats.bind(B, stroke, K.curveSplats.drivers.chart(context => context.chart), appearance);
        strokes.push(binding);
        return binding;
      },
      bindGrowth(growth, appearance) {
        const chart=strokeChart(i=>rest[i]);
        const binding=K.curveSplats.grow(B,{kind:'uv',chart:context=>context.chart ?? chart},growth,appearance);
        strokes.push(binding);
        return binding;
      },
      makeProxy({ pins = () => false, pinAt, ...options } = {}) {
        const solver = K.xpbd.sim({ ...o, ...(sceneWind && {wind:sim.wind}), ...options });
        linkGrid(solver, pins, pinAt, grid(0));
        return solver;
      },
      drawPose(st, positions) {
        if (!validPose(positions, rest.length * 3))
          throw new TypeError('A cloth pose needs one finite XYZ position per point');
        present(st, positions, 0, false, st.time);
      },
      bind(st) { if (sceneWind) st.usesSceneWind = true; },
      update(dt, t, st) {
        if (sceneWind && st.sceneWind && (!hasSceneWind || windOptions !== st.motionEnvironment)) {
          windOptions = st.motionEnvironment;
          sim.wind = st.sceneWind();
          hasSceneWind = true;
        }
        if (!sys.shared) sim.step(dt, t);
        const settings = st.motionSettings?.(), rate = settings?.cadence.cloth;
        const sample = sampleTime(settings, t, 'cloth');
        if (rate && sample === presented) return;
        presented = sample;
        present(st, sim.X, base0, sim.torn, sample);
      }
    };
    return sys;
  };

  const hair = (B, o) => {
    o = o || {};
    const roots = o.roots || [],
      segs = o.segs || 5,
      len0 = o.len || 0.4,
      sim = o.sim || K.xpbd.sim(o),
      sun = norm(o.sun || [-0.5, 0.7, 0.5]),
      ramp0 = o.ramp || [1, 2, 3],
      ramp = ramp0.map(c => pack(B, c)),
      wid = o.width || 0.022,
      hl = o.lit || [0.08, 0.5, 0.25],
      droop = o.droop === undefined ? 0.9 : o.droop,
      frizz = o.frizz === undefined ? 0.02 : o.frizz,
      trim = o.trim === undefined ? 0.3 : o.trim,
      rnd = K.grow ? K.grow.dice(o.seed || 41) : Math.random;
    if (!sim.wind && o.wind) sim.wind = o.wind;
    // clump centres: strands near each other are drawn together toward the tip
    const clumps = [];
    if (o.clump)
      for (let c = 0; c < o.clump.n; c++) {
        const r = roots[Math.floor(rnd() * roots.length)];
        if (r) clumps.push(r);
      }
    const strands = [];
    for (const r of roots) {
      const n0 = norm(r.n),
        len1 = len0 * (r.len || 1),
        side = norm(Math.abs(n0[1]) < 0.95 ? cross(n0, [0, 1, 0]) : cross(n0, [1, 0, 0])),
        fwd = cross(side, n0),
        L = len1 * (1 - trim * 0.5 + trim * rnd()),
        sl = L / segs,
        idx = [],
        restL = [];
      let cl = null,
        cd = 1e9;
      for (const c of clumps) {
        const d = Math.hypot(c.p[0] - r.p[0], c.p[1] - r.p[1], c.p[2] - r.p[2]);
        if (d < cd) ((cd = d), (cl = c));
      }
      // groomed: out along the normal, bending down as it goes (droop), curled, frizzed, drawn into its clump
      let p = r.p.slice(),
        dir = n0.slice();
      const ph = rnd() * 6.283;
      for (let k = 0; k <= segs; k++) {
        if (k > 0) {
          const t = k / segs;
          dir = norm([dir[0], dir[1] - droop * 0.9 * (1 / segs) * 2.2, dir[2]]);
          if (o.curl) {
            const a = ph + t * o.curl.turns * 6.283,
              rr = o.curl.r * t;
            dir = norm([
              dir[0] + (side[0] * Math.cos(a) + fwd[0] * Math.sin(a)) * rr * 4,
              dir[1] + (side[1] * Math.cos(a) + fwd[1] * Math.sin(a)) * rr * 4,
              dir[2] + (side[2] * Math.cos(a) + fwd[2] * Math.sin(a)) * rr * 4
            ]);
          }
          p = [
            p[0] + dir[0] * sl + (rnd() - 0.5) * frizz * t,
            p[1] + dir[1] * sl + (rnd() - 0.5) * frizz * t,
            p[2] + dir[2] * sl + (rnd() - 0.5) * frizz * t
          ];
          if (cl && cl !== r) {
            const kk = (o.clump.k || 0.4) * t * t,
              tip = [
                cl.p[0] + norm(cl.n)[0] * L * t,
                cl.p[1] + norm(cl.n)[1] * L * t - droop * L * t * t * 0.5,
                cl.p[2] + norm(cl.n)[2] * L * t
              ];
            p = [
              p[0] + (tip[0] - p[0]) * kk * 0.3,
              p[1] + (tip[1] - p[1]) * kk * 0.3,
              p[2] + (tip[2] - p[2]) * kk * 0.3
            ];
          }
        }
        const pi = sim.point(p, k === 0 ? 0 : 1, wid * 0.8);
        if (k) sim.drag(pi, o.air === undefined ? 1.5 : o.air);
        idx.push(pi);
        restL.push(p.slice());
      }
      // its shade: the lock it belongs to sets most of it (so locks read apart), a little is its own (o.tone: how much, 0.3)
      const ci = cl ? clumps.indexOf(cl) : -1,
        tone =
          (o.tone === undefined ? 0.3 : o.tone) *
          ((ci >= 0 ? (Math.sin(ci * 12.9898) * 43758.5453) % 1 : rnd()) - 0.5 + (rnd() - 0.5) * 0.4);
      strands.push({ r, idx, restL, L, tone: Math.abs(tone) > 1 ? 0 : tone });
    }
    // where each strand's root and its groomed shape are now: the rig part's matrix applied to the rest pose
    let Mx = null;
    const now = (s, v) => {
      if (!s.r.part || !Mx) return v;
      const k = s.part * 12;
      return [
        Mx[k] * v[0] + Mx[k + 1] * v[1] + Mx[k + 2] * v[2] + Mx[k + 9],
        Mx[k + 3] * v[0] + Mx[k + 4] * v[1] + Mx[k + 5] * v[2] + Mx[k + 10],
        Mx[k + 6] * v[0] + Mx[k + 7] * v[1] + Mx[k + 8] * v[2] + Mx[k + 11]
      ];
    };
    for (const s of strands) {
      sim.pin(s.idx[0], () => now(s, s.restL[0]));
      for (let k = 1; k <= segs; k++) {
        sim.link(s.idx[k - 1], s.idx[k], o.stretch || 0);
        if (k >= 2) sim.link(s.idx[k - 2], s.idx[k], o.bend === undefined ? 1e-3 : o.bend);
        // the groomed shape holds firmest at the root and is let go toward the tip
        const tk = k / segs;
        sim.tie(s.idx[k], () => now(s, s.restL[k]), (o.shape === undefined ? 8e-3 : o.shape) * (0.3 + 2.5 * tk * tk));
      }
    }
    const first = B.count(),
      per = 2;
    const curveStrands = o.renderer === 'curve-splats' ? strands.map((s, i) =>
      K.curveSplats.bind(B, { kind: 'path', id: s.r.id ?? 'strand:' + i, points: s.restL },
        K.curveSplats.drivers.xpbd(sim, s.idx), {
          object: o.object ?? 'hair', material: o.material ?? 'hair', radius: wid * 1.1,
          edge: 'beta', profileSamples: 24, taper: [[0, 1], [1, .45]],
          color: ({ u }) => B.P[ramp0[Math.max(0, Math.min(ramp0.length - 1,
            Math.floor((.22 + .68 * u + s.tone) * ramp0.length)))]],
          ...o.curveProfile
        })) : null;
    if (!curveStrands) for (const s of strands)
      for (let k = 0; k < segs * per; k++) B.iso(0, -99, 0, 0.02, B.P[ramp0[0]], 3, { nd: true });
    const sys = {
      sim,
      first,
      shared: !!o.sim,
      strands,
      bind(st) {
        for (const s of strands) if (s.r.part && st.rig) s.part = st.rig.part(s.r.part);
      },
      update(dt, t, st) {
        Mx = st.rig ? st.rig.M : null;
        if (!sys.shared) sim.step(dt, t);
        if (curveStrands) {
          for (const binding of curveStrands) binding.pose(st.W, { stage: st, time: t, dt });
          return;
        }
        const X = sim.X;
        let m = first;
        for (const s of strands) {
          for (let k = 1; k <= segs; k++) {
            const a = s.idx[k - 1] * 3,
              b = s.idx[k] * 3,
              dx = X[b] - X[a],
              dy = X[b + 1] - X[a + 1],
              dz = X[b + 2] - X[a + 2],
              l = Math.hypot(dx, dy, dz) || 1e-6,
              T = [dx / l, dy / l, dz / l],
              // lit as hair is: brightest where it lies across the light, not along it
              tl = T[0] * sun[0] + T[1] * sun[1] + T[2] * sun[2],
              sh = Math.sqrt(Math.max(0, 1 - tl * tl)),
              tk = k / segs,
              // darker at the root (the coat shades itself), brighter toward the tip and where it lies across the light
              lv = hl[0] + hl[1] * sh * (0.4 + 0.6 * tk) + hl[2] * tk + s.tone,
              col = ramp[Math.max(0, Math.min(ramp.length - 1, Math.floor(lv * ramp.length)))],
              w = wid * (1.1 - 0.6 * tk);
            for (let q = 0; q < per; q++) {
              const f = (q + 0.5) / per;
              put(st, m++, X[a] + dx * f, X[a + 1] + dy * f, X[a + 2] + dz * f, null, w, 0, col, T, (l / per) * 0.75);
            }
          }
        }
      }
    };
    return sys;
  };
  const rope = (B, o) => {
    o = o || {};
    const sim = o.sim || K.xpbd.sim(o),
      n = o.n || 16,
      a = o.from,
      b = o.to || [a[0], a[1] - (o.length || 1), a[2]],
      gap = Math.hypot(b[0] - a[0], b[1] - a[1], b[2] - a[2]),
      slack = o.slack === undefined ? 1.12 : o.slack,
      L = gap * slack,
      seg = L / n,
      sun = norm(o.sun || [-0.5, 0.7, 0.5]),
      ramp = (o.ramp || [1, 2, 3]).map(c => pack(B, c)),
      w = o.width || 0.025,
      chain = o.kind === 'chain',
      ids = [];
    if (!sim.wind && o.wind) sim.wind = o.wind;
    // laid out as a hanging curve between its ends (a parabola that has the rope's length near enough), so it starts nearly at rest
    for(let k=0;k<=n;k++){
      const p=xyz(I.hanging(point(a),point(b),k/n,L,gap,o.pinB===false));
      ids.push(sim.point(p, 1 / (o.mass || 0.05), w));
    }
    for(const {a,b,compliance,ratio} of K.xpbd.ropeLinks(n+1,o.comp||0,o.tear||0,o.bend))
      sim.link(ids[a],ids[b],compliance,ratio);
    const X0 = sim.X;
    const pinTo = (i, f) => {
      const p0 = [X0[i * 3], X0[i * 3 + 1], X0[i * 3 + 2]];
      sim.pin(i, typeof f === 'function' ? f : () => p0);
    };
    if (o.pinA !== false) pinTo(ids[0], o.pinA);
    if (o.pinB !== false) pinTo(ids[n], o.pinB);
    // its dabs: a rope is sticks along each segment, in a twist of light and dark; a chain is a ring of dabs to each link,
    // every other link turned a quarter
    const per = chain ? 10 : Math.max(2, Math.ceil(seg / (w * 1.6))),
      first = B.count();
    for (let k = 0; k < n; k++)
      for (let m = 0; m < per; m++) B.iso(0, -99, 0, 0.03, B.P[(o.ramp || [1])[0]], 3, { nd: true });
    const sys = {
      sim,
      ids,
      first,
      count: n * per,
      shared: !!o.sim,
      at: k => {
        const X = sim.X,
          i = ids[k];
        return [X[i * 3], X[i * 3 + 1], X[i * 3 + 2]];
      },
      update(dt, t, st) {
        if (!sys.shared) sim.step(dt, t);
        const X = sim.X;
        for (let k = 0; k < n; k++) {
          const i = ids[k] * 3,
            j = ids[k + 1] * 3,
            d = [X[j] - X[i], X[j + 1] - X[i + 1], X[j + 2] - X[i + 2]],
            dl = Math.hypot(d[0], d[1], d[2]) || 1e-6,
            dir = [d[0] / dl, d[1] / dl, d[2] / dl],
            // lit by how square it lies to the light (a cylinder is brightest seen across the light)
            lit = Math.sqrt(Math.max(0, 1 - dot(dir, sun) ** 2));
          if (sim.torn && dl > seg * (o.tear || 99)) {
            for (let m = 0; m < per; m++) hide(st, first + k * per + m);
            continue;
          }
          if (chain) {
            const side0 = norm(cross(dir, Math.abs(dir[1]) < 0.9 ? [0, 1, 0] : [1, 0, 0])),
              s2 = cross(dir, side0),
              side = k % 2 ? s2 : side0,
              nv = cross(dir, side),
              cx = (X[i] + X[j]) / 2,
              cy = (X[i + 1] + X[j + 1]) / 2,
              cz = (X[i + 2] + X[j + 2]) / 2;
            for (let m = 0; m < per; m++) {
              const an = (m / per) * Math.PI * 2,
                ca = Math.cos(an),
                sa = Math.sin(an),
                p = [
                  cx + dir[0] * ca * dl * 0.62 + side[0] * sa * dl * 0.32,
                  cy + dir[1] * ca * dl * 0.62 + side[1] * sa * dl * 0.32,
                  cz + dir[2] * ca * dl * 0.62 + side[2] * sa * dl * 0.32
                ],
                tg = norm([
                  -dir[0] * sa * 0.62 + side[0] * ca * 0.32,
                  -dir[1] * sa * 0.62 + side[1] * ca * 0.32,
                  -dir[2] * sa * 0.62 + side[2] * ca * 0.32
                ]),
                l2 = Math.max(
                  0,
                  Math.min(0.999, 0.25 + 0.6 * lit * (0.6 + 0.4 * Math.abs(dot(nv, sun))) + (sa > 0 ? 0.12 : 0))
                );
              put(
                st,
                first + k * per + m,
                p[0],
                p[1],
                p[2],
                null,
                w * 0.55,
                0,
                ramp[Math.floor(l2 * ramp.length)],
                tg,
                dl * 0.22
              );
            }
          } else
            for (let m = 0; m < per; m++) {
              const f = (m + 0.5) / per,
                stripe = ((k * per + m) % 3 === 0 ? -0.18 : 0) + 0.1 * Math.sin((k * per + m) * 1.7),
                l2 = Math.max(0, Math.min(0.999, 0.2 + 0.7 * lit + stripe));
              put(
                st,
                first + k * per + m,
                X[i] + d[0] * f,
                X[i + 1] + d[1] * f,
                X[i + 2] + d[2] * f,
                null,
                w,
                0,
                ramp[Math.floor(l2 * ramp.length)],
                dir,
                (dl / per) * 0.75
              );
            }
        }
      }
    };
    return sys;
  };

  const carry = (st, ids, sim, pts) => {
    const X = sim.X,
      P = i => [X[i * 3], X[i * 3 + 1], X[i * 3 + 2]],
      // { at, x, z }: hung from point `at`, its x toward point x, lying in the plane toward point z (a plank between two ropes)
      plank = () => {
        const a = P(pts.at),
          xp = P(pts.x),
          zp = P(pts.z),
          x = norm([xp[0] - a[0], xp[1] - a[1], xp[2] - a[2]]),
          y = norm(cross(x, [zp[0] - a[0], zp[1] - a[1], zp[2] - a[2]]));
        return { a, x, y, z: cross(x, y) };
      },
      frame = () => {
        if (!Array.isArray(pts)) return plank();
        const a = P(pts[0]),
          b = P(pts[1]),
          y = norm([b[0] - a[0], b[1] - a[1], b[2] - a[2]]);
        let x;
        if (pts[2] !== undefined) {
          const c = P(pts[2]);
          x = [c[0] - a[0], c[1] - a[1], c[2] - a[2]];
        } else x = Math.abs(y[1]) < 0.9 ? cross(y, [0, 1, 0]) : [1, 0, 0];
        const xd = dot(x, y);
        x = norm([x[0] - y[0] * xd, x[1] - y[1] * xd, x[2] - y[2] * xd]);
        return { a, x, y, z: cross(x, y) };
      },
      f0=frame(),
      matrix=f=>axes([...f.x,...f.y,...f.z]),
      initial=matrix(f0),zero={x:0,y:0,z:0},
      rest=ids.map(i=>matter.transform(initial,point(f0.a),zero,splat(st.D,i*16)));
    return {update(dt,t,target){
      const f=frame(),rotation=axes(K.M.tr([...f.x,...f.y,...f.z]));
      const stage=target?{D:st.D,rows:target.rows}:st;
      ids.forEach((i,k)=>draw(stage,i,matter.transform(rotation,zero,point(f.a),rest[k])));
    }};
  };

  const blades = (B, o) => {
    o = o || {};
    const R = dice(o.seed || 47),
      roots = o.roots || [],
      segs = o.segs || 8,
      len = o.len || 1.2,
      buoy = o.buoy === undefined ? 1 : o.buoy,
      sim = o.sim || K.xpbd.sim(Object.assign({ gravity: [0, -9.8 * (1 - buoy), 0], damp: 1.2 }, o)),
      wid =
        typeof o.width === 'function'
          ? o.width
          : t => (o.width || 0.06) * (0.55 + 0.6 * Math.sin(Math.PI * Math.min(1, t * 1.1 + 0.05))),
      sun = norm(o.sun || [-0.5, 0.7, 0.5]),
      ramp = (o.ramp || [1, 2, 3]).map(c => pack(B, c)),
      strands = [];
    if (o.flow) sim.wind = o.flow.length === 5 ? K.xpbd.fromFlow(o.flow) : o.flow;
    for (const r of roots) {
      const n0 = norm(r.n || [0, 1, 0]),
        L = len * (r.len || 1) * (0.7 + 0.6 * R()),
        sl = L / segs,
        ids = [],
        side0 = norm(cross(n0, Math.abs(n0[1]) < 0.9 ? [0, 1, 0] : [1, 0, 0])),
        lean = [(R() - 0.5) * 0.3, 0, (R() - 0.5) * 0.3];
      let p = r.p.slice(),
        d = n0.slice();
      for (let k = 0; k <= segs; k++) {
        if (k) {
          d = norm([d[0] + lean[0] / segs, d[1], d[2] + lean[2] / segs]);
          p = [p[0] + d[0] * sl, p[1] + d[1] * sl, p[2] + d[2] * sl];
        }
        const i = sim.point(p, k ? 1 / (o.mass || 0.01) : 0, wid(k / segs) * 0.5);
        ids.push(i);
        if (k) {
          sim.link(ids[k - 1], i, o.comp || 0);
          if (o.drag !== 0) sim.drag(i, o.drag === undefined ? 3 : o.drag);
          // keeping the shape it grew in, more firmly near the root
          if (o.stiff) {
            const q = p.slice(),
              kk = o.stiff / (1 - (k / segs) * 0.85);
            sim.tie(i, () => q, kk);
          }
        }
      }
      for (let k = 0; k + 2 <= segs; k++) sim.link(ids[k], ids[k + 2], o.bend === undefined ? 5e-3 : o.bend);
      strands.push({ ids, side0, ph: R() * 6.28, tw: (o.twist || 0.5) * (0.5 + R()) });
    }
    const per = o.per || 3,
      first = B.count();
    for (const s of strands)
      for (let k = 0; k < segs * per; k++) B.iso(0, -99, 0, 0.03, B.P[(o.ramp || [1])[0]], 3, { nd: true });
    const sys = {
      sim,
      first,
      shared: !!o.sim,
      update(dt, t, st) {
        if (!sys.shared) sim.step(dt, t);
        const X = sim.X;
        let q = first;
        for (const s of strands)
          for (let k = 0; k < segs; k++) {
            const i = s.ids[k] * 3,
              j = s.ids[k + 1] * 3,
              d = [X[j] - X[i], X[j + 1] - X[i + 1], X[j + 2] - X[i + 2]],
              dl = Math.hypot(d[0], d[1], d[2]) || 1e-6,
              dir = [d[0] / dl, d[1] / dl, d[2] / dl],
              // the blade's flat side, turned along its length (a slow twist), and kept square to its run
              an = s.ph + (k / segs) * s.tw * 6.28,
              s1 = s.side0,
              s2 = cross(dir, s1),
              side = norm([
                s1[0] * Math.cos(an) + s2[0] * Math.sin(an),
                s1[1] * Math.cos(an) + s2[1] * Math.sin(an),
                s1[2] * Math.cos(an) + s2[2] * Math.sin(an)
              ]),
              sd = dot(side, dir),
              sq = norm([side[0] - dir[0] * sd, side[1] - dir[1] * sd, side[2] - dir[2] * sd]),
              nv = cross(dir, sq),
              lit = Math.abs(dot(nv, sun)),
              t0 = k / segs;
            for (let m = 0; m < per; m++) {
              const f = (m + 0.5) / per,
                l2 = Math.max(0, Math.min(0.999, 0.15 + 0.45 * lit + 0.35 * (t0 + f / segs))),
                wv = wid(t0 + f / segs);
              put(
                st,
                q++,
                X[i] + d[0] * f,
                X[i + 1] + d[1] * f,
                X[i + 2] + d[2] * f,
                nv,
                wv,
                0.008,
                ramp[Math.floor(l2 * ramp.length)]
              );
              // (a flat disc as wide as the blade, drawn out along it: the covariance is set again as a stick across the blade)
              const o2 = (q - 1) * 16,
                D = st.D,
                a2 = (dl / per) * 0.7,
                b2 = wv,
                c2 = 0.008,
                M = [dir, sq, nv],
                sc = [a2 * a2, b2 * b2, c2 * c2];
              D[o2 + 4] = M[0][0] * M[0][0] * sc[0] + M[1][0] * M[1][0] * sc[1] + M[2][0] * M[2][0] * sc[2];
              D[o2 + 5] = M[0][0] * M[0][1] * sc[0] + M[1][0] * M[1][1] * sc[1] + M[2][0] * M[2][1] * sc[2];
              D[o2 + 6] = M[0][0] * M[0][2] * sc[0] + M[1][0] * M[1][2] * sc[1] + M[2][0] * M[2][2] * sc[2];
              D[o2 + 8] = M[0][1] * M[0][1] * sc[0] + M[1][1] * M[1][1] * sc[1] + M[2][1] * M[2][1] * sc[2];
              D[o2 + 9] = M[0][1] * M[0][2] * sc[0] + M[1][1] * M[1][2] * sc[1] + M[2][1] * M[2][2] * sc[2];
              D[o2 + 10] = M[0][2] * M[0][2] * sc[0] + M[1][2] * M[1][2] * sc[1] + M[2][2] * M[2][2] * sc[2];
            }
          }
      }
    };
    return sys;
  };
  return {cloth,hair,rope,blades,carry};
}
