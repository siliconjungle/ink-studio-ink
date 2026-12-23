import {freeze,json} from './portfield-data.mjs';
import {numberValue} from './numeric-values.mjs';

export function installShape({ink,provide,load}){
  const I=ink('portfield_shape');
  const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
  const format = 'ink-studio/shape-library', version = 1;
  const shapeCache = new WeakMap(), libraries = new WeakSet();
  // The host's frozen presets were already opened when Studio was initialized.
  const presets=load('KIT.procedural.shapeLibrary.presets');
  libraries.add(presets);
  const definitions=new WeakSet(Object.values(presets.entries).map(row=>row.definition));
  const range = (n,lo,hi) => Number.isFinite(n) && n >= lo && n <= hi;
  const integer = (n,lo,hi) => Number.isSafeInteger(n) && range(n,lo,hi);
  const tuple = (p,len,check) => Array.isArray(p) && p.length === len && Array.from(p).every(check);
  const coordinate = n => range(n,-1e6,1e6);
  const point = p => tuple(p,2,coordinate);
  const length = n => range(n,1e-8,1e6);
  const named = id => typeof id === 'string' && /^[A-Za-z][\w.-]{0,79}$/.test(id) && !['constructor','prototype'].includes(id);
  const fields = (source,keys) => record(source) && Object.keys(source).every(key => keys.includes(key));
  const windowShape = {type:'rectangle',size:[1,1]};
  function keys(source,allowed) {
    if (!fields(source,['type',...allowed])) throw new TypeError('Unknown '+source.type+' shape field');
  }
  const pack = (distance,cost=1) => ({distance,cost});
  const zero = () => 0;

  function radialPoints(center,count,radius,rotation,inner = radius) {
    return I.vertices(...center,count,radius,rotation,inner);
  }
  function profileDistance(points){
    const edges=I.edges(points,true,false);
    if(edges.length<3)throw new Error('A profile needs at least three nonzero edges');
    return (x,y)=>numberValue(I.polygon(edges,+x,+y));
  }
  function listPoints(points,lo,hi) {
    if (!Array.isArray(points) || !integer(points.length,lo,hi) || !Array.from(points).every(point))
      throw new RangeError('Shape needs '+lo+' to '+hi+' planar points');
  }

  function rectangle(source) {
    keys(source,['center','size','radius','angle']);
    const {center=[.5,.5],size=[.68,.46],radius=0,angle:rotation=0} = source;
    if (!point(center) || !tuple(size,2,length) || !range(radius,0,Math.min(...size)/2) || !Number.isFinite(rotation))
      throw new RangeError('Rectangle needs a center, positive size, bounded corner radius and angle');
    const [cx,cy]=center,[w,h]=size;
    return pack((x,y)=>numberValue(I.rect(+x,+y,cx,cy,w,h,radius,rotation)));
  }
  function distanceCircle(center,radius) {
    if (!point(center) || !length(radius)) throw new RangeError('Circular shape needs a center and positive radius');
    const [cx,cy] = center;
    return (x,y)=>numberValue(I.circle(+x,+y,cx,cy,radius));
  }
  function disc(source) {
    keys(source,['center','radius']);
    const {center=[.5,.5],radius=.32} = source;
    return pack(distanceCircle(center,radius));
  }
  function polygon(source) {
    keys(source,['points','sides','center','radius','angle']);
    const {points,sides=6,center=[.5,.5],radius=.36,angle:rotation=0} = source;
    if (points !== undefined) {
      if (Object.keys(source).some(key=>!['type','points'].includes(key)))
        throw new TypeError('Choose polygon points or regular polygon controls');
      listPoints(points,3,128);
      return pack(profileDistance(points.map(([x,y])=>({x,y}))),points.length);
    }
    if (!point(center) || !integer(sides,3,64) || !length(radius) || !Number.isFinite(rotation))
      throw new RangeError('Invalid regular polygon sides, radius, center or angle');
    return pack(profileDistance(radialPoints(center,sides,radius,rotation)),sides);
  }
  function star(source) {
    keys(source,['tips','center','radius','innerRadius','angle']);
    const {tips=5,center=[.5,.5],radius=.38,innerRadius=radius*.5,angle:rotation=0} = source;
    if (!point(center) || !integer(tips,3,32) || !length(radius) || !length(innerRadius) ||
        innerRadius >= radius || !Number.isFinite(rotation))
      throw new RangeError('Star needs 3–32 tips and an inner radius below the outer radius');
    return pack(profileDistance(radialPoints(center,tips*2,radius,rotation,innerRadius)),tips*2);
  }
  function stroke(source) {
    keys(source,['points','width','closed']);
    const {points=[[.24,.65],[.5,.35],[.76,.65]],width=.075,closed=false} = source;
    if (!length(width) || typeof closed !== 'boolean') throw new RangeError('Stroke needs a positive width and a closed flag');
    listPoints(points,closed ? 3 : 2,128);
    const edges=I.edges(points.map(([x,y])=>({x,y})),closed,true);
    if(!edges.length)throw new RangeError('Stroke points must have distinct adjacent positions');
    return pack((x,y)=>numberValue(I.stroke(edges,+x,+y,width)),edges.length);
  }
  function addressed(mode) {
    const index=['clamp','repeat','mirror'].indexOf(mode);
    if(index>=0)return index;
    throw new RangeError('Profile addressing must be clamp, repeat or mirror');
  }
  function linear(source,child) {
    keys(source,['from','to','address','clip']);
    const {from=[.15,.5],to=[.85,.5],address='clamp',clip=windowShape} = source;
    if (!point(from) || !point(to)) throw new RangeError('Linear profile needs two planar endpoints');
    const [x,y] = from, dx=to[0]-x, dy=to[1]-y, squared=dx*dx+dy*dy;
    if (squared<1e-16) throw new RangeError('Linear profile endpoints must be distinct');
    const geometry=child(clip), apply=addressed(address);
    return { ...pack(geometry.distance,geometry.cost+1), profile:(u,v)=>numberValue(I.linear(+u,+v,x,y,dx,dy,squared,apply)) };
  }
  function radial(source,child) {
    keys(source,['center','innerRadius','radius','address','clip']);
    const {center=[.5,.5],innerRadius=0,radius=.38,address='clamp',clip} = source;
    if (!range(innerRadius,0,radius-1e-8)) throw new RangeError('Radial profile needs ordered inner and outer radii');
    const radialDistance=distanceCircle(center,radius), geometry=clip===undefined ? pack(radialDistance) : child(clip);
    const apply=addressed(address);
    return { ...pack(geometry.distance,geometry.cost+1),
      profile:(x,y)=>numberValue(I.radial(radialDistance(x,y),radius,innerRadius,apply)) };
  }
  function spot(source) {
    keys(source,['center','radius','core','falloff']);
    const {center=[.5,.5],radius=.36,core=radius*.18,falloff='smooth'} = source;
    if (!range(core,0,radius-1e-8) || !['linear','smooth'].includes(falloff))
      throw new RangeError('Spot needs a core below the radius and linear or smooth falloff');
    const distance=distanceCircle(center,radius);
    return {...pack(distance,2),profile:(x,y)=>numberValue(I.spot(distance(x,y),radius,core,falloff==='smooth'))};
  }
  function gradient(source,child) {
    keys(source,['source','curve']);
    const base = child(source.source);
    if (!base.profile) throw new TypeError('Gradient needs a linear, radial or spot profile');
    const ramp = load('ColorCurves.scalar')(source.curve,true);
    return { ...pack(base.distance,base.cost+8), profile:(x,y)=>ramp(base.profile(x,y)) };
  }
  function symbol(source,child) {
    keys(source,['parts']);
    if (!Array.isArray(source.parts) || !integer(source.parts.length,1,32))
      throw new RangeError('Symbol needs 1–32 signed parts');
    const parts = Array.from(source.parts,(part,i)=>{
      if (!fields(part,['op','shape'])) throw new TypeError('Symbol part needs an operation and shape');
      const {op='union',shape} = part;
      if (!['union','subtract','intersect'].includes(op) || i===0 && op!=='union')
        throw new RangeError('Symbol starts with a union part, then supports union, subtract and intersect');
      return {op,...child(shape)};
    });
    return pack((x,y)=>numberValue(I.combine(parts.map(({op,distance})=>({
      op:['union','subtract','intersect'].indexOf(op),d:distance(x,y)
    })))),parts.reduce((sum,part)=>sum+part.cost,0));
  }
  function bevel(source,child) {
    keys(source,['shape','width','height','profile','side']);
    const {shape,width=.04,height=.11,profile='round',side='inside'} = source;
    if (!length(width) || !coordinate(height) || !['linear','round','smooth'].includes(profile) ||
        !['inside','outside','both'].includes(side))
      throw new RangeError('Invalid shape bevel width, height, profile or side');
    const base=child(shape), sample=d=>numberValue(I.bevel(+d,width,height,['linear','round','smooth'].indexOf(profile),['inside','outside','both'].indexOf(side)));
    return {...base,relief:sample};
  }
  const builders = {rectangle,disc,polygon,star,stroke,linear,radial,spot,gradient,symbol,bevel};
  function compile(source) {
    if (shapeCache.has(source)) return shapeCache.get(source);
    let remaining=256;
    function visit(shape,depth) {
      if (depth>8 || --remaining<0) throw new RangeError('Shape definition exceeds its nesting or part budget');
      if (!record(shape) || !Object.hasOwn(builders,shape.type)) throw new TypeError('Unknown signed shape type');
      return builders[shape.type](shape,value=>visit(value,depth+1));
    }
    const samples=visit(source,0), {distance,profile,relief} = samples;
    const kernel=Object.freeze({...samples,field:distance,scalar:profile ? (x,y)=>distance(x,y)<=0 ? profile(x,y) : 0 :
      (x,y)=>Number(distance(x,y)<=0),height:relief ? (x,y)=>relief(distance(x,y)) : zero});
    if(definitions.has(source))shapeCache.set(source,kernel);
    return kernel;
  }
  function define(source) {
    if (definitions.has(source)||shapeCache.has(source)) return source;
    // Compile before cloning so malformed nested definitions hit the part and depth limits first.
    const kernel=compile(source), editable=freeze(json(source));
    shapeCache.set(editable,kernel);
    return editable;
  }
  function open(source) {
    if (libraries.has(source)) return source;
    if (!record(source)) throw new TypeError('Shape library needs a versioned packet or record of entries');
    const versioned = typeof source.format==='string' || typeof source.version==='number';
    if (versioned && (!fields(source,['format','version','entries']) || source.format!==format || source.version!==version))
      throw new RangeError('Unsupported shape library format or version');
    const entries=versioned ? source.entries : source;
    if (!record(entries) || Object.keys(entries).length>128) throw new RangeError('Shape library supports up to 128 entries');
    const normalized=Object.fromEntries(Object.entries(entries).map(([id,row])=>{
      if (!named(id) || !fields(row,['label','definition']) ||
          row.label!==undefined && (typeof row.label!=='string' || !row.label.trim() || row.label.length>100))
        throw new TypeError('Invalid shape library entry '+id);
      return [id,{label:row.label??id,definition:define(row.definition)}];
    }));
    const library=freeze({format,version,entries:normalized});
    libraries.add(library);
    return library;
  }
  function pick(source,id) {
    const library=open(source);
    if (!named(id) || !Object.hasOwn(library.entries,id)) throw new RangeError('Unknown shape library entry '+id);
    return library.entries[id].definition;
  }
  function valid(check,value) {
    try { check(value); return true; }
    catch { return false; }
  }
  const root='KIT.procedural.shapeLibrary.';
  const api={compile,define,open,pick,valid:value=>value?.format===format&&value.version===version&&valid(open,value),
    validShape:value=>valid(compile,value)};
  for(const [name,fn] of Object.entries(api))provide(root+name,fn);
  const operations={
    define:({definition})=>({value:define(definition)}),
    library:({source})=>({value:open(source)}),
    pick:({source,id})=>({value:pick(source,id)}),
    field:({source})=>{const {field,scalar,height}=compile(source);return {value:field,profile:scalar,height};}
  };
  for(const [name,fn] of Object.entries(operations))provide(root+'operations.shape%2E'+name+'.run',fn);
}
