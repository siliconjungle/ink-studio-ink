import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';
import {freeze} from './portfield-data.mjs';

const NamedNoiseCells = ['worley','voronoi','cellular'];
const NamedNoiseStacks = ['fractal','ridged'];
const NamedNoiseIntegerPeriods = (family, carrier) =>
  ['perlin','white','gaussian',...NamedNoiseCells].includes(family) ||
  NamedNoiseStacks.includes(family) && (carrier ?? 'perlin') === 'perlin';


export function installNoise({compiledModule,load,provide}){
  const module=compiledModule('portfield_noise');
  const root='KIT.procedural.generator.';
  function noise(definition={type:'simplex',axes:['x','y']},{seed=0}={}){
    return load('KIT.procedural.fields.compile')(definition,{seed});
  }
  provide(root+'noise',noise,{partial:true});
  provide(root+'operations.proc%2Enoise.run',({definition,options},{seed})=>({
    value:noise(definition,{seed,...options})
  }),{partial:true});

  const dimensions = Object.freeze({
    perlin:[2,3,4], simplex:[2,3,4], gaussian:[2,3,4], white:[2,3,4], blue:[2],
    worley:[2,3], voronoi:[2,3], cellular:[2,3], fractal:[2,3,4], ridged:[2,3,4],
    anisotropic:[2], directional:[2]
  });
  const extra = {
    gaussian:['mean','deviation'], blue:['rankSize','sigma','density'],
    worley:['metric','jitter'], voronoi:['metric','jitter'], cellular:['metric','jitter'],
    fractal:['carrier','octaves','octaveRange','gain','lacunarity'], ridged:['carrier','octaves','octaveRange','gain','lacunarity'],
    anisotropic:['angle','aspect'], directional:['angle','wander']
  };
  const isCells = family => NamedNoiseCells.includes(family);
  const isStack = family => NamedNoiseStacks.includes(family);
  const phaseControls = ['disorder','animationSpeed'];
  const canEvolve = family => !['blue','white','gaussian'].includes(family);
  const finite = Number.isFinite, integer = Number.isSafeInteger, TAU = 2 * Math.PI;
  const range = (n,min,max) => finite(n) && n >= min && n <= max;
  const list = (values,count,test) => Array.isArray(values) && values.length === count && Array.from(values).every(test);
  function settings(family, options) {
    if (!Object.hasOwn(dimensions,family) || !options||typeof options!=='object'||Array.isArray(options)||![Object.prototype,null].includes(Object.getPrototypeOf(options)) ||
        Object.keys(options).some(key => !['dimension','seed','periods','output',...(extra[family] ?? []),
          ...(canEvolve(family) ? phaseControls : [])].includes(key)))
      throw new TypeError('Unknown named noise family or option');
    const { dimension = 2, seed = 0, output = 'unit' } = options;
    if (!dimensions[family].includes(dimension) || !integer(seed) || !['unit','native'].includes(output))
      throw new RangeError('Invalid dimensions, seed or noise sample encoding');
    const { periods = Array(dimension).fill(null) } = options;
    if (!list(periods,dimension,n => n === null || range(n,1e-4,1e6) &&
        (!NamedNoiseIntegerPeriods(family) || isStack(family) || integer(n))))
      throw new RangeError('Invalid per-axis noise periods');
    return { dimension,seed,periods:periods.slice(),output };
  }

  function create(family, options = {}, time = 0) {
    const { dimension,seed,periods,output } = settings(family,options);
    const stack=isStack(family),animated=canEvolve(family);
    const {disorder=0,animationSpeed=0}=options;
    if(animated&&(!range(disorder,-1e6,1e6)||!range(animationSpeed,-64,64)||
      animationSpeed!==0&&!finite(1/animationSpeed)||!range(time,-1e7,1e7)))
      throw new RangeError('Invalid noise disorder phase, animation speed or sample time');
    const {angle=0,aspect=4,wander=.26}=options;
    if(!finite(angle)||!range(aspect,1,128)||!range(wander,0,4))
      throw new RangeError('Invalid noise angle, aspect or directional wander');
    const {carrier=stack?'perlin':family,octaves=4,gain=.5,lacunarity=2}=options;
    if(stack&&(!['perlin','simplex'].includes(carrier)||!integer(octaves)||!range(octaves,1,8)||
        !range(gain,0,1)||!range(lacunarity,1,4)))
      throw new RangeError('Invalid fractal carrier, octave count, gain or lacunarity');
    const {octaveRange=[0,stack?octaves-1:0]}=options;
    if(Object.hasOwn(options,'octaveRange')&&Object.hasOwn(options,'octaves'))
      throw new TypeError('Choose octaveRange or octaves for a noise stack');
    if(!list(octaveRange,2,n=>integer(n)&&range(n,0,7))||octaveRange[0]>octaveRange[1])
      throw new RangeError('Noise octave range needs ordered inclusive bounds from zero to seven');
    const [first,last]=octaveRange;
    const {mean=0,deviation=1,metric='euclidean',jitter=1}=options;
    if(!range(mean??0,-1e6,1e6))throw new RangeError('Randomness: invalid normal mean');
    if(!range(deviation??1,1e-8,1e6))throw new RangeError('Randomness: invalid normal deviation');
    if(!['euclidean','manhattan','chebyshev'].includes(metric)||!range(jitter,0,1))
      throw new RangeError('Cell noise needs a distance metric and jitter from zero to one');
    const salt=module.functions.salt(Array.from('noise lattice/'+seed,ch=>ch.charCodeAt(0)));
    let ranks;
    const {rankSize=[32,32],sigma=1.4,density=.13}=options;
    if(family==='blue'){
      if(!list(rankSize,2,n=>integer(n)&&range(n,4,96))||!range(sigma,.35,8)||!range(density,1e-6,.499999)||
        periods.some((n,i)=>n!==null&&(!integer(n)||n%rankSize[i])))
        throw new RangeError('Blue noise periods must be multiples of its 4–96 texel rank tile');
      ranks=load('KIT.procedural.materials.blueNoise')({width:rankSize[0],height:rankSize[1],sigma,density,seed:salt});
    }
    const plan=module.functions.plan({family,periods:periods.map(p=>p??0),seed:salt,disorder,
      speed:animationSpeed,time:animated?time:0,first,last,gain,lac:lacunarity,carrier,angle,aspect,wander,metric,jitter,mean:mean??0,deviation:deviation??1});
    if(plan.error===1)throw new RangeError('Perlin needs integer lattice periods');
    if(plan.error===2)throw new Error('Periodic lattice needs positive integer periods or null per axis');
    const defaults=stack?{carrier,octaves:last-first+1,octaveRange:octaveRange.slice(),gain,lacunarity}:
      isCells(family)?{metric,jitter}:family==='gaussian'?{mean,deviation}:
      ranks?{rankSize:rankSize.slice(),sigma,density}:family==='anisotropic'?{angle,aspect}:family==='directional'?{angle,wander}:{};
    const animation=animated?{disorder,animationSpeed,loopSeconds:plan.loopTime||null,phase:plan.phase}:{};
    const units=isCells(family)&&family!=='voronoi'&&output==='native'?'noise-cells':'unitless';
    const spec=freeze({family,dimension,seed,periods,output,units,
      tiling:plan.tiling,...defaults,...animation});
    const evaluate=retained(module,plan)('sample');
    function value(...p){
      if(!list(p,dimension,n=>range(n,-5e7,5e7)))throw new RangeError('Noise coordinates must match the field dimension');
      if(ranks)return ranks.sample(...module.functions.foldPoint(plan.c.periods,p));
      return numberValue(evaluate(p,output==='unit'));
    }
    const field=(...p)=>value(...p.slice(0,dimension));
    return Object.freeze(Object.assign(field,{value,spec,cost:plan.cost}));
  }
  provide(root+'operations.proc%2EnoiseFamily.run',({family,options,time},{seed})=>{
    const value=create(family,{seed,...options},time);
    return {value,info:value.spec};
  });
}
