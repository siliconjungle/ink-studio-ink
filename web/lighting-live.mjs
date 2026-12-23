// KIT.light host bindings. Rig and shadow settings use Studio's public validation.
import {point,xyz,axes} from './geometry-values.mjs';
const triple=(a,i)=>({x:a[i],y:a[i+1],z:a[i+2]});
function proxyAPI(I){
  const maxCasters = 8, stride = 20;

  function boundPart(rig, name, field) {
    // A bound rig's part() method declares missing names, so check first.
    const id = typeof name === 'string' && name.trim() && rig?.has?.(name) !== false ? rig?.part?.(name) : 0;
    if (!Number.isSafeInteger(id) || id <= 0 || (rig.M && id >= rig.M.length / 12))
      throw new RangeError('Unknown bound rig part in ' + field + ': ' + name);
    return id;
  }

  function vector(value, field, positive = false) {
    const xyz = Array.isArray(value) || ArrayBuffer.isView(value) ? Array.from(value) : [];
    if (xyz.length !== 3 || !xyz.every(n => Number.isFinite(n) && Number.isFinite(Math.fround(n)) &&
      (!positive || Math.fround(n) > 0)))
      throw new TypeError(field + ' must be a ' + (positive ? 'positive ' : 'finite ') + 'XYZ vector');
    return xyz.map(Math.fround);
  }

  function prepare(rig, sun, parts) {
    const shadows = sun?.shadows;
    if (shadows === undefined || shadows === false) return null;
    if (shadows?.bake !== 'unshadowed')
      throw new TypeError('Proxy shadows require bake: "unshadowed" and receivers baked without a shadow march');
    const { casters, bias = 0.02 } = shadows;
    if (!Number.isFinite(bias) || bias < 0 || !Number.isFinite(Math.fround(bias)))
      throw new RangeError('Proxy shadow bias must be finite and nonnegative');
    if (!Array.isArray(casters) || !casters.length || casters.length > maxCasters)
      throw new RangeError('Proxy shadows need 1 to ' + maxCasters + ' authored casters');
    if (!rig?.M) throw new TypeError('Proxy shadows need a bound rig');
    const masks = new Uint8Array(rig.M.length / 12);
    const shapes = casters.map((caster, index) => {
      const part = boundPart(rig, caster?.part, 'shadow casters');
      if (!Array.isArray(caster.receivers) || !caster.receivers.length)
        throw new TypeError('Each shadow caster needs an explicit list of receivers');
      for (const name of caster.receivers) {
        const receiver = boundPart(rig, name, 'shadow receivers');
        if (!parts.has(receiver)) throw new RangeError('Shadow receiver must also be listed in sun.parts: ' + name);
        masks[receiver] |= 1 << index;
      }
      if (caster.type === 'box') return {
        part, type: 1, center: vector(caster.center, 'Box center'),
        shape: [...vector(caster.halfSize, 'Box halfSize', true), 0], feather: 0
      };
      if (caster.type !== 'capsule') throw new TypeError('Proxy shadow type must be box or capsule');
      const a = vector(caster.a, 'Capsule start'), b = vector(caster.b, 'Capsule end');
      const { radius, feather = 0 } = caster;
      if (!Number.isFinite(radius) || !Number.isFinite(Math.fround(radius)) || Math.fround(radius) <= 0 ||
          !Number.isFinite(feather) || feather < 0 || feather > radius)
        throw new RangeError('Capsule radius must be positive and feather must be between zero and radius');
      return { part, type: 2, center: a, shape: [...vector(xyz(I.sub(point(b),point(a))), 'Capsule axis'), radius], feather };
    });
    return {
      rig,
      shapes,
      frame: { bias: Math.fround(bias), masks, uniforms: new Float32Array(maxCasters * stride) }
    };
  }

  function update(settings, matrices = settings.rig.M) {
    const { shapes, frame } = settings;
    const { uniforms } = frame;
    for (let i = 0; i < shapes.length; i++) {
      const { part, type, center, shape, feather } = shapes[i];
      const k = part * 12, j = i * stride;
      const inv=I.inverse(axes(matrices.slice(k,k+9)),triple(matrices,k+9),point(center));
      uniforms[j+16]=0;
      uniforms.set(inv.rows,j);
      if(!inv.valid)continue;
      uniforms.set(shape,j+12);
      uniforms[j+16]=type;
      uniforms[j+17]=feather;
    }
    return frame;
  }
  function visibility(frame,mask,p,n,d){
    if(!mask)return 1;
    return I.visibility(Array.from(frame.uniforms),mask>>>0,point(p),point(n),point(d),frame.bias);
  }
  return {boundPart,prepare,update,visibility};
}

