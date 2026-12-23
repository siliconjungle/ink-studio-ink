import {mask} from './portlens-selectors.mjs';
import {numberValue} from './numeric-values.mjs';

export function quality(I,load){
  const empty = Object.freeze([]);
  function record(value, keys, label) {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype || Object.keys(value).some(key => !keys.includes(key)))
      throw new TypeError('Invalid ' + label + ' quality settings');
    return value;
  }
  function number(value, min, max, label) {
    if (!Number.isFinite(value) || value < min || value > max) throw new RangeError(label + ' is out of range');
    return value;
  }
  function selectors(value = empty) {
    if (!Array.isArray(value) || value.length > 64) throw new TypeError('Pass quality needs up to 64 target selectors');
    return Object.freeze(Array.from(value, load('TargetSelectors.prepare')));
  }
  function prepare(value) {
    if (value === undefined || value === false) return null;
    const { background, particles, reflections, preserve } = record(value,
      ['background', 'particles', 'reflections', 'preserve'], 'pass');
    const back = background === undefined ? null : record(background, ['select', 'retain'], 'background');
    const effects = particles === undefined ? null : record(particles, ['select', 'retain'], 'particle');
    const reflection = reflections === undefined ? null :
      record(reflections, ['primary', 'secondaryScale', 'maxSecondary'], 'reflection');
    const backgroundRate = number(back?.retain ?? 1, .125, 1, 'Background retain');
    const particleRate = number(effects?.retain ?? 1, 0, 1, 'Particle retain');
    const backgroundSelectors = selectors(back?.select), particleSelectors = selectors(effects?.select);
    if (backgroundRate < 1 && !backgroundSelectors.length)
      throw new TypeError('Background reduction requires explicit target selectors');
    let captures = null;
    if (reflection) {
      const { primary, secondaryScale = 1, maxSecondary = Infinity } = reflection;
      if (primary !== undefined && (!Array.isArray(primary) || primary.length > 64 ||
          !Array.from(primary).every(load('TargetSelectors.name')) || new Set(primary).size !== primary.length))
        throw new TypeError('Primary reflections need unique capture IDs');
      if (reflection.maxSecondary !== undefined && (!Number.isSafeInteger(maxSecondary) || maxSecondary < 0))
        throw new RangeError('Max secondary reflections must be a nonnegative integer');
      number(secondaryScale, .125, 1, 'Secondary reflection scale');
      if (I.limit(secondaryScale,maxSecondary))
        captures = Object.freeze({ primary: primary && Object.freeze(primary.slice()), secondaryScale, maxSecondary });
    }
    const protectedTargets = selectors(preserve);
    const rows = I.reduced(backgroundRate,particleRate);
    return rows || captures ? Object.freeze({ rows, backgroundRate, backgroundSelectors, particleRate,
      particleSelectors, protectedTargets, captures }) : null;
  }

  function prioritize(settings,rule){
    if(!rule)return settings;
    const {particleRate,rows,enabled}=I.prioritize(!!settings?.rows,Number(settings?.particleRate??1),
      Number(rule.particleRetain),!!settings?.captures);
    if(!enabled)return null;
    return {backgroundRate:1,backgroundSelectors:empty,particleSelectors:empty,...settings,rows,particleRate:numberValue(particleRate),
      protectedTargets:[...(settings?.protectedTargets??empty),...rule.subjects]};
  }

  function reflectionPlan(settings, ids) {
    const config = settings?.captures;
    if (!config) return null;
    const primary = new Set(config.primary ?? ids.slice(0, 1));
    const scales=I.reflections(ids.map(id=>primary.has(id)),config.maxSecondary,config.secondaryScale);
    return new Map(ids.map((id,i)=>[id,scales[i]]));
  }

  function planRows(world, settings, { data = world.data, count = world.count, particleStart = world.count,
    silhouette, protection } = {}) {
    if (!settings?.rows) return null;
    const { backgroundRate, particleRate, backgroundSelectors, particleSelectors, protectedTargets } = settings;
    const knownParticles = particleRate < 1 && new Uint8Array(world.count);
    if (knownParticles) {
      for (const ranges of [world.effectParticles, world.qualityParticleRanges, world.precipitationRanges, world.fallingSnowRanges])
        for (const { first, end, count } of ranges ?? []) knownParticles.fill(1, first, end ?? first + count);
    }
    const protectedSubjects = protection === undefined ? load('SilhouetteProtection.prepare')(world.look?.silhouetteProtection, silhouette) : protection;
    const protect = protectedTargets.concat(protectedSubjects?.targets.map(row => row.select) ?? empty);
    const indices = load('TargetSelectors.index')(world), decisions = new WeakMap();
    const matches = (rules, target) => rules.some(rule => load('TargetSelectors.matches')(rule,target));
    const rows=[];
    let groups=0;
    for (let i = 0; i < count; i++) {
      const q=i*16;
      let decision;
      if (i < world.count) {
        const target = indices.row(i);
        decision = decisions.get(target);
        if (!decision) {
          const preserve = Boolean(target.mark || target.markLayer || target.material === 'data-mark' || matches(protect, target));
          decision = { preserve, background: backgroundRate < 1 && matches(backgroundSelectors, target),
            particle: particleRate < 1 && matches(particleSelectors, target), group: groups++ };
          decisions.set(target, decision);
        }
      }
      rows.push({group:decision?.group??0,alpha:Number(data[q+3]),code:Number(data[q+11]),
        preserve:!!(decision?.preserve || world.paintCorrections && data[q+14]===world.paintCorrections.marker),
        background:!!decision?.background,particle:!!(decision?.particle||knownParticles?.[i]),
        optical:!!world.opticalSplats?.[i*12+3]});
    }
    const {keep,backgroundSkipped,particlesSkipped,submitted}=I.plan(rows,groups,particleStart,backgroundRate,particleRate);
    return backgroundSkipped||particlesSkipped?{keep:Uint8Array.from(keep),backgroundSkipped,particlesSkipped,submitted}:null;
  }
  return {prepare,prioritize,reflectionPlan,planRows};
}

