// Host validation, output identity and callbacks from Studio art-direction.js.
import {numberValue} from './numeric-values.mjs';

function write(values,out){
  for(let i=0;i<values.length;i++)out[i]=numberValue(values[i]);
  return out;
}

function direction(I){
  const motionChannels = ['foliage','cloth','rain','water','emissive'];
  const clockChannels = ['scene','environment',...motionChannels];
  const number = (x, min, max, name) => {
    if (!Number.isFinite(x) || x < min || x > max) throw new RangeError(name + ' is out of range');
    return x;
  };
  const record = (value, keys, name) => {
    if (!value || ![Object.prototype, null].includes(Object.getPrototypeOf(value)) ||
        Object.keys(value).some(key => !keys.includes(key))) throw new TypeError('Invalid ' + name + ' settings');
    return value;
  };

  function prepare(authored, override) {
    const source = override === true ? authored : override ?? authored;
    if (source == null || source === false) return null;
    const raw = typeof source === 'string' ? { preset: source } :
      record(source, ['preset','cloudEdge','atmosphereBands','foreground','cadence','windResponse'],'art direction');
    const { preset } = raw;
    const values=preset===undefined?[]:I.defaults(String(preset));
    if(preset!==undefined&&!values.length)throw new TypeError('Unknown art-direction preset '+preset);
    const [cloudEdgeDefault,atmosphereBands,contrastDefault,pivotDefault,scene,environment]=values;
    const base=values.length?{cloudEdge:cloudEdgeDefault,atmosphereBands,
      foreground:{contrast:contrastDefault,pivot:pivotDefault},cadence:{scene,environment}}:{};
    const hardness = number(raw.cloudEdge ?? base.cloudEdge ?? .5, 0, 1, 'Cloud edge hardness');
    const count = raw.atmosphereBands ?? base.atmosphereBands ?? 0;
    if (!Number.isInteger(count) || (count !== 0 && (count < 2 || count > 64)))
      throw new RangeError('Atmosphere bands need zero or an integer from 2 to 64');
    const fg = raw.foreground === false ? {} : { ...base.foreground,
      ...record(raw.foreground ?? {}, ['contrast','pivot','near','far'], 'foreground') };
    const contrast = number(fg.contrast ?? 1, 0, 4, 'Foreground contrast');
    const pivot = number(fg.pivot ?? .5, 0, 1, 'Foreground contrast pivot');
    const near = number(fg.near ?? 10, 0, 1e6, 'Foreground near distance');
    const far = number(fg.far ?? 31, near, 1e6, 'Foreground far distance');
    if (far <= near) throw new RangeError('Foreground far must exceed near');
    const authoredCadence = { ...base.cadence, ...record(raw.cadence ?? {}, clockChannels, 'motion cadence') };
    const cadence = Object.fromEntries(clockChannels.filter(key => key in authoredCadence || !motionChannels.includes(key))
      .map(key => [key, number(key in authoredCadence ? authoredCadence[key] : 0, 0, 240, key[0].toUpperCase()+key.slice(1)+' cadence')]));
    const response = record(raw.windResponse ?? {}, ['water','emissive'], 'motion wind response');
    const windResponse = Object.freeze({
      water: number(response.water ?? 0, 0, 1, 'Water wind response'),
      emissive: number(response.emissive ?? 0, 0, 1, 'Emissive wind response')
    });
    const cloudEdge=hardness===.5?null:opacity=>numberValue(I.edge(+opacity,hardness));
    const bands=count?value=>numberValue(I.band(+value,count)):null;
    function foreground(depth,r,g,b,out){
      return write(I.foreground(depth,r,g,b,near,far,contrast,pivot),out);
    }
    return Object.freeze({cloudEdge,bands,atmosphereBands:count,cloudHardness:hardness,
      foreground:contrast===1?null:foreground,cadence:Object.freeze(cadence),
      sceneCadence:Object.hasOwn(authoredCadence,'scene'),windResponse});
  }

  function gradeContrast(r,g,b,amount,pivot,out,bias=0){
    return write(I.grade(r,g,b,+amount,+pivot,+bias),out);
  }
  function time(settings,seconds,channel='scene'){
    const rate=settings?.cadence[channel];
    return rate?numberValue(I.tick(seconds,rate)):seconds;
  }
  function motion(settings,seconds,skySeconds=seconds,legacyScene=time(settings,seconds)){
    const rates=motionChannels.map(k=>settings?.cadence[k]===undefined?NaN:settings.cadence[k]);
    const [scene,environment,foliage,cloth,rain,falling,water,emissive]=
      I.motion(seconds,skySeconds,legacyScene,settings?.cadence.environment??0,...rates).map(numberValue);
    return {scene,environment,foliage,cloth,rain,falling,water,emissive};
  }
  function remapOpacity(sample,curve){
    const opacity=numberValue(I.opacity(+sample[3]));
    if(!(opacity>0))return sample;
    const mapped=curve(opacity);
    return write(I.remap(sample[0],sample[1],sample[2],opacity,+mapped),sample);
  }
  return {prepare,gradeContrast,time,motion,remapOpacity};
}

