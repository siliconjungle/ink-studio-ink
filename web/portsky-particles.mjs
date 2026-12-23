import {point,xyz} from './geometry-values.mjs';
import {socketTools} from './portsky-volume.mjs';

export function particles(I){
  const {up,number,vector,unit,pose,keyOf}=socketTools(I);
  const zero=[0,0,0];
  const brand = Symbol.for('ink-studio.atmosphere-emitters');
  const presets = {
    smoke: { representation: 'volume', rate: 11, lifetime: [1.5, 2.8], speed: .85, spread: .31,
      wind: .65, size: .25, growth: 2.9, density: 1.45, color: '#84929f', breakup: .65 },
    steam: { representation: 'volume', rate: 17, lifetime: [.55, 1.3], speed: 1.8, spread: .5,
      wind: .4, size: .19, growth: 3, density: 1.9, color: '#c5d6d9', breakup: .4 },
    spray: { representation: 'splat', rate: 94, lifetime: [.36, .96], speed: 2.4, spread: 1.2,
      wind: .14, gravity: [0, -7.5, 0], size: .029, growth: .61, stretch: 2.1, opacity: .74, color: '#c1e6ef' },
    fog: { representation: 'volume', rate: 8, lifetime: [1.8, 3.6], speed: .24, spread: .27,
      wind: .58, size: .5, growth: 2.7, density: .51, color: '#a7bcc6', breakup: .29 }
  };
  function object(value, name) {
    if (!value || ![Object.prototype, null].includes(Object.getPrototypeOf(value)))
      throw new TypeError(name + ' needs an object');
    return value;
  }
  function name(value, label) {
    if (typeof value !== 'string' || !value.trim()) throw new TypeError(label + ' needs a name');
    return value;
  }
  function target(value) {
    if (typeof value === 'string') return Object.freeze({ socket: name(value, 'Atmosphere socket') });
    const { entity, socket, dir = up } = object(value, 'Atmosphere emitter socket');
    return Object.freeze({ entity: name(entity, 'Atmosphere entity'), socket: name(socket, 'Atmosphere socket'),
      dir: Object.freeze(unit(dir)) });
  }
  function socketTrack(value) {
    if (typeof value === 'function') return time => pose(value(time));
    object(value, 'Atmosphere socket');
    if (value.keys === undefined) {
      const fixed = pose(value);
      return () => fixed;
    }
    const { keys } = value;
    if (!Array.isArray(keys) || !keys.length || keys.length > 2048)
      throw new TypeError('Atmosphere socket needs 1 to 2048 keys');
    const frames = Array.from(keys, (key, i) => {
      object(key, 'Atmosphere socket key');
      const time = number(key.at, -1e9, 1e9, 'Atmosphere socket key time');
      if (i && time <= keys[i - 1].at) throw new RangeError('Atmosphere socket key times must increase');
      return { time, pose: pose(key) };
    });
    const packed=frames.map(({time,pose})=>({time,pose:{p:point(pose.p),dir:point(pose.dir)}}));
    return time=>{
      const current=I.interpolate(packed,time);
      return {p:xyz(current.p),dir:xyz(current.dir)};
    };
  }

  function emitter(raw, sockets) {
    const { id, preset, representation, socket, motion = {}, life = {}, style = {} } = object(raw, 'Atmosphere emitter');
    name(id, 'Atmosphere emitter ID');
    if (!Object.hasOwn(presets, preset)) throw new TypeError('Atmosphere preset needs smoke, steam, spray or fog');
    const base = presets[preset], kind = representation ?? base.representation;
    if (kind !== 'volume' && kind !== 'splat') throw new TypeError('Atmosphere representation needs volume or splat');
    const attachment = target(socket), socketAt = attachment.entity === undefined && sockets.get(attachment.socket);
    object(life, 'Atmosphere emitter life');
    const { start = 0, end = Infinity, fadeIn = .1, fadeOut = .52 } = life, lifetime = life.lifetime ?? base.lifetime;
    number(start, -1e9, 1e9, 'Atmosphere start');
    if (end !== Infinity) number(end, start, 1e9, 'Atmosphere end');
    if (!(end > start)) throw new RangeError('Atmosphere end must follow start');
    number(fadeIn, 0, 1, 'Atmosphere fade in');
    number(fadeOut, 0, 1, 'Atmosphere fade out');
    if (!Array.isArray(lifetime) || lifetime.length !== 2) throw new TypeError('Atmosphere lifetime needs a min and a max');
    const short = number(lifetime[0], .005, 24, 'Atmosphere lifetime');
    const long = number(lifetime[1], short, 24, 'Atmosphere lifetime');
    const rate = number(life.rate ?? base.rate, .1, 4096, 'Atmosphere particle rate');
    const count = I.capacity(rate,long);
    if (count > (kind === 'volume' ? 128 : 4096)) throw new RangeError('Atmosphere emitter exceeds its live particle budget');
    const label='atmosphere:'+id;
    const seed=raw.seed??I.hash(Array.from({length:label.length},(_,i)=>label.charCodeAt(i)));
    if (!Number.isSafeInteger(seed)) throw new TypeError('Atmosphere seed needs an integer');
    const clock={start,rate,short,long,seed,fadeIn,fadeOut};
    object(motion, 'Atmosphere emitter motion');
    const speed = number(motion.speed ?? base.speed, -1000, 1000, 'Atmosphere launch speed');
    const spread = number(motion.spread ?? base.spread, 0, 1000, 'Atmosphere velocity spread');
    const sourceRadius = number(motion.sourceRadius ?? 0, 0, 100, 'Atmosphere source radius');
    const wind = number(motion.wind ?? base.wind, 0, 8, 'Atmosphere wind influence');
    const gravity = vector(motion.gravity ?? base.gravity ?? zero, 1000, 'Atmosphere gravity');
    const drift = vector(motion.drift ?? zero, 1000, 'Atmosphere drift');
    object(style, 'Atmosphere emitter style');
    const size = number(style.size ?? base.size, .0001, 100, 'Atmosphere size');
    const growth = number(style.growth ?? base.growth, .01, 32, 'Atmosphere growth');
    const breakup = number(style.breakup ?? base.breakup ?? 0, 0, 1, 'Atmosphere breakup');
    const stretch = number(style.stretch ?? base.stretch ?? 1, 1, 24, 'Atmosphere stretch');
    const density = number(style.density ?? base.density ?? 1, 0, 64, 'Atmosphere density');
    const opacity = number(style.opacity ?? base.opacity ?? .55, 0, .99, 'Atmosphere opacity');
    const color = style.color ?? base.color;
    if (typeof color !== 'string' || !/^#[\da-f]{6}$/i.test(color)) throw new TypeError('Atmosphere color needs #rrggbb');
    const packed = I.packed(parseInt(color.slice(1,3),16),parseInt(color.slice(3,5),16),parseInt(color.slice(5),16));
    const lit = style.lit ?? true, emissive = style.emissive ?? false;
    if (typeof lit !== 'boolean' || typeof emissive !== 'boolean') throw new TypeError('Atmosphere lighting flags need true or false');
    const anisotropy = number(style.anisotropy ?? .18, -.85, .85, 'Atmosphere anisotropy');
    const step = number(style.step ?? I.step(size,growth), .001, 100, 'Atmosphere step');

    const motionParams={speed,spread,sourceRadius,wind,drift:point(drift),gravity:point(gravity),size,growth};
    function sample(time,context){
      const particles=[];
      for(const b of I.births(clock,end,time,kind==='volume'?density:opacity)){
        const source=socketAt?socketAt(b.birth):pose(context.socket?.(attachment,b.birth));
        if(!source)continue;
        const axis=point(source.dir),origin=I.origin(b.seed,point(source.p),axis,sourceRadius);
        const [dx,dz]=wind&&context.travel?context.travel(xyz(origin),b.birth,time):[0,0];
        particles.push(I.puff(b,origin,axis,motionParams,dx,dz));
      }
      return particles;
    }
    function volume(puffs){
      const {lo,hi}=I.bounds(puffs);
      const min=Object.freeze(xyz(lo)),max=Object.freeze(xyz(hi));
      if(!min.every((n,i)=>Number.isFinite(n)&&Number.isFinite(max[i])&&n<max[i]))
        throw new RangeError('Density needs finite XYZ bounds with positive extent');
      const field=Object.freeze({
        bounds:Object.freeze({min,max}),
        sample(x,y,z,time=0,context){
          if(x<lo.x||x>hi.x||y<lo.y||y>hi.y||z<lo.z||z>hi.z)return 0;
          const v=I.density(puffs,{x,y,z},breakup);
          if(!Number.isFinite(v)||v<0)throw new RangeError('Density samples must be finite and nonnegative');
          return v;
        },
        skip:undefined
      });
      return {type:'field',density,color,near:0,far:undefined,id,mediumKind:preset,lit,step,anisotropy,
        field,min:min.slice(),max:max.slice(),ramp:undefined,emissive:emissive?color:'#000000',emissiveGain:emissive ? .5 : 0};
    }
    function write(particles,out,first,birthIds){
      for(const row of I.rows(particles,first,count,stretch,opacity,packed,emissive)){
        if(birthIds)birthIds[row.index]=row.serial;
        out.set(row.data,row.index*16);
      }
    }
    return { kind, count, lifetime: long, attachment: socketAt ? null : attachment, sample, volume, write };
  }

  function compile(source) {
    if (source?.[brand]) return source;
    const { sockets = {}, emitters } = object(source, 'Atmosphere emitters');
    const fixed = new Map(Object.entries(object(sockets, 'Atmosphere sockets')).map(([id,value]) => [id,socketTrack(value)]));
    if (!Array.isArray(emitters) || emitters.length > 48) throw new TypeError('Atmosphere emitters need an array of at most 48');
    const entries = Array.from(emitters, entry => emitter(entry, fixed));
    if (new Set(emitters.map(entry => entry.id)).size !== entries.length) throw new TypeError('Atmosphere emitter IDs must be unique');
    const layout=I.plan(entries.map(entry=>({volume:entry.kind==='volume',capacity:entry.count,lifetime:entry.lifetime,target:entry.attachment?keyOf(entry.attachment):""})));
    const {count,lifetime,offsets}=layout;
    const splats=layout.splats.map(i=>entries[i]),media=layout.media.map(i=>entries[i]);
    if(!layout.allowed)
      throw new RangeError('Atmosphere emitters exceed the scene particle budget');
    const targets=layout.targets.map(i=>entries[i].attachment);
    function frame(time, { volumes = true, ...context } = {}) {
      number(time, -1e9, 1e9, 'Atmosphere frame time');
      const fields = [];
      if (volumes) for (const entry of media) {
        const particles = entry.sample(time, context);
        if (particles.length) fields.push(entry.volume(particles));
      }
      const droplets = splats.map(entry => entry.sample(time, context));
      return {
        volumes: fields, count,
        write(out, first = 0, birthIds) {
          if (!(out instanceof Float32Array) || !Number.isSafeInteger(first) || first < 0 || out.length < (first+count)*16)
            throw new RangeError('Atmosphere splat buffer is too small');
          out.fill(0, first*16, (first+count)*16);
          if (birthIds) birthIds.fill(NaN, first, first+count);
          splats.forEach((entry,i) => {
            entry.write(droplets[i],out,first+offsets[i],birthIds);
          });
          return out;
        }
      };
    }
    return Object.freeze({ [brand]: true, targets: Object.freeze(targets), lifetime, frame });
  }
  function settings(authored, override) {
    const source = override === true ? authored : override ?? authored;
    return source == null || source === false ? null : compile(source);
  }

  return {compile,settings};
}
