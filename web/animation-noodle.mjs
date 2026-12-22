import {point,xyz} from './geometry-values.mjs';

export function noodles(I,T,A,V) {
  const D={};
  D.spinePoint=(points,t)=>xyz(I.spine_point(points.map(point),t));
  D.noodle=o=>{
    const {from,to}=o,n=o.handles||(o.points?o.points.length:4);
    const axis=I.axis(point(from),point(to),point(o.right||[0,0,0]),!!o.right);
    let cached;
    const layout=()=>cached??=I.build(axis,map.points.map(point),o.samples||64);
    const map=p=>{
      const b=layout(),q=I.locate(axis,point(from),point(p),b.lengths,b.span);
      return xyz(I.bend(point(map.points[0]),q,b.knots[q.index],b.knots[q.index+1],b.span,axis.span,map));
    };
    map.rest=Array.from({length:n},(_,i)=>V.lerp(from,to,i/(n-1)));
    map.points=(o.points||map.rest).map(p=>p.slice());
    map.widths=o.widths||map.points.map(()=>1);
    map.twists=o.twists||map.points.map(()=>0);
    map.stretch=o.stretch===undefined?1:o.stretch;
    map.thickness=o.thickness===undefined?1:o.thickness;
    map.turn=o.turn||0;
    map.volume=o.volume!==false;
    map.set=pose=>{
      if(pose)for(const k of ['points','widths','twists','stretch','thickness','turn'])
        if(pose[k]!==undefined)map[k]=pose[k];
      cached=null;
      return map;
    };
    map.pose=()=>({points:map.points.map(p=>p.slice()),widths:map.widths.slice(),twists:map.twists.slice(),
      stretch:map.stretch,thickness:map.thickness,turn:map.turn});
    map.span=()=>layout().span;
    return map;
  };
  D.noodleAt=(n,keys,time,options)=>{
    const o=options||{},dur=o.dur||(keys.length?keys.at(-1).t:1);
    const mix=(a,b,u)=>Array.isArray(a)?a.map((v,i)=>mix(v,b[i],u)):T.lerp([a],[b],u)[0];
    const rest=n.pose?{...n.pose(),points:n.rest.map(p=>p.slice())}:n;
    const sample=t=>{
      t=T.wrap(t,dur,!!o.loop);
      let a={t:0,v:rest,ease:'smooth'},b;
      for(const key of keys){if(key.t>t){b=key;break;}a=key;}
      if(!b)return a.v;
      const u=a.ease==='step'?0:A.ease((t-a.t)/(b.t-a.t),a.ease||'smooth'),out={};
      for(const k in rest)out[k]=mix(a.v[k]===undefined?rest[k]:a.v[k],b.v[k]===undefined?rest[k]:b.v[k],u);
      return out;
    };
    const out=JSON.parse(JSON.stringify(sample(time))),lag=o.lag||0,spring=o.spring||0,count=out.points.length;
    const handle=(v,i)=>({p:point(v.points[i]),twist:v.twists[i],width:v.widths[i]});
    if(lag>0)for(let i=1;i<count;i++){
      const d=lag*i/(count-1),a=sample(time-d),b=sample(time-d*1.65);
      const h=I.lag(handle(a,i),handle(b,i),spring);
      out.points[i]=xyz(h.p);out.twists[i]=h.twist;out.widths[i]=h.width;
    }
    return out;
  };
  return D;
}
