import {numberValue} from './numeric-values.mjs';

// Accept Studio's compact tuple keys as well as timeline editor records.
export const timeOf=k=>Array.isArray(k)?k[0]:k.t===undefined?k.time:k.t;
export const valueOf=k=>Array.isArray(k)?k[1]:k.v===undefined?k.value:k.v;
const operators=new Set(['add','mul','sub','div','pow','mod','min','max','sin','cos','exp','sqrt','abs','clamp','smooth']);
const logic={eq:v=>v[0]===v[1],gt:v=>v[0]>v[1],gte:v=>v[0]>=v[1],lt:v=>v[0]<v[1],
  not:v=>!v[0],and:v=>v.every(Boolean),or:v=>v.some(Boolean)};

export function timing(I,deform) {
  const A={};
  A.bezier=(...v)=>I.bezier(...v);
  A.ease=(t,name,bz)=>I.ease(t,name||'',bz||[]);
  A.keys=(keys,t,fallback)=>{
    if(!keys?.length)return fallback;
    const first=keys[0],last=keys.at(-1);
    if(t<=timeOf(first))return valueOf(first);
    if(t>=timeOf(last))return valueOf(last);
    let lo=1,hi=keys.length-1;
    while(lo<hi){
      const mid=(lo+hi)>>1;
      if(timeOf(keys[mid])>t)hi=mid;
      else lo=mid+1;
    }
    const a=keys[lo-1],b=keys[lo],left=valueOf(a),right=valueOf(b);
    const mode=(Array.isArray(a)?a[2]:a.ease||a.easing)||'smooth';
    const u=A.ease((t-timeOf(a))/(timeOf(b)-timeOf(a)),mode,Array.isArray(a)?a[3]:a.bezier);
    return Array.isArray(left)?I.lerp(left,right,u):I.lerp([left],[right],u)[0];
  };
  A.param=(value,t,fallback=0)=>Array.isArray(value)?A.keys(value,t,fallback):typeof value==='number'?value:fallback;
  A.multiplies=ch=>typeof ch==='string'?I.multiplies(ch):ch.startsWith('scale');
  A.shortAngle=(a,b)=>numberValue(deform.short_angle(a,b));
  A.path=(points,options)=>{
    const o=options||{},closed=!!o.closed,curve=o.curve===undefined?1:o.curve,steps=o.steps||8,n=points.length;
    const at=i=>closed?points[((i%n)+n)%n]:points[Math.max(0,Math.min(n-1,i))];
    const pts=[];
    if(!curve||n<2)for(const p of points)pts.push(p.slice());
    else {
      for(let i=0;i<(closed?n:n-1);i++)for(let j=0;j<steps;j++)
        pts.push(I.cardinal(at(i-1),at(i),at(i+1),at(i+2),j/steps,curve));
      if(!closed)pts.push(points[n-1].slice());
    }
    if(closed)pts.push(pts[0].slice());
    const lengths=[0];
    for(let i=1;i<pts.length;i++)lengths.push(lengths[i-1]+I.distance(pts[i-1],pts[i]));
    const total=lengths.at(-1)||1e-9;
    return {points:pts,length:total,closed,at(d){
      d=I.wrap(d,total,closed);
      let i=0,j=lengths.length-1;
      while(j-i>1){
        const mid=(i+j)>>1;
        if(lengths[mid]<=d)i=mid;else j=mid;
      }
      return I.sample(pts[i],pts[j],lengths[i],lengths[j],d);
    }};
  };
  A.spring=(value,v,target,dt,f=26,z=.65)=>I.spring(value,v,target,dt,f,z);
  A.poseAt=(time,keys)=>{
    let a=keys[0],b=keys.at(-1);
    for(let i=1;i<keys.length;i++)if(time<=keys[i][0]){a=keys[i-1];b=keys[i];break;}
    return I.pose(time,a,b);
  };
  A.wave=(age,dur,speed,damp)=>numberValue(I.wave(age,dur,speed,damp));
  A.dynamic=(m,time)=>{
    const out={x:0,y:0,rotation:0,scaleX:1,scaleY:1,skewX:0,skewY:0};
    if(!m||m.enabled===false||time<(m.delay||0))return out;
    const age=time-(m.delay||0),dur=Math.max(.001,m.duration===undefined?1:m.duration);
    const wave=m.mode==='timed'?I.timed(age,dur,!!m.pingpong,m.easing||'smooth'):
      A.wave(age,dur,m.speed===undefined?5:m.speed,m.damping===undefined?5:m.damping);
    for(const ch in out)out[ch]=I.channel(A.param(m[ch],time,0),ch.startsWith('scale'),wave);
    return out;
  };
  // Expressions are data. Variable lookups and lazy 'if' stay on the host,
  // while numeric operators use the same Ink library as raised functions.
  A.expr=e=>{
    if(!Array.isArray(e))return ()=>e;
    const [op,...args]=e;
    if(op==='var'){
      const path=String(args[0]).split('.');
      return vars=>{
        let value=vars;
        for(const key of path){
          if(key==='__proto__'||key==='prototype'||key==='constructor')throw Error('reserved variable path');
          value=value?.[key];
        }
        if(value===undefined)throw Error('unknown variable '+args[0]);
        return value;
      };
    }
    const children=args.map(A.expr);
    if(op==='if')return vars=>children[0](vars)?children[1](vars):children[2](vars);
    if(Object.hasOwn(logic,op))return vars=>logic[op](children.map(f=>f(vars)));
    if(!operators.has(op))throw Error('unknown operator '+op);
    return vars=>{
      const values=children.map(f=>f(vars));
      if(!values.length){
        if(op==='add'||op==='mul')throw new TypeError('Reduce of empty array with no initial value');
        if(op==='min')return Infinity;
        if(op==='max')return -Infinity;
      }
      if(op==='add'&&values.some(v=>typeof v==='string'))return values.reduce((a,b)=>a+b);
      return numberValue(I.reduce(op,values.map(Number)));
    };
  };
  A.run=(e,vars)=>A.expr(e)(vars);
  return A;
}
