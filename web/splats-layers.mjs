// Validation, callbacks and palette services use Studio's splat-effects ABI.
import {point,xyz} from './geometry-values.mjs';
const patterns=['solid','stripes','hatch','chevrons','rings','dots','checker','contour'];
export function installLayers({ink,load,provide},E,vector,coordinates,queried,raster){
  const I=ink('splats_layers');
  function image(spec){
    const sample=raster(spec);
    return (u,v,time,result)=>sample({u,v},[0,0],[1,1],time,4,result);
  }

  const record = (value, keys) => value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => keys.includes(key));
  const unit = value => Number.isFinite(value) && value >= 0 && value <= 1;

  function settings(value) {
    if (!record(value, ['stops', 'edge']) || !Array.isArray(value.stops) || !value.stops.length || value.stops.length > 32)
      throw new TypeError('Field bands need one to 32 color stops');
    let last = -1;
    const stops = Array.from(value.stops, stop => {
      if (!record(stop, ['at', 'color']) || !unit(stop.at) || stop.at <= last || stop.color === undefined)
        throw new RangeError('Field band stops need a color and strictly increasing thresholds in [0, 1]');
      last = stop.at;
      return { at: stop.at, color: stop.color };
    });
    const { edge } = value;
    if (edge !== undefined && (!record(edge, ['width', 'color']) || !unit(edge.width) || edge.width <= 0 ||
        edge.color === undefined || edge.width > (stops[1]?.at ?? 1) - stops[0].at + Number.EPSILON))
      throw new RangeError('The field band edge needs a color and a positive width inside the first band');
    return { stops, ...(edge && { edge: { width: edge.width, color: edge.color } }) };
  }

  function bind({ stops, edge }, color) {
    const entries = stops.map(({ at, color: swatch }) => ({ at, rgb: color(swatch) }));
    const rim = edge && { at: entries[0].at, rgb: color(edge.color) };
    const thresholds=entries.map(e=>e.at);
    const colors=rim?[...entries,rim]:entries;
    return {palette:colors.map(e=>e.rgb),sample:value=>colors[I.band(thresholds,edge?.width??0,value)-1]};
  }

  function prepare(cycles, slot, roles) {
    if (!cycles || Object.getPrototypeOf(cycles) !== Object.prototype)
      throw new TypeError('Palette cycles must be named in an object');
    const claimed = new Set();
    return Object.entries(cycles).map(([name, cycle]) => {
      if (!name.trim() || !cycle || Object.getPrototypeOf(cycle) !== Object.prototype ||
          Object.keys(cycle).some(key => !['role', 'slots', 'range', 'period', 'direction', 'phase'].includes(key)))
        throw new TypeError('Each palette cycle needs a name and cycle settings');
      const { role, slots, range, period, direction = 'forward', phase = 0 } = cycle;
      if (role !== undefined && roles === undefined)
        throw new TypeError('Palette cycles with a local palette need explicit slots or ranges');
      if ([role, slots, range].filter(value => value !== undefined).length !== 1)
        throw new TypeError('Palette cycle ' + name + ' needs one role, list of slots or inclusive range');
      let order = slots;
      if (role !== undefined) order = typeof role === 'string' && Object.hasOwn(roles, role) && roles[role];
      if (range !== undefined) {
        if (!Array.isArray(range) || range.length !== 2 || !Array.from(range).every(Number.isSafeInteger) ||
            range[0] < 0 || range[1] <= range[0] || range[1] - range[0] >= 256)
          throw new RangeError('Palette cycle ' + name + ' needs an increasing range of up to 256 slots');
        order = Array.from({ length: range[1] - range[0] + 1 }, (_, i) => range[0] + i);
      }
      if (!Array.isArray(order) || order.length < 2 || !Number.isFinite(period) || period <= 0 ||
          !['forward', 'reverse'].includes(direction) || !Number.isFinite(phase))
        throw new RangeError('Palette cycle ' + name + ' needs two or more slots, a positive period and valid direction and phase');
      const indices = Array.from(order, slot);
      for (const index of indices) {
        if (claimed.has(index)) throw new RangeError('Palette cycles cannot share a slot within one raster');
        claimed.add(index);
      }
      return { indices, period, direction: direction === 'forward' ? 1 : -1, phase };
    });
  }

  function indexedRaster(spec = {}, cycles = {}, resolveColor, roles) {
    const pixelStamps=load('KIT.pixelStamps');
    const { entries, at } = pixelStamps.prepare(spec);
    const read = pixelStamps.layout(spec), { palette } = spec;
    const local = outputColors(palette,resolveColor), swatches = new Map();
    const add = slot => {
      if (!Number.isInteger(slot) || slot < 0 || slot >= (local?.length ?? 0xffffffff))
        throw new RangeError('Indexed raster slots must be valid palette indices');
      if (!swatches.has(slot)) swatches.set(slot, local ? local[slot] : resolveColor(slot));
      return slot;
    };
    // Null paint leaves the underlying surface visible. Zero is a palette slot.
    const texels = entries.map(entry => Uint32Array.from(entry.slots, slot => slot === null ? 0 : add(slot) + 1));
    const groups = prepare(cycles, add, local ? undefined : roles ?? {});
    const active = new Map(swatches);
    let lastTime, frame = 0;
    return {
      palette: Array.from(swatches.values()),
      sample(u, v, time, result) {
        const texel = read(u,v);
        if (texel < 0) return 0;
        if (!Number.isFinite(time)) time = 0;
        if (lastTime !== time) {
          if (texels.length > 1) frame = at(time);
          for(const g of groups){
            const ids=I.cycle(g.indices,time,g.period,g.phase,g.direction);
            g.indices.forEach((id,i)=>active.set(id,swatches.get(ids[i])));
          }
          lastTime = time;
        }
        const slot = texels[frame][texel] - 1;
        if (slot === -1) return 0;
        const rgb = active.get(slot);
        for (let k = 0; k < 3; k++) result[k] = rgb[k];
        return E.channel(4,0,0,0,entries[frame].alpha?.[texel]??255);
      }
    };
  }

  function outputColors(values, resolveColor) {
    if (values === undefined) return undefined;
    if (!Array.isArray(values) || !values.length || values.length > 48 || !Array.from(values).every(value => value !== undefined))
      throw new TypeError('Surface output palettes need 1–48 colors');
    return values.map(resolveColor);
  }

  function curveSource(source, context) {
    if (source === 'luminance') return null;
    if (source === 'height') return sample => (sample.worldPosition ?? sample.position)[1];
    if (source === 'depth') return sample => sample.depth;
    if (typeof source === 'function') return source;
    if (!source || Object.getPrototypeOf(source) !== Object.prototype || typeof source.field !== 'string' || !source.field.trim())
      throw new TypeError('Color ramps need luminance, height, depth, a sampler or a named field');
    if (source.fallback !== undefined && !Number.isFinite(source.fallback))
      throw new TypeError('Color ramp fallback must be finite');
    if (source.channel !== undefined) {
      if (typeof source.channel !== 'string' || !source.channel)
        throw new TypeError('Projected color ramps need a named channel');
      const lookup = coordinates(source, [source.channel], context);
      return sample => lookup(sample)?.at(source.channel) ?? source.fallback;
    }
    if (typeof context?.query?.probe !== 'function')
      throw new TypeError('A world field ramp needs a scene query snapshot');
    return queried(source, context);
  }

  function colorCurve({ ramp, paletteRamp, channels, color, source = 'luminance', outputPalette }, context, resolveColor) {
    if (paletteRamp !== undefined && (ramp !== undefined || channels !== undefined || color !== undefined))
      throw new TypeError('A palette ramp uses its own color and ramp controls');
    const paletteTransfer = paletteRamp === undefined ? null : load('PaletteFields').ramp(paletteRamp,resolveColor);
    if (ramp === undefined && !paletteTransfer && source !== 'luminance')
      throw new TypeError('A color curve source requires a ramp');
    const rampAt = time => paletteTransfer.frame?.(time) ?? paletteTransfer;
    const transfer = paletteTransfer ? (base,out,value = I.luminance(point(base)),time) => rampAt(time).sample(value,out) :
      load('ColorCurves.prepare')({ ramp, channels, color }, resolveColor);
    const lookup = ramp === undefined && !paletteTransfer ? null : curveSource(source, context);
    const result = [0, 0, 0, 0, 1, 0];
    const explicit = outputColors(outputPalette, resolveColor);
    return {
      palette: explicit ?? paletteTransfer?.outputPalette,
      ...(!explicit && paletteTransfer?.frame && { paletteAt:time=>rampAt(time).outputPalette }),
      depth: source === 'depth',
      sample(sample, base) {
        const value = lookup?.(sample, base);
        result[3] = lookup && !Number.isFinite(value) ? 0 : 1;
        if (result[3]) transfer(base, result, value, sample.time ?? 0);
        return result;
      }
    };
  }

  function rgbEffect(transfer, outputPalette, resolveColor) {
    const result = [0, 0, 0, 1, 1, 0];
    return {
      palette: outputColors(outputPalette, resolveColor),
      sample(sample, base) { return transfer(base, result); }
    };
  }

  function colorLut({ lut, outputPalette }, resolveColor) {
    return rgbEffect(load('ColorLUT.prepare')(lut).apply, outputPalette, resolveColor);
  }

  function colorStack({ stack, outputPalette }, resolveColor) {
    const plan = load('ColorStack.prepare')(stack, { resolveColor });
    if (!plan) throw new TypeError('A colorStack layer needs a stack definition');
    return rgbEffect(plan.sample, outputPalette, resolveColor);
  }

  function paletteAxes(definition, label, signals) {
    if (definition === undefined) return [];
    if (!definition || Object.getPrototypeOf(definition) !== Object.prototype)
      throw new TypeError('Palette axes must name axis bindings');
    const allowed = label === 'hueBrightness' || label === 'polar'
      ? ['u','v','hue','brightness','saturation'] : ['u','v'];
    return Object.entries(definition).map(([axis,binding])=>{
      if (!allowed.includes(axis) || !binding || Object.getPrototypeOf(binding) !== Object.prototype ||
          Object.keys(binding).some(key=>!['signal','range'].includes(key)))
        throw new TypeError('Invalid palette axis binding for ' + axis);
      const { signal:id, range = [0,1] } = binding, signal = signals?.get(id);
      if (!signal) throw new TypeError('Palette axis ' + axis + ' needs a named surface signal');
      if (!vector(range,2) || !Number.isFinite(range[1]-range[0]) ||
          (axis !== 'hue' && range.some(value=>value<0 || value>1)))
        throw new RangeError('Palette axis ' + axis + ' needs a finite output range' + (axis === 'hue' ? ' in turns' : ' in [0, 1]'));
      return {axis,signal,low:range[0],high:range[1]};
    });
  }

  function paletteFieldLayer(value, resolveColor, label, bindings) {
    const polar = label === 'polar';
    if (!value || Object.getPrototypeOf(value) !== Object.prototype)
      throw new TypeError('Projected palette field needs a ' + label + ' definition');
    const { size = [1, 1], wrap = false, ...definition } = value;
    const isRamp = label === 'ramp', axis = isRamp ? definition.axis ?? 'along' : undefined;
    if (isRamp) {
      if (!['along','across'].includes(axis)) throw new RangeError('Projected ramp axis must be along or across');
      delete definition.axis;
    }
    if (!vector(size, 2) || size.some(n => n <= 0) || typeof wrap !== 'boolean')
      throw new RangeError('Projected palette fields need a positive size and optional wrap');
    const field = load('PaletteFields')[label](definition, resolveColor);
    const fieldAt = time => field.frame?.(time) ?? field;
    const [spanU, spanV] = size;
    const fit=I.aspect(spanU,spanV);
    if(polar&&(!Number.isFinite(fit.u)||!Number.isFinite(fit.v)))
      throw new RangeError('Projected polar field aspect ratio must be finite');
    const axes = bindings.length ? Object.create(null) : undefined;
    return {
      palette: field.outputPalette ?? field.palette,
      ...(field.frame && { paletteAt(time) {
        const current = fieldAt(time);
        return current.outputPalette ?? current.palette;
      } }),
      boundAxes: Boolean(axes),
      weather: bindings.some(binding=>binding.signal.weather),
      sample(u, v, time, out, readSignal) {
        const coord=I.normalize(u,v,spanU,spanV,wrap);
        if(!coord.visible)return 0;
        if(axes)for(const {axis,signal,low,high} of bindings)
          axes[axis]=I.axis(low,high,readSignal?.(signal)??0);
        const x=axes?.u??coord.u,y=axes?.v??coord.v,current=fieldAt(time);
        if(isRamp){current.sample(axis==='across'?y:x,out);return 1;}
        const p=polar?I.polar(x,y,fit):{u:x,v:y};
        return Number(Boolean(current.sample(p.u,p.v,out,axes)));
      }
    };
  }

  function layer(definition, context, resolveColor, roles = {}, signals) {
    const { projection = {}, space = 'rest', field, maskChannel, revealChannel, contourChannel,
      warpChannels, warp = 1, range = [0, 1], scroll = [0, 0], scale = 1, width = 0.16,
      pattern = 'solid', color, colors, outputPalette, ink = false, bandChannel, bands } = definition;
    if (!['rest', 'world'].includes(space) || !vector(scroll, 2) || !vector(range, 2) || !(range[1] > range[0]) ||
        !Number.isFinite(scale) || scale <= 0 || !Number.isFinite(width) || width <= 0 ||
        !Number.isFinite(warp) || (warpChannels && (!Array.isArray(warpChannels) || warpChannels.length !== 2)))
      throw new TypeError('Projected layers need a valid space, scale, range and scroll');
    if (pattern === 'bands' ? typeof bandChannel !== 'string' || colors !== undefined :
        bands !== undefined || bandChannel !== undefined)
      throw new TypeError('Projected bands need a bandChannel and their own color stops');
    const stepped = pattern === 'bands' ? bind(settings(bands), resolveColor) : null;
    const channels = [maskChannel, revealChannel, contourChannel, bandChannel, ...(warpChannels || [])].filter(name => name !== undefined);
    const lookup = coordinates({ projection, space, field }, channels, context);
    if (pattern === 'contour' && !contourChannel) throw new TypeError('Contours need a contourChannel');
    const indexed = pattern === 'indexed' ? indexedRaster(definition.raster, definition.cycles, resolveColor, roles) : null;
    const paletteKey = pattern === 'hue-brightness' ? 'hueBrightness' :
      pattern === 'polar-colour' ? 'polar' : pattern === 'chroma-field' ? 'chromaField' :
      pattern === 'palette-coverage' ? 'coverage' : pattern === 'palette-ramp' ? 'ramp' : undefined;
    const paletteField = paletteKey && paletteFieldLayer(
      definition[paletteKey === 'ramp' ? 'paletteRamp' : paletteKey],resolveColor,paletteKey,
      paletteAxes(definition.axes,paletteKey,signals));
    const pixels = indexed?.sample ?? paletteField?.sample ?? (pattern === 'raster' ? image(definition.raster) : null);
    const custom = typeof pattern === 'function' ? pattern :
      Object.hasOwn(context?.shaders || {}, pattern) ? context.shaders[pattern] : null;
    if (custom !== null && typeof custom !== 'function') throw new TypeError('A projected shader must be a function');
    if (!stepped && !pixels && !custom && !['solid', 'contour'].includes(pattern) && !patterns.includes(pattern))
      throw new RangeError('Unknown projected pattern: ' + pattern);
    if (colors !== undefined && (!Array.isArray(colors) || colors.length < 2 || !Array.from(colors).every(value => value !== undefined)))
      throw new TypeError('Projected color ramps need at least two colors');
    const explicit = outputColors(outputPalette, resolveColor);
    const palette = explicit ?? indexed?.palette ?? stepped?.palette ?? paletteField?.palette;
    const ramp = colors?.map(resolveColor);
    const tint = resolveColor(color);
    const result = new Float64Array(6); // RGB, amount, coverage, glint
    const style={scroll:{u:scroll[0],v:scroll[1]},scale,warp,lo:range[0],hi:range[1],width,
      mask:!!maskChannel,reveal:!!revealChannel,mode:Math.max(0,patterns.indexOf(pattern))};
    const detailSize=I.detail(style);
    const swatches=ramp?.map(point);
    return {
      palette, ...(!explicit && paletteField?.paletteAt && { paletteAt:paletteField.paletteAt }),
      detailSize, boundAxes: paletteField?.boundAxes, weather: paletteField?.weather,
      reveals: revealChannel !== undefined || Boolean(custom),
      sample(sample, base, _layer, readSignal) {
        result[0] = tint[0]; result[1] = tint[1]; result[2] = tint[2];
        result[3] = 0; result[4] = 1; result[5] = 0;
        const time = sample.time || 0;
        const coord = lookup(sample);
        if (!coord) {
          if (revealChannel) result[4] = 0;
          return result;
        }
        const { u, v, at } = coord;
        const pos=I.location(style,u,v,time,warpChannels?at(warpChannels[0]):0,warpChannels?at(warpChannels[1]):0,
          maskChannel?at(maskChannel):0,revealChannel?at(revealChannel):0,sample.footprint||0);
        const {x,y}=pos;
        result[4]=pos.reveal;
        let amount=1;
        if(swatches)result.set(xyz(I.ramp(swatches,at(contourChannel||maskChannel||revealChannel))));
        if (stepped) {
          const band = stepped.sample(at(bandChannel));
          amount = Number(Boolean(band));
          if (band) result.set(band.rgb, 0);
        } else if (pixels) amount = pixels(x, y, time, result, readSignal);
        else if (custom) {
          // Custom JS effects can set RGB, amount, coverage and glint in their sample.
          result[3] = 1;
          const returned = custom({ u, v, x, y, time, sample, base, field: at, settings: definition }, result);
          if (returned && typeof returned.then === 'function') throw new TypeError('Projected shaders must be synchronous');
          if (!result.every(Number.isFinite)) throw new TypeError('Projected shader outputs must be finite');
          amount = result[3];
        } else amount=I.pattern(style,pos,pattern==='contour'?at(contourChannel):0);
        const paint=I.finish(amount,pos.mask,!!ink,result[5]);
        result[3]=paint.opacity;
        result[5]=paint.glint;
        return result;
      }
    };
  }
  provide('SplatEffects.layer',layer);
  provide('SplatEffects.colorCurve',colorCurve);
  provide('SplatEffects.colorLut',colorLut);
  provide('SplatEffects.colorStack',colorStack);
}
