// Keep mutable renderer counters, callback order and active object identity
// at the host boundary. Ink computes the optical state at each interval.
import {point as p,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const zero={x:0,y:0,z:0};
const flashColor=v=>({x:v?.[0]??0,y:v?.[1]??0,z:v?.[2]??0});
function write(out,value){out[0]=numberValue(value.x);out[1]=numberValue(value.y);out[2]=numberValue(value.z);}
export function integration(I,addLocal){
  function mediumColor(volume, density) {
    const { ramp, rgb } = volume;
    if (!ramp) return rgb;
    return ramp[I.ramp(density,ramp.length)];
  }

  function illuminate(volume, output, x, y, z, direction, media, visibility) {
    const { ambient, sun, shadow } = media;
    output.fill(ambient);
    if (sun && sun.intensity && visibility && (!shadow || !shadow(x, y, z, sun.direction, sun.distance))) {
      const amount=I.sun(sun.intensity,visibility,volume.anisotropy,p(direction),p(sun.direction));
      write(output,I.add(p(output),amount,p(sun.rgb)));
    }
    addLocal(media, x, y, z, output, direction, volume.anisotropy);
  }

  function integrate(segments, origin, direction, stop, result, options = {}) {
    const { time = 0, media, maxSteps = 64, stepScale = 1, jitter = .5, skip = true, cloudShadow, flash, exposure, cutouts, counters, scatteringStats, extinctionOnly = false } = options;
    const active = new Set(), rgb = [0, 0, 0], light = [1, 1, 1], tint = [0, 0, 0];
    const scatteringStride = extinctionOnly ? 1 : options.scatteringStride ?? 1;
    let random = options.scatteringSeed || 1;
    result[0] = result[1] = result[2] = 0;
    result[3] = 1;
    let last = 0;
    const position=t=>xyz(I.position(p(origin),p(direction),t));
    const cloudVisibility=t=>cloudShadow(...position(t));
    function blend(density,length,gain=1){
      if(density<=0)return;
      const next=I.integrate(p(result),result[3],p(rgb),density,length,options?.fogScale??1,gain,!!extinctionOnly);
      if(!extinctionOnly)write(result,next.rgb);
      result[3]=numberValue(next.trans);
    }
    const entry = segments[0]?.[0] ?? 0;
    const bounds=I.bounds(entry,+stop,+(segments.at(-1)?.[0]??stop),maxSteps,options.depthOffset??0,options.axial??1);
    const exit=numberValue(bounds.exit);
    const cutRay=exit>entry ? cutouts?.fog?.ray(origin,direction,entry,exit) : null;
    const exposureLength=exposure?.fogDistance && ((a,b)=>exposure.fogDistance(origin,direction,a,b));
    const effectiveLength = cutRay ? (a,b) => cutRay.distance(a,b,exposureLength) : exposureLength;
    const depthZero=numberValue(bounds.zero);
    function paletteColor(volume, color, depth, altitude) {
      const field = volume.paletteField;
      return field ? field.apply(field.source === 'altitude' ? altitude : numberValue(I.paletteDepth(depth,depthZero)), color, tint) : color;
    }
    function fieldColor(volume, bandColor, value, depth, x, y, z, visibility, gain, strike) {
      const base = paletteColor(volume, bandColor ?? mediumColor(volume, value), depth, y);
      if (volume.lit && media) {
        if (scatteringStats) scatteringStats.lightingSamples++;
        illuminate(volume, light, x, y, z, direction, media, visibility * (exposure?.light?.(x, y, z) ?? 1));
      } else light.fill(volume.lit ? gain : 1);
      write(light,I.color(p(base),p(light),p(volume.emissiveRgb),volume.emissiveGain,flashColor(strike),!!volume.lit));
    }
    const rateFloor=numberValue(bounds.rate);
    const hasField = segments.some(([, volume]) => volume.type === 'field' || volume.lit || volume.densityField || volume.depthBand?.sample);
    // Intermediate writes into lower precision buffers round after each
    // segment, so keep those buffers and sampling callbacks on the step path.
    if(!hasField&&!flash&&!cloudShadow&&!effectiveLength&&(Array.isArray(result)||result instanceof Float64Array)
        && !segments.some(([,v])=>v.paletteField||(!extinctionOnly&&!v.rgb))){
      const ids=new Map();
      const events=segments.map(([at,v,sign])=>{
        if(!ids.has(v))ids.set(v,ids.size);
        return {at,id:ids.get(v),enter:sign>0,density:v.density,rgb:extinctionOnly?zero:p(v.rgb)};
      });
      const ray=I.analyticRay(events,options.fogScale??1,!!extinctionOnly);
      if(counters&&ray.segments)counters.analyticSegments+=ray.segments;
      write(result,ray.rgb);
      result[3]=numberValue(ray.trans);
      return result;
    }
    for (const [end, volume, sign] of segments) {
      if (hasField && result[3] < .001) break;
      if (active.size && end > last) {
        const volumes=[...active];
        const controls=volumes.map(v=>({
          step:v.type==='field'||v.lit||v.paletteField?+v.step:Infinity,
          density:v.densityField?+v.densityField.step:Infinity,
          band:v.depthBand?.sample?+v.depthBand.step:Infinity,field:v.type==='field',skip:!!v.field?.skip
        }));
        const plan=I.schedule(controls,flash?flash.step*stepScale:Infinity,stepScale,rateFloor,scatteringStride,!cloudShadow&&!flash,!!skip);
        if(plan.analytic){
          const constant=I.constant(volumes.map(v=>({density:v.density,rgb:extinctionOnly?zero:p(v.rgb)})));
          const density=numberValue(constant.density);
          write(rgb,constant.rgb);
          if (counters) counters.analyticSegments++;
          if (cloudShadow) {
            // Sample the changing light along the segment while keeping analytic extinction.
            for(const slice of I.shadows(last,end)){
              const length=effectiveLength?.(slice.start,slice.end)??slice.step;
              blend(density,length,extinctionOnly?1:I.dim(cloudVisibility(slice.mid)));
            }
          } else blend(density, effectiveLength?.(last,end) ?? end-last);
        } else {
          const step=numberValue(plan.step),stochastic=plan.stochastic;
          let weight = 0, count = 0, pickedDepth, pickedValue, pickedColor;
          const gaps=plan.gaps?new Array(volumes.length):null;
          let mask;
          for (let t = last; t < end && (!hasField || result[3] >= .001);) {
            const {distance,depth,stop:stalled}=I.interval(t,end,step,jitter);
            if(stalled)break;
            if (counters) counters.marchSteps++;
            if (scatteringStats) scatteringStats.marchSteps++;
            if (gaps) {
              // Check occupancy before evaluating lighting, exposure, or cutout samplers.
              const [x,y,z]=position(t);
              for (let i=0;i<volumes.length;i++) {
                const v = volumes[i];
                let gap = 0;
                if (v.type === 'field' && v.field.skip) {
                  if (counters) counters.skipTests++;
                  gap = v.field.skip(x,y,z,direction,time);
                }
                gaps[i]=+gap;
              }
              const occupancy=I.occupancy(gaps,distance,end-t,step);
              mask=occupancy.mask;
              if(occupancy.jump){
                if(counters)counters.skippedSteps+=occupancy.count;
                t+=occupancy.jump;
                continue;
              }
            }
            const [x,y,z]=position(depth);
            const visibility = extinctionOnly || stochastic ? 1 : cloudShadow?.(x, y, z) ?? 1;
            const gain = I.dim(visibility);
            const strike = !extinctionOnly && !stochastic && flash?.light(x, y, z);
            const mist=numberValue(I.mist(exposure?.fog?.(x,y,z)??1,!!cutRay,
              cutRay?cutRay.distance(t,t+distance):0,distance));
            let density = 0;
            rgb.fill(0);
            for (let i=0;i<volumes.length;i++) {
              if(mask?.[i])continue;
              const v = volumes[i];
              if (counters && (v.densityField || v.depthBand?.sample)) counters.densitySamples++;
              const localDensity = I.local(v.density,v.densityField?.sample(x,z)??1,v.depthBand?.sample?.(x,y,z,options)??1,mist);
              if (v.type !== 'field') {
                density += localDensity;
                if (extinctionOnly) continue;
                if (v.lit && media) {
                  if (scatteringStats) scatteringStats.lightingSamples++;
                  illuminate(v,light,x,y,z,direction,media,visibility);
                } else light.fill(gain);
                const base = paletteColor(v, v.rgb, depth, y);
                write(rgb,I.add(p(rgb),localDensity,I.color(p(base),p(light),zero,0,flashColor(strike),true)));
                continue;
              }
              if (counters) counters.densitySamples++;
              if (scatteringStats) scatteringStats.fieldSamples++;
              const value = v.field.sample(x, y, z, time, options);
              const band = v.bands?.sample(value);
              const extinction = (v.bands ? band?.at ?? 0 : value) * localDensity;
              if (!extinction) continue;
              density += extinction;
              if (extinctionOnly) continue;
              if (stochastic) {
                if (extinction <= 0) continue;
                // Keep the dense extinction march. Replace each group of scattering
                // evaluations with one draw proportional to visible opacity (T * alpha).
                const draw=I.draw(random,weight,result[3],extinction,distance,options.fogScale??1);
                weight=draw.weight;
                result[3]=draw.trans;
                random=draw.seed;
                if(draw.pick){
                  pickedDepth = depth;
                  pickedValue = value;
                  pickedColor = band?.rgb;
                }
                count++;
              } else {
                fieldColor(v, band?.rgb, value, depth, x, y, z, visibility, gain, strike);
                write(rgb,I.add(p(rgb),extinction,p(light)));
              }
            }
            if (stochastic) {
              if (count === scatteringStride) {
                flushScattering();
                weight = count = 0;
              }
            } else blend(density, distance);
            t += distance;
          }
          if (stochastic) flushScattering();
          function flushScattering() {
            if (!weight) return;
            fieldColor(volumes[0], pickedColor, pickedValue, pickedDepth,
              ...position(pickedDepth),1,1);
            write(result,I.add(p(result),weight,p(light)));
          }
        }
      }
      if (sign > 0) active.add(volume);
      else active.delete(volume);
      last = end;
    }
    return result;
  }

  return integrate;
}