function shadowArt(selectors){
  const fields = (value, keys, label) => {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype || Object.keys(value).some(key => !keys.includes(key)))
      throw new TypeError('Invalid shadow ' + label);
  };
  function ramp(value) {
    if (value === undefined) return;
    if (!Array.isArray(value) || value.length < 2 || value.length > 16 ||
        !Array.from(value).every((v, i) => Number.isFinite(v) && v >= 0 && v <= 1 && (i === 0 || v >= value[i - 1])) ||
        value.at(-1) !== 1)
      throw new RangeError('A shadow ramp needs 2 to 16 increasing gains in 0..1 ending at 1');
    return Object.freeze(value.slice());
  }
  function mask(value) {
    if (value === undefined) return;
    fields(value, ['include', 'exclude'], 'target mask');
    function read(list) {
      if (list === undefined) return;
      if (!Array.isArray(list)) throw new TypeError('Shadow include and exclude masks need arrays of selectors');
      return Object.freeze(Array.from(list, rule => {
        const selector = selectors.prepare(rule);
        if ('medium' in selector || 'mediumKind' in selector) throw new TypeError('Shadow masks select solids');
        return selector;
      }));
    }
    const include = read(value.include), exclude = read(value.exclude);
    return Object.freeze({ ...(include && { include }), ...(exclude && { exclude }) });
  }
  const allows = (mask, subject) => !mask ||
    (!mask.include || mask.include.some(rule => selectors.matches(rule, subject))) &&
    !mask.exclude?.some(rule => selectors.matches(rule, subject));
  function prepare(raw) {
    if (raw === undefined || raw === false) return null;
    fields(raw, ['ramp', 'cast', 'receive', 'small'], 'art settings');
    const gain = ramp(raw.ramp), cast = mask(raw.cast), receive = mask(raw.receive);
    let small;
    if (raw.small !== undefined) {
      fields(raw.small, ['belowPixels', 'referenceSize', 'ramp', 'strength'], 'small-size settings');
      const { belowPixels, referenceSize = 1, strength = 1 } = raw.small;
      if (!Number.isFinite(belowPixels) || belowPixels <= 0 || !Number.isFinite(referenceSize) || referenceSize <= 0 ||
          !Number.isFinite(referenceSize / belowPixels) || referenceSize / belowPixels <= 0 ||
          !Number.isFinite(strength) || strength < 0 || strength > 1)
        throw new RangeError('Small shadows need a positive pixel threshold and reference size, and strength in 0..1');
      const band = ramp(raw.small.ramp);
      small = Object.freeze({ belowPixels, referenceSize, strength, ...(band && { ramp: band }) });
    }
    const settings = Object.freeze({ ...(gain && { ramp: gain }), ...(cast && { cast }), ...(receive && { receive }),
      ...(small && { small }) });
    return Object.keys(settings).length ? Object.freeze({ ...settings, settings }) : null;
  }

  function bind(art, world, mode) {
    const mask = art?.[mode];
    const respectCasters = mode === 'cast' && world.renderMetadata?.targets?.some(target => target?.castsShadow === false);
    if (!mask && !respectCasters) return;
    const { row } = selectors.index(world), cache = new WeakMap();
    return i => {
      const target = row(i);
      if (!cache.has(target)) cache.set(target, (!respectCasters || target.castsShadow !== false) && allows(mask, target));
      return cache.get(target);
    };
  }

  return {prepare,bind};
}

