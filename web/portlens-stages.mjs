// Stage hosts retain callback identity, palette services, masks and output buffers.
import {point,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';
const rgb=p=>xyz(p).map(num);
const nameOf=v=>typeof v==='string'?v:'';
const paintedSurface=(I,settings)=>I.hasPaint(Object.values(settings.layers??{}).map(layer=>nameOf(layer?.stage)));
export function stages(I,original){
  const stability=original('ArtStability'),stacks=original('ColorStack'),pixels=original('PixelLook'),
    targets=original('TargetSelectors'),effects=original('SplatEffects'),inputs=original('LookInputs');
  const unpack=n=>rgb(I.unpack(+n)),pack=row=>num(I.pack(point(row))),byte=n=>num(I.byte(n));
  function stage(value) {
    if (!I.stage(nameOf(value))) throw new RangeError('Render stage must be material, lit, frame or palette');
    return value;
  }

  function blend({ order = 0, weight = 1 } = {}) {
    if (!Number.isSafeInteger(order)) throw new TypeError('Look order must be a safe integer');
    if (!Number.isFinite(weight) || !I.normalized(weight)) throw new RangeError('Look weight must be in [0, 1]');
    return { order, weight };
  }

  function albedo(value, palette, roles) {
    if (typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value)) return parseInt(value.slice(1), 16);
    if (Array.isArray(value) && value.length === 3 && Array.from(value).every(n => Number.isFinite(n) && I.normalized(n)))
      return pack(value);
    if (Number.isSafeInteger(value) && value >= 0 && Number.isSafeInteger(palette?.[value])) return palette[value];
    if (typeof value === 'string' && value && !value.startsWith('#') && palette)
      return pixels.roleColor(value, palette, roles);
    throw new TypeError('Material albedo must be a palette role, palette index, #rrggbb or normalized RGB triple');
  }

  function prepare(entries, options = {}) {
    if (entries === undefined || entries === false) return [];
    if (!Array.isArray(entries) || entries.length > 64) throw new TypeError('Expected up to 64 render stage rules');
    return Array.from(entries, (entry, i) => {
      if (!entry || Object.getPrototypeOf(entry) !== Object.prototype ||
          Object.keys(entry).some(key => !['stage', 'stack', 'palette', 'select', 'mask', 'assetId', 'order', 'weight', 'driver'].includes(key)))
        throw new TypeError('Invalid render stage rule at index ' + i);
      const name = stage(entry.stage), usePalette = entry.palette !== undefined;
      const sampled = entry.driver && !options.validateOnly && inputs.resolve(entry.driver, options.lookInputs);
      const { order, weight } = blend(entry);
      const strengthWeight = usePalette && entry.driver?.inputs?.strength !== undefined ? sampled?.strength ?? entry.driver.strength : 1;
      if (sampled) entry = { ...entry, ...(usePalette ? { palette: sampled.palette } : { stack: sampled.stack }), mask: sampled.mask };
      if (options.optical && entry.mask) throw new TypeError('Optical look inputs need a uniform binding');
      if (usePalette ? !entry.palette || entry.stack !== undefined : !entry.stack || name === 'palette')
        throw new TypeError(name === 'palette' ? 'The palette stage needs a palette policy' :
          'A render stage needs one color stack or palette policy');
      if (!usePalette && Object.getPrototypeOf(entry.stack) !== Object.prototype)
        throw new TypeError('A render stage color stack must be an object');
      if (Array.isArray(entry.stack?.steps) && entry.stack.steps.some(step => step?.type === 'paletteRemap'))
        throw new TypeError('Render stage stacks operate on RGB and require RGB color transforms');
      if (usePalette && entry.palette.source !== undefined)
        throw new TypeError('A stage palette samples the RGB entering its stage');
      const { amount: stackAmount = 1 } = entry.stack ?? {};
      if (!Number.isFinite(stackAmount) || !I.normalized(stackAmount))
        throw new RangeError('Color stack amount must be in [0, 1]');
      const mask = effects.prepareMask(entry.mask, options.context, { validateOnly: options.validateOnly || options.skipMasks });
      return {
        name, order, weight: num(I.amount(weight,+strengthWeight,1)), stackAmount,
        ...(sampled && { inputValues: { strength: sampled.strength, params: sampled.params } }), mask, disabled: Boolean(options.skipMasks && mask),
        select: entry.select === undefined ? null : targets.prepare(entry.select),
        ...(options.surface && { scope: 'surface' }),
        assetId: entry.assetId,
        stack: usePalette ? null : stacks.prepare({ ...entry.stack, amount: 1 }, {
          resolveColor: value => unpack(albedo(value, options.palette, options.roles))
        }),
        palette: usePalette ? pixels.preparePalette(entry.palette, options) : null
      };
    });
  }

  function optics(entries, options = {}) {
    if (entries === undefined || entries === false || Array.isArray(entries) && !entries.length) return null;
    if (!Array.isArray(entries) || entries.length > 32) throw new TypeError('Expected up to 32 optical look rules');
    const definitions = Array.from(entries).flatMap(entry => {
      if (!entry || Object.getPrototypeOf(entry) !== Object.prototype || !entry.select ||
          Object.keys(entry).some(key => !['select', 'stack', 'palette', 'order', 'weight', 'assetId', 'driver'].includes(key)) ||
          (!entry.stack && !entry.palette)) throw new TypeError('An optical look needs a selector and a stack or palette');
      const { stack, palette, ...scope } = entry;
      return [...(stack ? [{ ...scope, stage: 'lit', stack }] : []),
        ...(palette ? [{ ...scope, stage: 'palette', palette: Array.isArray(palette) ? { palette } : palette }] : [])];
    });
    const lookInputs = options.lookInputs ?? (options.time === undefined ? undefined : inputs.session(options.time, options.query));
    const rules = prepare(definitions, { ...options, lookInputs, optical: true }).sort((a, b) => a.order - b.order);
    function matching(target) {
      return rules.filter(rule => targets.matches(rule.select, target));
    }
    const palettes = [...new Set(rules.flatMap(rule => rule.palette?.packed ?? []))];
    return Object.freeze({ matching, palettes, transform(target) {
      const layers = matching(target);
      if (layers.length) return (rgb, visit, inspect) =>
        apply(layers, rgb, undefined, visit, inspect).map(value => num(I.clamp(value)));
    } });
  }

  function plan(world, options = {}) {
    const entries = options.sceneRules ?? world.look?.renderStages;
    const paint = world.surfaces?.some(({settings})=>paintedSurface(I,settings));
    if (!paint && (entries === undefined || entries === false || Array.isArray(entries) && !entries.length) &&
        !world.surfaces?.some(({ settings }) => settings.renderStages !== undefined && settings.renderStages !== false)) return null;
    const context = { palette: world.pal, roles: world.paletteRoles, context: world.surfaceEffects, ...options };
    const scene = prepare(entries, context);
    const surfaces = world.surfaces?.map(({ settings }) => settings.renderStages === undefined || settings.renderStages === false
      ? [] : prepare(settings.renderStages, { ...context, roles: pixels.bindRoles(context.palette, context.roles, settings.paletteRoles),
        surface: true })) ?? [];
    const rules = [...scene, ...surfaces.flat()];
    if (!rules.length && !paint) return null;
    const all = rules.filter(rule => !rule.disabled);
    const lookup = all.some(rule => rule.select) ? targets.index(world) : null;
    const cache = new Map();
    const group = (rules, target) => {
      const slots = {};
      for (const rule of rules) {
        if (rule.disabled || rule.select && (!target || !targets.matches(rule.select, target))) continue;
        (slots[rule.name] ??= []).push(rule);
      }
      for (const list of Object.values(slots)) list.sort((a, b) => a.order - b.order);
      return slots;
    };
    const global = group(scene);
    function at(i) {
      if (i < 0) return global;
      if (!lookup && !surfaces.length) return global;
      const surface = surfaces[(world.surfaceData?.[i * 8] || 0) - 1];
      const target = lookup?.row(i);
      const key = surface ?? null;
      if (!cache.has(key)) cache.set(key, new Map());
      const rows = cache.get(key);
      if (!rows.has(target)) rows.set(target, surface?.length ? group([...scene, ...surface], target) : group(scene, target));
      return rows.get(target);
    }
    const post = rule => !rule.disabled && I.post(nameOf(rule.name));
    const postMask = all.some(rule => post(rule) && rule.mask);
    const anchorSpaces = new Set(all.filter(post).map(rule => rule.palette?.anchor?.dither)
      .filter(Boolean));
    const owner = postMask || scene.some(rule => post(rule) && rule.select) || surfaces.some(rules => rules.some(post));
    return {
      at, post: all.some(post), postMask, owner, anchorSpaces,
      ditherRegions: all.some(rule => post(rule) && rule.palette?.tuning?.regions.length),
      ditherFade: all.some(rule => post(rule) && rule.palette?.tuning?.fade),
      palettes: [...new Set(all.flatMap(rule => rule.palette?.packed ?? []))],
      outputPalettes: [...new Set(all.filter(post).flatMap(rule => rule.palette?.packed ?? []))],
      surfaceMask: all.some(rule => !post(rule) && rule.mask)
    };
  }

  const coverage = (rule, sample) => rule.mask ? sample ? rule.mask(sample) : null : 1;

  function describe(rule, sample, maskWeight = coverage(rule, sample)) {
    return {
      asset: rule.assetId ?? null, select: rule.select, order: rule.order, weight: rule.weight,
      ...(rule.inputValues && { inputs: rule.inputValues }),
      ...(rule.stack && { stack: rule.stack.name, stackAmount: rule.stackAmount }),
      ...(rule.mask && { maskWeight }),
      effectiveWeight: maskWeight === null ? null : num(I.amount(+rule.weight,+rule.stackAmount,+maskWeight)),
      ...(rule.palette && { palette: rule.palette.packed, ...(rule.palette.matchId && { match: rule.palette.match }) })
    };
  }

  function evaluate(rules, rgb, sample, x, y, contributions, visit, anchorAt, placement, skipPalettes, inspect) {
    if (!rules) return rgb;
    let result = rgb;
    for (const rule of rules) {
      if (skipPalettes && rule.palette) continue;
      const maskWeight = coverage(rule, sample);
      const amount = num(I.amount(+rule.weight,+rule.stackAmount,+(maskWeight ?? 0)));
      const input = result;
      const applied = I.applyRule(amount,!!rule.palette);
      let transformed;
      if (applied && rule.palette) {
        const dither = x !== undefined && I.post(nameOf(rule.name));
        const anchor = dither && rule.palette.anchor;
        const [dx, dy] = anchor ? anchorAt ? anchorAt(anchor) :
          stability.sampleCoordinates(anchor, sample, x, y) : [x, y];
        const site = rule.palette.tuning && (placement?.() ?? { pixel: [x, y], sample });
        const trace = inspect && {};
        const index = rule.palette.index(input, dx, dy, dither, site, trace);
        transformed = result = rule.palette.swatches[index];
        inspect?.(rule,input,index,trace,amount);
      } else if (applied) {
        transformed = rule.stack.sample(input);
        result = amount === 1 ? transformed : transformed.map((n, i) => num(I.interpolate(+input[i],+n,amount)));
      }
      if (contributions) contributions.push({
        ...describe(rule, sample, maskWeight), applied, input, ...(transformed && { transformed }), output: result
      });
      if (applied && visit) visit(rule, rule.mask ? maskWeight : null, amount);
    }
    return result;
  }

  function apply(rules, rgb, sample, visit, inspect) {
    return evaluate(rules, rgb, sample, undefined, undefined, undefined, visit, undefined, undefined, false, inspect);
  }

  function trace(rules, rgb, sample, pixel = [0, 0]) {
    const [x, y] = pixel ?? [];
    const contributions = [];
    const output = evaluate(rules, rgb, sample, x, y, contributions);
    return { rgb: output, contributions };
  }

  function material(rules, shaded, reference, sample, contributions, visit, paintedAlbedo, inspect) {
    const base = reference === undefined ? shaded : unpack(reference);
    const painted = evaluate(rules, base, sample, undefined, undefined, contributions, visit, undefined, undefined, false, inspect);
    if (paintedAlbedo) for (let i=0;i<3;i++) paintedAlbedo[i] = painted[i];
    return reference === undefined ? painted : repaint(shaded,base,painted);
  }

  function repaint(shaded, base, painted) {
    if (base[0] === painted[0] && base[1] === painted[1] && base[2] === painted[2]) return shaded;
    return rgb(I.repaint(point(shaded),point(base),point(painted)));
  }

  function quantize(rules, rgb, x, y, sample) {
    return evaluate(rules, rgb, sample, x, y);
  }

  function finish(frame, plan, passes, time, visitPixel, audit, ditherAt, stable, beforePalette, inspect, frameGrade) {
    const { w, h, rgb } = frame;
    const swatches = new Map(plan.outputPalettes.map((color, i) => [color, i]));
    const use = new Uint32Array(swatches.size);
    for (let p = 0; p < w * h; p++) {
      const owner = (passes?.splatId?.[p] || 0) - 1;
      const rules = plan.at(owner);
      const offset = p * 3;
      if (!rules.frame && !rules.palette) {
        if (beforePalette) beforePalette.set(rgb.subarray(offset, offset + 3), offset);
        if (frameGrade) frameGrade.set(rgb.subarray(offset,offset+3),offset);
        const index = swatches.get(I.packed(point(rgb.subarray(offset,offset+3))));
        if (index !== undefined) use[index]++;
        continue;
      }
      const sample = plan.postMask && owner >= 0 ? {
        position: Array.from(passes.objectPosition.subarray(offset, offset + 3)),
        worldPosition: Array.from(passes.position.subarray(offset, offset + 3)),
        normal: Array.from(passes.normal.subarray(offset, offset + 3)), time
      } : null;
      const original = xyz(I.bytes(point(rgb.subarray(offset,offset+3))));
      const visit = visitPixel && visitPixel(p);
      const x = p % w, y = Math.floor(p / w);
      const palette = rules.palette || rules.frame?.some(rule => rule.palette);
      const [dx,dy] = palette && ditherAt ? ditherAt(x,y) : [x,y];
      const anchorAt = plan.anchorSpaces?.size ? anchor => stability.ditherCoordinates(null, passes, p, x, y, anchor) : undefined;
      const placement = () => stability.placement(stable, passes, p, x, y, time);
      const record = inspect?.pixel === p ? inspect.stage : undefined;
      const graded = evaluate(rules.frame, original, sample, dx, dy, undefined, visit, anchorAt, placement, false, record);
      if (frameGrade) for (let k=0;k<3;k++) frameGrade[offset+k]=byte(graded[k]);
      if (beforePalette) {
        const reference = rules.frame?.some(rule => rule.palette) ?
          evaluate(rules.frame, original, sample, dx, dy, undefined, undefined, undefined, undefined, true) : graded;
        for (let k = 0; k < 3; k++) beforePalette[offset + k] = byte(reference[k]);
      }
      const color = evaluate(rules.palette, graded, sample, dx, dy, undefined, visit, anchorAt, placement, false, record);
      if (audit) audit.pixel('frame', p, color[0], color[1], color[2]);
      const index = swatches.get(pack(color));
      if (index !== undefined) use[index]++;
      if (color !== original) for (let k = 0; k < 3; k++) rgb[offset + k] = byte(color[k]);
    }
    if (swatches.size) {
      frame.palette = plan.outputPalettes;
      frame.use = use;
    }
    return frame;
  }

  return {stage,blend,albedo,prepare,optics,plan,describe,trace,apply,material,repaint,quantize,finish};
}

