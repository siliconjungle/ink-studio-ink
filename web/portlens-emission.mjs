// EmissiveFinishes profile validation, renderer handles and pixel buffers.
import * as selectors from './portlens-selectors.mjs';
import {point,xyz} from './geometry-values.mjs';
const kernel=({radius,strength,falloff})=>({radius,strength,falloff});
export function emission(I,targets,area){
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const fields = (value, keys) => record(value) && Object.keys(value).every(key => keys.includes(key));
  const vector = values => Array.isArray(values) && values.length === 3 && Array.from(values).every(Number.isFinite);
  function value(n, low, high, name, integer = false) {
    if (!Number.isFinite(n) || n < low || n > high || integer && !Number.isSafeInteger(n))
      throw new RangeError(name + ' must be in [' + low + ', ' + high + ']');
    return n;
  }
  function color(raw, palette) {
    if (vector(raw) && raw.every(n => n >= 0 && n <= 1)) return raw.slice();
    const hex = typeof raw === 'string' && /^#[0-9a-f]{6}$/i.test(raw) ? parseInt(raw.slice(1), 16) :
      Number.isSafeInteger(raw) ? palette[raw] : undefined;
    if (!Number.isInteger(hex)) throw new TypeError('Emissive colors need a palette index, #rrggbb or normalized RGB');
    return xyz(I.decode(hex));
  }

  function halo(raw, palette, fallback) {
    if (!fields(raw, ['color', 'strength', 'radius', 'falloff', 'threshold', 'depthBias', 'small', 'scale']))
      throw new TypeError('Invalid emissive glow settings');
    const { radius = 3, strength = .55, falloff = 1.35, threshold = .24, depthBias = .06, small = {}, scale = 1 } = raw;
    if (small !== false && !fields(small, ['belowPixels', 'radius', 'strength']))
      throw new TypeError('Small emissive glow needs belowPixels, radius, or strength');
    return {
      color: raw.color === undefined ? fallback : color(raw.color, palette),
      radius: value(radius,1,48,'Glow radius',true),
      scale: value(scale,1,8,'Glow grid scale',true),
      strength: value(strength,0,1,'Glow strength'),
      falloff: value(falloff,.25,8,'Glow falloff'),
      threshold: value(threshold,.02,1,'Glow source coverage'),
      depthBias: value(depthBias,0,100,'Glow depth bias'),
      small: small && {
        belowPixels: value(small.belowPixels ?? 96,1,8192,'Small glow threshold',true),
        radius: value(small.radius ?? 1,1,8,'Small glow radius',true),
        strength: value(small.strength ?? strength * .68,0,1,'Small glow strength')
      }
    };
  }

  function prepare(definition, palette = []) {
    if (definition === undefined || definition === false) return [];
    if (!Array.isArray(definition) || definition.length > 16) throw new TypeError('Use up to 16 emissive finishes in a list');
    const ids = new Set();
    return Array.from(definition, profile => {
      if (!fields(profile, ['id', 'select', 'core', 'spill', 'glow']) || !selectors.name(profile.id) || ids.has(profile.id))
        throw new TypeError('Emissive finishes need unique IDs and named target selectors');
      const { id, select, core, spill, glow } = profile;
      ids.add(id);
      const result = { id, select: selectors.prepare(select) };
      if (core !== undefined && core !== false) {
        if (!fields(core, ['color','strength'])) throw new TypeError('Emissive core accepts color and strength');
        result.core = { strength:value(core.strength ?? 1,0,8,'Core strength'),
          ...(core.color !== undefined && { color:color(core.color,palette) }) };
      }
      if (spill !== undefined && spill !== false) {
        if (!record(spill) || spill.at !== undefined && spill.offset !== undefined)
          throw new TypeError('Emissive spill needs area light settings and either at or offset');
        const { at, offset = [0,0,0], ...settings } = spill;
        if (!vector(offset) || ['id','visible','reflection'].some(key => Object.hasOwn(settings,key)))
          throw new TypeError('Emissive spill needs an XYZ offset and supplies its own invisible light');
        const light = area.prepare([{ size:[.16,.16], twoSided:true, radius:2, sampleGrid:3,
          ...settings, id, at:at ?? [0,0,0], visible:false, reflection:false }])[0];
        result.spill = { ...light, follow:at === undefined, offset:offset.slice() };
      }
      if (glow !== undefined) result.glow = glow === false ? false :
        halo(glow, palette, result.core?.color ?? color('#ffbd77',palette));
      return result;
    });
  }

  function bind(profiles, world) {
    if (!profiles.length) return null;
    const match=selectors.matchRows(targets,world,profiles,true);
    const slots = new Uint8Array(world.count);
    let any = false;
    for (let i=0; i<slots.length; i++) {
      if(!I.emissive(world.data[i*16+11],!!world.renderMetadata?.muteEmission?.[i]))continue;
      slots[i]=match(i);
      any ||= slots[i] !== 0;
    }
    return any ? { profiles, slots } : null;
  }

  function coreRgb(core, r, g, b) {
    const rgb={x:r,y:g,z:b};
    const output=xyz(I.core(rgb,core.color?point(core.color):rgb,!!core.color,core.strength));
    return core.color?core.color.map((_,i)=>output[i]):output;
  }

  function spillLights(binding,{x,y,z,alpha}){
    if(!binding?.profiles.some(profile=>profile.spill?.intensity))return [];
    const {profiles,slots}=binding;
    const groups=profiles.map(()=>[]);
    for(let i=0;i<slots.length;i++){
      const group=groups[slots[i]-1];
      if(group)group.push({at:{x:x[i],y:y[i],z:z[i]},alpha:alpha[i]});
    }
    return profiles.flatMap(({spill},i)=>{
      if(!spill?.intensity)return [];
      const result=I.spill(groups[i],point(spill.offset),spill.points.map(point));
      if(!result.active)return [];
      return spill.follow?[{...spill,at:xyz(result.at),points:result.points.map(xyz)}]:[spill];
    });
  }

  function coarseGlow(grid, layer, id, w, h, scope, depth, emissionDepth, scores, slots, spend, stats) {
    const { cw, ch, seeds } = grid, sx = w/cw, sy = h/ch;
    const power = new Float32Array(cw*ch), owners = new Uint32Array(cw*ch);
    const radius = layer.radius + .35;
    let left = cw, top = ch, right = -1, bottom = -1;
    if (stats) {
      stats.coarseSources += seeds.size;
      stats.coarseTexels += cw*ch;
    }
    for (const p of seeds.values()) {
      const x = p%w + .5, y = Math.floor(p/w) + .5;
      const {x:x0,y:x1}=I.bounds(x,radius,sx,cw),{x:y0,y:y1}=I.bounds(y,radius,sy,ch);
      if (x1 < x0 || y1 < y0) continue;
      spend((x1-x0+1)*(y1-y0+1),true);
      left = Math.min(left,x0); top = Math.min(top,y0);
      right = Math.max(right,x1); bottom = Math.max(bottom,y1);
      for (let j=y0; j<=y1; j++) for (let i=x0; i<=x1; i++) {
        const q=j*cw+i,gain=I.score((i+.5)*sx-x,(j+.5)*sy-y,scope.coverage[p],kernel(layer));
        if (gain <= power[q]) continue;
        power[q] = gain;
        owners[q] = p + 1;
      }
    }
    function tap(i, receiver) {
      return owners[i] && receiver + layer.depthBias >= emissionDepth[owners[i]-1] ? power[i] : 0;
    }
    if (right < left) return;
    for (let y=Math.max(0,Math.floor((top-.5)*sy)); y<Math.min(h,Math.ceil((bottom+1.5)*sy)); y++) {
      const {x:j,y:j1,z:dy}=I.coordinate(y,sy,ch);
      const row=j*cw,next=j1*cw;
      for (let x=Math.max(0,Math.floor((left-.5)*sx)); x<Math.min(w,Math.ceil((right+1.5)*sx)); x++) {
        const p = y*w+x;
        if (scope.coverage[p] > .03) continue;
        const {x:i,y:k,z:dx}=I.coordinate(x,sx,cw),receiver=depth[p];
        const score=I.interpolate(tap(row+i,receiver),tap(row+k,receiver),
          tap(next+i,receiver),tap(next+k,receiver),dx,dy);
        if (score <= scores[p]) continue;
        scores[p] = score;
        slots[p] = id;
      }
    }
  }

  function applyGlow(frame, passes, profiles, stats) {
    const scope = passes?.scopedEmission;
    if (!scope) return frame;
    const { w,h,rgb,alpha } = frame, { depth, emissionDepth } = passes;
    const scores = new Float32Array(w*h), slots = new Uint8Array(w*h);
    const halo = profiles.map(({glow}) => {
      if (!glow?.strength) return null;
      if (!glow.small || Math.min(w,h) >= glow.small.belowPixels) return glow;
      return { ...glow, radius:Math.min(glow.radius,glow.small.radius), strength:glow.small.strength };
    });
    const coarse = halo.map(layer => layer?.scale > 1 && layer.radius >= layer.scale ?
      { cw:Math.ceil(w/layer.scale), ch:Math.ceil(h/layer.scale), seeds:new Map() } : null);
    if (stats) Object.assign(stats,{ coarseSources:0, nativeSources:0, coarseTexels:0, kernelTaps:0 });
    let broadWork = 0;
    function spend(amount, broad) {
      if (broad && (broadWork += amount) > 64e6) throw new RangeError('Broad emissive glow exceeds its kernel work budget');
      if (stats) stats.kernelTaps += amount;
    }
    for (let p=0; p<slots.length; p++) {
      const id=scope.slots[p], layer=halo[id-1], coverage=scope.coverage[p], z=emissionDepth[p];
      if (!layer?.strength || coverage<layer.threshold || !Number.isFinite(z)) continue;
      const x=p%w, y=Math.floor(p/w), radius=layer.radius;
      const grid = coarse[id-1];
      if (grid) {
        const key = I.seed(x,y,w,h,grid.cw,grid.ch), old = grid.seeds.get(key);
        if (old === undefined || I.replace(coverage,scope.coverage[old],z,emissionDepth[old]))
          grid.seeds.set(key,p);
        continue;
      }
      if (stats) stats.nativeSources++;
      if (stats || radius > 8) spend((radius*2+1)**2,radius > 8);
      const params=kernel(layer);
      for(let dy=-radius;dy<=radius;dy++){
        for(const {index:target,score} of I.row(x,y,dy,w,h,coverage,params)){
          if(scope.coverage[target]>.03 || depth[target]+layer.depthBias<z || score<=scores[target])continue;
          slots[target]=id;
          scores[target]=score;
        }
      }
    }
    for (const [i,grid] of coarse.entries()) if (grid?.seeds.size)
      coarseGlow(grid,halo[i],i+1,w,h,scope,depth,emissionDepth,scores,slots,spend,stats);
    for (let p=0; p<slots.length; p++) {
      if (!slots[p]) continue;
      const i=p*3,tint=halo[slots[p]-1].color;
      const pixel=I.screen({x:rgb[i],y:rgb[i+1],z:rgb[i+2]},point(tint),alpha?alpha[p]:255,scores[p]);
      rgb[i]=pixel.rgb.x;rgb[i+1]=pixel.rgb.y;rgb[i+2]=pixel.rgb.z;
      if(alpha)alpha[p]=pixel.alpha;
    }
    return frame;
  }

  return {prepare,bind,coreRgb,spillLights,applyGlow};
}
