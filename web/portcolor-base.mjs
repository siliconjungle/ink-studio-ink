// Studio settings validation and host-side reference ownership.
import {numberValue} from './numeric-values.mjs';

export function materialBase(I,images){
  const record = value => value && [Object.prototype, null].includes(Object.getPrototypeOf(value));
  const edges = ['clamp', 'transparent', 'wrap', 'mirror'];
  const positiveInteger = (value, max) => typeof value==='number'&&I.integer(value,max);

  const keys = ['size', 'output', 'pixelSizeMm', 'pixelRatio', 'tiling', 'seed'];
  const own = Object.hasOwn;
  const positive = n => typeof n==='number'&&I.positive(n);
  const pair = (value, test) => Array.isArray(value) && value.length === 2 && test(value[0]) && test(value[1]);

  function fields(value, keys, label) {
    if (!record(value) || Object.keys(value).some(key => !keys.includes(key)))
      throw new TypeError('Invalid material base ' + label);
  }

  function resolve(source = {}, { seed: defaultSeed = 0 } = {}) {
    fields(source, keys, 'settings');
    const { size = {}, output = {}, pixelSizeMm = 1, pixelRatio = [1, 1], tiling = {}, seed = defaultSeed } = source;
    fields(size, ['width', 'height', 'lock'], 'output size');
    fields(output, ['format', 'bitDepth'], 'output format');
    fields(tiling, ['u', 'v'], 'tiling');
    const { width = 256, height = 256, lock = false } = size;
    const dimensions=typeof width==='number'&&typeof height==='number'&&typeof lock==='boolean'?
      I.dimensions(width,height,lock):[];
    if(!dimensions.length)
      throw new RangeError('Material base size exceeds the raster budget or has an invalid lock');
    const { format = 'png', bitDepth = format === 'png' ? 8 : undefined } = output;
    if (format === 'png' ? ![8, 16].includes(bitDepth) : format !== 'json' || bitDepth !== undefined)
      throw new TypeError('Material base output needs PNG at 8 or 16 bits, or JSON');
    if (!Number.isFinite(pixelSizeMm) || pixelSizeMm <= 0 || !Array.isArray(pixelRatio) || pixelRatio.length !== 2 ||
        !positiveInteger(pixelRatio[0], 65535) || !positiveInteger(pixelRatio[1], 65535))
      throw new RangeError('Material base needs positive millimeters and a positive integer X:Y pixel ratio');
    const { u = 'wrap', v = 'wrap' } = tiling;
    if (!edges.includes(u) || !edges.includes(v)) throw new TypeError('Invalid per-axis material base tiling');
    if (!Number.isSafeInteger(seed)) throw new TypeError('Material base seed must be a safe integer');

    const settings = { size: { width, height: dimensions[1], lock },
      output: { format, ...(bitDepth !== undefined && { bitDepth }) }, pixelSizeMm, pixelRatio: pixelRatio.slice(),
      tiling: { u, v }, seed };
    if (measure(settings).pixelsPerMeter.some(value => !positiveInteger(value, 0xffffffff)))
      throw new RangeError('Material base pixel pitch exceeds the supported physical density range');
    return settings;
  }

  function measure({ size, pixelSizeMm, pixelRatio }) {
    const result=I.measure(+size.width,+size.height,+pixelSizeMm,+pixelRatio[0],+pixelRatio[1]);
    return {pixelPitchMm:result.pixelPitchMm.map(numberValue),physicalSizeMm:result.physicalSizeMm.map(numberValue),
      pixelsPerMeter:result.pixelsPerMeter.map(numberValue)};
  }

  function checkRules(rules = {}) {
    fields(rules, keys, 'inheritance rules');
    for (const [key, rule] of Object.entries(rules)) {
      if (!record(rule) || !['absolute', 'parent', 'primary'].includes(rule.mode))
        throw new TypeError('Material base ' + key + ' needs absolute, parent or primary inheritance');
      fields(rule,I.allowed(key,rule.mode),key+' inheritance');
      if (own(rule, 'scale') && !(key === 'size' ? pair(rule.scale, positive) :
          key === 'pixelRatio' ? pair(rule.scale, n => positiveInteger(n, 65535)) : positive(rule.scale)) ||
          own(rule, 'lock') && typeof rule.lock !== 'boolean' ||
          own(rule, 'offset') && !Number.isSafeInteger(rule.offset))
        throw new RangeError('Invalid material base ' + key + ' adjustment');
    }
    return rules;
  }

  function checkContext(context = {}) {
    fields(context, ['parent', 'primary'], 'inheritance context');
    const result = {};
    for (const [mode, provider] of Object.entries(context)) {
      fields(provider, ['id', 'settings'], mode + ' provider');
      const { id, settings } = provider;
      if (typeof id !== 'string' || !id.trim() || id.length > 120 || !record(settings))
        throw new TypeError('Material base ' + mode + ' provider needs an ID and settings');
      const normalized = resolve(settings);
      result[mode] = { id, settings: Object.fromEntries(Object.keys(settings).map(key => [key, normalized[key]])) };
    }
    return result;
  }

  function ratioFromPitch([x,y]){
    const result=I.ratio(+x,+y);
    if(result.length)return result;
  }

  function adjust(key,value,rule){
    if(key==='size'){
      const [width,height]=I.adjusted_size(value.width,value.height,...(rule.scale??[1,1])).map(numberValue);
      return {width,height,lock:rule.lock??value.lock};
    }
    if(key==='pixelRatio'&&rule.scale)return I.adjusted_ratio(...value,...rule.scale);
    if(key==='pixelSizeMm')return numberValue(I.adjust(key,value,rule.scale??1));
    if(key==='seed')return numberValue(I.adjust(key,value,rule.offset??0));
    return value;
  }

  function inherit(source={},rules={},context={},{seed,seedOverride}={}){
    const local=resolve(source,{seed}),sources=checkContext(context),policies=checkRules(rules);
    const choices=I.inheritance(keys.map(k=>policies[k]?.mode??'absolute'),keys.map(k=>own(source,k)),
      seed!==undefined,seedOverride!==undefined);
    const provenance={},selections={};
    for(const {key,mode,kind} of choices){
      if(mode==='absolute'){
        selections[key]=kind==='run-override'?seedOverride:kind==='authored'?source[key]:local[key];
        provenance[key]={mode,source:{kind}};
        continue;
      }
      const provider=sources[mode];
      if(!provider||!own(provider.settings,key))
        throw new RangeError('Material base '+key+' needs a value from '+(provider?mode+' '+provider.id:'the '+mode));
      const from=provider.settings[key],{mode:_,...adjustment}=policies[key];
      selections[key]=adjust(key,from,policies[key]);
      provenance[key]={mode,source:{kind,id:provider.id},sourceValue:from,...(Object.keys(adjustment).length&&{adjustment})};
    }
    const base=resolve(selections);
    for(const key of keys)provenance[key].value=base[key];
    return {base,provenance};
  }

  function primaryImage(id, image) {
    if (!images.valid(image)) throw new TypeError('Material primary input ' + id + ' needs a typed image');
    const { width, height } = image.raster, { precision, pixelPitchMm, tiling } = image.descriptor;
    const bitDepth=I.depth(precision)||undefined;
    const output = bitDepth === undefined ? { format: 'json' } : { format: 'png', bitDepth };
    const ratio = pixelPitchMm && ratioFromPitch(pixelPitchMm);
    return { id, settings: { size: { width, height }, output, tiling,
      ...(pixelPitchMm && { pixelSizeMm: pixelPitchMm[0] }), ...(ratio && { pixelRatio: ratio }),
      ...(image.descriptor.materialSeed !== undefined && { seed: image.descriptor.materialSeed }) } };
  }

  function fit(source, settings) {
    const base = resolve(settings);
    const { width, height } = base.size;
    const { pixelPitchMm } = measure(base);
    if (!images.valid(source)) throw new TypeError('Material image output needs a typed image');
    const prior = source.descriptor;
    const descriptor = { ...prior, tiling: base.tiling, pixelPitchMm, materialSeed: base.seed };
    const [declare,resize]=I.fit_actions(prior.materialSeed===base.seed,prior.tiling.u===base.tiling.u,
      prior.tiling.v===base.tiling.v,!!prior.pixelPitchMm?.every((v,i)=>v===pixelPitchMm[i]),
      source.raster.width,source.raster.height,width,height);
    const prepared=declare?images.declare(source.raster,descriptor):source;
    return resize?images.resize(prepared,width,height):prepared;
  }

  const operations={
    inherit({settings,rules,context,primary,primaryId}){
      if(primary!==null&&Object.hasOwn(context,'primary'))
        throw new TypeError('Choose a primary image or a primary settings provider');
      const {base,provenance}=inherit(settings,rules,primary===null?context:{...context,primary:primaryImage(primaryId,primary)});
      return {value:base,provenance};
    },
    base({settings}){
      const value=resolve(settings),{width,height}=value.size;
      const {pixelPitchMm,physicalSizeMm}=measure(value);
      const [u,v]=I.samples(...physicalSizeMm);
      return {value,width,height,pixelPitchMm,physicalSizeMm,tiling:value.tiling,seed:value.seed,samples:{width,height,u,v}};
    },
    imageOutput:({source,settings})=>({value:fit(source,settings)})
  };
  return {resolve,measure,inherit,checkRules,checkContext,ratioFromPitch,primaryImage,fit,operations};
}