function passes(I,{channels,surfaceKinds}){
  const surface=Object.freeze(I.surface());
  const ownsSurface=(alpha,writesDepth,depth,nearest)=>writesDepth&&I.owns(+alpha,true,+depth,+nearest);
  const needsPartMotion=selected=>I.part(selected.filter(value=>typeof value==='string'));
  function select(request) {
    if (!request) return [];
    if (request === true) return surface;
    if (!Array.isArray(request) || request.some(channel => !['environment', 'part-motion', 'strands', 'opaque-surface', 'depth-proxy'].includes(channel) && !channels.includes(channel)))
      throw new RangeError('Unknown art pass. Available passes: ' + channels.join(', '));
    // ABI conversion skips sparse holes, as the original flatMap does.
    // Remove duplicate requests before expanding groups to bound the input.
    return I.select([...new Set(request.filter(key=>typeof key==='string'))]);
  }
  function subset(passes, selected) {
    const output = { w: passes.w, h: passes.h };
    for (const channel of selected) output[channel] = passes[channel];
    const keys=selected.filter(key=>typeof key==='string'),populated=keys.filter(key=>output[key]);
    for(const channel of I.validation_keys(populated))
      if(passes[channel+'Valid'])output[channel+'Valid']=passes[channel+'Valid'];
    for(const name of I.metadata(keys,populated))
      output[name]=name==='surfaceKinds'?surfaceKinds:passes[name];
    return output;
  }
  function pick(passes,x,y) {
    if (!passes?.depth || !passes.surfaceKind || !passes.position)
      throw new TypeError('Surface picking needs the opaque-surface art passes');
    const {w,h,depth}=passes;
    if (!Number.isSafeInteger(x) || !Number.isSafeInteger(y)) return null;
    const p=I.pick(x,y,w,h);
    if (p<0||!Number.isFinite(depth[p])) return null;
    const tuple = (array,n) => array && Array.from(array.subarray(...I.tuple(p,n)));
    return { kind:surfaceKinds[passes.surfaceKind[p]], depth:depth[p],
      object:passes.objects?.[passes.objectId?.[p]] ?? null, material:passes.materials?.[passes.materialId?.[p]] ?? null,
      ...(passes.partId && {part:passes.parts?.[passes.partId[p]]?.part ?? null}),
      coverage:passes.surfaceCoverage?.[p], position:tuple(passes.position,3), restPosition:tuple(passes.objectPosition,3),
      geometricNormal:tuple(passes.geometricNormal,3), shadingNormal:tuple(passes.shadingNormal,3),
      uv:passes.surfaceUVValid?.[p] ? tuple(passes.surfaceUV,2) : null };
  }

  return {select,subset,pick,ownsSurface,needsPartMotion};
}

export function installArt({ink,provide,original}){
  const I=ink('portcolor_art');
  for(const [name,fn] of Object.entries(direction(I)))provide('ArtDirection.'+name,fn);
  for(const [name,fn] of Object.entries(passes(I,original('ArtPasses'))))provide('ArtPasses.'+name,fn);
}
