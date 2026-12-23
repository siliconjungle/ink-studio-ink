import {numberValue} from './numeric-values.mjs';
import {point} from './geometry-values.mjs';

// Preserve Studio's palette/curve plugins and callback order. Ink owns
// channel math, matte selection, transfers and diffusion coefficients.
export function installColor({ink,load,provide}){
  const I=ink('portpixel_color');
  // Resolve after linking, once for each service used in the pixel loops.
  const service=path=>{
    let fn;
    return (...args)=>(fn??=load(path))(...args);
  };
  const toLab=service('ColorSpace.toOKLab'),fromLab=service('ColorSpace.fromOKLab');
  const nearest=service('PixelLook.nearest');
  const R={rgba:service('KIT.procedural.raster.rgba'),channel:service('KIT.procedural.raster.channel')};
  const C={parse:service('KIT.procedural.materials.perceptual.parse'),toHex:service('KIT.procedural.materials.perceptual.toHex')};
  const validator=service('KIT.procedural.graphTypes.validator');
  const finite=Number.isFinite;
  const byte=n=>numberValue(I.byte(+n));
  const unit = n => finite(n) && n >= 0 && n <= 1;

  const valid = validator('raster');
  const record = validator('record');
  const tuple = (value,n,test=finite) => Array.isArray(value) && value.length===n && Array.from(value).every(test);
  const scalar = (width,height,data) => ({width,height,channels:1,data});
  const read = (data,i,out) => {
    for (let c=0; c<3; c++) out[c]=I.read(data[i+c]);
    return out;
  };


  function context({palette,roles=palette?.roles ?? {}} = {}) {
    const values = palette?.palette ?? palette;
    if ((values !== undefined && !validator('palette')(palette)) || !record(roles))
      throw new TypeError('Expected an Ink palette and named roles');
    const packed = values === undefined ? [] : Array.from(values,value=>C.toHex(C.parse(value)));
    return {palette:packed,roles};
  }
  const color = (value,ctx) => C.parse(
    typeof value==='string' && !value.startsWith('#') || Number.isInteger(value) && ctx.palette.length ?
      load('PixelLook.roleColor')(value,ctx.palette,ctx.roles) : value);

  function rgba(source) {
    if (!valid(source) || source.width*source.height > 8e6)
      throw new RangeError('Color operation needs a bounded raster');
    return R.rgba(source);
  }

  function readMask({width,height}, {mask, maskChannel='luma', maskScale=255} = {}) {
    if (mask === undefined) return () => 1;
    if (mask?.width !== width || mask?.height !== height || !finite(maskScale) || maskScale <= 0)
      throw new RangeError('Color mask needs the same dimensions as the raster and a positive scale');
    const {data}=R.channel(mask,{channel:maskChannel});
    return p=>numberValue(I.position(data[p],0,maskScale));
  }

  function transfer(value, operation, mask, protectedPixel = () => false) {
    const {data} = value, rgb = [0,0,0], out = [0,0,0];
    for (let p=0,i=0; i<data.length; p++,i+=4) {
      const gate = mask(p);
      if (!gate || !data[i+3] || protectedPixel(p)) continue;
      const amount = numberValue(I.product(gate,operation(read(data,i,rgb),out,p)));
      if (amount) for (let c=0; c<3; c++) data[i+c]=I.blend(rgb[c],+out[c],amount);
    }
    return value;
  }

  function coordinate(source, channel) {
    if (channel==='lightness') return {sample:(_,rgb)=>toLab(rgb)[0],range:[0,1]};
    const {data}=R.channel(source,{channel});
    return {sample:p=>data[p],range:[0,255]};
  }

  function gradientTransfer(source, ramp, options, ctx) {
    const {channel='lightness',time=0,strength=1} = options;
    const input=coordinate(source,channel), limits=options.range ?? input.range;
    if (!tuple(limits,2) || limits[0]>=limits[1] || !finite(limits[1]-limits[0]) || !unit(strength) || !finite(time))
      throw new RangeError('Invalid gradient range, strength or time');
    const resolve = value=>color(value,ctx);
    let sample, weight;
    if (ramp?.sample && typeof ramp.sample==='function') {
      const frame = ramp.frame?.(time) ?? ramp;
      sample = (t,out) => {
        const result = frame.sample(t,out);
        for (let c=0;c<3;c++) out[c]=result[c];
      };
    } else if (ramp?.type) {
      const field = load('KIT.palette.ramp')(ramp,resolve);
      sample=(field.frame?.(time) ?? field).sample;
    } else if (ramp?.colors !== undefined || ramp?.curves !== undefined || ramp?.transfer !== undefined) {
      const path=load('KIT.palette.path')(ramp);
      sample=(t,out)=>{
        const rgb=path.sample(t);
        for (let c=0;c<3;c++) out[c]=rgb[c];
      };
    } else {
      let stops = ramp?.stops, interpolation = ramp?.interpolation;
      let swatches = Array.isArray(ramp) ? ramp : undefined;
      if (typeof ramp==='string') swatches=load('PixelLook.paletteSelector')(ctx.palette,ctx.roles)(ramp);
      if (swatches) {
        if (!swatches.length || swatches.length>256) throw new RangeError('Gradient needs one to 256 ramp colors');
        stops=swatches.map((value,i)=>[i/Math.max(1,swatches.length-1),value]);
        if (stops.length===1) stops.push([1,swatches[0]]);
        interpolation=options.interpolation;
      }
      if (ramp?.weights !== undefined) {
        if (!Array.isArray(stops) || !tuple(ramp.weights,stops.length,unit))
          throw new TypeError('Gradient weights need one unit value per stop');
        weight=load('ColorCurves.scalar')({stops:stops.map(([at],i)=>[at,ramp.weights[i]]),interpolation},true);
      }
      sample=load('ColorCurves.ramp')({stops,interpolation},resolve);
    }
    return (rgb,out,p)=>{
      const t=numberValue(I.position(input.sample(p,rgb),...limits));
      sample(t,out);
      return numberValue(I.product(strength,weight?.(t) ?? 1));
    };
  }

  function gradient(source,ramp,options={}) {
    const value=rgba(source);
    return transfer(value,gradientTransfer(source,ramp,options,context(options)),readMask(value,options));
  }

  function stackTransfer(stack,ctx,strength=1) {
    if (!unit(strength)) throw new RangeError('Color stack strength must be in [0, 1]');
    const plan=load('PixelLook.prepareColorStack')(stack,ctx.palette,ctx.roles);
    if (!plan) return () => 0;
    const referenced=plan.requiresIndex ? ctx.palette.map(C.parse) : [], exact=new Map();
    if (referenced.length) ctx.palette.forEach((color,i)=>{ if (!exact.has(color)) exact.set(color,i); });
    return (rgb,out)=>{
      const index = referenced.length ? (exact.get(C.toHex(rgb)) ?? nearest(rgb,referenced,false)) : undefined;
      plan.sample(rgb,out,index);
      return strength;
    };
  }

  function stack(source,definition,options={}) {
    const value=rgba(source);
    return transfer(value,stackTransfer(definition,context(options),options.strength),readMask(value,options));
  }

  function channels(source,{order=['r','g','b','alpha']}={}) {
    const value=rgba(source), {data}=value;
    if (!Array.isArray(order) || ![3,4].includes(order.length)) throw new TypeError('Provide three or four output channel selectors');
    const names=['r','g','b','alpha','luma'];
    const list=Array.from(order, selector=>{
      if (finite(selector) && selector>=0 && selector<=255) return ()=>I.channel(0,0,0,0,-1,0,selector);
      const opts=typeof selector==='string' ? {channel:selector} : selector;
      const {channel,gain=1,bias=0}=opts ?? {}, from=names.indexOf(channel);
      if (from<0 || !finite(gain) || !finite(bias))
        throw new TypeError('A channel selector needs a named input and finite gain or bias');
      return i=>I.channel(data[i],data[i+1],data[i+2],data[i+3],from,gain,bias);
    });
    const pixel=[0,0,0,0];
    for (let i=0; i<data.length; i+=4) {
      for (let c=0; c<4; c++) pixel[c]=c<list.length ? list[c](i) : data[i+c];
      data.set(pixel,i);
    }
    return value;
  }

  function selection(from, metric, ctx, tolerance, softness) {
    if (!['rgb','perceptual','chroma'].includes(metric) || !finite(tolerance) || tolerance<0 || !finite(softness) || softness<0)
      throw new TypeError('Color selection needs rgb, perceptual or chroma distance and nonnegative tolerances');
    const rgb=color(from,ctx), target=metric==='rgb' ? rgb : toLab(rgb);
    const targetPoint=point(target);
    return (original,lab)=>{
      if (!tolerance && !softness && metric!=='chroma') return Number(C.toHex(original)===C.toHex(rgb));
      const value=metric==='rgb' ? original : lab;
      return numberValue(I.select_color(point(value),targetPoint,metric==='chroma',tolerance,softness));
    };
  }

  function replace(source,rules,options={}) {
    const {metric='perceptual'}=options, ctx=context(options);
    if (!Array.isArray(rules) || rules.length>64) throw new RangeError('Color replacement accepts up to 64 rules');
    const value=rgba(source), compiled=Array.from(rules, rule=>{
      const {from,to,tolerance=0,softness=0,amount=1,preserveLightness=false}=rule ?? {};
      if (!unit(amount) || typeof preserveLightness!=='boolean') throw new RangeError('Invalid replacement amount or lightness flag');
      const pick=selection(from,metric,ctx,tolerance,softness), rgb=color(to,ctx);
      return {pick,rgb,amount,lab:preserveLightness && toLab(rgb)};
    });
    if (compiled.length*value.width*value.height>64e6) throw new RangeError('Color replacement exceeds its rule visit budget');
    const needLab=metric!=='rgb' || compiled.some(rule=>rule.lab);
    return transfer(value,(rgb,out)=>{
      const point=needLab && toLab(rgb);
      for (const rule of compiled) {
        const weight=I.product(rule.amount,rule.pick(rgb,point));
        if (!weight) continue;
        const tint=rule.lab ? fromLab([point[0],rule.lab[1],rule.lab[2]]) : rule.rgb;
        for (let c=0;c<3;c++) out[c]=tint[c];
        return weight;
      }
      return 0;
    },readMask(value,options));
  }

  function key(source,options={}) {
    const {mode='color',metric='perceptual',tolerance=.04,softness=0,invert=false,strength=1,channel='luma',range}=options;
    if (!['color','channel'].includes(mode) || typeof invert!=='boolean' || !unit(strength) || !finite(softness) || softness<0)
      throw new TypeError('Invalid color key mode or settings');
    const value=rgba(source), mask=readMask(value,options), {width,height,data}=value;
    let select;
    if (mode==='color') {
      const pick=selection(options.color,metric,context(options),tolerance,softness);
      select=(_,rgb)=>pick(rgb,metric==='rgb' ? rgb : toLab(rgb));
    } else {
      if (!tuple(range,2) || range[0]>range[1]) throw new TypeError('Channel key needs an ordered range');
      const {sample}=coordinate(source,channel);
      select=(p,rgb)=>{
        const value=sample(p,rgb);
        return I.select_channel(value,...range,softness);
      };
    }
    const rgb=[0,0,0], matte=new Uint8Array(width*height);
    for (let p=0,i=0; i<data.length; p++,i+=4) {
      if (!data[i+3]) continue;
      const gate=numberValue(I.product(mask(p),strength)), selected=gate ? select(p,read(data,i,rgb)) : 0;
      data[i+3]=matte[p]=I.matte(data[i+3],gate,invert,selected);
    }
    return {value,matte:scalar(width,height,matte)};
  }

  function prepare(policy,ctx) {
    return load('PixelLook.preparePalette')(policy,{...ctx,blueNoise:load('KIT.procedural.materials.blueNoise'),skipDitherRegions:true});
  }

  function quantize(value, plan, options, mask, protectedPixel = () => false) {
    const {method='ordered',strength=1,serpentine=true,phase=[0,0],maskThreshold=.5} = options;
    if (!['solid','ordered','diffusion'].includes(method) || !unit(strength) || typeof serpentine!=='boolean' ||
        !tuple(phase,2,n=>Number.isSafeInteger(n) && Math.abs(n)<=1e9) || !unit(maskThreshold))
      throw new RangeError('Invalid palette resolve method, diffusion settings, phase or mask threshold');
    const {width,height,data}=value, pixels=width*height;
    const diffusion=method==='diffusion' && strength>0;
    const passes=diffusion || method==='ordered' && plan.amount ? 2 : 1;
    if (pixels*plan.packed.length*passes>96e6) throw new RangeError('Palette resolve exceeds its swatch visit budget');
    const slots=new Int16Array(pixels).fill(-1);
    let row=diffusion && new Float32Array((width+2)*3), next=diffusion && new Float32Array((width+2)*3);
    const rgb=[0,0,0], adjusted=[0,0,0];
    function spread(i,c,x,target,alpha,direction) {
      const e=I.spread(x,target,strength,alpha);
      row[i+direction*3+c]+=e.right;
      next[i-direction*3+c]+=e.left;
      next[i+c]+=e.down;
      next[i+direction*3+c]+=e.diagonal;
    }
    for (let y=0; y<height; y++) {
      const reverse=diffusion && serpentine && y%2;
      const direction=reverse ? -1 : 1;
      for (let x=reverse ? width-1 : 0; x>=0 && x<width; x+=direction) {
        const p=y*width+x, i=p*4, j=(x+1)*3, gate=mask(p);
        if (!data[i+3] || !gate || gate<maskThreshold || protectedPixel(p)) continue;
        read(data,i,rgb);
        const locked=plan.reservedIndex(rgb);
        let slot;
        if (locked!==undefined) slot=locked;
        else if (diffusion) {
          for (let c=0;c<3;c++) adjusted[c]=I.adjusted(rgb[c],row[j+c]);
          slot=plan.diffusionIndex(rgb,adjusted);
          if (plan.canMix(slot)) for (let c=0;c<3;c++)
            spread(j,c,adjusted[c],plan.swatches[slot][c],data[i+3],direction);
        } else slot=plan.index(rgb,x+phase[0],y+phase[1],method==='ordered');
        slots[p]=slot;
        for (let c=0;c<3;c++) data[i+c]=byte(plan.swatches[slot][c]);
      }
      if (diffusion) {
        [row,next]=[next,row];
        next.fill(0);
      }
    }
    return {value,indices:scalar(width,height,slots),
      palette:plan.packed.map(color=>'#'+color.toString(16).padStart(6,'0'))};
  }

  function resolve(source, policy, options={}) {
    const value=rgba(source), plan=prepare(policy,context(options));
    return quantize(value,plan,options,readMask(value,options));
  }

  function posterize(source,palette,{alpha=false}={}) {
    const value=rgba(source), {width,height,data}=value;
    const swatch=validator('rgb8');
    if (!Array.isArray(palette) || palette.length<1 || palette.length>256 || !Array.from(palette).every(swatch) ||
        typeof alpha!=='boolean' || width*height*palette.length>64e6)
      throw new RangeError('Posterize needs a bounded RGB(A) palette and a boolean alpha policy');
    for (let i=0;i<data.length;i+=4) {
      const pixel={x:data[i],y:data[i+1],z:data[i+2]};
      let closest=palette[0],min=Infinity;
      for (const color of palette) {
        const error=I.error(pixel,alpha?data[i+3]:255,point(color));
        if (error<min) {min=error;closest=color;}
        if (!min) break;
      }
      for (let c=0;c<3;c++) data[i+c]=I.channel(0,0,0,0,-1,0,closest[c]);
      if (alpha) data[i+3]=I.channel(0,0,0,0,-1,0,closest[3]??255);
    }
    return value;
  }

  function look(source, pack, binding, options={}) {
    if (binding===false) return {value:rgba(source),metadata:{id:null,revision:null,stack:false,ramp:false,palette:false}};
    const ctx=context(options), value=rgba(source), mask=readMask(value,options);
    const packs=Array.isArray(pack) ? pack : pack?.format==='ink-studio/asset-bundle' ?
      load('KIT.authoring.assetPacks.merge')([],pack).packs : [pack];
    const catalog=load('KIT.authoring.assetPacks.create')({packs}), bound=load('KIT.authoring.looks.bind')(binding,catalog);
    if (!bound) throw new TypeError('A raster look needs an asset binding');
    const {id,revision,weight=1,lightingRamp}=bound;
    const {time=0}=options;
    const active=bound.driver ? load('LookInputs.resolve')(bound.driver,load('LookInputs.session')(time)) : bound;
    const {strength,stack,palette,mask:sceneMask}=active, amount=I.product(strength,weight);
    const metadata={id,revision,stack:Boolean(stack),ramp:Boolean(lightingRamp),palette:Boolean(palette)};
    if (!amount) return {value,metadata};
    if (sceneMask && options.mask===undefined)
      throw new TypeError('A scene-masked look needs a raster mask when bound to a raster');
    const plan=palette && prepare(palette,ctx);
    const locks=plan && new Uint8Array(value.width*value.height);
    if (locks) {
      const rgb=[0,0,0], {data}=value;
      for (let p=0,i=0; p<locks.length;p++,i+=4)
        if (data[i+3] && plan.reservedIndex(read(data,i,rgb))!==undefined) locks[p]=1;
    }
    const protectedPixel=p=>locks?.[p]===1;
    if (stack) transfer(value,stackTransfer(stack,ctx,weight),mask,protectedPixel);
    if (lightingRamp) transfer(value,gradientTransfer(value,lightingRamp,{...options,strength:amount},ctx),mask,protectedPixel);
    if (plan) quantize(value,plan,options,p=>I.product(mask(p),weight),protectedPixel);
    return {value,metadata};
  }


  const prefix='KIT.procedural.rasterColor.';
  const runs={
    resolve:({source,policy,options})=>resolve(source,policy,options),
    posterize:({source,palette,options})=>({value:posterize(source,palette,options)}),
    look:({source,pack,binding,options},{time})=>look(source,pack,binding,{...options,time}),
    gradient:({source,ramp,options},{time})=>({value:gradient(source,ramp,{...options,time})}),
    stack:({source,stack:definition,options})=>({value:stack(source,definition,options)}),
    channels:({source,options})=>({value:channels(source,options)}),
    key:({source,options})=>key(source,options),
    replace:({source,rules,options})=>({value:replace(source,rules,options)})
  };
  for(const [name,fn] of Object.entries({resolve,posterize,look,gradient,stack,channels,key,replace})){
    provide(prefix+name,fn,{partial:true});
    provide(prefix+'operations.'+(name==='resolve'?'palette':'color')+'%2E'+name+'.run',runs[name],{partial:true});
  }
}