export function contract(I,original,stages,lenses,staging){
  const art=original('ArtDirection'),inputs=original('LookInputs'),pixels=original('PixelLook'),
    impulses=original('CameraImpulses'),grids=original('RenderGrid'),footprints=original('SplatFootprints');
  const scenePaletteLimit = 64, analyticFogLimit = 16;
  const stageDifferences = {
    'deep-compositing': ['Headless can capture deep fragments.', 'WebGL does not emit deep fragments.', 'Deliver the deep pass headlessly.'],
    'programmable-exposure': ['Headless can sample programmable shutters.', 'WebGL has no matching exposure pass.', 'Use a headless review for the shuttered image.'],
    'motional-coverage': ['Headless resolves motion-aware coverage.', 'WebGL has no matching coverage resolve.', 'Disable motional coverage for a shared preview.'],
    'live-pixel-boundaries': ['The shot solver uses a seekable frame sequence.', 'Live named features use the preceding frame.', 'Use the shot solver for an offline approval or disable the live pass for a shared preview.'],
    'post-stage': ['Headless applies frame and palette stage rules.', 'WebGL cannot apply those rules through shared staged color.', 'Use uniform material or lit stages for a shared look.'],
    'spatial-stage-mask': ['Headless evaluates spatial stage masks.', 'WebGL cannot apply the masked rules through shared staged color.', 'Use a uniform stage rule for a shared look.'],
    'textured-splat-color': ['Headless applies staged rules to per-pixel splat colors.', 'WebGL stages operate on baked splat RGB.', 'Review per-pixel stage color headlessly.'],
    'surface-finish': ['Headless composes staged rules with surface finishes.', 'WebGL has no shared staged path for this surface combination.', 'Review the combined finish headlessly.'],
    'contribution-color': ['Headless stages account for per-fragment color contributions.', 'WebGL has no shared staged path for these contributions.', 'Review staged translucent and coverage color headlessly.'],
    'live-lighting': ['Headless combines staged color and live lighting.', 'WebGL has no shared staged path for this lighting combination.', 'Review the lit stages headlessly or use baked lighting.']
  };

  function options(world, frame = {}, bindClocks) {
    let out = { ...frame, time: frame.time ?? frame.t };
    const clocks = out.timeDomains ?? world.timeDomains;
    switch(I.clockSource(!!clocks,out.take!==undefined,!!bindClocks,typeof clocks?.frame==='function')){
      case 1: out=bindClocks(world,out);break;
      case 2: out=clocks.frame(out);break;
      case 3: throw new TypeError('Expected a live render clock set');
    }
    const time = out.time ?? world.lookSnapshot?.time;
    const times=[time ?? 0,out.cameraTime ?? 0,out.skyTime ?? 0,out.interfaceTime ?? 0];
    if (!times.every(t=>typeof t==='number') || !I.validTimes(times))
      throw new RangeError('Render frame sample times must be finite');
    return { ...out, time, t: time };
  }

  function clock(world, frame) {
    const look = world.look ?? {};
    const time = frame.time ?? frame.t ?? world.lookSnapshot?.time ?? 0, skyTime = frame.skyTime ?? time;
    const direction = art.prepare(look.artDirection, frame.artDirection);
    const c=direction?.cadence??{};
    const times=I.clocks(+time,+skyTime,frame.stepAnimation===true,!!look.pixel,!!direction?.sceneCadence,{
      scene:c.scene??-1,environment:c.environment??-1,foliage:c.foliage??-1,cloth:c.cloth??-1,
      rain:c.rain??-1,water:c.water??-1,emissive:c.emissive??-1});
    return { time, skyTime, direction, cameraTime: frame.cameraTime ?? time, interfaceTime: frame.interfaceTime ?? time,
      simulationTime: frame.simulationTime ?? null, ...Object.fromEntries(Object.entries(times).map(([k,v])=>[k,num(v)])) };
  }

  function palette(world, frame, { grading = true, tone = true, onClip } = {}) {
    const look = world.look ?? {};
    const toneDefinition = tone ? frame.tone ?? look.tone : null;
    const animationGrade = frame.ignoreLookGrade ? undefined : world.anim?.grade;
    const colors = I.enabled(!grading,!!toneDefinition) ? pixels.colorGrade(world.pal, world.paletteRoles, animationGrade,
      frame.paletteRemap ?? look.paletteRemap, frame.colorCurves ?? look.colorCurves,
      frame.colorLut ?? look.colorLut, frame.colorStack ?? look.colorStack, onClip) : null;
    return { toneDefinition, colorGrade: colors, grade: colors || animationGrade };
  }

  function stagePlan(world, frame, time, { query, lookInputs, ...settings } = {}) {
    if (!I.enabled(!!frame.raw,frame.renderStages===false)) return null;
    return stages.plan(world, { ...settings, sceneRules: frame.renderStages,
      lookInputs: frame.lookInputSession ?? lookInputs ?? inputs.session(time, () =>
        world.lookSnapshot?.query ?? world.surfaceEffects?.query ?? query?.()) });
  }

  function stageRules(world, frame) {
    if (!I.enabled(!!frame.raw,frame.renderStages===false)) return [];
    return [...((frame.renderStages ?? world.look?.renderStages) || []),
      ...(world.surfaces?.flatMap(({ settings }) => settings.renderStages || []) ?? [])];
  }
  function hasSurfacePaint(world, frame) {
    return I.enabled(!!frame.raw,frame.renderStages===false) && world.surfaces?.some(({settings})=>paintedSurface(I,settings));
  }
  function hasStages(world,frame){
    return I.hasRules(stageRules(world,frame).length) || hasSurfacePaint(world,frame);
  }
  function codes(world,frame,live){
    const look=world.look??{},rules=stageRules(world,frame);
    return I.issues({
      deep:!!(frame.deepComposite??look.deepComposite),shutter:!!(frame.shutter??look.shutter),
      motion:!!(frame.motionalCoverage??look.motionalCoverage),raw:!!frame.raw,palette:+(world.pal?.length??0),
      paint:!!hasSurfacePaint(world,frame)
    },{
      pix:!!world.pix,fine:!!world.fine,styles:!!world.materialPixelStyles,atlases:!!world.spriteAtlases?.length,
      sprites:!!world.spriteSurfaces,decals:!!world.surfaceDecals,useDecals:frame.surfaceDecals!==false,
      meshes:!!world.meshes?.length,useMeshes:frame.meshes!==false,relief:!!world.reliefLOD?.length,useRelief:frame.reliefLOD!==false,
      previews:!!world.scalePreviews?.length,usePreviews:frame.scalePreviews!==false,
      layers:!!world.surfaces?.some(({settings})=>Object.keys(settings.layers??{}).length)
    },{
      optical:!!world.opticalSplats,water:!!world.water?.count,useWater:frame.water!==false,
      corrections:!!world.paintCorrections,useCorrections:frame.paintCorrections!==false,
      coverage:!!(frame.coverageAware??look.coverageAware),constraints:!!(frame.paletteConstraints??look.paletteConstraints),
      optics:!!look.optics?.length
    },{
      relighting:!!(frame.relighting??world.relighting),sun:!!(frame.liveSun??world.liveSun),area:!!world.areaLights?.length,
      bounce:!!world.bounceProbes,lamps:!!world.anim?.lamps?.length,emission:!!world.emissiveFinishes?.length,
      live:live && !!(frame.livePixelBoundaries??look.livePixelBoundaries)
    },rules.map(rule=>({name:nameOf(rule.stage),mask:!!rule.mask,driver:!!rule.driver?.inputs?.mask})));
  }
  function compatibility(world,frame={}){return codes(world,frame,false);}

  function resolved(worldSetting, frameSetting) {
    return frameSetting === true ? worldSetting : frameSetting ?? worldSetting;
  }

  function atmosphereIssues(world, frame, sample, issues) {
    if (frame.atmosphere === false || frame.environment === false) return;
    const volumeSources = world.atmosphere ?? [];
    const shaped = resolved(world.shapedAtmosphere, frame.shapedAtmosphere);
    const active = [...volumeSources, ...(shaped || []).map(volume => ({ ...volume, type: 'field' }))]
      .filter(volume => I.active(+(volume.density??.2)));
    const analytic = active.filter(volume => I.analytic(nameOf(volume.type)));
    const fields = active.filter(volume => volume.type === 'field');
    const describeVolumes = rows => ({ count: rows.length, volumes: rows.flatMap(volume => volume.id === undefined ? [] : [volume.id]) });
    const add = (code, kind, headless, webgl, action, detail) =>
      issues.push({ code, kind, headless, webgl, action, ...(detail && { detail }) });

    if (fields.length) add('density-field', 'omitted', 'Marches shaped density fields.',
      'The analytic fog pass omits these density fields.', 'Use an analytic fog volume for playback or review the density fields in the headless export.',
      describeVolumes(fields));

    const depthBands = resolved(world.atmosphereDepthBands, frame.atmosphereDepthBands);
    if (depthBands?.length || analytic.some(volume => volume.depthBand)) add('atmosphere-depth-bands', 'different',
      'Samples depth bands along the viewing ray.', 'The analytic fog pass has no depth-band sampling.',
      'Use constant-density volumes for a shared fog look.');

    const fronts = frame.weatherBinding !== false && frame.weatherFronts !== false &&
      (frame.weatherBinding?.fronts ?? world.weatherBinding?.fronts)?.length;
    if (I.overLimit(analytic.length) || analytic.length && fronts) {
      const environment=original('EnvironmentFrame');
      const tracks=world.weatherTracks && original('KIT.weather.tracks');
      const sky = environment.timeline(world, frame, sample.time, sample.direction, tracks);
      if (I.overLimit(analytic.length)) {
        const optics=original('SceneOptics');
        const uniform = environment.opticalWeather(world, frame, sky);
        const count = optics.prepareVolumes(analytic, world.pal, undefined, uniform?.fogGain, sky.skyTime).length;
        if (I.overLimit(count)) add('analytic-fog-limit', 'limit', 'Renders the authored analytic volumes.',
          'WebGL rejects frames above its active analytic fog limit.', 'Reduce the number of active analytic fog volumes.',
          { count, limit: analyticFogLimit });
      }
      if (fronts) {
        const regional = environment.opticalWeather(world, frame, sky, true);
        const affected = analytic.filter(volume => typeof regional?.fogGain(volume)?.sample === 'function');
        if (affected.length) add('regional-fog', 'different', 'Applies local weather-front density across the volume.',
          'WebGL uses the uniform weather sample for analytic fog.', 'Use uniform weather density for a shared fog look.', describeVolumes(affected));
      }
    }

    if ((active.length || depthBands?.length) && resolved(world.volumeCutouts, frame.volumeCutouts)) {
      const cutouts=original('KIT.atmosphere.cutouts')(resolved(world.volumeCutouts,frame.volumeCutouts));
      if (cutouts.frame(art.time(sample.direction,sample.time)).fog)
        add('volume-cutouts', 'omitted', 'Applies authored volume cutouts to fog.',
          'The analytic fog pass omits authored volume cutouts.', 'Review cutout openings in the headless export.');
    }
    if (active.length && frame.water !== false && world.water?.count && world.water.raySegments)
      add('coupled-water-air', 'different', 'Integrates water and fog along the same ray.',
        'WebGL uses separate water and analytic fog passes.', 'Review the waterline in both renderers.');
    const lit = analytic.filter(volume => volume.lit);
    if (lit.length) add('lit-fog', 'different', 'Samples light and shadow along the fog ray.',
      'WebGL samples analytic fog lighting from an emitter grid.', 'Compare the shot on its playback device before approving the lighting.',
      describeVolumes(lit));
  }

  function review(world, frame = {}, sample = clock(world, frame)) {
    const reasons=codes(world,frame,true);
    const issues = reasons.map(code => {
      if (code === 'palette-limit') return { code, kind: 'limit', headless: 'Resolves the full scene palette.',
        webgl: 'Scene palette resolve uses only the first ' + scenePaletteLimit + ' swatches.',
        action: 'Use at most ' + scenePaletteLimit + ' scene swatches for a shared palette resolve.',
        detail: { count: world.pal.length, limit: scenePaletteLimit } };
      const [headless, webgl, action] = stageDifferences[code];
      return { code, kind: 'different', headless, webgl, action };
    });
    atmosphereIssues(world, frame, sample, issues);
    return { version: 1, time: sample.time, status: issues.length ? 'differences' : 'no-known-differences', issues };
  }

  function requirePortable(world, frame) {
    const issues=codes(world,frame,true);
    if (issues.length) throw new Error('Frame is outside the shared rendering contract: ' + issues.join(', '));
  }

  function materialData(plan, world, source) {
    let data;
    for (let i = 0; i < world.count; i++) {
      const { material, lit } = plan.at(i);
      if (!material && !lit) continue;
      const q=i*16+7,color=+source[q];
      const baked=rgb(I.baked(color));
      const reference = world.materialAlbedo?.[i];
      const painted = material ? stages.material(material, baked, reference ? reference - 1 : undefined) : baked;
      const shaded = lit ? stages.apply(lit, painted) : painted;
      const packed=num(I.changed(point(shaded),color));
      if(packed===-1)continue;
      data ??= source.slice(0, world.count * 16);
      data[q] = packed;
    }
    return data ?? source;
  }

  function describe(world, frame = {}, bindClocks) {
    frame = options(world, frame, bindClocks);
    const sample = clock(world, frame);
    const { direction, ...clocks } = sample;
    const width = frame.width ?? frame.w ?? 900, height = frame.height ?? frame.h ?? 620;
    const camera = lenses.frame(world, frame, width, height,
      { orbit: staging.prepare(frame.cameraStaging ?? world.look?.cameraStaging)?.orbit, impulse: impulses.frame });
    const { time, ortho, tangent, clipNear, clipFar, setback } = camera;
    const view = lenses.artView(camera, num(I.rows(+height,+(frame.px??1))), world.look?.stable, frame.stable);
    const pose = view === camera.view ? camera.pose : lenses.fromView(view);
    const { grade, toneDefinition } = palette(world, frame, { grading: !frame.raw, tone: !frame.raw });
    const stageNames = new Set(stageRules(world, frame).map(rule => rule.stage));
    if (hasSurfacePaint(world, frame)) stageNames.add('material');
    const paletteMode = I.mode(!!frame.raw,!!stageNames.size,!!toneDefinition);
    const markPlan=(frame.splatFootprints??world.look?.splatFootprints)!==false&&footprints.plan(world);
    const grid = grids.prepare(frame.renderGrid ?? world.look?.renderGrid);
    return { version: 1, width, height, clocks,
      ...(markPlan&&{footprints:{styles:markPlan.styles.map(p=>p.shape),atlas:[markPlan.width,markPlan.height],atlasBytes:markPlan.atlas.byteLength,rowBytes:markPlan.indices.byteLength,textureReadsPerShapedFragment:4}}),
      ...(grid && { representation: { type: 'grid', mode: grid.mode, size: grid.size, angle: grid.angle,
        origin: grid.origin, aspect: grid.aspect, gap: grid.gap, resources: grids.dimensions(grid, width, height) } }), camera: { pose, time, ortho, tangent, clipNear, clipFar, setback },
      paletteMode, palette: !frame.raw && grade ? pixels.gradePalette(grade) : world.pal?.slice(),
      stages: [...stageNames], issues: compatibility(world, frame), compatibility: review(world, frame, sample) };
  }
  return {options,clock,palette,stagePlan,compatibility,review,requirePortable,materialData,describe,hasStages};
}
