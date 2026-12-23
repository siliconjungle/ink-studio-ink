import {numberValue as num} from './numeric-values.mjs';
import {rgba} from './portpixel-rows.mjs';
export function installEmission({ink,original,load,provide}){
  const I=ink('portpixel_emission'),palettes=original('KIT.emissionBands.palettes');
  const finite=Number.isFinite;
  const tuple=(v,n)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(finite);
  const raster = (width, height, channels, data) => ({ width, height, channels, data });
  function check(ok, message) {
    if (!ok) throw new TypeError('Emission bands: ' + message);
  }
  function record(v, keys, message) {
    check(v && Object.getPrototypeOf(v) === Object.prototype && Object.keys(v).every(k => keys.includes(k)), message);
  }
  function plane(source, name) {
    const { width, height, channels = (source?.data?.length ?? 0) / (width * height), data } = source ?? {};
    check(Number.isInteger(width) && Number.isInteger(height) && width > 0 && height > 0 &&
      channels === 1 && (ArrayBuffer.isView(data) || Array.isArray(data)) && data.length === width * height,
      name + ' needs a one-channel raster');
    return source;
  }
  function swatch(value) {
    check(typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value), 'palette swatches must be #rrggbb');
    return rgba(value);
  }

  function radial({ origin, scale, jagged }) {
    if(jagged===false)return {origin:origin??[],scale,teeth:[],amount:0,twist:0};
    record(jagged, ['amount','spokes','twist','seed'], 'invalid jagged settings');
    const { amount = 7, spokes = 19, twist = .029, seed = 0 } = jagged;
    check(finite(amount) && amount >= 0 && amount <= 512 && Number.isInteger(spokes) &&
      spokes >= 3 && spokes <= 128 && finite(twist) && Number.isSafeInteger(seed), 'invalid jagged amount, spokes, twist or seed');
    return {origin:origin??[],scale,teeth:I.teeth(spokes,seed),amount,twist};
  }
  function create(settings = {}) {
    record(settings, ['palette','crest','body','gap','speed','phase','start','end','origin','scale','jagged','field','mask','halo'],
      'invalid preset settings');
    const { palette = 'prism', crest = 1, body = 12, gap = 9, speed = 26, phase = 0,
      start = settings.field === undefined ? 16 : -Infinity, end = Infinity, origin, scale = [1,1], jagged = {}, halo = {} } = settings;
    check(finite(crest) && crest > 0 && finite(body) && body > 0 && finite(gap) && gap >= 0 &&
      finite(speed) && finite(phase) && start < end && (start === -Infinity || finite(start)) &&
      (end === Infinity || finite(end)), 'invalid band widths, distance interval or motion');
    check((origin === undefined || tuple(origin, 2)) && tuple(scale, 2) && scale.every(n => n > 0),
      'radial origin and scale need pixel XY and positive XY scale');
    const style=I.style(crest,body,gap,speed,start,end),pitch=num(style.pitch),crestStart=num(style.front);
    check(finite(pitch) && crestStart < pitch && gap < crestStart, 'band widths exceed numeric precision');
    const ramp = typeof palette === 'string' && Object.hasOwn(palettes, palette) ? palettes[palette] : palette;
    check(Array.isArray(ramp) && ramp.length > 0 && ramp.length <= 16, 'expected a preset or 1–16 wave palettes');
    const waves = Array.from(ramp, entry => {
      record(entry, ['crest','body'], 'invalid wave palette');
      check(Array.isArray(entry.body) && entry.body.length > 0 && entry.body.length <= 16, 'expected 1–16 body swatches');
      return { crest: swatch(entry.crest), body: Array.from(entry.body, swatch) };
    });
    let glow;
    if (halo !== false) {
      record(halo, ['radius','sigma','strength'], 'invalid halo settings');
      const { radius = 4, sigma = Math.max(.5, radius / 2), strength = .8 } = halo;
      check(Number.isInteger(radius) && radius >= 1 && radius <= 16 && finite(sigma) && sigma > 0 &&
        finite(strength) && strength >= 0 && strength <= 8, 'invalid halo radius, sigma or strength');
      glow = { radius, sigma, strength };
    }
    const radialField=settings.field===undefined;
    const radialOptions=radialField?radial({origin:origin?.slice(),scale:scale.slice(),jagged}):radial({scale:[1,1],jagged:false});
    const field=radialField?{}:typeof settings.field==='function'?settings.field:plane(settings.field,'distance field');
    const mask = settings.mask === undefined || typeof settings.mask === 'function' ? settings.mask : plane(settings.mask, 'mask');

    const fieldSize = field.width === undefined ? mask : field;
    function draw(context, withHalo) {
      const { time = 0, width = fieldSize?.width, height = fieldSize?.height } = context;
      const area = width * height, travel = num(I.travel(phase,speed,time));
      check(Number.isSafeInteger(width) && width >= 1 && width <= 8192 &&
        Number.isSafeInteger(height) && height >= 1 && height <= 8192 && area <= 4e6 &&
        finite(time) && finite(travel), 'expected a finite clock and a pixel grid up to four million pixels');
      for (const source of [radialField?null:field, mask]) if (source && typeof source !== 'function')
        check(source.width === width && source.height === height, 'field and mask must match the art grid');

      const ctx = { ...context, time, width, height };
      const value = raster(width,height,4,new Uint8Array(area*4));
      const emitter = raster(width,height,4,new Uint8Array(area*4));
      const coverage = raster(width,height,1,new Uint8Array(area));
      const gate = withHalo && glow?.strength ? new Uint8Array(area) : null;
      function write(q,i){
        check(q.error!==1,'distance samples must be finite');
        check(q.error!==2,'mask samples must be within the coverage range');
        check(q.error!==3,'wave index exceeds numeric precision');
        if(gate)gate[i]=q.alpha;
        if(!q.color.length)return;
        value.data.set(q.color,i*4);value.data[i*4+3]=q.alpha;
        if(q.crest){
          emitter.data.set(q.color,i*4);emitter.data[i*4+3]=q.alpha;
          coverage.data[i]=q.alpha;
        }
      }
      const dynamic=typeof field==='function'||typeof mask==='function';
      for(let row=0;row<height;row++){
        const start=row*width;
        if(!dynamic){
          const line={w:width,h:height,y:row,shift:travel};
          const values=radialField?[]:Array.from(field.data.slice(start,start+width),v=>finite(v)?v:NaN);
          const samples=mask?Array.from(mask.data.slice(start,start+width),Number):[];
          const hits=I.scan(radialOptions,style,waves,line,values,samples);
          for(let x=0;x<width;x++)write(hits[x],start+x);
        }else for(let x=0;x<width;x++){
          const i=start+x,u=x+.5,v=row+.5;
          const d=radialField?num(I.distance(radialOptions,u,v,width,height)):
            typeof field==='function'?field(u,v,ctx):field.data[i];
          check(finite(d),'distance samples must be finite');
          if(!I.active(style,d))continue;
          const opacity=typeof mask==='function'?mask(u,v,ctx):mask?mask.data[i]/255:1;
          write(I.sample(style,waves,travel,d,finite(opacity)?opacity:NaN),i);
        }
      }
      let blurred=raster(width,height,4,new Uint8Array(area*4));
      if(gate){
        blurred=load('KIT.procedural.pixelEffects.kernelBlur')(emitter,{radius:glow.radius,sigma:glow.sigma,edge:'transparent'});
        for(let i=0;i<area;i+=8192)blurred.data.set(I.halo(Array.from(blurred.data.subarray(i*4,(i+8192)*4)),
          Array.from(gate.subarray(i,i+8192)),glow.strength),i*4);
      }
      return { value, crest: emitter, mask: coverage, halo: blurred };
    }

    function frame(context = {}) { return draw(context, true); }
    function layer({ part = 'combined', resolution = fieldSize?.width === undefined ? undefined : [fieldSize.width,fieldSize.height],
      rect, opacity = 1, blend = 'over', needsCamera = false } = {}) {
      check(['combined','value','crest','halo'].includes(part), 'layer part must be combined, value, crest or halo');
      return { resolution, rect, opacity, blend, needsCamera, filter: 'nearest',
        source({ w, h, ...context }) {
          const bands = draw({ ...context, width: w, height: h }, part === 'halo' || part === 'combined');
          const result = part !== 'combined' ? bands[part] : glow?.strength ? load('KIT.procedural.raster.stack')({ width: w, height: h,
            layers: [{ source: bands.halo }, { source: bands.value }] }).value : bands.value;
          return { w, h, rgba: result.data };
        }
      };
    }
    return Object.freeze({ frame, layer, period: speed ? num(I.period(pitch,waves.length,speed)) : null });
  }

  provide('KIT.emissionBands.create',create);
  provide('KIT.procedural.pixelEffects.operations.fx%2EemissionBands.run',({source,mask,options},{time})=>{
    const {width,height,...settings}=options;
    return create({...settings,field:source??undefined,mask:mask??undefined}).frame({width,height,time});
  });
}
