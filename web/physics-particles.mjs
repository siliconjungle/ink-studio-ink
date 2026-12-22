import {point as vec,xyz as arr} from './geometry-values.mjs';

function assign(out,p){
  out[0]=p.x;out[1]=p.y;out[2]=p.z;
}
export function particleImpacts(I,{V},parseColor){
  const up=[0,1,0];
  const bounded = (value, low, high) => Number.isFinite(value) && value >= low && value <= high;
  const tuple = (value, n) => Array.isArray(value) && value.length === n && Array.from(value).every(v => bounded(v, -1e6, 1e6));
  const id = value => typeof value === 'string' && /^[a-z][a-z0-9._/-]{0,127}$/.test(value);
  function check(ok, message) {
    if (!ok) throw new RangeError('Particle impacts: ' + message);
  }
  function fields(value, keys, name) {
    check(value && Object.getPrototypeOf(value) === Object.prototype &&
      Object.keys(value).every(key => keys.includes(key)), 'invalid ' + name);
  }

  function receivers(value) {
    check(Array.isArray(value) && value.length > 0 && value.length <= 32, 'expected 1–32 receiving planes');
    const used = new Set();
    return Array.from(value, row => {
      fields(row, ['id', 'material', 'y', 'bounds'], 'receiver');
      const { id: name, material, y, bounds } = row;
      check(id(name) && !used.has(name) && id(material) && bounded(y, -1e6, 1e6) &&
        tuple(bounds, 4) && bounds[0] < bounds[2] && bounds[1] < bounds[3],
      'receivers need a unique ID, material, Y height and increasing XZ bounds');
      used.add(name);
      return { id: name, material, y, bounds: bounds.slice() };
    });
  }

  function first(receivers, candidate, position) {
    let hit;
    for (const surface of receivers) {
      const at = candidate(surface.y);
      if (at === null || hit && at >= hit.at) continue;
      const [x,,z] = position(at);
      const [l,b,r,f] = surface.bounds;
      if (x >= l && x < r && z >= b && z < f)
        hit = { at, receiver: surface.id, material: surface.material, point: [x,surface.y,z] };
    }
    return hit ?? null;
  }

  function sweep(value) {
    const surfaces = receivers(value);
    return (from, to, radius = 0) => {
      check(tuple(from, 3) && tuple(to, 3) && bounded(radius, 0, 100), 'sweep needs bounded XYZ endpoints and radius');
      if(from[1]<=to[1])return null;
      const hit=first(surfaces,y=>{
        const t=I.crossing(from[1],to[1],y,radius);
        return t<0?null:t;
      },t=>V.lerp(from,to,t));
      if (!hit) return null;
      const { at: fraction, ...contact } = hit;
      return { ...contact, fraction };
    };
  }

  function contact(hit, { particle, velocity, time, source }) {
    return { id: 'particle-impact/' + particle, interaction: 'impact', particle,
      receiver: hit.receiver, material: hit.material, point: hit.point, time,
      normal: up.slice(), heading: [velocity[0],0,velocity[2]], speed: Math.max(0,-velocity[1]),
      ...(source !== undefined && { source }) };
  }

  function landingTime(gap,vy,gravity,life){
    const t=I.landing(gap,vy,gravity,life);
    return t<0?null:t;
  }

  function compile(spec) {
    fields(spec, ['receivers', 'particles'], 'flight track');
    const surfaces = receivers(spec.receivers);
    check(Array.isArray(spec.particles) && spec.particles.length <= 512, 'expected up to 512 authored particles');
    const ids = new Set(), hits = [];
    const rows = Array.from(spec.particles, row => {
      fields(row, ['id', 'time', 'point', 'velocity', 'gravity', 'radius', 'life', 'color'], 'particle');
      const { id: particle, time, point, velocity, gravity = 9.81, radius = .035, life = 2, color = '#ffe7af' } = row;
      check(id(particle) && !ids.has(particle) && bounded(time, 0, 1e6) && tuple(point, 3) && tuple(velocity, 3) &&
        bounded(gravity, 0, 1e4) && bounded(radius, .001, 1) && bounded(life, .001, 120) && time + life <= 1e6,
      'particles need a unique ID, finite launch, radius, gravity and lifetime');
      ids.add(particle);
      const p = point.slice(), v = velocity.slice();
      const position=age=>arr(I.trajectory(vec(p),vec(v),gravity,age));
      const hit = first(surfaces, y => landingTime(p[1]-(y+radius),v[1],gravity,life), position);
      const end = time + (hit?.at ?? life);
      if (hit) hits.push(contact(hit, { particle, velocity: [v[0],v[1]-gravity*hit.at,v[2]], time: end }));
      return { time, end, position, radius, rgb: parseColor(color).map(c => Math.round(c*255)) };
    });
    hits.sort((a,b) => a.time-b.time || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
    const authored = structuredClone(spec);
    return Object.freeze({
      contacts: () => structuredClone(hits),
      snapshot: () => structuredClone(authored),
      duration: rows.reduce((end,row) => Math.max(end,row.end),0),
      frame(time) {
        check(bounded(time, -1e6, 1e6), 'invalid frame time');
        return rows.filter(row => time >= row.time && time < row.end).map(row => ({
          point: row.position(time-row.time), radius: row.radius, rgb: row.rgb.slice(), alpha: 255
        }));
      }
    });
  }

  return {sweep,contact,compile};
}

// Flow callbacks mutate an existing XYZ vector, including when composed
// with user fields. A field can opt out of per-particle contexts.
export function fields(I,{V},current){
  const spatial=new WeakSet();
  const field=fn=>{spatial.add(fn);return fn;};
  const noise3=(x,y,z)=>I.noise3(x,y,z);
  const flow={
    contextFree:f=>spatial.has(f),
    wind:v=>field((x,y,z,t,out)=>assign(out,vec(v))),
    curl(scale,speed){
      const sample=current?.()??noise3;
      if(sample===noise3)return field((x,y,z,t,out)=>assign(out,I.curl(x,y,z,t,scale,speed)));
      // A custom sampler still receives exactly the twelve reference
      // stencil locations, with its result combined by the same Ink curl.
      return field((x,y,z,t,out)=>{
        x*=scale;y*=scale;z=z*scale+t*.13;
        const a=x+5,b=y+17,c=z+31,e=.1;
        const yy=sample(x,y+e,c)-sample(x,y-e,c),zz=sample(x,b,z+e)-sample(x,b,z-e);
        const xz=sample(a,y,z+e)-sample(a,y,z-e),zx=sample(x+e,y,c)-sample(x-e,y,c);
        const yx=sample(x+e,b,z)-sample(x-e,b,z),xy=sample(a,y+e,z)-sample(a,y-e,z);
        assign(out,I.curl_value({x:0,y:xy,z:xz},{x:yx,y:0,z:zz},{x:zx,y:yy,z:0},speed));
      });
    },
    vortex(c,axis,strength,radius){
      const ax=vec(V.norm(axis));
      return field((x,y,z,t,out)=>assign(out,I.vortex({x,y,z},vec(c),ax,strength,radius)));
    },
    sink:(c,strength)=>field((x,y,z,t,out)=>assign(out,I.sink({x,y,z},vec(c),strength))),
    sum(...flows){
      const temp=[0,0,0];
      return field((x,y,z,t,out)=>{
        let sum=[0,0,0];
        for(const fn of flows){fn(x,y,z,t,temp);sum=V.add(sum,temp);}
        assign(out,vec(sum));
      });
    },
    around(fn,sdf,margin){
      const reach=margin||.5;
      return field((x,y,z,t,out)=>{
        fn(x,y,z,t,out);
        const d=sdf(x,y,z);
        if(d>reach)return;
        const grad={x:sdf(x+.05,y,z)-d,y:sdf(x,y+.05,z)-d,z:sdf(x,y,z+.05)-d};
        assign(out,I.around(vec(out),grad,d,reach));
      });
    }
  };
  return {flow,noise3};
}

export function particles(I,K){
  const {V,M}=K;
  return (st, pool, o) => {
    o = o || {};
    const { renderTransforms, impacts } = o;
    if (impacts !== undefined && (typeof impacts?.track?.add !== 'function' || impacts.source !== undefined &&
        (typeof impacts.source !== 'string' || impacts.source.length > 128)))
      throw new TypeError('Particle impacts need a material-response track and optional source ID');
    const sweepImpact = impacts && K.particleImpacts.sweep(impacts.receivers);
    if (renderTransforms !== undefined && typeof renderTransforms !== 'function')
      throw new TypeError('Particle renderTransforms needs a pose callback');
    const n = pool.n,
      P = [],
      fl = [0, 0, 0],
      palP = st.W.pal.map(h => ((h >> 16) & 255) + (h & 0xff00) + ((h & 255) << 16));
    for (let i = 0; i < n; i++) P.push({ life: 0 });
    let next = 0, generation = 0;
    const ps = {
      live: 0,
      flow: o.flow || null,
      emit(e) {
        const q = P[next],
          i = pool.first + next;
        next = (next + 1) % n;
        q.i = i;
        if (renderTransforms || sweepImpact) q.id = 'particle-' + pool.first + '-' + generation++;
        q.materialImpact = Boolean(sweepImpact && e.materialImpact !== false);
        q.p = e.p.slice();
        q.v = (e.v || [0, 0, 0]).slice();
        q.life = q.max = e.life || 1;
        q.size = e.size || 0.05;
        q.cols = e.cols || [1];
        q.grav = e.grav === undefined ? 0 : e.grav;
        q.drag = e.drag || 0;
        q.streak = e.streak || 0;
        q.fade = e.fade === undefined ? 0.3 : e.fade;
        q.ride = e.ride || 0;
        q.grow = e.grow || 0;
        q.bounce = e.bounce === undefined ? -1 : e.bounce;
        q.alpha = e.alpha || 3;
        q.fixed = !!e.fixed;
        q.ax = e.ax || null;
        q.len = e.len || 0;
        return q;
      },
      update(dt, t) {
        let live = 0;
        const pending = renderTransforms && [];
        for (let k = 0; k < n; k++) {
          const q = P[k];
          if (q.life <= 0) continue;
          const flight = q.materialImpact && !q.fixed;
          const remaining = q.life, step = flight ? Math.min(dt, remaining) : dt;
          q.life -= dt;
          if (q.life <= 0 && !flight) {
            pool.hide(st, q.i);
            continue;
          }
          live++;
          const u = 1 - q.life / q.max;
          if (!q.fixed) {
            assign(q.v,I.falling(vec(q.v),q.grav,step));
            const riding=q.ride&&ps.flow;
            if(riding)ps.flow(q.p[0],q.p[1],q.p[2],t,fl);
            assign(q.v,I.velocity(vec(q.v),vec(fl),riding?q.ride:0,q.drag,step));
            if (flight) {
              const hit = sweepImpact(q.p, V.mad(q.p, q.v, step), q.size);
              if (hit && step * hit.fraction < remaining) {
                const particle = impacts.source ? impacts.source + '/' + q.id : q.id;
                const time = Math.max(0, t - dt + step * hit.fraction);
                impacts.track.add([K.particleImpacts.contact(hit, { particle, time, velocity: q.v, source: impacts.source })]);
                q.life = 0;
                live--;
                pool.hide(st, q.i);
                continue;
              }
            }
            if (q.life <= 0) {
              live--;
              pool.hide(st, q.i);
              continue;
            }
            assign(q.p,I.trajectory(vec(q.p),vec(q.v),0,dt));
            const floor=o.ground?o.ground(q.p[0],q.p[2]):-1e9;
            const landing=I.land(q.p[1],vec(q.v),floor+q.size,q.bounce);
            if(landing.hide){q.life=0;pool.hide(st,q.i);continue;}
            if(landing.hit){q.p[1]=landing.y;assign(q.v,landing.v);}
          }
          const mark=I.mark(u,q.size,q.grow,q.fade,q.cols.length,vec(q.v),q.streak);
          const size=mark.size,col=palP[q.cols[mark.slot]];
          const streak=!q.ax&&q.streak;
          const axis=streak?arr(mark.axis):q.ax,length=streak?mark.span:q.len;
          if (!pending) pool.put(st, q.i, q.p[0], q.p[1], q.p[2], size, col, q.alpha, axis, length);
          else {
            const axisLength = axis ? V.len(axis) : 0, along = axisLength ? V.mul(axis, 1 / axisLength) : [0, 1, 0];
            const across = V.perp(along);
            const pose = { id: q.id, position: q.p.slice(), rotation: M.cols(across, along, V.cross(across, along)),
              scale: Math.abs(size) || 1 };
            pending.push({ pose, i: q.i, alpha: q.alpha, col, axis, axisLength, length, size, scale: pose.scale });
          }
        }
        if (pending) {
          const instances = pending.map(row => row.pose);
          const poses = K.procedural.animationGraph.captureTransforms(renderTransforms({ time: t, instances }) ?? instances);
          const rows = new Map(poses.map(pose => [pose.id, pose]));
          if (rows.size !== pending.length || pending.some(({ pose }) => !Number.isFinite(rows.get(pose.id)?.scale)))
            throw new TypeError('Particle render transforms need the same IDs and uniform scales');
          for (const particle of pending) {
            const { position, rotation, scale } = rows.get(particle.pose.id);
            const ratio = scale / particle.scale;
            const axis = particle.axis && V.mul([rotation[1], rotation[4], rotation[7]], particle.axisLength);
            pool.put(st, particle.i, ...position, particle.size * ratio, particle.col, particle.alpha, axis, particle.length * ratio);
          }
        }
        ps.live = live;
      }
    };
    const rr=(a,b)=>a+(b-a)*K.rnd();
    const ball=s=>arr(I.ball(rr(0,6.283),rr(-1,1),s));
    ps.dust = (p, cnt, cols, spread) => {
      for (let k = 0; k < cnt; k++) {
        const a = rr(0, 6.283),
          s = rr(0.4, 1.6) * (spread || 1);
        ps.emit({
          p: V.add(p,arr(I.radial(a,.2,.05))),
          v: arr(I.radial(a,s,rr(.2,.9))),
          life: rr(0.35, 0.8),
          size: rr(0.06, 0.13),
          cols,
          drag: 2.5,
          grow: 1.2,
          fade: 0.6,
          ride: 0.2
        });
      }
    };
    ps.sparks = (p, cnt, cols, dir, speed) => {
      for (let k = 0; k < cnt; k++) {
        const d = ball(1),
          s = (speed || 6) * rr(0.4, 1);
        ps.emit({
          p,
          v: [(d[0] + (dir ? dir[0] : 0)) * s, (d[1] + (dir ? dir[1] : 0.6)) * s, (d[2] + (dir ? dir[2] : 0)) * s],
          life: rr(0.25, 0.6),
          size: 0.035,
          cols,
          grav: 14,
          streak: 0.03,
          fade: 0.5,
          bounce: 0.3
        });
      }
    };
    ps.embers = (p, cnt, cols) => {
      for (let k = 0; k < cnt; k++) {
        const d = ball(0.25);
        ps.emit({
          p: V.add(p, d),
          v: [d[0], rr(0.8, 2), d[2]],
          life: rr(1.2, 3),
          size: rr(0.03, 0.05),
          cols,
          grav: -0.6,
          ride: 0.8,
          fade: 0.4,
          alpha: 3
        });
      }
    };
    ps.smoke = (p, cnt, cols) => {
      for (let k = 0; k < cnt; k++) {
        const d = ball(0.2);
        ps.emit({
          p: V.add(p, d),
          v: [d[0], rr(0.5, 1.1), d[2]],
          life: rr(1.5, 2.8),
          size: rr(0.12, 0.2),
          cols,
          grav: -0.4,
          ride: 0.6,
          grow: 1.5,
          fade: 0.7,
          drag: 0.6
        });
      }
    };
    ps.chips = (p, cnt, cols, dir, speed) => {
      for (let k = 0; k < cnt; k++) {
        const d = ball(1),
          s = (speed || 4) * rr(0.3, 1);
        ps.emit({
          p: V.add(p, V.mul(d, 0.15)),
          v: [(d[0] + (dir ? dir[0] : 0)) * s, Math.abs(d[1]) * s + 1.5, (d[2] + (dir ? dir[2] : 0)) * s],
          life: rr(0.7, 1.4),
          size: rr(0.05, 0.1),
          cols,
          grav: 16,
          bounce: 0.35,
          fade: 0.25
        });
      }
    };
    ps.ring = (p, r, cols, cnt, life) => {
      cnt = cnt || 40;
      for (let k = 0; k < cnt; k++) {
        const a = (k / cnt) * 6.283,
          s = r / (life || 0.5);
        ps.emit({
          p: [p[0], p[1] + 0.06, p[2]],
          v: arr(I.radial(a,s,0)),
          life: life || 0.5,
          size: 0.07,
          cols,
          drag: 1.5,
          fade: 0.5,
          streak: 0.015
        });
      }
    };
    // lightning from a to b: a jagged line of short bright sticks that stays a moment and leaves a dimmer one
    ps.bolt = (a, b, cols, jag) => {
      const steps = Math.max(4, Math.ceil(V.dist(a, b) / 0.35));
      let prev = a;
      for (let k = 1; k <= steps; k++) {
        const t = k / steps,
          m = V.lerp(a, b, t),
          j = (jag === undefined ? 0.35 : jag) * Math.sin(Math.PI * t),
          q = k === steps ? b : [m[0] + rr(-j, j), m[1] + rr(-j, j), m[2] + rr(-j, j)],
          d = V.sub(q, prev),
          len = V.len(d) || 1e-3;
        ps.emit({
          p: V.lerp(prev, q, 0.5),
          life: 0.22,
          size: 0.045,
          cols,
          fixed: true,
          ax: V.mul(d, 1 / len),
          len: len * 0.55,
          fade: 0.6,
          alpha: 3
        });
        prev = q;
      }
    };
    ps.rain = (box, cnt, cols) => {
      for (let k = 0; k < cnt; k++)
        ps.emit({
          p: [rr(box[0], box[1]), box[3], rr(box[4], box[5])],
          v: [0.4, -rr(14, 18), 0],
          life: 1.2,
          size: 0.02,
          cols,
          streak: 0.02,
          fade: 0.1
        });
    };
    return ps;
  };
}
