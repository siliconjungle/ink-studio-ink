import {point,xyz,rows} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const finitePoint=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(Number.isFinite);
const vector=p=>xyz(p).map(numberValue);

export function installMotion({ink,provide}){
  const I=ink('portcurve_motion');
  function uprightMotion(before,after,tolerance=1e-5){
    const valid=p=>Array.isArray(p)&&p.length===3&&p.every(Number.isFinite);
    if(!Array.isArray(before)||!Array.isArray(after)||!before.length||before.length!==after.length||
       !Array.from(before).every(valid)||!Array.from(after).every(valid)||
       !Number.isFinite(tolerance)||tolerance<=0)
      throw Error('Upright motion needs paired 3D points and a positive tolerance');
    const fit=I.upright(before.map(point),after.map(point),tolerance);
    return fit.valid?{R:rows(fit.axes).map(numberValue),t:vector(fit.offset)}:null;
  }
  function follower(route,{loop=false,lookAhead=.8,up=[0,1,0]}={}){
    const length=route?.length;
    const unit=p=>finitePoint(p)&&I.usable(point(p));
    if(!Number.isFinite(length)||length<=1e-7||typeof route.sample!=='function'||
      typeof loop!=='boolean'||!Number.isFinite(lookAhead)||lookAhead<=0||!unit(up))
      throw Error('A route follower needs a sampled route, positive look ahead and a nonzero up direction');
    const canonicalUp=I.unit(point(up));
    function at(t){
      const frame=route.sample(numberValue(t));
      if(!finitePoint(frame?.point))throw Error('Route samples need finite points');
      return frame;
    }
    const first=at(0),last=at(1);
    if(loop&&numberValue(I.distance(point(first.point),point(last.point)))>1e-5)
      throw Error('A repeating route needs coincident endpoints');
    function sample(distance,direction=1){
      if(!Number.isFinite(distance)||(direction!==1&&direction!==-1))
        throw Error('Route poses need a finite distance and direction of 1 or -1');
      const query=I.sample(distance,direction,length,loop,lookAhead);
      const center=at(query.t),ahead=at(query.ahead).point,behind=at(query.behind).point;
      const heading=I.heading(point(ahead),point(behind)),fallback=!I.usable(heading);
      if(fallback&&!unit(center.tangent))throw Error('Route sample needs a direction at this distance');
      const pose=I.basis(canonicalUp,fallback?point(center.tangent):heading,fallback?direction:1);
      return {distance:numberValue(query.distance),t:numberValue(query.t),lap:numberValue(query.lap),
        point:center.point.slice(),forward:vector(pose.forward),side:vector(pose.side),up:vector(pose.up),ended:query.ended};
    }
    return Object.freeze({length,loop,sample});
  }
  provide('KIT.procedural.routes.uprightMotion',uprightMotion);
  provide('KIT.procedural.routes.follower',follower);
}
