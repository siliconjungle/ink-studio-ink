import {art,effects,recipes} from './portpixel-assets.mjs';

const record=value=>value&&Object.getPrototypeOf(value)===Object.prototype;
const sources=Object.fromEntries(art.map(({id,source})=>[id,source]));
export function installPresets({ink,provide}){
  const I=ink('portpixel_presets');
  let metadata;
  const clips=()=>metadata??=I.catalog(art.map(({id,label,source})=>({
    id,label,width:source.width,height:source.height,roles:source.swatchRoles,
    durations:source.frames.map(f=>f.duration)
  })));
  function catalog(){return structuredClone({clips:clips(),presets:effects});}
  function clip(name,{swatches}={}){
    if(!Object.hasOwn(sources,name))throw new RangeError('Unknown pixel stamp clip: '+name);
    const source=sources[name],roles=source.swatchRoles;
    if(swatches!==undefined&&(!record(swatches)||Object.keys(swatches).some(k=>!roles.includes(k))))
      throw new TypeError('Pixel stamp '+name+' swatches need roles from '+roles.join(', '));
    const keys=Object.getOwnPropertyNames(swatches??{});
    const selected=I.swatches(roles,keys);
    const result=structuredClone(source);
    result.palette=result.palette.map((color,i)=>selected[i]<keys.length?structuredClone(swatches[keys[selected[i]]]):color);
    return result;
  }

  function preset(name, options = {}) {
    if (!Object.hasOwn(recipes,name)) throw new RangeError('Unknown pixel stamp preset: '+name);
    if (!record(options) || Object.keys(options).some(key=>
      !['at','variant','start','period','phase','swatches','offset','opacity','depth','objectId','materialId','keepSwatches'].includes(key)))
      throw new TypeError('Pixel stamp preset needs placement, timing and optional swatches');
    const variants = recipes[name];
    const { at, variant=Object.keys(variants)[0], start=0, phase=0, swatches, offset=[0,0],
      period:repeat,opacity,depth,objectId,materialId,keepSwatches=true } = options;
    if (!Object.hasOwn(variants,variant)) throw new RangeError('Unknown pixel stamp '+name+' variant: '+variant);
    if ((typeof at!=='function' && (!Array.isArray(at) || at.length!==3 || !Array.from(at).every(Number.isFinite))) ||
        !Number.isFinite(start) || !Number.isFinite(phase) || !Array.isArray(offset) || offset.length!==2 ||
        !Array.from(offset).every(value=>Number.isInteger(value)&&Math.abs(value)<=65500))
      throw new RangeError('Pixel stamp presets need an anchor, finite timing and an integer offset');
    const parts=variants[variant].map(([id,delay,keys=[]])=>({id,delay,keys}));
    const plan=I.preset(String(name),String(variant),parts,clips(),start,Number.isFinite(repeat)?repeat:0,repeat!==undefined,...offset);
    if(!plan.valid)throw new RangeError('Pixel stamp preset period must cover the whole effect');
    return plan.cues.map(cue=>({
      stamp:clip(cue.id,{swatches}),at:typeof at==='function'?at:at.slice(),nativePixels:true,keepSwatches,
      cue:{start:cue.start,...(plan.repeat&&{period:plan.period})},phase,offsets:cue.offsets,
      ...(opacity!==undefined&&{opacity}),...(depth!==undefined&&{depth}),
      ...(objectId!==undefined&&{objectId}),...(materialId!==undefined&&{materialId})
    }));
  }
  for(const [name,fn] of Object.entries({catalog,clip,preset}))provide('KIT.pixelStamps.'+name,fn);
}
