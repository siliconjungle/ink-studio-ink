import {point,xyz,bounds} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

const coordinates=p=>xyz(p).map(numberValue);
const bounded=(n,max)=>Number.isSafeInteger(n)&&n>0&&n<=max;
const finite=p=>Array.isArray(p)&&p.length===3&&p.every(x=>Number.isFinite(x)&&Math.abs(x)<=1e6);
const epsilon=1e-9;
function read(run,index){
  const points=Array.isArray(run)?run:run?.points,id=run?.id??String(index);
  if(typeof id!=='string'||!id||!Array.isArray(points)||points.length<2||!points.every(finite))
    throw Error('Contact curves need an ID and at least two finite 3D points');
  return {id,points};
}

export function contacts(module,data,load){
  const I=module.functions;
  const close=(a,b)=>I.close(point(a),point(b));
  function field(runs,{maxSegments=60000}={}){
    if(!Array.isArray(runs)||!bounded(maxSegments,200000))throw Error('Contact fields need a bounded list of curves');
    const ids=new Set(),names=[],totals=[],parts=[],boxes=[];
    let count=0,lines=[],carry=0;
    function flush(){
      if(!lines.length)return;
      const index=I.assemble(lines,carry);
      carry=index.carry;
      for(const {curve,size} of index.totals)totals[curve]=size;
      if(index.segments.length){
        boxes.push(index.bounds);
        parts.push(retained(module,index,index.segments.length>=8)('nearest'));
      }
      lines=[];
    }
    for(const [curve,run] of runs.entries()){
      const {id,points}=read(run,curve);
      if(ids.has(id))throw Error('Contact field curve IDs must be unique');
      ids.add(id);names.push(id);
      count+=points.length-1;
      if(count>maxSegments)throw Error('Contact field exceeds its segment budget');
      for(let i=1;i<points.length;i++){
        lines.push({curve,index:i-1,a:point(points[i-1]),b:point(points[i]),last:i===points.length-1});
        if(lines.length===1024)flush();
      }
    }
    flush();
    function nearest(p,maxDistance=Infinity){
      if(!finite(p)||typeof maxDistance!=='number'||!(maxDistance>=0))
        throw Error('Contact field queries need a finite point and nonnegative radius');
      // Equal distances are resolved in input order both within each tree
      // and across chunk boundaries. Never retain the caller's coordinates.
      const q=point(p);
      let best=null,limit=Math.min(Number.MAX_VALUE,maxDistance*maxDistance);
      for(const visit of parts){
        const hit=visit(q,limit);
        if(hit.found&&(!best||numberValue(hit.square)<limit)){
          best=hit;limit=numberValue(hit.square);
        }
      }
      if(!best)return null;
      const arc=numberValue(best.arc),t=I.normalized(arc,totals[best.curve]);
      return {id:names[best.curve],distance:numberValue(best.distance),point:coordinates(best.point),
        tangent:coordinates(best.tangent),segment:best.index,arc,t};
    }
    function mask({inner=0,outer,weight}={}){
      if(!Number.isFinite(inner)||!Number.isFinite(outer)||inner<0||outer<=inner||
        weight!==undefined&&typeof weight!=='function')
        throw Error('Contact masks need 0 <= inner < outer and an optional weight function');
      return (x,y,z)=>{
        const p=[x,y,z],hit=nearest(p,outer);
        if(!hit)return 0;
        const distance=hit.distance,value=weight?weight(hit,p):1;
        if(!Number.isFinite(value))throw Error('Contact mask weight must be finite');
        return I.mask(distance,inner,outer,value);
      };
    }
    const distance=(x,y,z)=>nearest([x,y,z])?.distance??Infinity;
    function sdf(radius){
      if(!Number.isFinite(radius)||radius<0)throw Error('Contact SDF needs a nonnegative finite radius');
      return (x,y,z)=>{
        const d=distance(x,y,z);
        return d===Infinity?Infinity:I.sdf(d,radius);
      };
    }
    return Object.freeze({bounds:boxes.length?data.freeze(bounds(I.enclose(boxes))):null,nearest,mask,distance,sdf});
  }

  function expose(runs,occluder,{step=.05,maxSamples=200000,clearance=0}={}){
    if(!Array.isArray(runs)||typeof occluder!=='function'||!Number.isFinite(step)||step<=epsilon||
        !Number.isFinite(clearance)||!bounded(maxSamples,2000000))
      throw Error('Contact exposure needs curves, an occluding field, and bounded sampling');
    let tests=0;
    function visible(p){
      if(++tests>maxSamples)throw Error('Contact exposure exceeds its sample budget');
      const d=occluder(...p);
      if(typeof d!=='number'||Number.isNaN(d))throw Error('Contact occluder must return a distance');
      return d>=clearance;
    }
    const exposed=[];
    for(const [index,run] of runs.entries()){
      const {id,points}=read(run,index),parts=[];
      const closed=close(points[0],points.at(-1));
      let previous=points[0],shown=visible(previous),active=shown?[previous.slice()]:null;
      for(let i=1;i<points.length;i++){
        const a=point(points[i-1]),b=point(points[i]),n=I.subdivisions(a,b,step);
        for(let j=1;j<=n;j++){
          const p=xyz(I.interpolate(a,b,j,n)),next=visible(p);
          if(next!==shown){
            let low=previous,high=p;
            for(let k=0;k<14;k++){
              const mid=xyz(I.midpoint(point(low),point(high)));
              if(visible(mid)===shown)low=mid;
              else high=mid;
            }
            if(next)active=[high];
            else{
              if(!close(active.at(-1),low))active.push(low);
              if(active.length>1)parts.push(active);
              active=null;
            }
          }
          if(next&&j===n&&!close(active.at(-1),p))active.push(p.slice());
          previous=p;shown=next;
        }
      }
      if(active?.length>1){
        if(closed&&parts.length&&close(parts[0][0],points[0]))parts[0]=active.slice(0,-1).concat(parts[0]);
        else parts.push(active);
      }
      for(const [i,points] of parts.entries())exposed.push({id:id+':'+i,points,closed:close(points[0],points.at(-1))});
    }
    return data.freeze(exposed);
  }

  function traceSdf(chart,signedDistance,{id='contact',bounds={min:[0,0],max:[1,1]},
    cell=.035,iso=0,maxCells,occluder,exposure}={}){
    if(!chart||typeof chart.sample!=='function'||typeof signedDistance!=='function'||typeof id!=='string'||!id)
      throw Error('SDF contact tracing needs a carrier chart, a signed distance function and an ID');
    function sample(uv){
      const p=chart.sample(uv)?.p??null;
      if(p!==null&&!finite(p))throw Error('Contact chart samples need a finite world point');
      return p;
    }
    const paths=load('KIT.procedural.contours.march')((u,v)=>{
      const p=sample([u,v]);
      return p===null?null:signedDistance(...p);
    },{bounds,cell,iso,maxCells});
    const runs=[];
    for(const [i,path] of paths.entries()){
      let points=[],part=0;
      function emit(){
        if(points.length<2)return;
        const key=id+':'+i+(part?':'+part:'');
        runs.push({id:key,points,closed:close(points[0],points.at(-1))});
        part++;
      }
      for(const at of path.points){
        const p=sample(at);
        if(p===null){emit();points=[];}
        else if(!points.length||!close(points.at(-1),p))points.push(p.slice());
      }
      emit();
    }
    return occluder===undefined?data.freeze(runs):expose(runs,occluder,exposure);
  }

  function runoff(runs,project,{spacing=.2,step=.06,distance=1,direction=[0,-1,0],
    maxPaths=4096,maxSamples=100000}={}){
    if(!Array.isArray(runs)||typeof project!=='function'||!finite(direction)||!I.valid_direction(point(direction))||
      ![spacing,step,distance].every(v=>Number.isFinite(v)&&v>epsilon)||
      !bounded(maxPaths,100000)||!bounded(maxSamples,2000000))
      throw Error('Runoff needs curves, a carrier projection and bounded path settings');
    const gravity=I.direction(point(direction)),out=[];
    let paths=0,samples=0;
    function onSurface(p){
      if(++samples>maxSamples)throw Error('Runoff exceeds its sample budget');
      const hit=project(p);
      if(hit==null)return null;
      if(!finite(hit.p)||!finite(hit.n)||!I.valid_direction(point(hit.n)))
        throw Error('Runoff projection must return a point and normal');
      return {p:point(hit.p),n:I.direction(point(hit.n))};
    }
    for(const [index,run] of runs.entries()){
      const {id,points}=read(run,index),route=load('KIT.procedural.routes.polyline')(points);
      const n=I.divisions(route.length,spacing);
      paths+=n;
      if(paths>maxPaths)throw Error('Runoff exceeds its path budget');
      for(let i=0;i<n;i++){
        let hit=onSurface(route.sample(I.spaced(i,n)).point);
        if(!hit)continue;
        const trail=[xyz(hit.p)];
        let travelled=0;
        for(;;){
          const request=I.downstream(hit.p,hit.n,gravity,travelled,distance,step);
          if(!request.active)break;
          const next=onSurface(xyz(request.point));
          if(!next||!I.descends(hit.p,next.p,gravity))break;
          trail.push(xyz(next.p));
          travelled+=request.stride;
          hit=next;
        }
        if(trail.length>1)out.push({id:id+':runoff:'+i,points:trail});
      }
    }
    return data.freeze(out);
  }
  return {expose,traceSdf,field,runoff};
}
