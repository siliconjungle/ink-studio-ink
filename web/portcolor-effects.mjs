// Host buffers, options and callbacks from Studio art-effects.js.
import {numberValue} from './numeric-values.mjs';

export function effects(I){
  const strength=(rgb,p)=>numberValue(I.strength(rgb[p*3],rgb[p*3+1],rgb[p*3+2]));
  const packed=(rgb,p)=>I.pack(rgb[p*3],rgb[p*3+1],rgb[p*3+2]);
  function write(rgb,p,color){
    const [r,g,b]=I.rgb(color>>>0);
    rgb[p*3]=r;rgb[p*3+1]=g;rgb[p*3+2]=b;
  }

  function numeric(value, lo, hi, name, integer = false) {
    if (!Number.isFinite(value) || !I.bounded(value,lo,hi,integer))
      throw new RangeError(name + ' must be in [' + lo + ', ' + hi + ']');
    return value;
  }

  function colors(values, palette) {
    if (!Array.isArray(values) || !values.length || values.length > 64)
      throw new RangeError('Effect palettes need between one and 64 colors');
    return values.map(value => {
      if (typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value)) return parseInt(value.slice(1), 16);
      return palette[numeric(value, 0, palette.length - 1, 'Effect color index', true)];
    });
  }

  function timing(value) {
    return I.timing(numeric(value.rate ?? 0, 0, 240, 'Effect rate'),
      numeric(value.phase ?? 0, -1e6, 1e6, 'Effect phase'));
  }

  function paletteLayer(value, palette, fallback) {
    return { ...timing(value), colors: colors(value.colors || fallback, palette),
      threshold: numeric(value.threshold ?? .18, 0, 1, 'Emission threshold') };
  }

  function prepare(definition, palette) {
    if (!definition) return null;
    const options = definition === true ? { glow: true } : definition;
    if (typeof options !== 'object' || Array.isArray(options)) throw new TypeError('Expected art effects options');
    const { glow, heat, emitter, reflection, cycle, trail, smear } = options;
    if (![glow, heat, emitter, reflection, cycle, trail, smear].some(Boolean)) return null;
    const halo = glow && {
      ...paletteLayer(glow, palette, ['#683327', '#aa6743']),
      radius: numeric(glow.radius ?? 2, 1, 6, 'Glow radius', true),
      bands: numeric(glow.bands ?? 2, 1, 2, 'Glow bands', true),
      depthBias: numeric(glow.depthBias ?? .06, 0, 100, 'Glow depth bias')
    };
    const haze = heat && {
      ...timing({ rate: heat.rate ?? 4, phase: heat.phase }),
      radius: numeric(heat.radius ?? 6, 1, 12, 'Heat radius', true),
      up: numeric(heat.up ?? 4, 0, 24, 'Heat rise', true),
      pixels: numeric(heat.pixels ?? 1, 1, 4, 'Heat displacement', true),
      threshold: numeric(heat.threshold ?? .18, 0, 1, 'Heat emission threshold'),
      depthBias: numeric(heat.depthBias ?? .06, 0, 100, 'Heat depth bias')
    };
    const feedback = (value, defaults) => value && {
      ...paletteLayer(value, palette, defaults),
      frames: numeric(value.frames ?? 4, 1, 24, 'Feedback frames', true),
      duration: numeric(value.duration ?? .4, .001, 5, 'Feedback duration'),
      steps: numeric(value.steps ?? 4, 1, 12, 'Smear steps', true),
      reach: numeric(value.reach ?? 16, 1, 64, 'Smear reach', true),
      depthBias: numeric(value.depthBias ?? .08, 0, 100, 'Feedback depth bias')
    };
    const cycles = cycle ? (Array.isArray(cycle) ? cycle : [cycle]).map(rule => ({
      ...timing({ rate: rule.rate ?? 6, phase: rule.phase }),
      colors: colors(rule.colors, palette),
      material: rule.material === undefined ? null : String(rule.material)
    })) : [];
    return { halo, haze, cycles, emitter: emitter && paletteLayer(emitter, palette, ['#ecad60', '#fff2c7']),
      reflection: reflection && paletteLayer(reflection, palette, ['#895b54', '#e0b579']),
      trail: feedback(trail, ['#32243a', '#74395a']), smear: feedback(smear, ['#724563', '#de8c78']) };
  }

  const phase=(layer,time)=>numberValue(I.tick(layer.rate,layer.phase,+time));
  const ranked=(layer,value,time)=>layer.colors[numberValue(I.rank(value,+time,layer.rate,layer.phase,layer.colors.length))];

  function history({frames=12}={}){
    numeric(frames,1,24,'History frames',true);
    let items=[];
    return {
      push(frame){
        const last=items.at(-1);
        const same=!!last&&frame.w===last.w&&frame.h===last.h&&frame.world===last.world;
        const [start,end]=I.push_range(items.length,frames,same,+(last?.time),+frame.time);
        items=items.slice(start,end);
        items.push(frame);
      },
      previous(time,w,h,world){
        return I.previous(items.map(f=>+f.time),items.map(f=>f.w===w&&f.h===h&&f.world===world),+time).map(i=>items[i]);
      },
      clear(){items=[];}
    };
  }

  function walkSources(passes, threshold, visit) {
    const { w, h, emission, emissionDepth } = passes;
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
      const p = y * w + x, intensity = strength(emission, p);
      if (I.active(intensity,threshold,+emissionDepth[p])) visit(x, y, intensity, emissionDepth[p], p);
    }
  }

  function sourceSpread(passes, layer, up = 0, sourceAllowed) {
    const { w, h, depth } = passes, radius = layer.radius;
    const scores = new Float32Array(w * h);
    const sourceDepth = new Float32Array(w * h).fill(Infinity);
    const rings = new Uint8Array(w * h);
    walkSources(passes, layer.threshold, (x, y, intensity, z, p) => {
      if (sourceAllowed && !sourceAllowed(p)) return;
      const points=I.spread(x,y,w,h,radius,up,intensity);
      for(let i=0;i<points.length;i+=3){
        const p=points[i],score=points[i+1];
        if(!I.closer(depth[p],layer.depthBias,z,score,scores[p]))continue;
        scores[p]=score;
        sourceDepth[p]=z;
        rings[p]=points[i+2];
      }
    });
    return { scores, sourceDepth, rings };
  }

  function apply(frame, passes, settings, time, context = {}) {
    const { w, h, rgb, alpha } = frame, { depth, emission, emissionDepth, materialId, materials } = passes;
    const { halo, haze, emitter, cycles, trail, smear } = settings;
    const size = w * h, mask = new Uint8Array(size);
    const earlier = context.history && (trail || smear) ? context.history.previous(time, w, h, context.world) : [];
    const shifts=cycles.map(rule=>phase(rule,time));
    const actions=I.schedule({
      trail:trail?.frames??0,trailDuration:trail?.duration??1,
      smear:smear?.frames??0,smearDuration:smear?.duration??1,
      haze:!!haze,halo:!!halo,emitter:!!emitter,cycles:shifts
    },earlier.map(f=>f.time),time);
    const visible=(trail||smear)&&new Float32Array(size);
    function put(x,y,z,value,layer,age,tag){
      const p=I.pixel(x,y,w,h);
      if(p<0)return;
      const weight=I.feedback(strength(emission,p),depth[p],layer.depthBias,z,value,age,visible[p]);
      if(!weight)return;
      visible[p]=weight;
      mask[p]=tag;
      if(alpha)alpha[p]=I.alpha(alpha[p],weight);
      write(rgb,p,ranked(layer,weight,time));
    }
    // The Ink schedule owns layer order, frame selection and feedback lifetime.
    // The host dispatches visits against mutable typed arrays and callbacks.
    for(const {kind,index,age,mask:tag} of actions)switch(kind){
      case 'trail':
        walkSources(earlier[index].passes,trail.threshold,(x,y,v,z)=>put(x,y,z,v,trail,age,tag));
        break;
      case 'smear':
        walkSources(passes,smear.threshold,(x,y,v,z,p)=>{
          const dx=passes.emissionMotion?.[p*2]||0,dy=passes.emissionMotion?.[p*2+1]||0;
          const path=I.smear(x,y,dx,dy,smear.reach,smear.steps,age);
          for(let i=0;i<path.length;i+=3)put(path[i],path[i+1],z,v,smear,path[i+2],tag);
        });
        break;
      case 'capture':
        context.history?.push({time,w,h,passes:{w,h,emission,emissionDepth},
          motionReference:context.motionReference,world:context.world});
        break;
      case 'haze': {
        const spread=sourceSpread(passes,haze,haze.up),source=rgb.slice(),tick=phase(haze,time);
        for(let p=0;p<size;p++){
          const q=I.haze_source(p,w,spread.scores[p],strength(emission,p),haze.threshold,tick,haze.pixels);
          if(q<0||!I.closer(depth[q],haze.depthBias,spread.sourceDepth[p],1,0))continue;
          write(rgb,p,packed(source,q));
          mask[p]=tag;
        }
        break;
      }
      case 'halo': {
        const spread=sourceSpread(passes,halo,0,context.haloSource);
        for(let p=0;p<size;p++){
          const level=I.halo_level(spread.scores[p],strength(emission,p),halo.threshold,spread.rings[p],halo.bands,halo.radius);
          if(level<0)continue;
          write(rgb,p,ranked(halo,level,time));
          if(alpha)alpha[p]=I.glow(alpha[p],level);
          mask[p]=tag;
        }
        break;
      }
      case 'emitter':
        walkSources(passes,emitter.threshold,(x,y,amount,z,p)=>{
          write(rgb,p,ranked(emitter,amount,time));
          mask[p]=tag;
        });
        break;
      case 'cycle': {
        const rule=cycles[index];
        for(let p=0;p<size;p++){
          const actual=rule.material===null||mask[p]?'':String(materials[materialId[p]]??materialId[p]);
          const slot=I.cycle_index(mask[p],rule.material!==null,rule.material??'',actual,packed(rgb,p),rule.colors,shifts[index]);
          if(slot<0)continue;
          write(rgb,p,rule.colors[slot]);
          mask[p]=tag;
        }
        break;
      }
    }
    return paletteUse({ ...frame, effectsMask: mask }, context.palette);
  }

  function paletteUse(frame,fallback){
    const palette=new Map();
    for(const color of Array.from(frame.palette??fallback))if(!palette.has(color))palette.set(color,palette.size);
    const counts=[];
    // Intern only the distinct keys in each chunk. This avoids copying the
    // complete palette across the ABI for every block of a high-color image.
    const size=frame.w*frame.h;
    for(let start=0;start<size;start+=2048){
      const ids=new Map(),slots=[];
      for(let p=start;p<Math.min(size,start+2048);p++){
        const color=packed(frame.rgb,p);
        if(!ids.has(color))ids.set(color,ids.size);
        slots.push(ids.get(color));
      }
      const destinations=[];
      for(const color of ids.keys()){
        if(!palette.has(color))palette.set(color,palette.size);
        destinations.push(palette.get(color));
      }
      const totals=I.count_slots(slots,destinations.map(i=>counts[i]??0));
      destinations.forEach((id,i)=>{counts[id]=totals[i];});
    }
    const use=new Uint32Array(palette.size);
    use.set(counts);
    return {...frame,palette:Array.from(palette.keys()),use};
  }

  function tintReflection(rgb,coverage,emission,w,h,layer,time){
    for(let p=0;p<w*h;p++){
      const amount=strength(emission,p);
      if(amount<=layer.threshold)continue;
      const q=I.reflect_index(p,w,h);
      const result=I.tint(ranked(layer,amount,time)>>>0,coverage[q]);
      for(let k=0;k<3;k++)rgb[q*3+k]=numberValue(result[k]);
    }
  }
  return {prepare,apply,history,paletteUse,tintReflection};
}