export function installLive({ink,load,provide}){
  const I=ink('lighting_live'),RigShadowProxies=proxyAPI(ink('lighting_proxies'));
  const lamps=(lights,i)=>Array.from(lights??[]).filter(l=>!l.off&&l.r>0).map(l=>({
    p:point(l.p),radius:l.r,strength:l.s,visibility:l.vis?Number(l.vis[i]):255,ramp:l.ramp?.length??-1,source:l
  }));
  function level(sun,p,n,i,visibility){
    const {amb,sky,k,dir}=sun;
    return I.level({amb,sky,k,dir:point(dir)},p,n,visibility,lamps(sun.lights,i));
  }
  function sunSettings(st, sun) {
    const keep = sun?.keep ?? 0.09;
    if (!(keep >= 0) || typeof keep !== 'number') throw new RangeError('Sun keep must be nonnegative');
    const delta = keep === Infinity;
    const parts = new Set();
    const names = sun?.parts ?? [], rig = st.rig;
    if (typeof names === 'string' || typeof names[Symbol.iterator] !== 'function')
      throw new TypeError('Sun parts must be a list of rig part names');
    for (const name of names) {
      if (typeof name !== 'string' || !name.trim()) throw new TypeError('Sun parts need nonempty rig part names');
      parts.add(RigShadowProxies.boundPart(rig, name, 'sun.parts'));
    }
    return { keep, delta, parts };
  }

  function sunReference(st,sun,settings,i,t,nx,ny,nz){
    const p=triple(st.base??st.D,i*16);
    const ambient=level(sun,p,{x:nx,y:ny,z:nz},i,1);
    const shade=settings.delta&&sun.shade?sun.shade(...xyz(p)):1;
    return I.reference(t,ambient,settings.keep,settings.delta,shade);
  }
  const rampStep=I.step;
  function bakedPalette(st){
    return new Map(Array.from(st.W.pal,(rgb,i)=>[I.swap(rgb>>>0),i]));
  }
  function bakedIndex(st, palette, i, fallback) {
    return palette.get((st.base ?? st.D)[i * 16 + 7]) ?? fallback;
  }

  const packedProxies = new WeakMap(), shadowMarchRanges = new WeakMap();

  function prepareProxies(st, cap, sun, parts) {
    const proxies = RigShadowProxies.prepare(st.rig, sun, parts);
    if (!proxies) return null;
    const { masks } = proxies.frame;
    for (const [first, end] of shadowMarchRanges.get(cap) ?? []) {
      for (let i = first; i < end; i++) {
        if (masks[st.rig.bid[i]])
          throw new RangeError(
            'Proxy shadow receivers were baked with a shadow march. Set S.shSteps = 0 before baking them.'
          );
      }
    }
    return proxies;
  }
  function proxyFrame(packed, matrices) {
    const proxies = packedProxies.get(packed);
    if (!proxies) return null;
    if (matrices !== undefined && matrices?.length !== proxies.rig.M.length)
      throw new RangeError('Proxy shadow pose palette must match rig.M');
    return RigShadowProxies.update(proxies, matrices);
  }

  function pack(st, cap, { sun = null } = {}) {
    const settings = sunSettings(st, sun);
    const proxies = prepareProxies(st, cap, sun, settings.parts);
    const normalLevel = new Float32Array(st.N * 4);
    const rigRamp = new Float32Array(st.N * 4);
    const baked = settings.delta ? new Int32Array(st.N).fill(-1) : null;
    const palette = baked ? bakedPalette(st) : null;
    const partIds = st.rig?.bid;
    for (let i = 0, row = 0; i < st.N; i++, row += 4) {
      const ramp = (cap.ramp[i] || 0) - 1;
      rigRamp[row] = ramp;
      if (ramp < 0) continue;
      const [nx, ny, nz] = cap.n[i];
      normalLevel[row] = nx;
      normalLevel[row + 1] = ny;
      normalLevel[row + 2] = nz;
      const t = (normalLevel[row + 3] = Math.fround(cap.t[i]));
      const part = (rigRamp[row + 1] = partIds?.[i] ?? 0);
      if (settings.parts.has(part)) {
        rigRamp[row + 2] = 1;
        rigRamp[row + 3] = sunReference(
          st,
          sun,
          settings,
          i,
          t,
          normalLevel[row],
          normalLevel[row + 1],
          normalLevel[row + 2]
        );
        if (baked) baked[i] = bakedIndex(st, palette, i, cap.ramps[ramp][rampStep(t, cap.ramps[ramp].length)]);
      }
    }
    const packed = {
      count: st.N,
      normalLevel,
      rigRamp,
      baked,
      ramps: cap.ramps.map(r => Array.from(r)),
      sun,
      delta: settings.delta
    };
    if (proxies) {
      packedProxies.set(packed, proxies);
      proxyFrame(packed);
    }
    return packed;
  }

  function evaluate(packed,i,p,n,lights,flash,frame){
    const q=i*4;
    const ramp=packed.ramps[packed.rigRamp[q]];
    if(!ramp)return;
    const t=packed.normalLevel[q+3];
    let base=t;
    if(packed.rigRamp[q+2]){
      const {sun}=packed;
      const mask=frame?.masks[packed.rigRamp[q+1]];
      const vis=mask&&sun.k>0?RigShadowProxies.visibility(frame,mask,xyz(p),xyz(n),sun.dir):1;
      const value=level(sun,p,n,i,vis);
      base=I.base(value,sun.shade?sun.shade(...xyz(p)):1,t,packed.rigRamp[q+3],packed.delta);
    }
    const active=lamps(lights,i);
    const choice=I.chooseLamp(active,p,n,flash,base,t,ramp.length,packed.baked?.[i]??-1);
    const override=choice.override<0?choice.slot:active[choice.override].source.ramp[choice.slot];
    return {index:choice.index,override,lit:choice.lit,ramp};
  }
  function step(packed,i,position,normal,lights=[],flash=0){
    const c=evaluate(packed,i,point(position),point(normal),lights,flash,packedProxies.get(packed)?.frame);
    return !c?-1:c.override>=0?c.override:c.ramp[c.index];
  }
  const methods={pack,step,proxyFrame,proxyVisibility:RigShadowProxies.visibility,
    capture(B, S) {
      const cap = { ramp: [], t: [], n: [], ramps: [], ids: new Map() };
      const marched = [];
      shadowMarchRanges.set(cap, marched);
      const prior = S.tap;
      S.tap = function (ramp, t, nx, ny, nz, flat) {
        const i = B.count();
        if (prior) prior.apply(this, arguments);
        if (flat) return;
        const last=marched.at(-1),id=cap.ids.get(ramp);
        const row=I.capture(i,S.shSteps??0,last?.[1]??-1,id??cap.ramps.length);
        if(row.march){
          if(row.extend)last[1]=row.end;
          else marched.push([i,row.end]);
        }
        if(id===undefined){
          cap.ids.set(ramp,cap.ramps.length);
          cap.ramps.push(ramp);
        }
        cap.ramp[i]=row.slot;
        cap.t[i] = t;
        cap.n[i] = [nx, ny, nz];
      };
      return cap;
    },
    system(st,cap,lights,o){
      const packed=pack(st,cap,o??{}),rest=st.base;
      const grid=I.grid(Array.from({length:st.N},(_,i)=>({p:triple(rest,i*16),alpha:rest[i*16+3],
        moving:!!st.rig?.bid[i],has:!!cap.ramp[i]})));
      const list=grid.live,cur=new Int16Array(st.N).fill(-1),over=new Int16Array(st.N).fill(-1);
      const proxies=packedProxies.get(packed);
      for(const i of list){
        cur[i]=I.step(packed.normalLevel[i*4+3],cap.ramps[cap.ramp[i]-1].length);
        over[i]=packed.baked?.[i]??-1;
      }
      let previous=[],dirty=true,flash=0,remaining=0,wasFlash=false;
      const sys={lights,count:list.length,
        touch(){dirty=true;},
        flash(amount,duration){flash=amount;remaining=duration||.12;dirty=true;},
        update(dt){
          const tick=I.tick(dt,remaining,flash,wasFlash,dirty||!!sys.live||!!proxies);
          if(!tick.update)return;
          remaining=tick.remaining;
          flash=tick.flash;
          dirty=false;
          const frame=proxyFrame(packed);
          const work=tick.all?list:I.schedule(grid,Array.from({length:st.N},(_,i)=>triple(rest,i*16)),
            Array.from(lights).filter(l=>!l.off).map(l=>({p:point(l.p),radius:l.r})),previous);
          wasFlash=flash>0;
          previous=[];
          for(const i of work){
            const id=st.rig?.bid[i],k=id*12;
            let normal=triple(packed.normalLevel,i*4);
            if(id)normal=I.turn(axes(st.rig.M.slice(k,k+9)),normal);
            const c=evaluate(packed,i,triple(st.D,i*16),normal,lights,flash,frame);
            if(c.lit)previous.push(i);
            if(cur[i]!==c.index||over[i]!==c.override){
              cur[i]=c.index;over[i]=c.override;st.repaint(i);
            }
          }
        },
        paint(i,c){
          if(!cap.ramp[i])return;
          const slot=over[i]>=0?over[i]:cap.ramps[cap.ramp[i]-1][cur[i]];
          [c[0],c[1],c[2]]=I.color(st.W.pal[slot]>>>0);
        }
      };
      return sys;
    },
    shadow(st,cap,lamp,sdf,o){
      const ShadowArt=shadowArt(load('TargetSelectors'));
      o = o || {};
      const art = ShadowArt.prepare(st.W?.look?.shadowArt);
      const receives = ShadowArt.bind(art, st.W, 'receive'), distance = sdf.forShadow ?? sdf;
      const N = st.N,
        D = st.base || st.D,
        vis = new Uint8Array(N).fill(255),
        dark=I.dark(o.dark??.12,art?.ramp??[]);
      let count=0;
      for(let i=0;i<N;i++){
        if(!cap.ramp[i]||receives&&!receives(i))continue;
        const ray=I.ray(triple(D,i*16),point(cap.n[i]),point(lamp.p),lamp.r);
        let t=.08;
        for(let k=0;k<32&&t<ray.end;k++){
          t=I.advance(t,distance(...xyz(I.probe(ray,t))));
          if(t<0){vis[i]=dark;count++;break;}
        }
      }
      lamp.vis=vis;
      return count;
    },
    flicker(sys,lamp,o){
      const strength=lamp.s,rate=o?.rate||9,depth=o?.depth===undefined ? .3 : o.depth;
      const phase=I.phase(point(lamp.p));
      let last=-1;
      return {update(dt,t){
        const next=I.flicker(t,rate,phase,strength,depth);
        lamp.s=next.value;
        if(next.code!==last){last=next.code;sys.touch();}
      }};
    }
  };
  for(const [name,fn] of Object.entries(methods))
    provide('KIT.light.'+name,fn);
}
