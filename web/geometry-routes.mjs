import {point,xyz,vector} from './geometry-values.mjs';
import {retained} from './geometry-retained.mjs';
import {numberValue} from './numeric-values.mjs';

const errors=[
  null,
  'A route needs 2 to 4097 finite points and a nonzero up direction',
  'Route segments need distinct points and finite length',
  'Route perimeter has no area',
  'Route perimeter has a repeated vertex',
  'Route perimeter must be convex',
  'Route perimeter offset is too acute',
  'Projected route endpoints coincide'
];
const coordinates=p=>xyz(p).map(numberValue);
function frame(hit){
  return {point:coordinates(hit.point),tangent:coordinates(hit.tangent),side:coordinates(hit.side),
    normal:coordinates(hit.normal),t:numberValue(hit.t),segment:hit.segment};
}
export function routes(module,data){
  const I=module.functions;
  function route(value){
    if(value.error)throw Error(errors[value.error]);
    const bind=retained(module,value,value.sections.length>=4);
    let at,project;
    function sample(t){
      if(!Number.isFinite(t))throw Error('Route sampling needs a finite arc coordinate');
      at??=bind('sample');
      return frame(at(t));
    }
    function closest(p){
      if(!vector(p))throw Error('Route projection needs a finite point');
      project??=bind('closest');
      const hit=project(point(p));
      return {...frame(hit),distance:numberValue(hit.distance)};
    }
    return Object.freeze({points:data.freeze(value.vertices.map(coordinates)),length:numberValue(value.length),
      sample,closest,bounds:data.freeze({min:coordinates(value.bounds.min),max:coordinates(value.bounds.max)}),
      breaks:Object.freeze(value.breaks.map(numberValue))});
  }
  function polyline(input,{up=[0,1,0]}={}){
    if(!Array.isArray(input)||input.length<2||input.length>4097||!input.every(p=>vector(p))||!vector(up))
      throw Error(errors[1]);
    return route(I.polyline(input.map(point),point(up)));
  }
  function aroundConvex(outline,start,end,{offset=0,direction='shortest'}={}){
    if(!Array.isArray(outline)||outline.length<3||outline.length>256||
      !outline.every(p=>vector(p,2)&&p.every(v=>Math.abs(v)<=1e6))||!vector(start)||!vector(end)||
      !Number.isFinite(offset)||offset<0||offset>1e4||!['shortest','longest','forward','backward'].includes(direction))
      throw Error('Perimeter routes need a convex XZ outline, two endpoints and a valid offset and direction');
    return route(I.perimeter(outline.map(([x,z])=>({x,y:0,z})),point(start),point(end),offset,direction));
  }
  function layout(path,{pitch,gap=0,distribution='ceil',from=0,to=1,preserveCorners=true,key='route',budget=4096}={}){
    if(!path||!Number.isFinite(path.length)||path.length<=0||typeof path.sample!=='function'||
      !Number.isFinite(pitch)||pitch<=0||!Number.isFinite(gap)||gap<0||
      !Number.isFinite(from)||!Number.isFinite(to)||from<0||to>1||to<=from||
      !['round','floor','ceil'].includes(distribution)||typeof key!=='string'||!key||
      !Number.isSafeInteger(budget)||budget<1||budget>4096)
      throw Error('Route layout needs a valid route, pitch, distribution and interval budget');
    const breaks=preserveCorners?path.breaks||[]:[];
    if(!Array.isArray(breaks)||breaks.length>=4096||
      breaks.some((x,i)=>!Number.isFinite(x)||x<=(breaks[i-1]??0)||x>=1))
      throw Error('Route breaks must be ordered internal arc coordinates');
    const stops=[0,...breaks,1],rows=[];
    function station(t){
      const hit=path.sample(t);
      if(!hit||!vector(hit.point))throw Error('Route sampling needs a finite point');
      return data.clone(hit);
    }
    // Preserve callback ordering when an authored station mutates its own
    // metadata or raises an exception before a later interval is reached.
    for(let segment=0;segment+1<stops.length;segment++){
      const span=I.layout(path.length,pitch,gap,distribution,from,to,stops[segment],stops[segment+1],budget-rows.length);
      if(span.error===1)throw Error('Route layout exceeds its interval budget');
      if(span.error===2)throw Error('Route gap must leave a positive piece length');
      for(const {index,start,end,size,span:length,first,last,middle} of span.pieces){
        rows.push({key:JSON.stringify([key,segment,index]),segment,index,start:numberValue(start),
          end:numberValue(end),size:numberValue(size),length:numberValue(length),
          first:station(numberValue(first)).point,last:station(numberValue(last)).point,
          frame:station(numberValue(middle))});
      }
    }
    return data.freeze(rows);
  }
  return {polyline,aroundConvex,layout};
}
