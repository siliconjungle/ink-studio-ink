import {retained} from './geometry-retained.mjs';
import {xyz,array} from './portfield-sample.mjs';
import {numberValue} from './numeric-values.mjs';
const numeric=v=>Number.isFinite(v)?v:{F64Bits:Number.isNaN(v)?'9221120237041090560':v<0?'18442240474082181120':'9218868437227405312'};

export function installHydro({ink,provide,load,compiledModule}){
  const I=ink('portfield_hydro');
  const budget=(n,max)=>Number.isSafeInteger(n)&&n>=1&&n<=max;
  const positive=n=>Number.isFinite(n)&&n>0;
  function grid(basin) {
    const source = basin?.grid, fields = basin?.fields,
      { origin, cell, columns, rows } = source ?? {},
      count = columns * rows;
    if (
      !Array.isArray(origin) || origin.length !== 2 || !origin.every(Number.isFinite) || !positive(cell) ||
      !budget(columns, 250000) || !budget(rows, 250000) || columns < 2 || rows < 2 || count > 250000 ||
      !['elevation', 'terrainHeight', 'drainageHeight', 'receiver', 'accumulation'].every(k => fields?.[k]?.length === count) ||
      typeof basin?.sample !== 'function'
    ) throw new Error('Terrain analysis needs a complete watershed result');
    const c={x:origin[0],z:origin[1],w:columns,h:rows,cell};
    const points=I.points(c);
    const lakes=points.map((p,i)=>!!(fields.lakeIds?fields.lakeIds[i]:basin.sample(...p)?.lakeId));
    const lookup=field=>(x,z)=>{
      if(!Number.isFinite(+x)||!Number.isFinite(+z))return null;
      const q=I.tap(c,+x,+z);
      return q.ids.length?numberValue(I.bilinear(q,q.ids.map(i=>numeric(field[i])))):null;
    };
    return {c,count,fields,lakes,points,lookup};
  }
  function breach(basin, { grade = 0.002, maxDepth = 1.25, maxLength = 25, maxPaths = 4000, maxVisits = 1500000 } = {}) {
    if (
      !positive(grade) || grade > 1 || !positive(maxDepth) || !positive(maxLength) ||
      !budget(maxPaths, 40000) || !budget(maxVisits, 10000000)
    ) throw new Error('Breaching needs positive grade, cut limits and a work budget');
    const module=compiledModule?compiledModule('portfield_breach'):{functions:ink('portfield_breach')};
    const B=module.functions;
    const {c,lakes,fields,lookup,points}=grid(basin);
    const raw=Array.from(fields.elevation),elevation=Float64Array.from(raw);
    const {pits,dry}=B.regions(c,raw,Array.from(fields.drainageHeight),lakes);
    const path=retained(module,{receiver:Array.from(fields.receiver),lakes},raw.length<=65536)('path');
    const channels=[],config={grade,maxDepth,maxLength,maxVisits};
    let visits=0;
    for(const {id,count} of pits){
      if(channels.length>=maxPaths)throw new Error('Breaching exceeds its path budget');
      const rows=path(id).map(i=>({id:i,natural:elevation[i],original:raw[i],lake:lakes[i],dry:dry[i]}));
      const draft=B.plan(c,config,rows,visits,count);
      if(draft.reason==='budget')throw new Error('Breaching exceeds its traversal budget');
      const level=draft.reason==='ask'?(basin.sample(...points[draft.last]).lakeLevel??elevation[draft.last]):0;
      const {edits,volume,from,reason}=B.resolve(c,draft,rows,level);
      visits=draft.visits;
      Object.freeze(from);
      if(reason)channels.push(Object.freeze({status:'blocked',reason,from}));
      else{
        for(const {id,y} of edits)if(!lakes[id])elevation[id]=y;
        const route=load('KIT.procedural.routes.polyline')(edits.map(edit=>edit.point));
        channels.push(Object.freeze({status:'ok',from,volume,route}));
      }
    }
    const work=Object.freeze({visits,depressionCount:channels.length});
    return Object.freeze({elevation,height:lookup(elevation),channels:Object.freeze(channels),work});
  }
  function incise(basin, { strength = 0.2, areaExponent = 0.45, slopeExponent = 1,
    areaUnit = 1, maxDepth = 1, steps = 3, minArea = 0, allow, maxWork = 10000000 } = {}) {
    if (
      ![strength, areaExponent, slopeExponent, minArea].every(n => Number.isFinite(n) && n >= 0) ||
      strength > 1000 || areaExponent > 8 || slopeExponent > 8 ||
      !positive(areaUnit) || !positive(maxDepth) || !budget(steps, 128) ||
      !budget(maxWork, 32000000) || (allow !== undefined && typeof allow !== 'function')
    ) throw new Error('Stream-power incision needs finite rates, exponents and limits');
    const {c,count,fields,lakes,points,lookup}=grid(basin);
    if(count*steps>maxWork)throw new Error('Stream-power incision exceeds its cell budget');
    const h=Array.from(fields.terrainHeight),receiver=Array.from(fields.receiver),areas=Array.from(fields.accumulation);
    const valid=I.candidates(lakes,receiver,areas,minArea);
    const accepted=allow?valid.map((flag,i)=>flag&&!!allow(...points[i],h[i])):valid;
    const result=I.incise(c,{strength,areaExponent,slopeExponent,areaUnit,maxDepth,steps},h,receiver,areas,accepted);
    const elevation=Float64Array.from(result,row=>numberValue(row.elevation)),depth=Float64Array.from(result,row=>numberValue(row.depth));
    return Object.freeze({elevation,depth,height:lookup(elevation),incision:lookup(depth)});
  }
  function habitat(basin, {
    wind = [1, 0], sun = [0.35, 0.8, 0.48], humidity = 0.75, rain = 0.025, uplift = 0.65,
    temperature = 0.7, lapse = 0.08, insolation = 0.2, vaporGain = 0.22,
    waterDistance, waterRange = 1.5
  } = {}) {
    if (
      !Array.isArray(wind) || wind.length !== 2 || !wind.every(Number.isFinite) || !positive(Math.hypot(...wind)) ||
      !Array.isArray(sun) || sun.length !== 3 || !sun.every(Number.isFinite) || !positive(Math.hypot(...sun)) ||
      ![humidity, rain, vaporGain].every(n => Number.isFinite(n) && n >= 0 && n <= 1) ||
      ![uplift, lapse, insolation].every(n => Number.isFinite(n) && n >= 0 && n <= 100) ||
      !Number.isFinite(temperature) || !positive(waterRange) ||
      (waterDistance !== undefined && typeof waterDistance !== 'function')
    ) throw new Error('Habitat fields need wind, a sun direction, and finite climate controls');
    const {c,fields,lakes,points,lookup}=grid(basin);
    const sweep=I.wind(c,wind);
    const distances=sweep.order.map(i=>{
      const d=lakes[i]?0:waterDistance?waterDistance(...points[i]):Infinity;
      if(typeof d!=='number'||Number.isNaN(d))throw new Error('Water distance must be numeric');
      return numeric(d);
    });
    const climate={sun:xyz(sun),humidity,rain,uplift,temperature,lapse,insolation,gain:vaporGain,waterRange};
    const rows=I.habitat(c,climate,sweep,Array.from(fields.terrainHeight),Array.from(fields.wetness??[]),distances);
    const arrays=Object.fromEntries(['precipitation','vapor','moisture','temperature','exposure','waterProximity']
      .map(name=>[name,Float64Array.from(rows,row=>numberValue(row[name]))]));
    const scalar=Object.entries(arrays).map(([key,data])=>[key,lookup(data)]);
    return Object.freeze({
      fields: Object.freeze(arrays),
      sample(x, z) {
        const first = scalar[0][1](x, z);
        if (first === null) return null;
        return Object.fromEntries(scalar.map(([key, get], i) => [key, i ? get(x, z) : first]));
      }
    });
  }

  const R=ink('portfield_river');
  const nonnegative=x=>Number.isFinite(x)&&x>=0;
  const limit=(x,lo,hi)=>Number.isSafeInteger(x)&&x>=lo&&x<=hi;
  function valid(route) {
    return route && positive(route.length) && typeof route.sample === 'function';
  }

  function meander(route, {
    spacing = 0.3, iterations = 7, curvatureGain = 0.05, smoothing = 0.12,
    amplitude = 0, wavelength = 4, maxShift = 1.25, seed = 0,
    cutoffDistance = 0, minLoop = 1.5, maxChecks = 600000, allow
  } = {}) {
    if (
      !valid(route) || ![spacing, wavelength, maxShift, minLoop].every(positive) ||
      ![curvatureGain, amplitude, smoothing, cutoffDistance].every(nonnegative) || smoothing > 1 ||
      !limit(iterations, 0, 128) || !limit(maxChecks, 1, 10000000) || !Number.isSafeInteger(seed) ||
      (allow !== undefined && typeof allow !== 'function')
    ) throw new Error('River meanders need a route, migration controls and bounded work');
    const samples=R.samples(route.length,spacing);
    if(!samples.length)throw new Error('River meanders exceed their sample budget');
    const phase=R.phase(seed>>>0,Array.from('river-meander',ch=>ch.charCodeAt(0)));
    const c={phase,spacing,iterations,gain:curvatureGain,smoothing,amplitude,wavelength,maxShift,len:route.length};
    const raw=samples.map(t=>xyz(route.sample(t).point));
    let points=raw;
    if(!allow)points=R.migrate(c,raw);
    else for(let pass=0;pass<=iterations;pass++){
      const moves=R.moves(c,raw,points,pass===0);
      points=R.accept(points,moves,moves.map(({p,check})=>!check||!!allow(...array(p))));
    }
    points=R.distinct(points);
    const polyline=load('KIT.procedural.routes.polyline'),cutoffs=[];
    let checked=0;
    while(cutoffDistance){
      let state=R.start(spacing,minLoop,cutoffDistance,checked);
      do{
        state=R.scan(points,state,!!allow,state.ask&&!!allow(...array(state.mid)),maxChecks);
      }while(state.ask);
      checked=state.checked;
      if(checked>maxChecks)throw new Error('River cutoffs exceed their comparison budget');
      if(!state.hi)break;
      const {cut,rest}=R.split(points,state);
      cutoffs.push(polyline(cut.map(array)));
      points=rest;
    }
    if(points.length<2)throw new Error('A migrated river must have distinct endpoints');
    return Object.freeze({route:polyline(points.map(array)),cutoffs:Object.freeze(cutoffs),work:Object.freeze({checked,iterations})});
  }
  function corridor(routes, height, {
    channelWidth = 0.4, floodWidth = 1.5, maxRise = 0.45, maxSlope = 0.4,
    leveeWidth = 0.42, leveeHeight = 0.16, step = 0.05, waterLevel
  } = {}) {
    if (
      !Array.isArray(routes) || routes.length > 16000 || !routes.every(valid) || typeof height !== 'function' ||
      ![channelWidth, floodWidth, maxRise, maxSlope, leveeWidth, step].every(positive) || floodWidth <= channelWidth ||
      !nonnegative(leveeHeight) || (waterLevel !== undefined && typeof waterLevel !== 'function')
    ) throw new Error('River corridors need routes, a height field and valid bank settings');
    const lines=routes.map((route,i)=>{
      if(!Array.isArray(route.points)||route.points.length<2)throw new Error('River corridors need polylines with world points');
      return {id:String(i),points:R.flatten(route.points.map(xyz))};
    });
    const index=load('KIT.procedural.contacts.field')(lines);
    const config={channelWidth,floodWidth,maxRise,maxSlope,leveeWidth,leveeHeight,step};
    const radius=R.radius(config);
    function sample(x,z){
      const hit=index.nearest([x,0,z],radius);
      if(!hit)return {floodplain:0,levee:0,river:null};
      const line=routes[hit.id];
      const base=numberValue(R.level(xyz(line.points[hit.segment]),xyz(line.points[hit.segment+1]),xyz(hit.point)));
      const river=waterLevel?waterLevel(base,hit,line):base;
      const h=R.probes(x,z,step).map(p=>numeric(+height(...p)));
      if(!Number.isFinite(river))throw new Error('River corridor height inputs must be finite');
      const {valid,...result}=R.sample(config,river,hit.distance,h);
      if(!valid)throw new Error('River corridor height inputs must be finite');
      return result;
    }
    return Object.freeze({sample,floodplain:(x,z)=>sample(x,z).floodplain,levee:(x,z)=>sample(x,z).levee,
      height:(x,z)=>numberValue(R.height(numeric(height(x,z)),sample(x,z).levee))});
  }
  for(const [key,fn] of Object.entries({incise,habitat,meander,corridor,breach}))provide('KIT.procedural.hydrology.'+key,fn);
}
