import {point,axes} from './geometry-values.mjs';

const matrix=([a,b,c,d])=>({a,b,c,d,valid:true});
const array=m=>m.valid?[m.a,m.b,m.c,m.d]:null;
const triple=(a,i,stride=1)=>({x:a[i],y:a[i+stride],z:a[i+2*stride]});

export function installFootprints({original,provide},I){
  const field=original('SplatFootprints.field');
  function transform(p,A,B,C){
    return array(I.transform(matrix(p.matrix),A,B,C));
  }
  function frameTransform(p,ux,uy,vx,vy){
    return array(I.frameTransform(matrix(p.matrix),ux,uy,vx,vy));
  }
  function carryFrame(out,offset,source,at,rotation,scale=1){
    const overlaps=a=>a===out||!!out.buffer&&a.buffer===out.buffer;
    if(!overlaps(source)&&!overlaps(rotation)){
      const pair=I.carryPair(axes(rotation),triple(source,at),triple(source,at+3),scale,true);
      for(let i=0;i<6;i++)out[offset+i]=pair[i];
      return;
    }
    // Read after each write, including when source and output overlap.
    for(let k=0;k<6;k+=3)for(let a=0;a<3;a++)
      out[offset+k+a]=I.carry(triple(rotation,a*3),triple(source,at+k),scale);
  }
  function posedFrame(world,i,time=0,scaleOverride){
    const frames=world.splatFootprints?.frames,k=i*6;
    if(!frames||k+6>frames.length||!frames.subarray(k,k+6).some(Boolean))return null;
    const d=world.data,q=i*16,rest=world.rest??d;
    const pose=I.pose(d[q+11],rest[q+11],time,d[q+12],d[q+13],d[q+14],d[q+15]);
    let rotation=pose.axes,rotate=pose.spinning;
    if(!rotate&&pose.skinned&&world.anim?.bones){
      const start=(pose.useRest?rest:d)[q+12]*12;
      rotation=axes(world.anim.bones.subarray(start,start+9));
      rotate=true;
    }
    const scale=scaleOverride===undefined?pose.scale:scaleOverride;
    return Array.from(I.carryPair(rotation,triple(frames,k),triple(frames,k+3),scale,rotate));
  }
  function planeSample(center,frame,origin,direction){
    const u=point(frame),v=triple(frame,3);
    const t=I.rayTime(u,v,point(center.map((x,i)=>x-origin[i])),point(direction));
    if(t<0)return null;
    const position=origin.map((x,i)=>x+direction[i]*t);
    const uv=I.planeUV(u,v,point(position.map((x,i)=>x-center[i])));
    return {t,position,uv:Array.from(uv)};
  }
  function read(p,{x,y,outside,distance}){
    if(outside)return distance;
    const data=field(p),i=Math.floor(x),j=Math.floor(y),k=Math.min(i+1,127),l=Math.min(j+1,127);
    return I.interpolate(x,y,data[j*128+i],data[j*128+k],data[l*128+i],data[l*128+k]);
  }
  function distance(p,x,y){return read(p,I.locate(x,y));}
  function coverage(p,x,y){return I.coverage(distance(p,x,y),p.softness||0);}
  function sample(p,map,x,y){
    return map?I.coverage(read(p,I.mapped(matrix(map),x,y)),p.softness||0):0;
  }
  function rayCoverage(style,cov,center,origin,direction,view,frame){
    if(!view?.view||view.view.length!==16||!Array.from(view.view).every(Number.isFinite)||
      ![view.width,view.height,view.tangent,view.clipNear].every(n=>Number.isFinite(n)&&n>0)||
      (view.variance!==undefined&&(!Number.isFinite(view.variance)||view.variance<0)))
      throw new TypeError('Splat footprint: invalid projected ray view');
    if(style.depth==='plane'&&frame){
      const hit=planeSample(center,frame,origin,direction);
      return hit?sample(style,style.matrix,...hit.uv):0;
    }
    const m=view.view,axes={x:triple(m,0,4),y:triple(m,1,4),z:triple(m,2,4)};
    const camera={axes,offset:triple(m,12),width:view.width,height:view.height,tangent:view.tangent,
      near:view.clipNear,variance:view.variance??.15,ortho:!!view.ortho,snap:!!view.snap};
    const [a,b,c,d,e,f]=cov;
    const tensor={x:point([a,b,c]),y:point([b,d,e]),z:point([c,e,f])};
    const zero=point([0,0,0]);
    const hit=I.project(matrix(style.matrix),tensor,point(center),point(origin),point(direction),
      camera,!!frame,frame?point(frame):zero,frame?triple(frame,3):zero);
    return hit.valid?coverage(style,hit.x,hit.y):0;
  }
  for(const [key,fn] of Object.entries({transform,frameTransform,carryFrame,posedFrame,planeSample}))
    provide('SplatFootprints.'+key,fn);
  // Retain the shared tile cache used by the reference atlas planner.
  for(const [key,fn] of Object.entries({distance,coverage,sample,rayCoverage}))
    provide('SplatFootprints.'+key,fn,{partial:true});
}
