import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {cloudDetail} from './portsky-detail.mjs';

function recipes(I){
  const presets = {
    cirrus: { height:27, thickness:.95, scale:15, stretch:6.5, heading:-.22, coverage:.33,
      edgeBreakup:.56, velocity:[1.3,.34], color:'#9fb8d4', opacity:.63,
      lighting:{ color:'#fff2dc', ambient:.38, strength:.56, rim:.32 } },
    'coastal-stratus': { height:8.2, thickness:1.6, scale:22, stretch:2.8, heading:.14, coverage:.65,
      edgeBreakup:.25, velocity:[.64,.38], color:'#8193a8', opacity:.9,
      lighting:{ color:'#d9e4ee', ambient:.25, strength:.48, rim:.14 } },
    cumulus: { height:13, thickness:7.8, steps:28, scale:20, stretch:1, heading:0, coverage:.48,
      edgeBreakup:.48, velocity:[.44,.31], color:'#8095bc', opacity:.98,
      lighting:{ color:'#fff6e4', ambient:.32, strength:.78, rim:.37 } },
    'storm-front': { height:11, thickness:7.4, steps:20, scale:28, stretch:2.65, heading:.12, coverage:.69,
      edgeBreakup:.67, velocity:[1.12,.24], color:'#29334e', opacity:1,
      lighting:{ color:'#a6aabd', ambient:.10, strength:.52, rim:.29 } }
  };
  const bounded = (value,min,max,label) => {
    if (!Number.isFinite(value) || value<min || value>max) throw new RangeError('Cloud recipe ' + label + ' is out of range');
    return value;
  };
  function resolve(descriptor) {
    const { recipe, seed=1, bounds={ min:[-160,-160], max:[160,160] }, resolution=[192,192],
      shape={}, repeat=false } = descriptor;
    if (typeof recipe!=='string' || !Object.hasOwn(presets,recipe)) throw new RangeError('Unknown cloud recipe: ' + recipe);
    if (!Number.isSafeInteger(seed) || seed < -0x80000000 || seed > 0x7fffffff) throw new RangeError('Cloud recipe seed must be a signed 32-bit integer');
    if (!shape || Object.getPrototypeOf(shape)!==Object.prototype ||
        Object.keys(shape).some(key => !['scale','stretch','heading','center'].includes(key)))
      throw new TypeError('Cloud recipe shape needs scale, stretch, heading or center');
    const d=presets[recipe], min=bounds?.min, max=bounds?.max;
    if (![min,max].every(p=>Array.isArray(p)&&p.length===2&&Array.from(p).every(Number.isFinite)))
      throw new TypeError('Cloud recipe bounds need finite XZ vectors');
    const { coverage=d.coverage, edgeBreakup=d.edgeBreakup, height=d.height, thickness=d.thickness,
      opacity=d.opacity, color=d.color, velocity=d.velocity, visible, steps=d.steps } = descriptor;
    const { scale=d.scale, stretch=d.stretch, heading=d.heading,
      center=min.map((n,i)=>I.midpoint(n,max[i])) } = shape;
    const lighting = descriptor.lighting === false ? false : { ...d.lighting, ...descriptor.lighting };
    if (descriptor.lighting !== undefined && descriptor.lighting !== false &&
        (!descriptor.lighting || Object.getPrototypeOf(descriptor.lighting)!==Object.prototype))
      throw new TypeError('Cloud recipe lighting must be an object or false');
    if (!Array.isArray(center)||center.length!==2||!Array.from(center).every(Number.isFinite))
      throw new TypeError('Cloud recipe center needs finite XZ coordinates');
    bounded(scale,.01,1e6,'shape scale');
    bounded(stretch,.05,100,'shape stretch');
    bounded(heading,-1e6,1e6,'shape heading');
    bounded(coverage,0,1,'coverage');
    bounded(edgeBreakup,0,1,'edge breakup');
    const params={kind:recipe,seed,cx:center[0],cz:center[1],scale,stretch,heading,coverage,breakup:edgeBreakup};
    return {bounds,resolution,params,repeat,height,thickness,opacity,color,velocity,visible,steps,lighting};
  }
  return {resolve};
}