export function shadows(I,load){
  const stride = 6;
  const fields = (value, keys, label) => {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype || Object.keys(value).some(key => !keys.includes(key)))
      throw new TypeError('Invalid shadow ' + label);
  };
  function ramp(value) {
    if (value === undefined) return;
    if (!Array.isArray(value) || value.length < 2 || value.length > 16 ||
        !Array.from(value).every(Number.isFinite) || !I.ramp(value))
      throw new RangeError('A shadow ramp needs 2 to 16 increasing gains in 0..1 ending at 1');
    return Object.freeze(value.slice());
  }
  function allows(mask,subject){
    if(!mask)return true;
    const test=load('TargetSelectors.matches');
    const matches=list=>!!list?.some(rule=>test(rule,subject));
    const included=I.allows(!!mask.include,matches(mask.include),false);
    return included && I.allows(true,included,matches(mask.exclude));
  }
  function small(art,footprint){
    return !!art?.small && I.small(Number(footprint),art.small.referenceSize,art.small.belowPixels);
  }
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
  function transfer(art, visibility, small = false) {
    if (!art) return visibility;
    const coarse = small && art.small, steps = coarse?.ramp ?? art.ramp;
    if(steps && Number.isNaN(Number(visibility)))return coarse?NaN:undefined;
    return numberValue(I.transfer(steps??[],Number(visibility),!!coarse,coarse?.strength??1));
  }
  function bind(art, world, mode) {
    const mask = art?.[mode];
    const respectCasters = mode === 'cast' && world.renderMetadata?.targets?.some(target => target?.castsShadow === false);
    if (!mask && !respectCasters) return;
    const { row } = load('TargetSelectors.index')(world), cache = new WeakMap();
    return i => {
      const target = row(i);
      if (!cache.has(target)) cache.set(target, (!respectCasters || target.castsShadow !== false) && allows(mask, target));
      return cache.get(target);
    };
  }

  function frame(world, footprint) {
    const rows = world.shadowLod;
    if (!rows || !(footprint > 0)) return world;
    let data, pix, fine, surfaceData;
    const slice=(buffer,i,n)=>buffer?.subarray?.(i,i+n)??buffer?.slice(i,i+n)??[];
    for(let start=0;start<world.count && start*stride<rows.length;start+=4096){
      const count=Math.min(4096,world.count-start);
      const changes=I.patches(slice(rows,start*stride,count*stride),slice(world.data,start*16,count*16),
        slice(world.pix,start*8,count*8),slice(world.fine,start*12,count*12),slice(world.surfaceData,start*8,count*8),footprint);
      for(const patch of changes){
        data??=world.data.slice();
        data[start*16+patch.data]=numberValue(patch.color);
        if(patch.pix){
          pix??=world.pix.slice();
          pix[start*8+patch.pix-1]=numberValue(patch.light);
          pix[start*8+patch.pix]=numberValue(patch.shadow);
        }
        if(patch.fine){
          fine??=world.fine.slice();
          fine[start*12+patch.fine]=0;
        }
        if(patch.surface){
          surfaceData??=world.surfaceData.slice();
          surfaceData[start*8+patch.surface]=numberValue(patch.gain);
        }
      }
    }
    return data ? { ...world, data, pix: pix ?? world.pix, fine: fine ?? world.fine,
      surfaceData: surfaceData ?? world.surfaceData } : world;
  }

  return {prepare,small,allows,transfer,bind,frame};
}
