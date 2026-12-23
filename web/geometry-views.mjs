import {point,xyz,box} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const coords=value=>xyz(value).map(numberValue);
const finite=Number.isFinite;
const vector=(p,size=3)=>Array.isArray(p)&&p.length===size&&Array.from(p).every(finite);
const bounded=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
function check(ok,message){
  if(!ok)throw new TypeError('Field views: '+message);
}
function validBounds(b){
  return vector(b?.min)&&vector(b?.max)&&b.min.every((n,i)=>n<=b.max[i]&&finite(b.max[i]-n));
}
function gridSize(counts,dimensions,budget){
  check(Array.isArray(counts)&&counts.length===dimensions&&Array.from(counts).every(n=>bounded(n,1,budget))&&
    counts.reduce((a,b)=>a*b,1)<=budget,'grid exceeds the '+budget+' sample budget');
  return counts;
}
function describe({origin,u,v,normal,width,height}){
  return {origin:coords(origin),u:coords(u),v:coords(v),normal:coords(normal),size:[numberValue(width),numberValue(height)]};
}
function points(I,bounds,frame,counts){
  const total=counts.reduce((a,b)=>a*b,1);
  const values=[];
  for(let first=0;first<total;first+=512){
    const size=Math.min(512,total-first);
    const rows=frame?I.planePoints(frame,...counts,first,size):I.gridPoints(box(bounds),...counts,first,size);
    for(const row of rows)values.push(coords(row));
  }
  return values;
}

