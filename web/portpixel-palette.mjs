import {numberValue as num} from './numeric-values.mjs';

// Callbacks, swatch identity, masks and typed-array rounding are observable
// at the JS boundary. Resolve peer Ink services lazily after linking.
export function installPalette({ink:kernel,original,load,provide},look){
  const P=kernel('portpixel_palette'),K=kernel('portpixel_raised'),G=kernel('portpixel_grade');
  const {paletteSelector,roleColor,nearest,bayerRank,ink,gradePalette}=look;
  const presets=original('PixelLook.presets'),stipple=presets.stipple;
  let bayerRanks;
  const getBayerRanks=()=>bayerRanks??=Float32Array.from({length:16},(_,i)=>bayerRank(i&3,i>>2));
  const fraction=n=>typeof n==='number'&&K.fraction(n);
  const isColor=n=>typeof n==='number'&&K.isColor(n);
  const isSwatch=s=>typeof s==='string'&&/^#[0-9a-f]{6}$/i.test(s);
  const record=v=>v&&Object.getPrototypeOf(v)===Object.prototype;
  const swatchValue=v=>typeof v==='string'&&v.trim()||Number.isSafeInteger(v)&&v>=0||
    Array.isArray(v)&&v.length===3&&Array.from(v).every(fraction);
  const packedRgb=([r,g,b])=>G.pack(+r,+g,+b);
  const unpack=n=>P.unpack(+n);
  const clamp=n=>num(P.unit(+n));
  const matchModes=['rgb','perceptual','brightness','chroma','hue'];
  const hueWeight=c=>K.hueWeight(c);
  const matchDistance=(a,b,mode,hue)=>num(K.matchDistance(a,b,mode,hue));
  let lab;
  const labColor=rgb=>(lab??=load('ColorSpace.toOKLab'))(rgb);
  function labPoint(rgb){
    const values=labColor(rgb);
    return [...values,P.chroma(values[1],values[2])];
  }

  function prepareRemap(definition, palette, roles = {}, override, { deferTargets = false } = {}) {
    if (definition === undefined || definition === false) return null;
    if (!record(definition) || Object.keys(definition).some(key => !['rules', 'protect', 'color'].includes(key)))
      throw new TypeError('Palette remap needs a settings object with rules and optional protect');
    const colors = Array.isArray(palette) || ArrayBuffer.isView(palette) ? Array.from(palette) : [];
    if (!deferTargets && (!colors.length || !colors.every(isColor)))
      throw new TypeError('Palette remap needs a palette of packed RGB colors');
    const { rules, protect = [] } = definition;
    const contract = load('ColorSpace.settings')(override === undefined ? definition.color : override);
    const encodeTarget = contract && load('ColorSpace.prepare')(undefined, { ...contract.output, outOfRange: 'preserve' });
    const applyTarget = contract && load('ColorSpace.wrap')((rgb, out, target) => {
      for (let i = 0; i < 3; i++) out[i] = target[i];
    }, contract);
    if (!Array.isArray(rules) || rules.length > 1024 || !Array.isArray(protect) || protect.length > 1024)
      throw new TypeError('Palette remap rules and protect must be lists of at most 1024 entries');
    const select = deferTargets ? value => {
      if (!(typeof value === 'string' && value.trim() || Number.isSafeInteger(value) && value >= 0))
        throw new TypeError('Expected a palette index, #rrggbb swatch or role');
      return [];
    } : paletteSelector(colors, roles);
    const overrides = new Map();
    for (const rule of rules) {
      if (!rule || Object.getPrototypeOf(rule) !== Object.prototype ||
          Object.keys(rule).some(key => key !== 'from' && key !== 'to'))
        throw new TypeError('Expected a palette remap rule with from and to');
      let color = rule.to;
      if (isSwatch(color)) color = parseInt(color.slice(1), 16);
      else if (typeof color === 'string' && color.trim() && !color.startsWith('#'))
        color = deferTargets ? 0 : roleColor(color, colors, roles);
      let output;
      if (isColor(color)) output = encodeTarget ? encodeTarget(unpack(color)) : unpack(color);
      else if (contract && Array.isArray(color) && color.length === 3 && Array.from(color).every(Number.isFinite)) output = color.slice();
      else throw new TypeError('Palette remap output needs a role stop, hex swatch, packed RGB or a declared numeric RGB triple');
      for (const i of select(rule.from)) overrides.set(i, Object.freeze(output));
    }
    const locked = new Set();
    for (const from of protect) for (const i of select(from)) {
      locked.add(i);
      overrides.set(i, Object.freeze(unpack(colors[i])));
    }
    const base = Float32Array.from(colors.flatMap(unpack));
    function target(index, rgb) {
      const value = overrides.get(index);
      return value && applyTarget && !locked.has(index) ? applyTarget(rgb ?? unpack(colors[index]), undefined, value) : value;
    }
    return Object.freeze({
      target,
      protects: index => locked.has(index),
      grade(prior, amount = 1, onClip) {
        if (!fraction(amount)) throw new RangeError('Palette remap strength must be in [0, 1]');
        const output = base.slice();
        if (prior) output.set(prior.subarray ? prior.subarray(0, output.length) : prior.slice(0, output.length));
        for (const i of overrides.keys()) {
          const input = applyTarget && prior?.length >= i * 3 + 3 ? prior.slice(i * 3, i * 3 + 3) : undefined;
          const rgb = target(i, input);
          if (onClip) onClip(i, ...rgb.map((n, k) => num(P.mix(base[i*3+k],n,amount))));
          for (let channel = 0; channel < 3; channel++) {
            const key = i * 3 + channel;
            output[key] = clamp(num(P.mix(base[key],rgb[channel],amount)));
          }
        }
        return output;
      }
    });
  }

  function prepareColorStack(stack, palette, roles) {
    return load('ColorStack.prepare')(stack, { palette, roles,
      paletteRemap: (definition, color) => prepareRemap(definition, palette, roles, color) });
  }

  function colorGrade(palette, roles, prior, remap, definition, lut, stack, onClip) {
    const transfer = load('ColorCurves.prepare')(definition), plan = prepareRemap(remap, palette, roles);
    const lookup = lut === undefined || lut === false ? null : load('ColorLUT.prepare')(lut);
    const ordered = prepareColorStack(stack, palette, roles);
    if (!transfer && !lookup && !ordered) return plan ? plan.grade(prior, 1, onClip) : null;
    const grade = new Float32Array(palette.length * 3), result = [0, 0, 0], protectedSlots = [];
    for (let i = 0; i < palette.length; i++) {
      const offset = i * 3;
      if (ordered?.protects(i)) {
        protectedSlots.push(i);
        grade.set(unpack(palette[i]), offset);
        continue;
      }
      const base = prior?.length >= offset + 3 ? prior.slice(offset, offset + 3) : unpack(palette[i]);
      let shaped = transfer ? transfer(base, result) : base;
      if (lookup) shaped = lookup.apply(shaped, result);
      if (ordered) shaped = ordered.sample(shaped, result, i);
      grade.set(shaped, offset);
    }
    const resolved = plan ? plan.grade(grade, 1, onClip) : grade;
    if (plan) for (const i of protectedSlots) resolved.set(grade.subarray(i * 3, i * 3 + 3), i * 3);
    for (let i = 0; i < resolved.length; i += 3) {
      if (onClip) onClip(i / 3, resolved[i], resolved[i + 1], resolved[i + 2]);
      for (let channel = 0; channel < 3; channel++) resolved[i + channel] = clamp(resolved[i + channel]);
    }
    return resolved;
  }

  function framePalette(world, frame, { grading = true, tone = true, onClip } = {}) {
    const look = world.look ?? {};
    const toneDefinition = tone ? frame.tone ?? look.tone : null;
    const animationGrade = frame.ignoreLookGrade ? undefined : world.anim?.grade;
    const colors = grading && !toneDefinition ? colorGrade(world.pal, world.paletteRoles, animationGrade,
      frame.paletteRemap ?? look.paletteRemap, frame.colorCurves ?? look.colorCurves,
      frame.colorLut ?? look.colorLut, frame.colorStack ?? look.colorStack, onClip) : null;
    return { toneDefinition, colorGrade: colors, grade: colors || animationGrade };
  }

  function toneSettings(definition) {
    if (definition === undefined || definition === false) return null;
    const overrides = typeof definition === 'string' ? { preset: definition } : definition;
    if (!overrides || Object.getPrototypeOf(overrides) !== Object.prototype)
      throw new TypeError('Expected a tone preset name or settings object');
    const { preset = 'stipple', ...changes } = overrides;
    if (!Object.hasOwn(presets, preset)) throw new RangeError('Unknown tone preset: ' + preset);
    for (const key of Object.keys(changes)) {
      if (!Object.hasOwn(stipple, key)) throw new TypeError('Unknown tone setting: ' + key);
    }
    const settings = { ...presets[preset], ...changes };
    const { cutoff, stops, pattern, amount, seed, preserveDots } = settings;
    if (!fraction(cutoff) || cutoff === 1) throw new RangeError('Tone cutoff must be in [0, 1)');
    if (!fraction(amount)) throw new RangeError('Tone dither amount must be in [0, 1]');
    if (pattern !== 'bayer' && pattern !== 'blue-noise')
      throw new RangeError('Tone pattern must be bayer or blue-noise');
    if (!Number.isSafeInteger(seed)) throw new RangeError('Tone seed must be a safe integer');
    if (typeof preserveDots !== 'boolean') throw new TypeError('Tone preserveDots must be a boolean');
    if (!Array.isArray(stops) || stops.length < 2 || stops.length > 48 ||
        !Array.from(stops).every((stop, i) => Array.isArray(stop) && stop.length === 2 &&
          fraction(stop[0]) && typeof stop[1] === 'string' && /^#[\da-f]{6}$/i.test(stop[1]) &&
          (i === 0 || stop[0] > stops[i - 1][0])) ||
        stops[0][0] !== 0 || stops[0][1] !== '#000000' || stops.at(-1)[0] !== 1)
      throw new RangeError('Use 2 to 48 increasing [position, #rrggbb] tone stops from [0, "#000000"] to position 1');
    return settings;
  }

  function prepareTone(definition, blueNoise) {
    const settings = toneSettings(definition);
    if (!settings) return null;
    let width = 4, height = 4, thresholds;
    if (settings.pattern === 'blue-noise') {
      if (typeof blueNoise !== 'function') throw new TypeError('Pass materials.blueNoise to prepare this tone pattern');
      const tile = blueNoise({ seed: settings.seed });
      width = tile.width;
      height = tile.height;
      thresholds = Float32Array.from(tile.ranks, rank => P.rank(rank,tile.ranks.length));
    } else thresholds = getBayerRanks().slice();
    return {
      ...settings, width, height, thresholds,
      palette: settings.stops.map(stop => parseInt(stop[1].slice(1), 16))
    };
  }

  // Coordinates are top-left art pixels. Each band mixes its two adjacent palette entries.
  function prepareDitherTuning(dither, { context, validateOnly, skipMasks }) {
    const { scale = 1, fade, regions = [] } = dither;
    const validScale = value => Number.isFinite(value) && value >= 1/64 && value <= 64;
    if (!validScale(scale)) throw new RangeError('Dither scale must be in [1/64, 64]');
    if (fade !== undefined && (!Array.isArray(fade) || fade.length !== 2 ||
        !Array.from(fade).every(Number.isFinite) || fade[0] < 0 || fade[0] >= fade[1]))
      throw new RangeError('Dither fade needs an increasing nonnegative art-pixel range');
    if (!Array.isArray(regions) || regions.length > 32) throw new TypeError('Dither accepts up to 32 regional rules');
    const effects = regions.length && load('SplatEffects');
    const rules = Array.from(regions, rule => {
      if (!record(rule) || Object.keys(rule).some(key => !['mask', 'scale', 'strength'].includes(key)) ||
          !record(rule.mask) || rule.scale === undefined && rule.strength === undefined)
        throw new TypeError('A dither region needs a mask and a scale or strength');
      if (rule.scale !== undefined && !validScale(rule.scale) || rule.strength !== undefined && !fraction(rule.strength))
        throw new RangeError('Dither region scale must be in [1/64, 64] and strength in [0, 1]');
      return { scale: rule.scale, strength: rule.strength,
        mask: effects.prepareMask(rule.mask, context, { validateOnly: validateOnly || skipMasks }) };
    });
    if (dither.scale === undefined && fade === undefined && !rules.length) return undefined;
    return { scale, fade: fade?.slice(), regions: skipMasks ? [] : rules, screenGain: load('StableDetail.weight')(fade, scale) };
  }

  function reserveEntries(entries) {
    if (!Array.isArray(entries) || entries.length > 48) throw new RangeError('Reserved list needs up to 48 swatches');
    return Array.from(entries, entry => {
      const row = record(entry) ? entry : { color: entry };
      const { color, match = false, dither = false } = row;
      if (Object.keys(row).some(key => !['color', 'match', 'dither'].includes(key)) ||
          typeof match !== 'boolean' || typeof dither !== 'boolean' || !swatchValue(color))
        throw new TypeError('A reserved swatch needs a color and optional match and dither booleans');
      return { color, match, dither };
    });
  }

  function preparePalette(definition, { palette = [], roles = {}, blueNoise, deferDitherColors = false, prepareDitherTile = false,
    context, validateOnly, skipMasks, skipDitherRegions, ditherSpaceOverride } = {}) {
    if (!record(definition) || Object.keys(definition).some(key => !['palette', 'reserved', 'dither', 'source', 'match'].includes(key)))
      throw new TypeError('A palette constraint accepts palette, reserved, dither, source and match settings');
    const { source = 'lit', match = 'rgb' } = definition;
    const matchId = matchModes.indexOf(match);
    if (matchId < 0) throw new RangeError('Palette match must be rgb, perceptual, brightness, chroma or hue');
    if (!['lit', 'graded'].includes(source)) throw new RangeError('Palette source must be lit or graded');
    const select = paletteSelector(palette, roles);
    function colors(values, name) {
      if (!Array.isArray(values) || values.length > 48)
        throw new RangeError(name + ' needs up to 48 swatches');
      return [...new Set(Array.from(values).flatMap(value => {
        if (isSwatch(value)) return parseInt(value.slice(1), 16);
        if (Array.isArray(value) && value.length === 3 && Array.from(value).every(fraction)) return packedRgb(value);
        return select(value).map(index => {
          const color = palette[index];
          if (!isColor(color)) throw new RangeError('Palette constraints require packed RGB scene swatches');
          return color;
        });
      }))];
    }
    const reserved = new Map();
    for (const { color, match, dither } of reserveEntries(definition.reserved ?? [])) {
      const access = Number(match) | (Number(dither) << 1);
      for (const swatch of colors([color], 'Reserved list')) {
        if (reserved.has(swatch) && reserved.get(swatch) !== access)
          throw new RangeError('A reserved swatch cannot have conflicting match or dither settings');
        reserved.set(swatch, access);
      }
    }
    const candidates = colors(definition.palette ?? Array.from(palette, (_, i) => i), 'Output palette')
      .filter(color => !reserved.has(color));
    const count = candidates.length, packed = [...candidates, ...reserved.keys()];
    const reserveAccess = [...reserved.values()];
    const matchSlots = [...candidates.keys()], mixSlots = candidates.map((_, slot) => ({ slot }));
    reserveAccess.forEach((access, i) => {
      if (access & 1) matchSlots.push(count + i);
      if (access & 2) mixSlots.push({ slot: count + i });
    });
    if (!matchSlots.length || packed.length > 48)
      throw new RangeError('Use 1 to 48 swatches with at least one swatch enabled for matching');
    const swatches = packed.map(unpack), exact = new Map([...reserved.keys()].map((color, i) => [color, count + i]));
    const canMix = slot => slot >= 0 && (slot < count || (reserveAccess[slot - count] & 2) !== 0);
    const lab = matchId ? swatches.map(labPoint) : undefined;
    const dither = definition.dither ?? {};
    if (!record(dither) || Object.keys(dither).some(key => !['pattern', 'strength', 'seed', 'pairs', 'space', 'spacing', 'origin', 'scale', 'fade', 'regions'].includes(key)))
      throw new TypeError('Invalid palette dither settings');
    const { pattern = 'bayer', strength = 0, seed = 0 } = dither;
    if (!['none', 'checker', 'bayer', 'blue-noise'].includes(pattern) || !fraction(strength) || !Number.isSafeInteger(seed))
      throw new RangeError('Palette dither requires a valid pattern, strength in [0, 1] and integer seed');
    if (dither.space === undefined && (dither.spacing !== undefined || dither.origin !== undefined))
      throw new TypeError('Set a dither space to use spacing or origin');
    const authoredAnchor = dither.space === undefined ? undefined :
      load('ArtStability.pattern')({ dither: dither.space, spacing: dither.spacing, origin: dither.origin });
    const anchor = authoredAnchor && ditherSpaceOverride !== undefined ?
      load('ArtStability.pattern')({ ...authoredAnchor, dither:ditherSpaceOverride }) : authoredAnchor;
    const tuning = prepareDitherTuning(dither, { context, validateOnly, skipMasks: skipMasks || skipDitherRegions });
    let pairs, partners;
    if (dither.pairs !== undefined) {
      if (!Array.isArray(dither.pairs) || dither.pairs.length > 256)
        throw new TypeError('Palette dither accepts up to 256 authorized pairs');
      partners = packed.map(() => []);
      const rules = Array.from(dither.pairs, rule => {
        if (!record(rule) || Object.keys(rule).some(key => !['colors', 'lightness'].includes(key)) ||
            !Array.isArray(rule.colors) || rule.colors.length !== 2)
          throw new TypeError('A dither pair needs two swatches and an optional lightness range');
        const { lightness } = rule;
        if (lightness !== undefined && (!Array.isArray(lightness) || lightness.length !== 2 ||
            !Array.from(lightness).every(fraction) || lightness[0] > lightness[1]))
          throw new RangeError('Dither lightness must be an ordered range in [0, 1]');
        for (const value of rule.colors) {
          if (!swatchValue(value))
            throw new TypeError('A dither pair needs palette swatches, indices or named stops');
        }
        return rule;
      });
      pairs = deferDitherColors ? [] : rules.map(rule => {
        const slots = rule.colors.map(value => {
          const swatches = colors([value], 'Dither pair');
          const slot = swatches.length === 1 ? packed.indexOf(swatches[0]) : -1;
          if (!canMix(slot))
            throw new RangeError('Dither pair colors must identify single unreserved palette candidates or reserved swatches with dithering enabled');
          return slot;
        });
        const [a, b] = slots;
        if (a === b) throw new RangeError('A dither pair needs two distinct palette colors');
        const range = rule.lightness?.slice();
        partners[a].push({ slot: b, range });
        partners[b].push({ slot: a, range });
        return { slots, lightness: range };
      });
    }
    const amount = pattern === 'none' ? 0 : strength;
    let width = 4, height = 4, ranks;
    if (pattern === 'checker') {
      width = height = 2;
      ranks = Float32Array.of(.25, .75, .75, .25);
    } else if (pattern === 'blue-noise' && (amount || prepareDitherTile)) {
      if (typeof blueNoise !== 'function') throw new TypeError('Pass materials.blueNoise to prepare this palette pattern');
      const tile = blueNoise({ seed });
      ({ width, height } = tile);
      ranks = Float32Array.from(tile.ranks, rank => P.rank(rank,tile.ranks.length));
    } else ranks = getBayerRanks();
    const reservedIndex = rgb => exact.size ? exact.get(packedRgb(rgb)) : undefined;
    const sites = lab ?? swatches;
    function closest(input, hue) {
      let best = matchSlots[0], distance = Infinity;
      for (const slot of matchSlots) {
        const next = matchDistance(input, sites[slot], matchId, hue);
        if (next < distance) {
          best = slot;
          distance = next;
        }
      }
      return best;
    }
    function diffusionIndex(original, adjusted) {
      const locked = reservedIndex(original);
      if (locked !== undefined) return locked;
      const base = lab ? labPoint(original) : original;
      const best = closest(base, matchId === 4 ? hueWeight(base[3]) : 0);
      if (!canMix(best)) return best;
      const input = lab ? labPoint(adjusted) : adjusted;
      const hue = matchId === 4 ? hueWeight(input[3]) : 0;
      let result = best, distance = matchDistance(input, sites[best], matchId, hue), lightness;
      for (const {slot,range} of partners?.[best] ?? mixSlots) {
        if (range) {
          lightness ??= clamp(lab ? base[0] : labColor(original)[0]);
          if (lightness < range[0] || lightness > range[1]) continue;
        }
        const next = matchDistance(input, sites[slot], matchId, hue);
        if (next < distance || next === distance && slot < result) {
          result = slot;
          distance = next;
        }
      }
      return result;
    }
    function index(rgb, x = 0, y = 0, useDither = true, placement, trace) {
      const locked = reservedIndex(rgb);
      if (locked !== undefined) {
        if (trace) trace.method = 'reserved';
        return locked;
      }
      const input = lab ? labPoint(rgb) : rgb;
      const hue = matchId === 4 ? hueWeight(input[3]) : 0;
      const best = closest(input,hue);
      if (!amount || !useDither || mixSlots.length < 2 || !canMix(best)) return best;
      let gain = 1;
      if (tuning) {
        const { sample, pixel = [x, y], inherited } = placement ?? {};
        let scale = tuning.scale;
        if (sample) for (const region of tuning.regions) {
          const weight = region.mask(sample);
          if (region.scale !== undefined) scale=P.mix(scale,region.scale,weight);
          if (region.strength !== undefined) gain=P.mix(gain,region.strength,weight);
        }
        const rule = anchor ?? inherited, point = load('ArtStability.samplePoint')(rule, sample);
        if (tuning.fade) {
          const footprint = point && sample.footprint?.(rule.dither);
          const pixels = point ? footprint ? num(P.gain(rule.spacing,scale,footprint)) : Infinity : scale;
          gain *= load('StableDetail.weight')(tuning.fade, pixels);
        }
        if (gain <= 0) return best;
        [x, y] = load('ArtStability.coordinates')(rule, point, ...pixel, scale, sample?.ditherView);
      }
      const rank = num(P.ratio(+ranks[P.rank_index(+x,+y,width,height)],gain));
      if (rank >= .5 && !trace) return best;
      let second = best, secondDistance = Infinity, lightness;
      for (const { slot, range } of partners?.[best] ?? mixSlots) {
        if (slot === best) continue;
        if (range) {
          lightness ??= clamp(lab ? input[0] : labColor(rgb)[0]);
          if (lightness < range[0] || lightness > range[1]) continue;
        }
        const distance = matchDistance(input, sites[slot], matchId, hue);
        if (distance < secondDistance || distance === secondDistance && slot < second) {
          second = slot;
          secondDistance = distance;
        }
      }
      if (second === best) return best;
      const threshold = num(P.threshold(rank,amount));
      if (trace) trace.dither = { mode:'pair', pattern, coordinates:[x,y], pair:[packed[best],packed[second]],
        authorized:Boolean(partners), rank, threshold, strength:amount };
      const pair=P.project(input,sites[best],sites[second],matchId,hue,secondDistance);
      const projection=num(pair.x),length=num(pair.y);
      if(lab&&length<=0)return best;
      const mixed = P.mixed(rank,projection,threshold,length);
      if (trace) {
        trace.dither.share = length ? num(P.ratio(projection,length)) : 0;
        if (mixed) trace.method = 'dither-pair';
      }
      return mixed ? second : best;
    }
    return { packed, swatches, count, reserveAccess, matchSlots, width, height, ranks, amount, source, match, matchId, lab,
      pairs, anchor, tuning, reservedIndex, index, diffusionIndex, canMix };
  }

  function prepareLookPolicy(definition, options = {}) {
    if (!record(definition)) throw new TypeError('Expected a look palette policy');
    const { stack, assetId, mask, ...policy } = definition;
    const active = options.skipMaskedStacks && mask ? undefined : stack;
    if (stack && !active && !Object.keys(policy).length) return null;
    const grade = active && colorGrade(options.palette, options.roles, undefined, false, false, false, active,
      options.onPaletteClip && ((i, r, g, b) => options.onPaletteClip({ assetId, stack: active.name }, i, r, g, b)));
    const mapOnly = Boolean(grade && !Object.keys(policy).length);
    const plan = preparePalette(mapOnly ? { palette: ['#000000'] } : policy, options);
    if (mapOnly) {
      plan.packed = gradePalette(grade);
      plan.swatches = plan.packed.map(unpack);
    }
    const effects = mask !== undefined && mask !== false ?
      load('SplatEffects') : null;
    return Object.assign(plan, { grade, mapOnly, assetId, stackName: active?.name, maskSource: mask || undefined,
      sourceSwatches: grade ? Array.from(options.palette, unpack) : undefined,
      mask: effects?.prepareMask(mask, options.context, { validateOnly: options.validateOnly }) });
  }

  function preparePaletteConstraints(definition, options) {
    if (definition === undefined || definition === false) return null;
    if (!record(definition) || Object.keys(definition).some(key => key !== 'default' && key !== 'targets'))
      throw new TypeError('Palette constraints accept default and targets');
    const { default: fallback, targets = [] } = definition;
    if (!Array.isArray(targets) || targets.length > 63)
      throw new RangeError('Palette constraints accept up to 63 targets');
    const rules = [], palettes = [];
    const skipMask = policy => Boolean(policy?.mask && (options?.skipMasks ||
      options?.maskSupported && !options.maskSupported(policy.mask)));
    const defaultPolicy = fallback === undefined || skipMask(fallback) ? null :
      prepareLookPolicy(fallback, options);
    const defaultSlot = defaultPolicy ? palettes.push(defaultPolicy) : 0;
    for (const target of targets) {
      if (!record(target)) throw new TypeError('Expected a palette target');
      const { select, object, material, ...policy } = target;
      if (select !== undefined && (object !== undefined || material !== undefined))
        throw new TypeError('Use select or legacy object and material fields on a target');
      const filter = load('TargetSelectors.prepare')(select ?? { ...(object !== undefined && { object }), ...(material !== undefined && { material }) });
      const prepared = skipMask(policy) ? null : prepareLookPolicy(policy, options);
      if (prepared) rules.push({ select: filter, slot: palettes.push(Object.assign(prepared, { select: filter })) });
    }
    if (!palettes.length) return null;

    const match = target => rules.findLast(rule => load('TargetSelectors.matches')(rule.select, target))?.slot ?? 0;
    function slots(world) {
      const index = load('TargetSelectors.index')(world);
      const matches = new Map(), result = new Uint8Array(world.count);
      if (!rules.length) return result;
      for (let i = 0; i < world.count; i++) {
        const target = index.row(i);
        let slot = matches.get(target);
        if (slot === undefined) {
          slot = match(target);
          matches.set(target, slot);
        }
        result[i] = slot;
      }
      return result;
    }
    return { palettes, defaultSlot, slots, match, rules };
  }

  function outputPalettes(base, locals) {
    const packed = base.slice();
    const indices = new Map(packed.map((color, index) => [color, index]));
    const rows = locals.map(palette => palette.map(([r, g, b]) => {
      const color = P.raw_pack(+r,+g,+b);
      if (!indices.has(color)) {
        indices.set(color, packed.length);
        packed.push(color);
      }
      return indices.get(color);
    }));
    return { packed, rows };
  }

  function paletteIndex(policy, rgb, x, y, { scene, grade, useDither, placement, trace } = {}) {
    const input = policy.sourceSwatches ?? scene;
    const mapping = policy.grade || (policy.source === 'graded' ? grade : undefined);
    if (input && mapping) {
      const reserved = policy.reservedIndex(rgb);
      if (reserved !== undefined) {
        if (trace) trace.method = 'reserved';
        return reserved;
      }
      const at = nearest(rgb, input, false);
      if (policy.mapOnly) {
        if (trace) trace.method = 'indexed-grade';
        return at;
      }
      rgb = mapping.slice(at * 3, at * 3 + 3);
      if (trace) trace.matchInput = Array.from(rgb);
    }
    return policy.index(rgb, x, y, useDither, placement, trace);
  }

  function localIndex(local, id, rgb, x, y, useDither, screenX, screenY, trace) {
    const row = id - 1, policy = local.constraints?.[row];
    const slot = policy ? paletteIndex(policy, rgb, x, y, { scene: local.scene, grade: local.grade, useDither,
      placement: policy.tuning && local.placement?.(screenX, screenY), trace }) :
      nearest(rgb, local.palettes[row], false);
    if (trace) trace.slot = slot;
    return local.output.rows[row][slot];
  }

  function mediumTransform(plan, medium) {
    const slot = plan?.match(medium);
    if (!slot) return undefined;
    const policy = plan.palettes[slot - 1];
    if (policy.mask) return undefined;
    return rgb => unpack(policy.packed[paletteIndex(policy, rgb, 0, 0, { useDither: false })]);
  }

  function resolve({ color, depth, w, h, palette, grade, interiorColor, dither = 0, local, contour = true, ditherAt, localDitherAt, inspect }) {
    const width = w / 2, height = h / 2, rgb = new Uint8Array(width * height * 3), use = new Uint32Array(local?.output.packed.length ?? palette.length);
    const mapped = i => grade ? grade.slice(i * 3, i * 3 + 3) : palette[i];
    const at = (x, y) => Math.max(0, Math.min(h - 1, y)) * w + Math.max(0, Math.min(w - 1, x));
    const z = (x, y) => Math.min(...[at(x * 2, y * 2), at(x * 2 + 1, y * 2), at(x * 2, y * 2 + 1), at(x * 2 + 1, y * 2 + 1)].map(i => depth[i]));
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      const ids = [at(x * 2, y * 2), at(x * 2 + 1, y * 2), at(x * 2, y * 2 + 1), at(x * 2 + 1, y * 2 + 1)];
      const samples = ids.map(i => [0,1,2].map(k=>num(P.read(+color[i*3+k]))));
      const average = [0, 1, 2].map(k => num(P.average(...samples.map(c=>c[k]))));
      const base = (y * width + x) * 3;
      const native = interiorColor ? [0, 1, 2].map(k => num(P.read(+interiorColor[base+k]))) : average;
      const pixel = (height - 1 - y) * width + x, trace = inspect?.pixel === pixel ? {} : undefined;
      const anchor = ditherAt?.(x, y);
      const localId = local?.at[y * width + x];
      if (localId) {
        const rule = local.constraints?.[localId - 1]?.anchor;
        const [dx, dy] = (rule ? localDitherAt?.(rule, x, y) : anchor) ?? [x, height - 1 - y];
        const index = localIndex(local, localId, native, dx, dy, true, x, height - 1 - y, trace);
        if (trace) inspect.local(local,localId,native,trace);
        const tone = local.output.packed[index], q = ((height - 1 - y) * width + x) * 3;
        rgb[q] = tone >> 16;
        rgb[q + 1] = (tone >> 8) & 255;
        rgb[q + 2] = tone & 255;
        use[index]++;
        continue;
      }
      const rank = anchor ? bayerRank(...anchor) : bayerRank(x, y);
      const noise = interiorColor ? num(P.bias(rank,+dither)) : 0;
      let selected = nearest(native.map(v => clamp(v+noise)), palette, false);
      let c = Array.from(mapped(selected));
      const votes = new Map(); let best = -1, bestSample = 0, score = 0, coverage = 0;
      ids.forEach((id, j) => {
        if (depth[id] >= 0.995) return;
        coverage++;
        const label = nearest(samples[j], palette, true), n = (votes.get(label) || 0) + 1;
        votes.set(label, n);
      });
      ids.forEach((id, j) => {
        if (depth[id] >= 0.995) return;
        const label = nearest(samples[j], palette, true), n = votes.get(label);
        if (n > score) { best = label; score = n; bestSample = j; }
      });
      if (best >= 0) {
        const outer = coverage < 4 || [z(x - 1, y), z(x + 1, y), z(x, y - 1), z(x, y + 1)].some(d => d >= 0.995);
        if (outer && contour) {
          selected = best;
          if (trace) trace.method = 'contour-vote';
          const body = mapped(best), tone = ink(Array.from(body)), background = mapped(0);
          c = body.map((v, k) => num(P.shade(+background[k],+v,+tone[k],coverage)));
        }
      }
      if (trace) {
        if (!trace.method && dither && interiorColor) trace.dither = {mode:'ordered-bias',pattern:'bayer',
          coordinates:anchor ?? [x,y],rank,strength:dither,bias:noise};
        inspect.scene(trace.method === 'contour-vote' ? samples[bestSample] : native,
          inspect.colors,selected,trace.method,trace);
      }
      use[selected]++;
      const q = ((height - 1 - y) * width + x) * 3;
      c.forEach((v, k) => { rgb[q + k] = num(P.byte(+v)); });
    }
    return { w: width, h: height, rgb, use, ...(local && { palette: local.output.packed }) };
  }

  const partial={preparePalette,prepareLookPolicy,preparePaletteConstraints};
  const full={prepareRemap,prepareColorStack,colorGrade,framePalette,toneSettings,prepareTone,
    reserveEntries,outputPalettes,paletteIndex,localIndex,mediumTransform,resolve};
  for(const [key,fn] of Object.entries(full))provide('PixelLook.'+key,fn);
  for(const [key,fn] of Object.entries(partial))provide('PixelLook.'+key,fn,{partial:true});
}
