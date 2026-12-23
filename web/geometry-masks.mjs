import {bounds} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

const named=k=>typeof k==='string'&&k.length>0;
const valid=(n,lo,hi)=>Number.isFinite(n)&&n>=lo&&n<=hi;
const pair=q=>Array.isArray(q)&&q.length===2&&q.every(Number.isFinite);
function point(q){
  if(!pair(q)||!Number.isFinite(q[0])||!Number.isFinite(q[1]))throw Error('Brush queries need a finite 2D point');
}
function parameters(spec,data){
  const p=Object.assign({layer:'default',operation:'add',order:0,width:1.2,softness:.06,elevation:0,
    material:'default',pattern:'flat'},data.clone(spec));
  if(!named(p.layer)||!['add','erase'].includes(p.operation)||!Number.isSafeInteger(p.order)||p.order<0||
    !valid(p.width,0,128)||!p.width||!valid(p.softness,0,32)||!Number.isFinite(p.elevation)||
    !named(p.material)||!named(p.pattern))
    throw Error('Invalid brush layer, operation, order, width or appearance');
  if(!Array.isArray(p.points)||!p.points.length||p.points.length>65536||
    !p.points.every(q=>pair(q)&&q.every(v=>Math.abs(v)<=1e6)))throw Error('Brush strokes require finite 2D points');
  if(p.radii!==undefined&&(!Array.isArray(p.radii)||p.radii.length!==p.points.length||
    !p.radii.every(v=>valid(v,0,64)&&v>0)))throw Error('Brush radii must match the points and be positive');
  p.points=p.points.map(q=>q.slice());
  p.radii=p.radii?p.radii.slice():p.points.map(()=>p.width/2);
  return data.freeze(p);
}

export function masks(module,data){
  const I=module.functions,cache=new WeakMap(),bodies=new WeakMap();
  function stroke(spec){
    if(!named(spec?.id))throw Error('A mask stroke needs a stable id');
    const immutable=data.isImmutable(spec);
    if(immutable&&cache.has(spec))return cache.get(spec);
    const p=parameters(spec,data);
    const body=I.brush(p.points.map(([x,y],i)=>({x,y,radius:p.radii[i]})),p.softness,p.elevation,p.operation==='add');
    let last,x,y,sweep;
    function at(q){
      point(q);
      if(last&&q[0]===x&&q[1]===y)return last;
      sweep??=retained(module,body,p.points.length>=24&&p.points.length<=32768)('sweep');
      const next=sweep(q[0],q[1]);
      x=q[0];y=q[1];last=next;
      return next;
    }
    const distance=(q,wantRadius=false)=>numberValue(at(q)[wantRadius?'radius':'distance']);
    const result=Object.freeze({owner:spec.id,parameters:p,bounds:data.freeze(bounds(body.bounds)),distance,
      radius:q=>distance(q,true),weight:q=>numberValue(at(q).weight)});
    bodies.set(result,body);
    if(immutable)cache.set(spec,result);
    return result;
  }
  function compose(specs,options={}){
    if(!Array.isArray(specs)||specs.length>4096)throw Error('Mask composition needs at most 4096 strokes');
    const ids=new Set(),selected=[];
    let count=0;
    for(const spec of specs){
      if(options.layer&&spec?.layer!==undefined&&spec.layer!==options.layer)continue;
      count+=Array.isArray(spec?.points)?spec.points.length:0;
      if(count>262144)throw Error('Mask composition exceeds its point budget');
      const compiled=stroke(spec);
      if(options.layer&&compiled.parameters.layer!==options.layer)continue;
      if(ids.has(compiled.owner))throw Error('Mask stroke ids must be unique');
      ids.add(compiled.owner);selected.push(compiled);
    }
    if(new Set(selected.map(s=>s.parameters.layer)).size>1)throw Error('Select one brush layer for composition');
    selected.sort((a,b)=>a.parameters.order-b.parameters.order||(a.owner<b.owner?-1:a.owner>b.owner?1:0));
    const slots=new Map(selected.map((s,i)=>[s.owner,i+1]));
    const brushes=selected.map(s=>bodies.get(s));
    const capture=count+4*selected.length;
    const bind=retained(module,brushes,capture>=24&&capture<=32768);
    const identifier=slot=>selected[slot-1]?.owner??null;
    let last,x,y;
    function sample(q){
      point(q);
      if(last&&x===q[0]&&y===q[1])return {...last};
      const row=bind('sample')(q[0],q[1]);
      x=q[0];y=q[1];
      last={distance:numberValue(row.distance),weight:numberValue(row.weight),owner:identifier(row.owner)};
      return {...last};
    }
    function distanceAt(x,y,ceiling=Infinity){
      if(!Number.isFinite(x)||!Number.isFinite(y)||typeof ceiling!=='number'||Number.isNaN(ceiling))
        throw Error('Brush queries need a finite 2D point and a numeric ceiling');
      return numberValue(bind('distanceAt')(x,y,ceiling));
    }
    function distance(q){point(q);return distanceAt(...q);}
    function visibleDistance(id,q){point(q);return numberValue(bind('visible')(...q,slots.get(id)??0));}
    function radiusSmooth(q,blend=.2){
      point(q);
      if(!Number.isFinite(blend)||blend<=0)throw Error('Radius blending needs a positive distance');
      return numberValue(bind('radiusSmooth')(...q,blend));
    }
    function radius(q){point(q);return numberValue(bind('radius')(...q));}
    function owner(q){point(q);return identifier(bind('owner')(...q));}
    function contains(q){point(q);return distanceAt(...q,0)<0;}
    return {radiusSmooth,strokes:data.freeze(selected.slice()),bounds:selected.length?data.freeze(bounds(I.bounds(brushes))):null,
      sample,distance,distanceAt,weight:q=>sample(q).weight,contains,visibleDistance,radius,owner};
  }
  return {stroke,compose};
}
