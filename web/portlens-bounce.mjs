// Probe and contribution contracts adapted from Studio's bounce-probes
// and contribution-rules modules. Keep typed array identity on writes.
import * as targets from './portlens-selectors.mjs';
import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const unpack=v=>xyz(v).map(numberValue);
const numbers=(values,n)=>Array.from({length:n},(_,i)=>+values[i]);
export function bounce(I){
  const format = 'ink-studio/bounce-probes';
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const vector = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);
  const bounded = (n, min, max) => Number.isFinite(n) && n >= min && n <= max;
  function dynamicSettings(value) {
    if (value === undefined || value === false) return;
    if (!record(value) || Object.keys(value).some(key => !['reflect', 'emit', 'lights'].includes(key)))
      throw new TypeError('Dynamic bounce needs reflector selectors, emitter selectors or named area lights');
    const { reflect = [], emit = [], lights = [] } = value;
    if (![reflect, emit, lights].every(rows => Array.isArray(rows) && rows.length <= 16) ||
        !Array.from(lights).every(targets.name) || new Set(lights).size !== lights.length ||
        !reflect.length && !emit.length && !lights.length)
      throw new TypeError('Dynamic bounce needs one or more sources and up to 16 entries of each kind');
    return {
      reflect: Array.from(reflect, targets.prepare),
      emit: Array.from(emit, item => {
        if (!record(item) || Object.keys(item).some(key => key !== 'select' && key !== 'gain') ||
            !bounded(item.gain ?? 1, 0, 16)) throw new TypeError('A dynamic bounce emitter needs a selector and gain from 0 to 16');
        return { select: targets.prepare(item.select), gain: item.gain ?? 1 };
      }),
      lights: lights.slice()
    };
  }

  function geometrySettings(value) {
    if (value === undefined || value === false) return;
    if (!record(value) || Object.keys(value).some(key => !['meshes','sdfs','epsilon','steps','light'].includes(key)))
      throw new TypeError('Probe geometry needs mesh IDs and retained SDF object IDs');
    const { meshes=[],sdfs=[],epsilon=.003,steps=128,light }=value;
    if (![meshes,sdfs].every(rows=>Array.isArray(rows)&&rows.length<=32) || !meshes.length&&!sdfs.length ||
        !bounded(epsilon,.0001,.05) || !Number.isInteger(steps) || !bounded(steps,16,256))
      throw new RangeError('Probe geometry needs 1–64 proxies, a finite SDF tolerance and a bounded step count');
    function list(rows,key) {
      const ids=new Set();
      return Array.from(rows,row=>{
        const fields=key==='object'?[key,'mode','color']:[key,'mode'];
        if(!record(row)||Object.keys(row).some(field=>!fields.includes(field)) ||
            !targets.name(row[key]) || ids.has(row[key]) || !['reflect','occlude'].includes(row.mode ?? 'reflect') ||
            row.color!==undefined && !(typeof row.color==='string' && /^#[0-9a-f]{6}$/i.test(row.color)))
          throw new TypeError('Probe proxies need distinct IDs, reflect or occlude mode, and optional SDF hex color');
        ids.add(row[key]);
        return {[key]:row[key],mode:row.mode??'reflect',...(row.color!==undefined&&{color:row.color.toLowerCase()})};
      });
    }
    let lighting;
    if(light!==undefined){
      if(!record(light)||Object.keys(light).some(key=>!['direction','color','intensity','ambient'].includes(key)))
        throw new TypeError('Probe bake light needs a direction, color, intensity, and ambient level');
      const {direction,color='#ffffff',intensity=1,ambient=0}=light;
      if(!vector(direction)||!(Math.hypot(...direction)>1e-8)||!Number.isFinite(Math.hypot(...direction))||
          typeof color!=='string'||!/^#[0-9a-f]{6}$/i.test(color)||!bounded(intensity,0,4)||!bounded(ambient,0,1))
        throw new RangeError('Probe bake light needs a finite nonzero direction, hex color, intensity 0–4 and ambient 0–1');
      lighting={direction:direction.slice(),color:color.toLowerCase(),intensity,ambient};
    }
    return { meshes:list(meshes,'id'),sdfs:list(sdfs,'object'),epsilon,steps,...(lighting&&{light:lighting}) };
  }

  function prepare(value) {
    if (value === false || value === undefined) return null;
    if (!record(value) || Object.keys(value).some(key=>!['format','version','probes','samples','reach','strength',
      'bounceStrength','skyStrength','cast','receive','dynamic','geometry'].includes(key))) throw new TypeError('Invalid bounce probe settings');
    const baked = value.format !== undefined || value.version !== undefined;
    if (baked && (value.format !== format || value.version !== 1)) throw new TypeError('Unsupported bounce probe format or version');
    const { probes, samples = 96, reach = 8, strength = 1, bounceStrength = .9, skyStrength = .4, cast, receive } = value;
    if (!Array.isArray(probes) || probes.length > 128 || !Number.isInteger(samples) || !bounded(samples,24,256) ||
        !bounded(reach,.05,400) || !bounded(strength,0,1) || !bounded(bounceStrength,0,4) || !bounded(skyStrength,0,4))
      throw new RangeError('Bounce probes need up to 128 sites, 24–256 samples, positive reach and valid strengths');
    const masks = {cast:targets.mask(cast),receive:targets.mask(receive)}, dynamic = dynamicSettings(value.dynamic);
    const geometry=geometrySettings(value.geometry), ids = new Set();
    return {
      ...(geometry && { geometry }), ...(baked && { format, version:1 }), samples, reach, strength, bounceStrength, skyStrength,
      ...(dynamic && { dynamic }), ...(masks?.cast && { cast:masks.cast }), ...(masks?.receive && { receive:masks.receive }),
      probes: Array.from(probes, probe=>{
        const fields=['id','at','radius','bounds', ...(baked ? ['coefficients','open'] : [])];
        if (!record(probe) || Object.keys(probe).some(key=>!fields.includes(key))) throw new TypeError('Invalid bounce probe site');
        const { id, at, radius = 3, bounds, coefficients, open } = probe;
        if (typeof id !== 'string' || !id.trim() || ids.has(id) || !vector(at) || !bounded(radius,.01,400))
          throw new RangeError('Bounce probe sites need unique IDs, XYZ positions and positive radii');
        ids.add(id);
        let region;
        if (bounds !== undefined) {
          if (!record(bounds) || Object.keys(bounds).some(key=>!['min','max','feather'].includes(key)) ||
              !vector(bounds.min) || !vector(bounds.max) || !I.ordered(point(bounds.min),point(bounds.max)) ||
              !bounded(bounds.feather ?? 0,0,400))
            throw new RangeError('Bounce probe bounds need ordered XYZ limits and a nonnegative feather');
          region = { min:bounds.min.slice(),max:bounds.max.slice(),feather:bounds.feather ?? 0 };
        }
        if (baked && (!Array.isArray(coefficients) || coefficients.length !== 27 ||
            !Array.from(coefficients).every(n=>bounded(n,-64,64)) || !Array.isArray(open) ||
            open.length !== samples || !Array.from(open).every(n=>bounded(n,0,1))))
          throw new RangeError('Invalid baked bounce coefficients or sky visibility');
        return { id,at:at.slice(),radius, ...(region && {bounds:region}),
          ...(baked && {coefficients:coefficients.slice(),open:open.slice()}) };
      })
    };
  }


  function basis([x,y,z],out=new Float64Array(9)){
    const values=I.basis({x,y,z});
    for(let i=0;i<9;i++)out[i]=numberValue(values[i]);
    return out;
  }
  function directions(count){
    const n=+count,limit=Math.max(0,Math.trunc(n)||0);
    if(limit>0xffffffff)throw new RangeError('Invalid array length');
    const output=[];
    for(let start=0;start<limit;start+=256){
      for(const row of I.directions(n,start,limit))
        output.push({direction:unpack(row.axis),basis:Float64Array.from(row.coefficients,numberValue)});
    }
    return output;
  }
  function project(coefficients,basis,rgb,weight){
    const next=I.project(numbers(coefficients,27),numbers(basis,9),numbers(rgb,3),+weight);
    for(let i=0;i<27;i++)coefficients[i]=numberValue(next[i]);
  }
  function influence(probe,position){
    const blend=numberValue(I.influence(point(probe.at),point(position),probe.radius));
    if(!blend||!probe.bounds)return blend;
    const {min,max,feather}=probe.bounds;
    return numberValue(I.edge(blend,point(min),point(max),point(position),feather||0,position instanceof Float32Array));
  }
  return {basis,directions,project,influence,prepare};
}

export function rules(I){
  function coverageMode(value='legacy'){
    const result=I.mode(typeof value==='string'?value:'');
    if(result<0)throw new RangeError('Splat coverage must be legacy, continuous or soft');
    return result;
  }
  function alpha(power,density,solid,materialEdge=0,continuous=false){
    return numberValue(I.alpha(+power,+density,!!solid,+materialEdge,!!continuous));
  }
  function axis({axis='y',origin=[0,0,0]}){
    const keys={x:[1,0,0],y:[0,1,0],z:[0,0,1]};
    const v=typeof axis==='string'&&Object.hasOwn(keys,axis)?keys[axis]:axis;
    const valid=a=>Array.isArray(a)&&a.length===3&&Array.from(a).every(Number.isFinite);
    if(!valid(v)||!valid(origin))throw new TypeError('An axis mask needs an XYZ axis and origin');
    const result=I.axis(point(v),point(origin));
    if(!Number.isFinite(numberValue(result.len))||result.len<=1e-8)throw new RangeError('An axis mask needs a nonzero direction');
    return {direction:unpack(result.direction),offset:numberValue(result.offset)};
  }
  function plane({origin=[0,0,0],along=[1,0,0],across=[0,0,1]}={}){
    const x=axis({axis:along}).direction;
    const q=unpack(I.across(point(x),point(numbers(across,3))));
    const z=axis({axis:across.map((_,i)=>q[i])}).direction;
    return {x,z,origin};
  }
  function supportsMask(mask){
    if(!mask)return true;
    const kind=typeof mask.type==='string'?mask.type:'';
    const projection=kind==='texture'?mask.projection:undefined;
    if(projection!==undefined&&!projection)return projection;
    return I.supports(kind,projection===undefined||typeof projection==='object'&&(projection.type??'plane')==='plane');
  }
  function reduce(layers,threshold=.004){
    const rows=[];
    const packed=Array.from(layers,layer=>{
      rows.push(layer);
      const c=layer.transmissionRGB;
      return {alpha:+layer.alpha,colored:!!c,red:c?.[0]!=null,green:c?.[1]!=null,blue:c?.[2]!=null,
        rgb:{x:+(c?.[0]??0),y:+(c?.[1]??0),z:+(c?.[2]??0)}};
    });
    const r=I.reduceLayers(packed,+threshold);
    const contributions=r.items.map(({index,weight,before,after})=>({...rows[index],weight:numberValue(weight),
      transmissionBefore:numberValue(before),transmission:numberValue(after)}));
    return {contributions,transmission:numberValue(r.transmission),...(r.colored&&{transmissionRGB:unpack(r.spectrum)})};
  }
  return {coverageMode,alpha,axis,plane,supportsMask,reduce};
}
