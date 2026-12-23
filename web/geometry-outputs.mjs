import {numberValue} from './numeric-values.mjs';
import {decodeVector} from './geometry-vectors.mjs';

const finite=Number.isFinite;
const types=['number','category','rgb','vec2','vec3'];
const kinds=['slice','contours','isosurface','streamlines','glyphs','lic'];
const record=v=>v!=null&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const tuple=(v,n)=>(Array.isArray(v)||ArrayBuffer.isView(v))&&v.length===n&&Array.from(v).every(finite);
const point=v=>({x:v[0],y:v[1],z:v[2]??0});
function check(test,message){
  if(!test)throw new TypeError('Field outputs: '+message);
}

export function fieldOutputs(I,R,data,load){
  function boxFor(bounds,dimensions){
    check(tuple(bounds?.min,dimensions)&&tuple(bounds.max,dimensions)&&
      Array.from(bounds.min).every((v,i)=>v<=bounds.max[i]&&finite(bounds.max[i]-v)),'expected finite ordered bounds');
    return data.freeze({min:Array.from(bounds.min),max:Array.from(bounds.max)});
  }
  const color=v=>load('ColorCurves.color')(v);
  function typed(name,type,value){
    if(value==null)return null;
    if(type==='rgb')return Object.freeze(color(value));
    if(type==='vec2'||type==='vec3'){
      check(tuple(value,type==='vec2'?2:3),'invalid vector sample for '+name);
      return Object.freeze(Array.from(value));
    }
    check(type==='number'?finite(value):Number.isSafeInteger(value)||typeof value==='string'&&value.length>0,
      'invalid '+type+' sample for '+name);
    return value;
  }
  function channel([name,descriptor]){
    const {type='number',units=null,range}=descriptor??{};
    check(name.trim().length>0&&name.length<=256&&record(descriptor)&&
      Object.keys(descriptor).every(k=>['type','units','range'].includes(k))&&types.includes(type)&&
      (units===null||typeof units==='string'&&units.trim().length)&&
      (range===undefined||type==='number'&&tuple(range,2)&&range[1]>range[0]&&finite(range[1]-range[0])),
      'invalid descriptor for '+name);
    return [name,{type,units,...(range!==undefined&&{range:Array.from(range)})}];
  }
  const lift=p=>decodeVector(R.toWorld(p,0));
  const at=(row,name)=>row!=null&&Object.hasOwn(row,name)?row[name]:null;
  return function create({bounds:extent,channels:specs,sample:sampleAll,sampleChannel}={}){
    const dimensions=extent?.min?.length;
    check(dimensions===2||dimensions===3,'expected a 2D or 3D sampling domain');
    const bounds=boxFor(extent,dimensions);
    const native={min:point(bounds.min),max:point(bounds.max)};
    check(record(specs)&&(sampleAll===undefined||typeof sampleAll==='function')&&
      (sampleChannel===undefined||typeof sampleChannel==='function')&&(sampleAll||sampleChannel),
      'expected named channel descriptors and a sample or sampleChannel function');
    const entries=Object.entries(specs);
    check(entries.length>=1&&entries.length<=64,'expected 1–64 named channels');
    const descriptors=data.freeze(Object.fromEntries(entries.map(channel)));
    const channels=Object.freeze(Object.keys(descriptors));
    function info(name){
      check(Object.hasOwn(descriptors,name),'unknown channel '+String(name));
      return descriptors[name];
    }
    function inside(p){
      check(tuple(p,dimensions),'expected finite '+dimensions+'D sample coordinates');
      return I.contains(native,point(p));
    }
    function rowAt(p){
      const row=sampleAll(...p);
      check(row==null||record(row),'expected a sample record or null');
      return row;
    }
    function sample(name,...p){
      const {type}=info(name);
      if(!inside(p))return null;
      return typed(name,type,sampleChannel?sampleChannel(name,...p):at(rowAt(p),name));
    }
    function read(...p){
      if(!inside(p))return null;
      const row=sampleAll&&rowAt(p);
      if(sampleAll&&row==null)return null;
      return Object.freeze(Object.fromEntries(channels.map(name=>[name,
        typed(name,descriptors[name].type,sampleAll?at(row,name):sampleChannel(name,...p))])));
    }
    function scalar(name,{map,missing=null}={}){
      const {type}=info(name);
      check((map===undefined?type==='number':typeof map==='function')&&(missing===null||finite(missing)),
        'scalar output needs a numeric channel or an explicit map, and a finite or null fallback');
      return (...p)=>{
        let value=sample(name,...p);
        if(value!==null&&map)value=map(value,...p)??null;
        check(value===null||finite(value),'scalar map must return a finite number or null');
        return value??missing;
      };
    }
    function source(name,{bounds:xyz,project,map,units=info(name).units,components='xz'}={}){
      const {type}=info(name),mapped=map!==undefined;
      check((mapped||['number','vec2','vec3'].includes(type))&&(project===undefined||typeof project==='function'&&xyz),
        'a world source needs a number or vector channel, and a custom projection needs XYZ bounds');
      const world=xyz===undefined?dimensions===3?bounds:{min:lift(bounds.min),max:lift(bounds.max)}:boxFor(xyz,3);
      const evaluate=mapped?scalar(name,{map}):(...p)=>sample(name,...p);
      return load('KIT.fieldViews.source')({type:mapped?'number':type,units,bounds:world,components,sample(x,y,z){
        const p=project?project([x,y,z]):dimensions===3?[x,y,z]:[x,z];
        if(p==null)return null;
        check(tuple(p,dimensions),'projection must return native coordinates or null');
        return evaluate(...p);
      }});
    }
    function pigment(name,{ramp,colors}={}){
      const {type,range=[0,1]}=info(name);
      check(type==='number'&&colors===undefined||type==='category'&&ramp===undefined&&record(colors)||
        type==='rgb'&&ramp===undefined&&colors===undefined,'pigment needs a numeric ramp, category colors, or an RGB channel');
      const tint=type==='number'?load('ColorCurves.ramp')(ramp??{
        stops:[[range[0],'#192b68'],[range[1],'#ffad63']]}):null;
      const palette=type==='category'?new Map(Object.entries(colors).map(([id,v])=>[id,R.pigment(color(v))])):null;
      return (...p)=>{
        const value=sample(name,...p);
        if(value===null)return null;
        if(palette)return palette.get(String(value))??null;
        return R.pigment(tint?tint(value):value);
      };
    }
    function relief(name,{carrier,project,map,missing=0,scale=1,offset=0,segments=[32,32],maxTriangles,flip=false}={}){
      const height=scalar(name,{map,missing});
      check(typeof carrier?.sample==='function'&&finite(scale)&&finite(offset)&&finite(missing)&&
        (project===undefined||typeof project==='function')&&typeof flip==='boolean',
        'relief needs a UV carrier, finite height controls and optional projection');
      const position=(u,v)=>{
        const uv=[u,v],{p,n}=carrier.sample(uv)??{};
        const length=tuple(n,3)?numberValue(I.magnitude(point(n))):0;
        check(tuple(p,3)&&finite(length)&&length>0,'relief carrier needs a finite point and nonzero normal');
        const q=project?project({uv,position:p}):dimensions===3?p:uv;
        check(q==null||tuple(q,dimensions),'relief projection must return native coordinates or null');
        const value=q==null?missing:height(...q);
        return decodeVector(R.relief(Array.from(p),Array.from(n),length,offset,scale,value));
      };
      return load('TexturedSurface.grid')({segments,maxTriangles,flip,point:position});
    }
    function density(name,{scale=1,...settings}={}){
      check(finite(scale)&&scale>=0&&(settings.map!==undefined||info(name).type==='number'),
        'density needs a numeric output and a finite nonnegative scale');
      const field=source(name,settings);
      return load('KIT.procedural.density.bounded')({bounds:field.bounds,
        sample:(x,y,z)=>numberValue(R.density(field.sample(x,y,z)??0,scale))});
    }
    function view(name,{kind='slice',source:spatial,options}={}){
      check(kinds.includes(kind),'unknown field view '+kind);
      return load('KIT.fieldViews.'+kind)(source(name,spatial),options);
    }
    function splats(builder,name,{kind,source:spatial,options,...stamp}={}){
      return load('KIT.fieldViews.stamp')(builder,view(name,{kind,source:spatial,options}),stamp);
    }
    function projected(){
      const names=Object.freeze(channels.filter(name=>descriptors[name].type==='number'));
      const frame=Object.freeze({sample});
      return Object.freeze({dimensions,channels:names,frame:()=>frame});
    }
    return Object.freeze({dimensions,bounds,channels,info,sample,read,scalar,source,pigment,relief,density,view,splats,projected});
  };
}
