import {freeze} from './portfield-data.mjs';
export function installWater({ink,provide,load,original}){
  const I=ink('portfield_water'),prefix='KIT.procedural.waterBodies.';
  const tileScenes=new WeakMap();
  const ranged = (n,a,b) => Number.isFinite(n) && n>=a && n<=b;
  const tuple = (v,a,b) => Array.isArray(v) && v.length===2 && Array.from(v).every(n=>ranged(n,a,b));

  function detailSettings(value) {
    if (value === undefined || value === false) return undefined;
    if (value === true) value = {};
    if (!value || Object.getPrototypeOf(value)!==Object.prototype ||
        Object.keys(value).some(key=>!['core','stretch','direction','rotation','distance','cluster'].includes(key)))
      throw new TypeError('Invalid reflection detail settings');
    const {core=.6,stretch=[2,.55],direction='ripple',rotation=0,distance,cluster=3} = value;
    if (!ranged(core,0,1) || !tuple(stretch,0,64) || !['ripple','surface'].includes(direction) ||
        !Number.isFinite(rotation) || !Number.isFinite(Math.fround(rotation)) ||
        !Number.isInteger(cluster) || !ranged(cluster,1,16) ||
        distance!==undefined && (!tuple(distance,0,1e6) || Math.fround(distance[1])<=Math.fround(distance[0])))
      throw new RangeError('Reflection detail needs core in [0,1], stretch in [0,64], a direction, an increasing distance and cluster in [1,16]');
    return {core,stretch:stretch.slice(),direction,rotation,cluster,...(distance && {distance:distance.slice()})};
  }

  const settingsRecord=value=>value&&Object.getPrototypeOf(value)===Object.prototype;
  const range=(n,lo,hi)=>Number.isFinite(n)&&n>=lo&&n<=hi;
  function band(value,limit,label) {
    if(value===false)return false;
    if(!Array.isArray(value)||value.length!==2||!Array.from(value).every(n=>range(n,0,limit))||value[0]>value[1])
      throw new RangeError('Reflection proxy '+label+' needs an ordered pair');
    return value.slice();
  }
  function proxySettings(value, roughness=0) {
    if(value===undefined||value===false)return;
    if(!settingsRecord(value)||Object.keys(value).some(key=>!['distance','roughness','roughnessRange','probe','probeSize'].includes(key)))
      throw new TypeError('Invalid reflection proxy settings');
    const {distance=[7,12],roughnessRange=[.5,.85],roughness:surface=roughness,probe,probeSize=32}=value;
    if(!range(surface,0,1)||probe!==undefined&&(typeof probe!=='string'||!probe.trim()||probe.length>256)||
        ![16,32,64].includes(probeSize))
      throw new RangeError('Reflection proxy needs roughness in [0,1] and an optional named 16, 32 or 64 pixel probe');
    return {distance:band(distance,10000,'distance'),roughnessRange:band(roughnessRange,1,'roughness'),
      roughness:surface,...(probe!==undefined&&{probe,probeSize})};
  }
  const bounded = (value, min, max, name) => {
    if (!Number.isFinite(value) || value < min || value > max)
      throw new RangeError(name + ' must be between ' + min + ' and ' + max);
    return value;
  };
  const record = (value, keys, name) => {
    if (!value || typeof value !== 'object' || Array.isArray(value) ||
        Object.keys(value).some(key => !keys.includes(key)))
      throw new TypeError('Invalid ' + name);
  };
  function color(value, name) {
    if (typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value))
      value = I.color(value.slice(1).match(/../g).map(channel => parseInt(channel,16)));
    if (!Array.isArray(value) || value.length !== 3)
      throw new TypeError(name + ' must be a hex color or an RGB triple');
    return Object.freeze(Array.from(value, channel => bounded(channel, 0, 1, name)));
  }
  function material(options = {}) {
    record(options, ['absorption', 'reflection', 'scattering', 'scatteringColor', 'reflectionColor', 'depth', 'coverage'], 'optical material');
    const { absorption = 0, reflection = 0, scattering = 0, scatteringColor, reflectionColor = '#ffffff', depth = {} } = options;
    record(depth, ['thickness', 'scale'], 'optical depth');
    const result = Object.freeze({
      absorption: bounded(absorption, 0, 32, 'Absorption'),
      reflection: bounded(reflection, 0, 1, 'Reflection'),
      scattering: bounded(scattering, 0, 32, 'Scattering'),
      coverage: bounded(options.coverage ?? 0, 0, 1, 'Slab coverage'),
      ...(scatteringColor !== undefined && { scatteringColor: color(scatteringColor, 'Scattering color') }),
      reflectionColor: color(reflectionColor, 'Reflection color'),
      depth: Object.freeze({
        thickness: bounded(depth.thickness ?? 1, 0.0001, 1024, 'Optical thickness'),
        scale: bounded(depth.scale ?? 1, 0, 32, 'Optical depth scale')
      })
    });
    return result;
  }
  const number = value => Number.isFinite(value) && Number.isFinite(Math.fround(value));
  const pair = value => Array.isArray(value) && value.length === 2 && number(value[0]) && number(value[1]);
  const unit = value => number(value) && value >= 0 && value <= 1;
  const name = value => typeof value === 'string' && value.trim().length > 0;
  const compare = (a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0;

  function optics({
    optical, reflection, tint = [0.05, 0.25, 0.31], extinction = [0.8, 0.32, 0.18],
    surfaceColor = [0.46, 0.75, 0.79], surface = 0.22,
    refraction = 1.5, foam = 0.45, caustics = 0.26,
    deepTint, depthRange = [0.25, 3],
    sediment: { color = [0.71, 0.62, 0.39], strength = 0, height = 0.3, scale = 10 } = {}
  } = {}) {
    const rgb = values => Array.isArray(values) && values.length === 3 && Array.from(values).every(unit);
    if (!rgb(tint) || !rgb(surfaceColor) || !Array.isArray(extinction) || extinction.length !== 3 ||
        !Array.from(extinction).every(v => number(v) && v >= 0 && v <= 32) ||
        ![surface, foam, caustics, strength].every(unit) || !number(refraction) || refraction < 0 || refraction > 4 ||
        (deepTint !== undefined && !rgb(deepTint)) || !pair(depthRange) || depthRange[0] < 0 ||
        !(Math.fround(depthRange[1]) > Math.fround(depthRange[0])) || !rgb(color) ||
        !number(height) || height < 1e-4 || !number(scale) || scale <= 0 || scale > 64)
      throw new RangeError('Invalid water optics');
    if (reflection !== undefined && (!name(reflection?.plane) ||
        !number(reflection.distortion ?? 5) || (reflection.distortion ?? 5) < 0 || (reflection.distortion ?? 5) > 64 ||
        !number(reflection.blur ?? 0) || (reflection.blur ?? 0) < 0 || (reflection.blur ?? 0) > 16))
      throw new RangeError('Water reflection needs a plane ID, distortion in [0,64] and blur in [0,16]');
    const detail = reflection && detailSettings(reflection.detail);
    const proxy=reflection && proxySettings(reflection.proxy,I.roughness(reflection.blur??0));
    const binding = reflection && { plane: reflection.plane, distortion: reflection.distortion ?? 5, blur: reflection.blur ?? 0,
      ...(detail && {detail}), ...(proxy&&{proxy}) };
    const profile = optical === undefined ? undefined : material(optical);
    if (profile) {
      const medium=I.medium(profile.absorption,profile.scattering,profile.depth.scale,profile.scatteringColor??tint,deepTint??[]);
      tint = medium.tint;
      extinction = medium.extinction;
      surface = profile.reflection;
      surfaceColor = profile.reflectionColor;
      if (deepTint) deepTint = medium.deep;
    }
    return freeze({ ...(profile && { optical: profile }), ...(binding && { reflection: binding }), tint: tint.slice(), extinction: extinction.slice(), surfaceColor: surfaceColor.slice(),
      surface, refraction, foam, caustics, deepTint: deepTint?.slice() ?? tint.slice(), depthRange: depthRange.slice(),
      sediment: { color: color.slice(), strength, height, scale }, styled: deepTint !== undefined || strength > 0 });
  }

  const C=ink('portfield_columns');
  // Keep the renderer-owned objects for Studio's private WeakMap. The public
  // query adapter reads the same sampled columns, without resampling the user.
  const rendererBodies=new WeakMap(),sceneInputs=new WeakMap();
  function create({id,bounds,resolution=[1,1],sample,optics}={}){
    const rows=[];
    const capture=(x,z)=>{
      const row=sample(x,z);
      if(row==null){
        rows.push({bed:0,surface:0,current:[0,0]});
        return null;
      }
      const {bed,surface,current=[0,0]}=row;
      const column={bed,surface,current:Array.isArray(current)?current.slice():current};
      rows.push(column);
      return column;
    };
    const renderer=original(prefix+'create')({id,bounds,resolution,optics,sample:typeof sample==='function'?capture:sample});
    const [nx,nz]=resolution;
    const grid=C.grid(bounds.min,bounds.max,nx,nz),state=C.body(grid,rows);
    function columnAt(x,z){
      if(!Number.isFinite(x)||!Number.isFinite(z))return null;
      const cell=state.cells[C.index(grid,x,z)];
      if(!cell)return null;
      const hit=C.column(cell);
      return hit.depth>0?hit:null;
    }
    function particles({count=64,seed=0}={}){
      if(!Number.isInteger(count)||count<0||count>10000||!Number.isSafeInteger(seed))
        throw new RangeError('Water particles need a count from 0 to 10000 and an integer seed');
      return C.particles(state,Array.from({length:id.length},(_,i)=>id.charCodeAt(i)),seed>>>0,count);
    }
    const body=Object.freeze({...renderer,columnAt,shoreline:()=>C.shoreline(state),particles});
    rendererBodies.set(body,renderer);
    return body;
  }
  function fromShallowWater(snapshot,{id,resolution=[snapshot?.width,snapshot?.height],optics}={}){
    if(typeof snapshot?.sample!=='function')throw new TypeError('Expected a shallow-water snapshot');
    return create({id,resolution,optics,bounds:snapshot.bounds,sample(x,z){
      const local=snapshot.sample(x,z);
      if(!local||!C.wetDepth(+local.depth||0))return null;
      return {bed:local.bed,surface:local.level,current:local.velocity};
    }});
  }
  function fromSpans(grid,options){
    // Keep the private renderer atlas for scene packing. Public medium queries
    // use the span columns directly, including connected layers across IDs.
    const renderer=original(prefix+'fromSpans')(grid,options);
    const labels=new Map(renderer.media.map((row,i)=>[row.id,i+1]));
    const kind=v=>v==='water'?1:v==='air'?2:0;
    const media=Object.freeze(renderer.media.map(row=>{
      function query(x,y,z){
        const at=grid.locate(x,z);
        if(!at||!Number.isFinite(y)||y<grid.bounds.min[1]||y>=grid.bounds.max[1])return null;
        const column=grid.column(...at);
        const hit=C.probe(column.map(r=>({top:r.max,kind:kind(r.kind),
          label:labels.get(r.id??(r.kind==='water'?renderer.id:null))??0})),y,kind(row.kind),labels.get(row.id));
        return {...hit,row:column[hit.index]};
      }
      const sdf=(x,y,z)=>query(x,y,z)?.distance??1;
      if(row.kind==='air')return Object.freeze({...row,sdf});
      return Object.freeze({...row,sdf,surfaceAt(x,y,z){
        const hit=query(x,y,z);
        if(!hit)throw new TypeError("Cannot read properties of null (reading 'max')");
        return hit.top;
      },current:(x,y,z)=>(query(x,y,z)?.row??null).current});
    }));
    const body=Object.freeze({...renderer,media});
    rendererBodies.set(body,renderer);
    return body;
  }
  function scene(bodies,{airPockets=[]}={}){
    const host=original(prefix+'scene');
    const inputs=Array.isArray(bodies)?bodies.map(b=>rendererBodies.get(b)??b):bodies;
    // The host validates private span/body tags and owns the renderer atlas.
    const result=host(inputs,{airPockets});
    const sorted=inputs.slice().sort(compare);
    const shape=C.scene(sorted.map(b=>({min:(b.grid??b).bounds.min,max:(b.grid??b).bounds.max,layered:!!b.grid})));
    if(shape.left!==shape.right)throw new RangeError('Water body bounds overlap: '+sorted[shape.left].id+' and '+sorted[shape.right].id);
    const pockets=result.media.slice(result.media.length-airPockets.length);
    sceneInputs.set(result,{physical:shape.physical.map(i=>sorted[i]),pockets});
    return result;
  }
  function combine(...scenes){
    const present=scenes.filter(Boolean);
    if(present.length<2)return present[0];
    if(present.some(s=>!sceneInputs.has(s)))return original(prefix+'combine')(...scenes);
    const rows=[],token=v=>rows.push(v)-1;
    const plan=C.combine(present.map(s=>{
      const {physical,pockets}=sceneInputs.get(s);
      return {physical:physical.map(token),pockets:pockets.map(token)};
    }));
    return scene(plan.physical.map(i=>rows[i]),{airPockets:plan.pockets.map(i=>rows[i])});
  }
  for(const [key,fn] of Object.entries({create,fromShallowWater,fromSpans,scene,combine}))provide(prefix+key,fn,{partial:true});
  function sceneFromSpans(tiles,{previous,optics:look,onWork}={}){
    const old=tileScenes.get(previous);
    // External scenes may still carry only the original private cache.
    if(previous!==undefined&&!old)return original(prefix+'sceneFromSpans')(tiles,{previous,optics:look,onWork});
    if(!Array.isArray(tiles)||tiles.length>4096||new Set(tiles).size!==tiles.length||
      !Array.from(tiles).every(load('KIT.procedural.verticalSpans.isGrid'))||
      onWork!==undefined&&typeof onWork!=='function')
      throw new TypeError('Expected span grids and an optional previous span water scene and work callback');
    const key=typeof look==='function'?look:JSON.stringify(optics(look??undefined));
    const labels=new Map(),prior=old?.bodies??new Map();
    const label=id=>{
      if(!labels.has(id))labels.set(id,labels.size);
      return labels.get(id);
    };
    const ids=tiles.map(grid=>'span/'+grid.bounds.min.join('/'));
    const previousIds=Array.from(prior.values(),body=>body.id);
    const plan=I.transition(tiles.map((grid,i)=>({active:!!(grid.hasWater||grid.hasNamedAir),
      prior:prior.has(grid)?0:prior.size,label:label(ids[i])})),previousIds.map(label),old?.key===key);
    if(plan.active.length>256)throw new RangeError('A span water scene supports up to 256 wet or tagged-air tiles');
    const bodies=new Map(),fromSpans=load(prefix+'fromSpans');
    const cached=new Set(plan.reused);
    for(const i of plan.active){
      const grid=tiles[i];
      bodies.set(grid,cached.has(i)?prior.get(grid):fromSpans(grid,{id:ids[i],optics:look??undefined}));
    }
    if(onWork)onWork(load('KIT.procedural.data.freeze')({rebuilt:plan.rebuilt.map(i=>ids[i]),
      reused:plan.reused.map(i=>ids[i]),removed:plan.removed.map(i=>previousIds[i])}));
    if(plan.same)return previous;
    const result=load(prefix+'scene')([...bodies.values()]);
    tileScenes.set(result,{key,bodies});
    return result;
  }
  provide(prefix+'optics',optics);
  provide(prefix+'sceneFromSpans',sceneFromSpans,{partial:true});
}