export function fieldViews(I,data,load,legacy,createLIC){
  const sources=new WeakMap();
  function source({type,sample,bounds,units=null,components='xz'}={}){
    const scalar=type==='number';
    check(['number','vec2','vec3'].includes(type)&&(type!=='vec2'||['xy','xz','yz'].includes(components))&&
      typeof sample==='function'&&validBounds(bounds)&&(units===null||typeof units==='string'&&units.trim().length),
      'expected a scalar or vector sampler, units and a finite XYZ box');
    const extent=data.freeze({min:bounds.min.slice(),max:bounds.max.slice()});
    const domain=I.domain(box(extent));
    // Dense views clip a page of sites in Ink before dispatching callbacks.
    // Both entry points share ordering, return validation and vector lifting.
    function read(hit){
      if(!hit.valid)return null;
      const value=sample(...coords(hit.point));
      if(value==null)return null;
      check(scalar?finite(value):vector(value,type==='vec2'?2:3),'invalid field sample');
      if(type==='vec2')return coords(I.promote(value[0],value[1],components));
      return scalar?value:value.slice();
    }
    const field=Object.freeze({type:scalar?type:'vec3',units,bounds:extent,sample(x,y,z){
      check(finite(x)&&finite(y)&&finite(z),'sample coordinates must be finite');
      return read(I.clip(domain,{x,y,z}));
    }});
    sources.set(field,{domain,read});
    return field;
  }
  function fromQuery(query,name,{bounds,fallbackBounds,args}={}){
    const info=query?.field?.(name),spatial=info?.spatial;
    check(spatial&&['number','vec2','vec3'].includes(info.type),'unknown or non-numeric spatial field '+name);
    const native=spatial.space==='world'&&spatial.axes==='xyz'?spatial.bounds:null;
    return source({type:info.type,units:info.units,bounds:bounds??native??fallbackBounds,components:spatial.components,
      sample:query.sampler(name,{args})});
  }
  function magnitude(field){
    return source({...field,type:'number',sample(x,y,z){
      const value=field.sample(x,y,z);
      return value&&numberValue(I.magnitude(point(value)));
    }});
  }
  function frameFor(bounds,plane={axis:'y'}){
    const problem='expected a plane with an axis or origin, two directions and positive size';
    if(plane&&['x','y','z'].includes(plane.axis)){
      check(plane.at==null||finite(plane.at),problem);
      plane=describe(I.axial(box(bounds),plane.axis,plane.at!=null,plane.at??0));
    }
    check(vector(plane?.origin)&&vector(plane.u)&&vector(plane.v)&&vector(plane.size,2)&&plane.size.every(n=>n>0),problem);
    const {frame:native,error}=I.orientation(point(plane.origin),point(plane.u),point(plane.v),...plane.size);
    check(!error,[null,'plane directions must be nonzero','plane directions must be perpendicular',
      'plane extends beyond finite coordinates'][error]);
    return {frame:data.freeze(describe(native)),native};
  }
  function rangeOf(values){
    const pair=I.range(values.filter(v=>v!==null));
    return pair.length?pair.map(numberValue):null;
  }
  function slice(field,{plane,counts=[64,64]}={}){
    const {frame,native}=frameFor(field.bounds,plane);
    gridSize(counts,2,65536);
    const values=points(I,field.bounds,native,counts).map(p=>field.sample(...p));
    return data.freeze({kind:'slice',frame,counts:counts.slice(),values,range:rangeOf(values),units:field.units});
  }
  function contours(field,{plane,levels=[0],cell,maxCells=120000}={}){
    const {frame,native}=frameFor(field.bounds,plane);
    check(Array.isArray(levels)&&bounded(levels.length,1,32)&&Array.from(levels).every(finite)&&
      bounded(maxCells,levels.length,500000),'invalid contour levels or cell budget');
    const {spacing,budget}=I.levels(native,levels.length,maxCells);
    const cache=new Map(),bounds={min:[0,0],max:frame.size};
    function sample(u,v){
      const key=u+','+v;
      if(!cache.has(key))cache.set(key,field.sample(...coords(I.onPlane(native,u,v))));
      return cache.get(key);
    }
    const march=load('KIT.procedural.contours.march');
    const paths=levels.flatMap(level=>march(sample,{bounds,cell:cell??numberValue(spacing),iso:level,maxCells:budget})
      .map(row=>({...row,level,points:I.projected(native,row.points.map(([x,y])=>({x,y}))).map(coords)})));
    return data.freeze({kind:'contours',frame,paths,range:rangeOf(levels),units:field.units});
  }
  function isosurface(field,{level=0,inside='above',resolution,maxCells=64000,maxTriangles=250000,edgeRefinements=0}={}){
    check(finite(level)&&['above','below'].includes(inside)&&bounded(maxCells,8,160000)&&bounded(maxTriangles,1,500000),
      'invalid isosurface level, interior or cell budget');
    const {bounds}=field;
    const mesh=load('KIT.procedural.geometry.implicitSurface')(p=>{
      const value=field.sample(...p);
      return value===null?null:numberValue(I.signed(value,level,inside==='above'));
    },bounds,{resolution:resolution??numberValue(I.spacing(box(bounds))),maxCells,maxTriangles,edgeRefinements,allowMissing:true});
    return Object.freeze({kind:'isosurface',level,inside,mesh,range:data.freeze([level,level]),units:field.units});
  }
  function streamlines(field,{seeds,maxChecks=240000,mask,...options}={}){
    check(Array.isArray(seeds)&&bounded(seeds.length,1,512)&&Array.from(seeds).every(p=>vector(p))&&
      bounded(maxChecks,1,2000000),'expected bounded streamline seeds and a sample budget');
    check(mask===undefined||typeof mask==='function','invalid streamline mask');
    const {bounds}=field,extent=box(bounds);
    const speeds=[];
    let checks=0,exhausted=false,previous,velocity;
    const sample=(x,y,z)=>{
      if(!previous||x!==previous[0]||y!==previous[1]||z!==previous[2]){
        if(checks>=maxChecks){exhausted=true;return null;}
        checks++;
        previous=[x,y,z];
        velocity=field.sample(x,y,z);
      }
      return velocity;
    };
    const valid=(x,y,z,t)=>(!mask||mask(x,y,z,t))&&sample(x,y,z)!==null;
    const paths=seeds.map(seed=>{
      const remaining=maxChecks-checks;
      if(remaining<=0)return {seed:seed.slice(),points:[],magnitudes:[],status:'budget'};
      if(!I.contains(extent,point(seed))||!valid(...seed,options.time??0))
        return {seed:seed.slice(),points:[],magnitudes:[],status:'missing'};
      const result=load('KIT.procedural.motion.streamline')(sample,seed,{...options,bounds,mask:valid,maxChecks:remaining});
      const status=exhausted?'budget':result.status;
      const magnitudes=result.points.map(p=>{
        const value=sample(...p);
        return value===null?null:numberValue(I.magnitude(point(value)));
      });
      for(const n of magnitudes)speeds.push(n);
      return {...result,status,seed:seed.slice(),magnitudes};
    });
    return data.freeze({kind:'streamlines',paths,range:rangeOf(speeds),units:field.units,samples:checks});
  }
  function glyphs(field,{points:explicit,plane,counts,scale=.4,normalize=false,minLength=0,maxLength=Infinity}={}){
    check(finite(scale)&&scale>0&&finite(minLength)&&minLength>=0&&
      (maxLength===Infinity||finite(maxLength)&&maxLength>0)&&maxLength>=minLength&&typeof normalize==='boolean',
      'invalid glyph length settings');
    check(explicit===undefined||Array.isArray(explicit)&&explicit.length<=16000&&Array.from(explicit).every(p=>vector(p))&&
      plane===undefined&&counts===undefined,'explicit glyph points cannot be mixed with a grid or plane');
    const {frame,native}=plane===undefined?{frame:null}:frameFor(field.bounds,plane);
    const sites=explicit??points(I,field.bounds,native,gridSize(counts??(frame?[11,11]:[8,1,8]),frame?2:3,16000));
    const arrows=[];
    for(const from of sites){
      const value=field.sample(...from);
      if(value===null)continue;
      const hit=I.glyph(point(from),point(value),scale,normalize,minLength,maxLength);
      check(!hit.error,hit.error===1?'non-finite glyph length':'glyph extends beyond finite coordinates');
      if(hit.emit)arrows.push({from:from.slice(),to:coords(hit.to),vector:value,magnitude:numberValue(hit.magnitude)});
    }
    return data.freeze({kind:'glyphs',frame,arrows,range:rangeOf(arrows.map(row=>row.magnitude)),units:field.units});
  }

  const views={magnitude,slice,contours,isosurface,streamlines,glyphs};
  if(createLIC)views.lic=createLIC({data,check,bounded,vector,frameFor,gridSize,rangeOf,source,sources});
  const api={source,fromQuery};
  for(const [name,view] of Object.entries(views)){
    const type=['slice','contours','isosurface'].includes(name)?'number':'vec3';
    api[name]=(field,options)=>{
      // Legacy generators return branded, frozen sources. Their original
      // WeakSet is private, so let their own consumers validate those inputs.
      if(!sources.has(field)&&legacy)return legacy[name](field,options);
      check(sources.has(field)&&field.type===type,'expected a '+(type==='number'?'scalar':'vector')+' field source');
      return view(field,options);
    };
  }
  return api;
}
