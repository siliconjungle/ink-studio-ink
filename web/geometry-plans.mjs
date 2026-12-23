import {point,xyz,transform} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const uv=([x,y])=>({x,y});
const pair=p=>[numberValue(p.x),numberValue(p.y)];
const coords=p=>xyz(p).map(numberValue);
const finite=(q,n)=>Array.isArray(q)&&q.length===n&&Array.from(q).every(Number.isFinite);
const bounded=(q,n)=>finite(q,n)&&q.every(v=>Math.abs(v)<=1e6);
const ring=(row,n)=>Array.isArray(row)&&row.length>=3&&row.length<=256&&Array.from(row).every(q=>finite(q,n));
const positive=v=>Number.isFinite(v)&&v>=0;

export function plans(I,J,data){
  function normalized(plan){
    if(!Array.isArray(plan)||plan.length>256||!Array.from(plan).every(q=>finite(q,2)))
      throw TypeError('Convex plans need finite XZ coordinates');
    const result=I.normalize(plan.map(uv));
    if(result.error)throw RangeError(result.error);
    return result.points;
  }
  function intersectConvexPlans(subject,boundary){
    const domain=normalized(boundary);
    return I.intersect(normalized(subject),domain).map(pair);
  }
  function convexFootprint(points,{margin=0,maxSides}={}){
    if(!Array.isArray(points)||points.length<3||points.length>4096||!points.every(p=>bounded(p,2))||
      !positive(margin)||margin>1e4||maxSides!==undefined&&(!Number.isSafeInteger(maxSides)||maxSides<4||maxSides>256))
      throw Error('A clearance footprint needs finite XZ samples and a nonnegative margin');
    const result=I.footprint(points.map(uv),margin,maxSides??0);
    if(result.error)throw Error(result.error);
    return Object.freeze(result.points.map(p=>Object.freeze(pair(p))));
  }
  function frameFor(drift,datum){
    if(!bounded(drift,2)||!bounded([datum],1))throw Error('An elevation frame needs finite drift and datum');
    return I.frame(uv(drift),datum);
  }
  function interfaceFor(frame){
    const project=p=>coords(I.project(frame,point(p)));
    const lift=p=>coords(I.lift(frame,point(p)));
    function prismFootprint(ring,min,max,options){
      if(!Array.isArray(ring)||ring.length<3||ring.length>2048||!Array.from(ring).every(p=>bounded(p,2))||
        !bounded([min,max],2)||min>max)throw Error('Frame footprints need a bounded ring and ordered heights');
      return convexFootprint(I.sweep(frame,ring.map(uv),min,max).map(pair),options);
    }
    function grade(maxGrade){
      if(!Number.isFinite(maxGrade)||maxGrade<=0)throw Error('Frame grade must be positive and finite');
      return numberValue(I.grade(frame,maxGrade));
    }
    return Object.freeze({project,lift,prismFootprint,grade,speed:numberValue(frame.speed)});
  }
  const elevationFrame=({drift,datum=0}={})=>interfaceFor(frameFor(drift,datum));

  function heightPrismPlanes({lower,upper}={}){
    if(!ring(lower,3)||!ring(upper,3)||lower.length!==upper.length)
      throw Error('Height prisms need ordered planar caps on one footprint');
    const result=J.prism(lower.map(point),upper.map(point));
    if(result.error)throw Error(result.error);
    return result.planes.map(({normal,offset,kind,edge})=>({
      normal:coords(normal),offset:numberValue(offset),kind,...(kind==='side'&&{edge})
    }));
  }
  function contour(outline,{offset=0,drift=[0,0],below=0,above=0,miterLimit=Infinity}={}){
    if(!ring(outline,2)||!finite(drift,2)||![offset,below,above].every(positive)||
      typeof miterLimit!=='number'||!(miterLimit>=1))
      throw Error('A convex perimeter needs a valid outline and clearance');
    const result=J.perimeter(outline.map(uv),{offset,drift:uv(drift),below,above,miterLimit});
    if(result.error)throw Error(result.error);
    return result;
  }
  const sections=walls=>walls.map(({edge,bevel})=>({edge,bevel}));
  function convexPerimeter(outline,options){
    const result=contour(outline,options);
    const points=outline.map(q=>q.slice());
    const planes=result.planes.map(({n,pad,edge,bevel})=>({a:points[edge],n:pair(n),pad:numberValue(pad),edge,bevel}));
    return data.freeze({poly:result.poly.map(pair),sections:sections(planes),planes});
  }
  function inclinedPerimeter(outline,pose,{offset=0,below=0,above=0,miterLimit=Infinity}={}){
    if(!ring(outline,2)||!finite(pose?.R,9)||!finite(pose?.t,3)||![offset,below,above].every(positive))
      throw Error('An inclined perimeter needs a convex outline, an affine frame and nonnegative clearance');
    const result=J.incline(outline.map(uv),transform(pose));
    if(!result.valid)throw RangeError('Extrusion axis is too close to horizontal');
    const datum=pose.t[1],drift=pair(result.drift);
    const settings=frameFor(drift,datum),frame=interfaceFor(settings);
    const {poly,planes}=contour(result.points.map(pair),{offset,drift,below,above,miterLimit});
    const flatten=points=>data.freeze(points.map(p=>[numberValue(p.x),datum,numberValue(p.y)]));
    function project(p){
      const q=frame.project(p);
      q[1]=datum;
      return q;
    }
    function lift([x,,z],y){return frame.lift([x,y,z]);}
    function allows(guide,tolerance=1e-6){
      if(!Array.isArray(guide)||!guide.length||!Array.from(guide).every(p=>finite(p,3))||!positive(tolerance))
        throw Error('An inclined clearance check needs guide vertices and a nonnegative tolerance');
      return J.allows(settings,planes,guide.map(point),tolerance);
    }
    return Object.freeze({raw:flatten(result.points),poly:flatten(poly),sections:data.freeze(sections(planes)),
      frame,project,lift,allows});
  }
  return {geometry:{heightPrismPlanes,intersectConvexPlans,convexPerimeter,inclinedPerimeter},
    routes:{convexFootprint,elevationFrame}};
}