export function clouds(I,load){
  const recipeSource=recipes(I),detail=cloudDetail(I);
  const volume={bounded:(...args)=>load('VolumeField.bounded')(...args),sparse:(...args)=>load('VolumeField.sparse')(...args)};
  function resolve(source) {
    if (typeof source?.sample==='function') {
      load('VolumeField.bounds')(source.bounds);
      return source;
    }
    switch (source?.type) {
      case 'path': return load('KIT.procedural.density.fromPath')(source);
      case 'sdf': return load('VolumeField.fromSdf')({ ...source, bounds:source.bounds??source.field?.bounds });
      case 'terrain': return load('KIT.procedural.density.fromTerrain')(source);
      default: throw new TypeError('Shaped density needs a bounded field, path, SDF or terrain');
    }

  }
  const brand = Symbol.for('ink-studio.cloud-field');
  const namedFields = new Map();
  const record = (value, name) => {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype) throw new TypeError(name + ' needs an object');
    return value;
  };
  const vector = (value, size, name) => {
    if (!Array.isArray(value) || value.length !== size || !Array.from(value).every(Number.isFinite))
      throw new TypeError(name + ' needs ' + size + ' finite numbers');
    return value.slice();
  };
  const number = (value, lo, hi, name) => {
    if (!Number.isFinite(value) || value < lo || value > hi) throw new RangeError(name + ' is out of range');
    return value;
  };
  const colorRGB = (color, label) => {
    if (typeof color !== 'string' || !/^#[0-9a-f]{6}$/i.test(color)) throw new TypeError(label + ' needs #rrggbb');
    return [1,3,5].map(i => I.ratio(parseInt(color.slice(i,i+2),16),255));
  };
  function prepareLight(lighting) {
    if (!lighting) return null;
    const value = record(lighting,'Cloud lighting');
    if (Object.keys(value).some(key=>!['color','ambient','strength','rim','direction'].includes(key)))
      throw new RangeError('Unknown cloud lighting setting');
    const { color='#fff4dd', ambient=.26, strength=.66, rim=.24, direction } = value;
    const rgb = colorRGB(color,'Cloud light color');
    for (const [name,n] of Object.entries({ ambient,strength,rim })) number(n,0,1,'Cloud light ' + name);
    const sun = direction === undefined ? null : vector(direction,3,'Cloud lighting direction');
    if (sun && (!Math.hypot(...sun) || !Number.isFinite(Math.hypot(...sun))))
      throw new RangeError('Cloud lighting direction must be nonzero');
    return { rgb, ambient, strength, rim, sun };
  }
  function prepareSelfShadow(value) {
    if (value === undefined || value === false) return null;
    const settings = value === true ? {} : record(value,'Cloud self-shadows');
    if (Object.keys(settings).some(key=>!['strength','distance','steps'].includes(key)))
      throw new TypeError('Cloud self-shadows need strength, distance or steps settings');
    const { strength=1, distance, steps=6 } = settings;
    number(strength,0,1,'Cloud self-shadow strength');
    if (distance !== undefined) number(distance,Number.MIN_VALUE,1e6,'Cloud self-shadow distance');
    if (!Number.isInteger(steps) || steps<1 || steps>16) throw new RangeError('Cloud self-shadow steps must be 1–16');
    return { strength, distance:distance ?? Infinity, steps };
  }
  const defaultLight = prepareLight({});
  function compile(value) {
    if (value?.[brand] === true) return value;
    if (typeof value === 'string') {
      if (!namedFields.has(value)) namedFields.set(value,compile({ recipe:value }));
      return namedFields.get(value);
    }
    const source = record(value,'Cloud field');
    const isRecipe = source.recipe !== undefined, lod=source.lod;
    const geometry=source.field!==undefined ? resolve(source.field) : null;
    let settings=source, geometricDensity;
    if (geometry) {
      if (['recipe','coverage','bounds','height','thickness'].some(key=>source[key]!==undefined) || source.repeat)
        throw new TypeError('A shaped cloud derives its bounds, height and coverage from its nonrepeating field');
      const { min,max }=geometry.bounds;
      const { density=.48,bakeTime=0,densityResolution }=source;
      number(density,0,64,'Shaped cloud density');
      if (!Number.isFinite(bakeTime)) throw new RangeError('Shaped cloud bake time must be finite');
      const depth=max[1]-min[1];
      const snapshot=volume.sparse(volume.bounded({ bounds:geometry.bounds,sample:geometry.sample.bind(geometry) }),{ resolution:densityResolution,time:bakeTime });
      geometricDensity=(x,y,z) => I.product(snapshot.sample(x,y,z),density);
      settings={ ...source, steps:source.steps??32, bounds:{ min:[min[0],min[2]], max:[max[0],max[2]] },
        height:min[1]+depth*.5, thickness:depth,
        coverage(x,z) {
          const length=depth/32;
          let optical=0;
          for (let i=0;i<32;i++) optical=I.offset(optical,geometricDensity(x,I.center(min[1],i,length),z),length);
          return I.opacity(optical);
        }
      };
    } else if (isRecipe) settings=recipeSource.resolve(source);
    const { bounds, resolution = [48,48], coverage, velocity = [0,0], height = 8,
      color = '#d9e0ed', opacity = .85, repeat = false, visible = true, thickness=0,
      steps=12, lighting } = settings;
    const [minX,minZ] = vector(bounds?.min, 2, 'Cloud field minimum');
    const [maxX,maxZ] = vector(bounds?.max, 2, 'Cloud field maximum');
    const [width, rows] = vector(resolution, 2, 'Cloud resolution');
    const [vx,vz] = vector(velocity, 2, 'Cloud velocity');
    if (!(maxX > minX && maxZ > minZ) || !Number.isFinite((maxX-minX)+(maxZ-minZ)))
      throw new RangeError('Cloud bounds must have finite positive extent');
    if (![width,rows].every(n => Number.isInteger(n) && n >= 2 && n <= 256))
      throw new RangeError('Cloud resolution must be 2–256 samples per axis');
    number(height, -1e6, 1e6, 'Cloud height');
    number(opacity, 0, 1, 'Cloud opacity');
    if (typeof repeat !== 'boolean' || typeof visible !== 'boolean') throw new TypeError('Cloud repeat and visible must be boolean');
    const rgb = colorRGB(color,'Cloud color');
    const style = prepareLight(lighting);
    const authoredSelfShadow = prepareSelfShadow(source.selfShadows);
    const paletteProgram = source.paletteField===undefined?null:load('AtmospherePalette.compile')(source.paletteField,load('AtmospherePalette.cloudDomains'));
    number(thickness,0,1e5,'Cloud thickness');
    if (authoredSelfShadow?.strength && (!thickness || repeat))
      throw new RangeError('Cloud self-shadows need a bounded, nonrepeating field with positive thickness');
    if (!Number.isInteger(steps) || steps<2 || steps>32) throw new RangeError('Cloud steps must be 2–32');
    const low=I.offset(height,-.5,thickness),high=I.offset(height,.5,thickness);
    const grid=I.grid(minX,minZ,maxX,maxZ,width,rows,repeat);
    const {sx,sz}=grid,horizon=I.horizon(grid,thickness);
    const cells=new Float32Array(width*rows);
    if(isRecipe){
      const baked=I.bakeGrid(grid,settings.params);
      for(let i=0;i<cells.length;i++)cells[i]=number(baked[i],0,1,'Cloud coverage');
    }else{
      const generate=typeof coverage==='function';
      if(!generate&&(!(Array.isArray(coverage)||ArrayBuffer.isView(coverage))||coverage.length!==cells.length))
        throw new TypeError('Cloud coverage needs a row-major grid matching its resolution or a sample function');
      for(let z=0;z<rows;z++)for(let x=0;x<width;x++){
        const i=z*width+x;
        cells[i]=number(generate?coverage(I.center(minX,x,sx),I.center(minZ,z,sz)):coverage[i],0,1,'Cloud coverage');
      }
    }
    function sampleAt(data,x,z,dx=0,dz=0){
      if(!Number.isFinite(x)||!Number.isFinite(z))return 0;
      const q=I.quad(grid,x,z,dx,dz);
      return I.filter(data[q.a]??0,data[q.b]??0,data[q.c]??0,data[q.d]??0,q.u,q.v);
    }
    function createDetail(){
      if(!thickness||repeat)throw new RangeError('Cloud representations need a bounded, nonrepeating field with positive thickness');
      return detail.compile({min:[minX,low,minZ],max:[maxX,high,maxZ],steps:Math.max(24,steps),
        density:geometricDensity??((x,y,z)=>I.density(sampleAt(cells,x,z),y,low,thickness))},lod&&lod!==true?lod:{});
    }
    let asset=lod||geometry?createDetail():null;
    const cache=new Map();
    function softened(softness){
      if(!softness)return cells;
      if(!cache.has(softness)){
        if(cache.size>=8)cache.delete(cache.keys().next().value);
        const row=I.blur(Array.from(cells),grid,I.ratio(softness,sx),true);
        cache.set(softness,I.blur(row,grid,I.ratio(softness,sz),false));
      }
      return cache.get(softness);
    }
    function frame(time, shadows, light = [-.52, .64, .57], displacement, representation, flashAt, cutouts, edge, selfShadows) {
      const paletteField = paletteProgram?.frame?.(time) ?? paletteProgram;
      if (selfShadows !== undefined && typeof selfShadows !== 'boolean')
        throw new TypeError('Cloud self-shadow render override must be boolean');
      const selfShadow = selfShadows === false ? null : authoredSelfShadow ?? (selfShadows && prepareSelfShadow(true));
      const shadowEnabled=!!selfShadow?.strength;
      if (shadowEnabled && (!thickness || repeat))
        throw new RangeError('Cloud self-shadows need a bounded, nonrepeating field with positive thickness');
      const mode=representation ?? (lod || (geometry && lod!==false) ? 'auto' :
        authoredSelfShadow?.strength || shadowEnabled ? 'volume' : 'off');
      if (!detail.modes.includes(mode)) throw new RangeError('Unknown cloud representation: ' + mode);
      const useDetail=mode!=='off';
      if (useDetail && !asset) asset=createDetail();
      if (!Number.isFinite(time)) throw new RangeError('Cloud time is out of range');
      const offset = vector(displacement ?? [0,0],2,'Cloud displacement');
      const drift = !displacement || isRecipe || geometry;
      const [dx,dz] = vector([numberValue(I.offset(offset[0],drift?vx:0,time)),numberValue(I.offset(offset[1],drift?vz:0,time))],2,'Cloud displacement');
      const sample = (data,x,z) => sampleAt(data,x,z,dx,dz);
      let shadow = null;
      if (shadows) {
        const [lx,ly,lz] = shadows.direction ?? light;
        if (ly > 1e-5) {
          const map = softened(shadows.softness);
          const slopeX=I.ratio(lx,ly), slopeZ=I.ratio(lz,ly);
          shadow = (x,y,z) => {
            if (y>=height) return 1;
            const px=I.offset(x,I.difference(height,y),slopeX),pz=I.offset(z,I.difference(height,y),slopeZ);
            const blockage=I.product(shadows.strength,sample(map,px,pz));
            if (!blockage || !cutouts) return I.transmission(blockage,1);
            if (!thickness) return I.transmission(blockage,cutouts.gain(px,height,pz));
            const from=Math.max(y,low);
            const origin=[x,y,z], direction=[slopeX,1,slopeZ];
            const cutRay=cutouts.ray(origin,direction,from-y,high-y);
            const gain=cutRay ? cutRay.distance(from-y,high-y)/(high-from) : 1;
            return I.transmission(blockage,gain);
          };
        }
      }
      const volumeStyle = style ?? (shadowEnabled && lighting!==false ? defaultLight : null);
      const sun = volumeStyle ? volumeStyle.sun ?? light : [0,0,0];
      const direction=I.unit(point(sun)),[lx,ly,lz]=xyz(direction);
      const daylight=I.day(ly),probe=I.probe(grid);
      const lit=(settings,x,z,y,density,rim,visibility=1)=>{
        const upstream=sample(cells,I.offset(x,lx,probe),I.offset(z,lz,probe));
        return I.lit(settings.ambient,settings.strength,settings.rim,daylight,density,upstream,y,rim,visibility);
      };
      const rendered=visible && opacity>0;
      const shift=[dx,0,dz], tint = [0,0,0];
      const shadowVolume=(mode==='auto' || mode==='volume') && rendered && shadowEnabled && volumeStyle &&
        daylight>0 && (volumeStyle.strength || volumeStyle.rim) && Math.hypot(...sun)
        ? asset.sunShadow([lx,ly,lz],selfShadow,shift,cutouts) : null;
      function cloudColor(out, height, density, light, flash, settings=style) {
        const base = paletteField ? paletteField.apply(paletteField.source === 'altitude' ? height :
          paletteField.source === 'density' ? density : light, rgb, out) : rgb;
        for (let c=0;c<3;c++) out[c] = I.color(base[c],settings?settings.rgb[c]:base[c],light,flash?.[c]??0);
      }
      const shade=(origin,ray,depth,optical,out,visibility) => {
        const {x,y,z}=I.pointAt(point(origin),point(ray),depth);
        const settings=visibility === undefined ? style : volumeStyle;
        const rim=settings ? I.rim(direction,point(ray)) : 0;
        const density = settings || paletteField?.source === 'density' ? sample(cells,x,z) : 0;
        const brightness=settings ? I.scatter(lit(settings,x,z,I.normalized(y,low,thickness),density,rim,visibility),optical) : 0;
        cloudColor(out, y, density, brightness, flashAt?.(x,y,z),settings);
      };
      function shapedView(source) {
        if (!edge) return source;
        return { ...source, trace(origin, ray, start, stop, out, counters) {
          const sample = source.trace(origin,ray,start,stop,out,counters), amount = 1-sample[3];
          if (amount > 0) load('ArtDirection.remapOpacity')(sample,a=>opacity*edge(Math.min(1,a/opacity)));
          return sample;
        } };
      }
      const view=useDetail && rendered ? (eye,parallel) => {
        const result = shapedView(asset.view(eye,parallel,mode,shift,shade,opacity,cutouts,shadowVolume));
        if (!result.card) return result;
        const lighting = style && { ...style, direction:[lx,ly,lz], daylight, probe, cells, width, rows,
          origin:[minX+dx,minZ+dz], cell:[sx,sz], low, thickness };
        return { ...result, card:{ ...result.card, rgb, lighting, paletteField } };
      } : null;
      const reflections=(useDetail || geometry) && rendered ? shapedView(asset.view([0,0,0],null,'volume',
        shift,shade,opacity,cutouts,shadowVolume)) : null;
      const reflectionSample=[0,0,0,1];
      function paintVolume(origin, ray, out, flashAt, signal, counters) {
        const o=point(origin),d=point(ray);
        const {first,last,valid}=I.interval(o,d,{x:minX+dx,y:low,z:minZ+dz},{x:maxX+dx,y:high,z:maxZ+dz},0,horizon,repeat);
        if(!valid)return out;
        const cutRay=cutouts?.ray(origin,ray,first,last);
        const step=I.stepSize(first,last,steps);
        if(!(step>0))return out;
        const rim=style?I.rim(direction,d):0;
        const lightSum=[0,0,0];
        let through=1;
        for(let i=0;i<steps&&through>.005;i++){
          const {x,y,z}=I.pointAt(o,d,I.center(first,i,step));
          if(counters)counters.cloudSamples++;
          const density=sample(cells,x,z);
          if(density<=0)continue;
          const h=I.stepSize(low,y,thickness),body=I.body(density,h,d.y,step,thickness);
          if(body<=0)continue;
          const near=I.offset(first,i,step);
          const occupied=cutRay?.distance(near,near+step)??step;
          const weight=I.weight(through,density,body,occupied,thickness);
          const brightness=style?lit(style,x,z,h,density,rim):0;
          cloudColor(tint,y,density,brightness,flashAt?.(x,y,z));
          for(let c=0;c<3;c++)lightSum[c]=I.offset(lightSum[c],weight,tint[c]);
          through=I.difference(through,weight);
        }
        const a=1-through, amount=opacity*(edge ? edge(a) : a);
        const gain=edge && a>0 ? amount/a : opacity;
        if (signal) signal[0] = amount;
        for (let c=0;c<3;c++) out[c]=I.compose(out[c],amount,gain,lightSum[c]);
        return out;
      }
      function paint(origin, direction, out, light, signal, counters) {
        if (signal) signal[0] = 0;
        if (!rendered) return out;
        if (reflections) {
          reflections.trace(origin,direction,0,Infinity,reflectionSample,counters);
          if (signal) signal[0] = 1-reflectionSample[3];
          for (let c=0;c<3;c++) out[c]=I.offset(reflectionSample[c],out[c],reflectionSample[3]);
          return out;
        }
        if (counters) counters.cloudTraces++;
        if (thickness>0) return paintVolume(origin,direction,out,light,signal,counters);
        if (Math.abs(direction[1]) < 1e-8) return out;
        const distance=I.stepSize(origin[1],height,direction[1]);
        if (distance <= 0) return out;
        const {x,z}=I.pointAt(point(origin),point(direction),distance);
        if (counters) counters.cloudSamples++;
        const coverage = sample(cells,x,z), amount = opacity*(edge ? edge(coverage) : coverage)*(cutouts?.gain(x,height,z)??1);
        if (!(amount>0)) return out;
        if (signal) signal[0] = amount;
        const flash = light?.(x,height,z);
        const rim = style ? I.rim({x:lx,y:ly,z:lz},point(direction)) : 0;
        const brightness = style ? lit(style,x,z,.5,coverage,rim) : 0;
        cloudColor(tint, height, coverage, brightness, flash);
        for (let i=0;i<3;i++) out[i] = I.mix(out[i],tint[i],amount);
        return out;
      }
      return { visible: rendered, coverage:(x,z)=>sample(cells,x,z), paint, shadow, view };
    }
    return Object.freeze({ [brand]:true, frame });
  }

  return {compile,recipe:(name,options={})=>compile({...options,recipe:name}),
    asset:(source,lod={})=>compile({...(typeof source==='string'?{recipe:source}:record(source,'Cloud asset')),lod})};
}
