import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

const unit=n=>Number.isFinite(n)&&n>=0&&n<=1;
const dimensions=n=>Number.isFinite(n)&&n>0&&n<=5e5;
const point=uv=>Array.isArray(uv)&&uv.length===2&&uv.every(unit);
const uv=([x,y])=>({x,y});
const pair=({x,y})=>[x,y];
function check(strokes){
  if(!Array.isArray(strokes)||strokes.length>256)throw Error('Surface masks need at most 256 strokes');
}
function changed(a,b){
  check(a);check(b);
  let i=0;
  while(i<a.length&&i<b.length&&(a[i]===b[i]||JSON.stringify(a[i])===JSON.stringify(b[i])))i++;
  return [a.slice(i),b.slice(i)];
}
function chart(size,joins,periodic=false){
  if(!Array.isArray(size)||size.length!==2||!size.every(dimensions)||typeof periodic!=='boolean')
    throw Error('Surface masks need a finite chart size');
  return {width:size[0],height:size[1],periodic,joined:!!joins,joins:joins??{periodicU:false,periodicV:false,twistedU:false}};
}
function query(module,paint,name){
  // Use the ordinary ABI for tiny charts or unusually many lifted images.
  let n=0;
  for(const layer of paint.layers)for(const run of layer.runs){
    n+=38+run.brush.segments.length*16+run.brush.nodes.length*12+run.copies.length*12;
  }
  return retained(module,paint,n>=300&&n<=800000)(name);
}

export function surfaceMasks(module,joins,coordinates,data){
  const I=module.functions;
  function layer(c,spec,points,slot,consume){
    const {operation='add',width,softness=0}=spec||{};
    if(!['add','erase'].includes(operation)||!Array.isArray(points)||!points.length||!points.every(point))
      throw Error('Surface strokes need unit chart points and an add or erase operation');
    consume(points.length);
    data.clone({width,softness});
    if(!Number.isFinite(width)||width<=0||width>128||!Number.isFinite(softness)||softness<0||softness>32)
      throw Error('Invalid brush layer, operation, order, width or appearance');
    return I.layer(c,points.map(uv),width,softness,operation==='erase',slot);
  }
  function budget(){
    let count=0;
    return n=>{
      count+=n;
      if(count>8192)throw Error('Surface masks exceed their point budget');
    };
  }
  function prepare(strokes,{size,periodic=false,topology}={}){
    const c=chart(size,joins.get(topology),periodic);
    if(topology!==undefined&&(periodic||!c.joined))
      throw Error('Surface masks need a chart join descriptor without legacy periodic wrapping');
    check(strokes);
    const consume=budget();
    return {chart:c,layers:strokes.map(spec=>layer(c,spec,spec?.points,0,consume))};
  }
  function compile(strokes,options){
    const sample=query(module,prepare(strokes,options),'sample');
    return Object.freeze({weight(u,v,initial=0){
      if(!Number.isFinite(u)||!Number.isFinite(v)||!unit(initial))
        throw Error('Surface mask queries need finite chart coordinates and unit initial coverage');
      return numberValue(sample(u,v,initial));
    }});
  }
  function dirtyBounds(before,after,options){
    return changed(before,after).flatMap(strokes=>I.dirty(prepare(strokes,options)).map(({min,max})=>({min:pair(min),max:pair(max)})));
  }
  function prepareLoop(strokes,{charts,height}){
    const loop=coordinates.loop(charts),c=chart([loop.length,height]),byKey=new Map();
    const keys=charts.map(({key,length},i)=>{
      byKey.set(key,{slot:i+1,start:loop.station(key,0),width:length});
      return key;
    });
    check(strokes);
    const consume=budget();
    const layers=strokes.map(spec=>{
      const {chart:key,points}=spec||{},local=key!==undefined,band=byKey.get(key);
      if(local&&!band||!Array.isArray(points)||!points.length)throw Error('Loop strokes need points on known charts');
      consume(points.length);
      const measured=local?points:points.map(row=>{
        const {chart:key,uv}=row||{};
        if(!byKey.has(key)||!point(uv))throw Error('Loop stroke points need a chart and unit UV coordinates');
        return pair(I.loopPoint(byKey.get(key),uv[0],uv[1],loop.length));
      });
      return layer({...c,width:local?band.width:c.width,periodic:!local},spec,measured,band?.slot??0,()=>{});
    });
    return {paint:{chart:c,layers},byKey,keys};
  }
  function compileLoop(strokes,options){
    const {paint,byKey}=prepareLoop(strokes,options);
    const sample=query(module,paint,'sampleLoop');
    return Object.freeze({weight(key,u,v,initial=0){
      if(!byKey.has(key)||!Number.isFinite(u)||!Number.isFinite(v)||!unit(initial))
        throw Error('Loop mask queries need a known chart, finite UV and unit initial coverage');
      return numberValue(sample(byKey.get(key),u,v,initial));
    }});
  }
  function loopDirtyBounds(before,after,options){
    return changed(before,after).flatMap(strokes=>{
      const {paint,byKey,keys}=prepareLoop(strokes,options);
      return I.dirtyLoop(paint,[...byKey.values()]).map(({slot,min,max})=>({chart:keys[slot-1],min:pair(min),max:pair(max)}));
    });
  }
  return {compile,dirtyBounds,compileLoop,loopDirtyBounds};
}
