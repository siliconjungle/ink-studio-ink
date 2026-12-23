import {numberValue} from './numeric-values.mjs';
import {point,xyz,axes,rows} from './geometry-values.mjs';

const origin=[0,0,0],up=[0,1,0],east=[1,0,0];
const value=(v,defaultValue)=>v===undefined?defaultValue:v;
export function deformation(I,K){
  const D={},V=K.V;
  const frame=o=>I.basis(point(o.up||up),point(o.side||origin),!!o.side);
  D.body=o=>{
    const f=frame(o),map=p=>xyz(I.body(f,point(map.base),point(p),map.height,map.waist,map.stretch,map.bend[0],map.bend[1]));
    return Object.assign(map,{base:o.base||[0,0,0],height:o.height||1,stretch:value(o.stretch,1),waist:o.waist||0,bend:o.bend||[0,0]});
  };
  D.squash=(pivot,axis,s,keep)=>{
    const map=p=>xyz(I.squash(point(p),point(map.pivot),point(map.axis),map.s,map.keep));
    return Object.assign(map,{pivot,axis:V.norm(axis||up),s:value(s,1),keep:keep!==false});
  };
  D.fold=o=>{
    const f=I.plane(point(o.x||east),point(o.y||up));
    const map=p=>xyz(I.fold(f,point(map.origin),point(p),map.axis,map.angle,map.offset,map.width));
    return Object.assign(map,{origin:o.origin||[0,0,0],angle:o.angle||0,axis:o.axis||0,offset:o.offset||0,width:value(o.width,.4)});
  };
  D.morph=o=>{
    const f=frame(o),map=p=>xyz(I.morph(f,point(map.base),point(p),map.height,map.inflate,map.taper,map.arc,map.twist));
    return Object.assign(map,{base:o.base||[0,0,0],height:o.height||1,inflate:o.inflate||0,taper:o.taper||0,arc:o.arc||0,twist:o.twist||0});
  };
  D.smear=o=>{
    const map=p=>map.len?xyz(I.smear(point(p),point(map.front),point(map.dir),map.extent,map.power,map.len)):p.slice();
    Object.assign(map,{dir:V.norm(o.dir||east),len:o.len||o.length||0,front:o.front||[0,0,0],extent:o.extent||1,power:value(o.power,1.6)});
    map.from=(velocity,front)=>{
      const t=I.velocity(point(velocity),value(o.threshold,4),value(o.max,.6),value(o.gain,.05));
      if(!t.keep)map.dir=xyz(t.axis);
      map.len=t.len;
      if(front)map.front=front;
      return map;
    };
    return map;
  };
  D.burst=o=>{
    const pcs=o.pieces.map(c=>c.slice(0,3)),from=o.from?point(o.from):I.centre(pcs.map(point));
    const drag=value(o.drag,1.2),gravity=value(o.gravity,-4),shrink=value(o.shrink,0),life=o.life||1;
    const velocity=pcs.map((p,i)=>I.burst_velocity(point(p),from,i,value(o.up,.8),value(o.vary,1),value(o.speed,1.6)));
    const sample=(p,i,t)=>I.burst(point(p),point(pcs[i]),velocity[i],t,drag,gravity,shrink,life);
    const map=p=>{
      if(!(map.t>0))return p.slice();
      const index=I.nearest(point(p),pcs.map(point));
      return xyz(sample(p,index,map.t).point);
    };
    map.t=0;
    map.pieces=pcs;
    map.piece=(index,seconds=map.t)=>{
      if(!Number.isInteger(index)||!pcs[index]||!Number.isFinite(seconds))
        throw new RangeError('Burst sampling needs a piece index and a finite time');
      const b=sample(pcs[index],index,Math.max(0,seconds));
      return {point:xyz(b.point),scale:b.scale};
    };
    return map;
  };
  D.emoteField=(motion,x,y,t,intensity)=>I.emote_field(typeof motion==='string'?motion:'',x,y,t,intensity).map(numberValue);
  D.emote=o=>{
    const right=point(V.norm(o.right||east)),upAxis=point(V.norm(o.up||up));
    const map=p=>!map.motion||!map.k?p.slice():xyz(I.emote(point(p),{
      center:point(map.center),right,up:upAxis,width:map.width,height:map.height,
      motion:typeof map.motion==='string'?map.motion:'',time:map.t,speed:map.speed,intensity:map.k
    })).map(numberValue);
    return Object.assign(map,{center:o.center||[0,0,0],width:o.width||1,height:o.height||1,
      motion:o.motion||null,t:0,k:value(o.k,1),speed:value(o.speed,1)});
  };
  D.foliage=o=>{
    const f=frame(o);
    const map=p=>xyz(I.foliage(f,point(map.base),point(p),{
      kind:map.kind,height:map.height,width:map.width,time:map.t,phase:map.phase,
      wind:map.wind,bx:map.bend[0],bz:map.bend[1],impact:map.impact
    }));
    return Object.assign(map,{kind:o.kind||'grass',base:o.base||[0,0,0],height:o.height||1,
      width:o.width||o.height||1,phase:o.phase||0,wind:value(o.wind,1),t:0,bend:[0,0],impact:0});
  };
  D.boil=o=>{
    o=o||{};
    const map=p=>xyz(I.boil(point(p),map.t,map.fps,map.amp,map.cell));
    return Object.assign(map,{fps:o.fps||8,amp:value(o.amp,.02),cell:o.cell||.35,t:0});
  };
  D.field=fn=>p=>V.add(p,fn(p));
  D.chain=(...maps)=>{
    const list=maps.filter(Boolean);
    return list.length===1?list[0]:p=>{for(const map of list)p=map(p);return p;};
  };
  D.jac=(map,p,e)=>{
    if(typeof map.jacobian==='function'){
      const j=map.jacobian(p);
      if(!(Array.isArray(j)||ArrayBuffer.isView(j))||j.length!==9||!Array.from(j).every(Number.isFinite))
        throw new TypeError('A deformation Jacobian must contain nine finite values');
      return Array.from(j);
    }
    e=e||1e-3;
    const read=(axis,step)=>{
      const v=[p[0],p[1],p[2]];
      v[axis]+=step;
      return point(map(v));
    };
    return rows(I.jacobian(read(0,e),read(0,-e),read(1,e),read(1,-e),read(2,e),read(2,-e),e));
  };
  D.euler=r=>rows(I.euler(point(r)));
  D.angles=(matrix,near)=>xyz(I.angles(axes(matrix),point(near||origin),!!near));
  return D;
}
