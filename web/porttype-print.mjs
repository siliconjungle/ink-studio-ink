import {point} from './geometry-values.mjs';

export function screenPrint(I,{shapes,channels}){
  const prepared = new WeakSet(),
    cache = new WeakMap(),
    buffers = new WeakMap();

  const record = (v, keys, name) => {
    if (!v || Object.getPrototypeOf(v) !== Object.prototype || Object.keys(v).some(k => !keys.includes(k)))
      throw new TypeError('Screen print: invalid ' + name);
  };
  const color = (v, name) => {
    if (typeof v === 'string' && /^#[a-f\d]{6}$/i.test(v))
      v = [1, 3, 5].map(i => I.divide(parseInt(v.slice(i, i + 2), 16),255));
    return vector(v, 3, 0, 1, name);
  };
  const presets = Object.freeze(['mono', 'duotone', 'cmyk']);
  function preset(name = 'duotone', overrides = {}) {
    const definitions = {
      mono: { plates: [{ id: 'key', ink: '#17334b', channel: 'luma', angle: I.angle(1,4) }] },
      duotone: {
        plates: [
          { id: 'blue', ink: '#14607e', channel: 'luma', angle: I.angle(1,12), gamma: 1.25 },
          { id: 'vermilion', ink: '#ed6744', channel: 'midtone', angle: I.angle(1,3), gain: 0.78 }
        ]
      },
      cmyk: {
        paper: '#f8f0dc',
        plates: [
          { id: 'cyan', ink: '#1db5d0', channel: 'cyan', angle: I.angle(1,12) },
          { id: 'magenta', ink: '#db387d', channel: 'magenta', angle: I.angle(5,12) },
          { id: 'yellow', ink: '#f5d839', channel: 'yellow', angle: 0 },
          { id: 'key', ink: '#253039', channel: 'black', angle: I.angle(1,4) }
        ]
      }
    };
    if (!presets.includes(name)) throw new TypeError('Screen print: unknown recipe');
    return prepare({ ...definitions[name], ...overrides });
  }
  function prepare(value = true) {
    if (value === false || value === undefined) return null;
    if (prepared.has(value)) return value;
    if (value && typeof value === 'object' && cache.has(value)) return cache.get(value);
    if (typeof value === 'string') return preset(value);
    if (value === true) value = {};
    record(
      value,
      [
        'paper',
        'spacing',
        'space',
        'strength',
        'contrast',
        'exposure',
        'dotGain',
        'blackGeneration',
        'grain',
        'grainScale',
        'seed',
        'lighting',
        'plates'
      ],
      'settings'
    );
    const {
      paper = '#f6e9cc',
      spacing = 0.22,
      space = 'surface',
      strength = 1,
      contrast = 1,
      exposure = 0,
      dotGain = 0,
      blackGeneration = 0.82,
      grain = 0.035,
      grainScale = 16,
      seed = 1,
      lighting = 0,
      plates = [{ id: 'key', ink: '#17334b', channel: 'luma', angle: I.angle(1,4) }]
    } = value;
    if (!['surface', 'screen'].includes(space) || !Array.isArray(plates) || !plates.length || plates.length > 6)
      throw new TypeError('Screen print: invalid space or ink plate budget');
    const ids = new Set(),
      p = {
        paper: color(paper, 'paper'),
        spacing: number(spacing, 0.001, 4096, 'spacing'),
        space,
        strength: number(strength, 0, 1, 'strength'),
        contrast: number(contrast, 0.1, 4, 'contrast'),
        exposure: number(exposure, -2, 2, 'exposure'),
        dotGain: number(dotGain, -0.25, 0.25, 'dot gain'),
        blackGeneration: number(blackGeneration, 0, 1, 'black generation'),
        grain: number(grain, 0, 0.3, 'grain'),
        grainScale: number(grainScale, 1, 64, 'grain scale'),
        seed: number(seed, 0, 4294967295, 'seed'),
        lighting: number(lighting, 0, 1, 'lighting')
      };
    if (!Number.isInteger(seed)) throw new RangeError('Screen print: seed must be uint32');
    p.plates = Object.freeze(
      plates
        .map((raw, index) => {
          record(
            raw,
            [
              'id',
              'ink',
              'shape',
              'channel',
              'angle',
              'frequency',
              'offset',
              'gain',
              'gamma',
              'range',
              'opacity',
              'order',
              'blend',
              'invert',
              'enabled'
            ],
            'plate'
          );
          const {
            id = 'ink-' + index,
            ink = '#17334b',
            shape = 'circle',
            channel = 'luma',
            angle = 0,
            frequency = 1,
            offset = [0, 0],
            gain = 1,
            gamma = 1,
            range = [0, 1],
            opacity = 1,
            order = index,
            blend = 'overprint',
            invert = false,
            enabled = true
          } = raw;
          if (
            typeof id !== 'string' ||
            !id.length ||
            id.length > 128 ||
            ids.has(id) ||
            !shapes.includes(shape) ||
            !channels.includes(channel) ||
            !['overprint', 'knockout'].includes(blend) ||
            typeof invert !== 'boolean' ||
            typeof enabled !== 'boolean'
          )
            throw new TypeError('Screen print: invalid or duplicate ink plate');
          ids.add(id);
          const r = vector(range, 2, 0, 1, 'range');
          if (!I.validRange(r[0],r[1])) throw new RangeError('Screen print: plate range must increase');
          if (!Number.isSafeInteger(order)) throw new RangeError('Screen print: order must be an integer');
          return Object.freeze({
            id,
            ink: color(ink, 'ink'),
            shape,
            channel,
            angle: number(angle, I.angle(-8,1), I.angle(8,1), 'angle'),
            frequency: number(frequency, 0.125, 8, 'frequency'),
            offset: vector(offset, 2, -8, 8, 'registration'),
            gain: number(gain, 0, 2, 'gain'),
            gamma: number(gamma, 0.25, 4, 'gamma'),
            range: r,
            opacity: number(opacity, 0, 1, 'opacity'),
            order: number(order, -1024, 1024, 'order'),
            blend,
            invert,
            enabled,
            index
          });
        })
        .sort((a, b) => a.order - b.order || a.index - b.index)
        .map(({ index, ...p }) => Object.freeze(p))
    );
    Object.freeze(p);
    prepared.add(p);
    cache.set(value, p);
    return p;
  }

  function number(v,lo,hi,name){
    if(!Number.isFinite(v)||!I.within(v,lo,hi))throw new RangeError('Screen print: invalid '+name);
    return v;
  }
  function vector(v,n,lo,hi,name){
    if(!Array.isArray(v)||v.length!==n)throw new TypeError('Screen print: invalid '+name);
    return Object.freeze(Array.from(v,x=>number(x,lo,hi,name)));
  }
  function mark(shape,u,v,area,footprint=0){
    if(!shapes.includes(shape))throw new TypeError('Screen print: unknown screen');
    number(u,-1e12,1e12,'screen coordinate');
    number(v,-1e12,1e12,'screen coordinate');
    number(area,0,1,'coverage');
    number(footprint,0,1e6,'footprint');
    return I.mark(shapes.indexOf(shape),u,v,area,footprint);
  }
  function separate(definition,rgb,{light=1}={}){
    const p=prepare(definition);
    if(!p)return [];
    const color=vector(rgb,3,0,1,'sample color');
    number(light,0,1,'lighting');
    const c=point(color.map((v,i)=>I.expose(v,p.paper[i],p.exposure,p.lighting,light)));
    return p.plates.map(plate=>{
      const value=I.channel(c,p.blackGeneration,channels.indexOf(plate.channel));
      const area=I.area(value,p.contrast,plate.invert,...plate.range,plate.gamma,plate.gain,p.dotGain);
      return {id:plate.id,area:plate.enabled?area:0,plate};
    });
  }
  function shade(definition,uv,rgb,{footprint=0,screen,light=1}={}){
    const p=prepare(definition);
    if(!p)return rgb;
    vector(uv,2,-1e6,1e6,'surface coordinate');
    vector(rgb,3,0,1,'sample color');
    number(footprint,0,1e6,'footprint');
    number(light,0,1,'lighting');
    if(p.space==='screen'){
      if(!screen)throw new TypeError('Screen print: screen-space sampling needs pixel coordinates');
      uv=vector(screen,2,-1e6,1e6,'pixel coordinate');
      footprint=1;
    }
    const plates=separate(p,rgb.map(v=>I.illuminate(v,p.lighting,light)));
    const [x,y]=uv.map(v=>I.divide(v,p.spacing)),width=I.divide(footprint,p.spacing);
    const grain=I.grain(x,y,p.grainScale,p.seed,width,p.grain);
    let result=p.paper.map(v=>I.product(v,grain));
    for(const {area,plate:q} of plates){
      const pos=I.plate(x,y,q.angle,q.frequency,...q.offset,width);
      const a=mark(q.shape,pos.x,pos.y,area,pos.z);
      result=result.map((v,i)=>I.blend(v,p.paper[i],q.ink[i],a,q.opacity,q.blend==='overprint'));
    }
    return result.map((v,i)=>I.clamp(I.mix(rgb[i],v,p.strength)));
  }
  function pack(definition){
    const p=prepare(definition);
    if(!p)throw new TypeError('Screen print: expected a recipe');
    if(buffers.has(p))return buffers.get(p);
    const data=new Float32Array(16+16*p.plates.length);
    data.set([...p.paper,p.strength,p.spacing,p.contrast,p.exposure,p.dotGain,p.grain,p.grainScale,
      I.low(p.seed),I.high(p.seed),p.blackGeneration,+(p.space==='screen'),p.plates.length,p.lighting]);
    p.plates.forEach((q,i)=>{
      const {x,y}=I.direction(q.angle);
      data.set([...q.ink,q.opacity,shapes.indexOf(q.shape),channels.indexOf(q.channel),x,y,
        q.frequency,...q.offset,q.gain,q.gamma,...q.range,I.flags(q.blend==='knockout',q.invert,q.enabled)],16+i*16);
    });
    buffers.set(p,data);
    return data;
  }
  return {prepare,preset,mark,separate,shade,pack};
}
