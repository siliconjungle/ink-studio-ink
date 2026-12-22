import {point,xyz} from './geometry-values.mjs';

const zero={x:0,y:0,z:0};
const read=(a,i)=>({x:a[3*i],y:a[3*i+1],z:a[3*i+2]});
function write(a,i,p){
  a[3*i]=p.x;a[3*i+1]=p.y;a[3*i+2]=p.z;
}
function grow(a){
  const next=new Float32Array(a.length*2);
  next.set(a);return next;
}
function pose(a,n){
  return (Array.isArray(a)||ArrayBuffer.isView(a))&&a.length===3*n&&Array.from(a).every(Number.isFinite);
}
function gradient(distance,p,e){
  return p.map((_,axis)=>{
    const hi=p.slice(),lo=p.slice();
    hi[axis]+=e;lo[axis]-=e;
    return distance(hi)-distance(lo);
  });
}

// The public stage hands mutable arrays to user callbacks. Leave ownership,
// callback order and sparse index tables here. Ink advances each constraint
// before the next callback observes the updated point.
export function xpbd(I){
  function gust(base,options){
    const {gust=.6,turn=.35,freq=.35,scale=.4}=options||{};
    return (x,y,z,t)=>xyz(I.gust(point(base),gust,turn,freq,scale,x,y,z,t));
  }
  function fromFlow(flow){
    const out=[0,0,0];
    return (x,y,z,t)=>{out.fill(0);flow(x,y,z,t,out);return out.slice();};
  }
  function ropeLinks(count,compliance,tear,bend,guardBends=false){
    const links=[];
    for(let i=0;i<count-1;i++){
      const {a,b,bend:brace,g1,g2}=I.rope_span(i,count,!!bend);
      links.push({a,b,compliance,ratio:tear,kind:'stretch'});
      if(brace){
        const link={a,b:b+1,compliance:bend,ratio:0,kind:'bend'};
        if(guardBends)link.guards=[g1,g2];
        links.push(link);
      }
    }
    return links;
  }
  function clothGrid({nu,nv,at,u,v,stretch=1e-6,shear=1e-5,bend=2e-3,tear=0}){
    const points=[],links=[],faces=[],horizontal=[],vertical=[];
    const link=(a,b,compliance,ratio,kind)=>links.push({a,b,compliance,ratio,kind})-1;
    for(let j=0;j<nv;j++)for(let i=0;i<nu;i++){
      const q=I.cloth_node(i,j,nu,nv,point(at),point(u),point(v));
      const {a,b,c,d,x,y}=q;
      points.push(xyz(q.p));
      const ratio=typeof tear==='function'?tear(x,y):tear;
      if(q.right)horizontal[a]=link(a,b,stretch,ratio,'stretch');
      if(q.down)vertical[a]=link(a,c,stretch,ratio,'stretch');
      if(q.right&&q.down){
        link(a,d,shear,ratio*1.3,'shear');
        const diagonal=link(b,c,shear,ratio*1.3,'shear');
        faces.push({nodes:[a,b,c],diagonal},{nodes:[b,d,c],diagonal});
      }
      if(q.bend_x)link(a,a+2,bend,ratio*1.1,'bend');
      if(q.bend_y)link(a,a+2*nu,bend,ratio*1.1,'bend');
    }
    return {points,links,faces,horizontal,vertical};
  }
  function contactField(sdf,{friction,tolerance,fallback}){
    function hit(p,time,radius){
      const sample=q=>{
        const value=sdf(...q,time);
        if(!Number.isFinite(value)&&value!==Infinity)throw new RangeError('Contact field must return a signed distance');
        return value;
      };
      const d=sample(p);
      if(d>radius+tolerance)return null;
      const grad=gradient(sample,p,Math.max(.0001,radius*.01));
      const q=I.hit(point(p),d,grad.every(Number.isFinite)?point(grad):zero,point(fallback));
      return {distance:q.distance,normal:xyz(q.normal),point:xyz(q.point)};
    }
    function project(_,p,previous,clearance,time){
      const q=hit(p,time,clearance);
      if(!q||q.distance>=clearance)return null;
      return xyz(I.project(point(p),point(previous),point(q.normal),clearance-q.distance,friction));
    }
    return {hit,project};
  }
  function sim(options){
    const o=options||{},gravity=o.gravity||[0,-9.8,0],steps=o.substeps||6;
    const {damp=.6,friction=.4,thick=.02}=o;
    let n=0,X=new Float32Array(768),P=new Float32Array(768),V=new Float32Array(768);
    let W=new Float32Array(256),R=new Float32Array(256),drag=new Float32Array(256);
    const links=[],pins=[],ties=[],faces=[];
    let near=[],age=99;
    function pinAt(time,h){
      for(const [i,at] of pins){
        const q=at(time),old=read(X,i);
        write(P,i,old);write(X,i,point(q));
        write(V,i,h?I.pace(read(X,i),old,h):zero);
      }
    }
    function pressure(time,h){
      for(const {nodes,k,guards} of faces){
        if(guards?.some(system.broken))continue;
        const [a,b,c]=nodes,p=read(X,a),q=read(X,b),r=read(X,c);
        const center=I.mean(p,q,r);
        const wind=point(system.wind(center.x,center.y,center.z,time));
        const force=I.air(p,q,r,read(V,a),read(V,b),read(V,c),wind,k,h);
        for(const i of nodes)if(W[i])write(V,i,I.push(read(V,i),force,W[i]));
      }
    }
    function solve(time,h2){
      for(let k=0;k<links.length;k++){
        const {a,b,broken,guards,rest,tear,compliance}=links[k];
        if(broken||guards?.some(system.broken)||(!W[a]&&!W[b]&&!o.substepPins))continue;
        const pa=read(X,a),pb=read(X,b);
        const length=typeof rest==='function'?rest(time):rest;
        const q=I.link(pa,pb,W[a],W[b],length,tear,compliance,h2);
        if(q.torn)system.breakLink(k,length===0?Infinity:q.stretch);
        else {write(X,a,q.a);write(X,b,q.b);}
      }
      for(const [i,target,compliance] of ties)if(W[i]){
        const p=point(target(time));
        write(X,i,I.tie(read(X,i),p,W[i],compliance,h2));
      }
    }
    function collide(substep){
      for(const {c,r} of system.spheres){
        const center=point(c);
        for(let i=0;i<n;i++)if(W[i]){
          const radius=r+R[i],p=read(X,i);
          // A broad-phase rejection avoids crossing the ABI for distant spheres.
          if(Math.abs(p.x-center.x)>Math.abs(radius)||Math.abs(p.y-center.y)>Math.abs(radius)||
             Math.abs(p.z-center.z)>Math.abs(radius))continue;
          write(X,i,I.sphere(p,read(P,i),center,radius,friction));
        }
      }
      if(!o.sdf||substep%2===0)return;
      for(const i of near){
        const p=read(X,i),d=o.sdf(p.x,p.y,p.z)-R[i]-thick;
        if(d>=0)continue;
        const grad=gradient(q=>o.sdf(...q),xyz(p),.01);
        write(X,i,I.field(p,read(P,i),point(grad),d,friction));
      }
    }
    const system={
      o,spheres:o.spheres||[],wind:o.wind||null,torn:0,
      get n(){return n;},get X(){return X;},
      resetPose(positions){
        if(!pose(positions,n))throw new TypeError('An XPBD pose needs one finite XYZ position per point');
        X.set(positions);P.set(positions);V.fill(0);near=[];age=99;
      },
      motion(){
        return {positions:Array.from(X.subarray(0,n*3)),velocities:Array.from(V.subarray(0,n*3)),
          broken:links.map(link=>link.broken)};
      },
      restoreMotion({positions,velocities,broken}){
        if(!pose(velocities,n)||!Array.isArray(broken)||broken.length!==links.length||
          !broken.every(value=>typeof value==='boolean'))throw new TypeError('Invalid XPBD motion');
        system.resetPose(positions);V.set(velocities);
        system.torn=0;links.forEach((link,i)=>{link.broken=broken[i];system.torn+=+broken[i];});
      },
      point(p,w=1,r=.03){
        if(n===W.length){
          X=grow(X);P=grow(P);V=grow(V);W=grow(W);R=grow(R);drag=grow(drag);
        }
        write(X,n,point(p));write(P,n,read(X,n));W[n]=w;R[n]=r;return n++;
      },
      link(a,b,comp,tear,guards,restLength){
        const rest=restLength??I.distance(read(X,a),read(X,b));
        return links.push({a,b,compliance:comp||0,tear:tear||0,guards,rest,broken:false})-1;
      },
      broken:k=>links[k].broken,
      breakLink(k,ratio){
        if(links[k].broken)return false;
        links[k].broken=true;system.torn++;o.onTear?.(k,ratio);return true;
      },
      cut(p,r){
        let count=0;
        for(let k=0;k<links.length;k++){
          const {a,b,broken}=links[k];
          if(!broken&&(I.distance(read(X,a),point(p))<r||I.distance(read(X,b),point(p))<r)){
            system.breakLink(k);count++;
          }
        }
        return count;
      },
      drag(i,k){drag[i]=k;},
      pin(i,at){W[i]=0;pins.push([i,at]);},
      tie(i,target,comp){ties.push([i,target,comp||0]);},
      face(a,b,c,k=1,guards){faces.push({nodes:[a,b,c],k,guards});},
      step(seconds,t,subs=steps){
        if(seconds<=0)return;
        if(!Number.isSafeInteger(subs)||subs<1)throw new RangeError('XPBD substeps must be a positive integer');
        const clock=I.timestep(seconds,subs,!!o.fixedStep,damp);
        const {dt,h,h2}=clock;
        if(o.sdf&&++age>6){
          age=0;near=[];
          for(let i=0;i<n;i++)if(W[i]>0&&o.sdf(X[3*i],X[3*i+1],X[3*i+2])<.6)near.push(i);
        }
        if(!o.substepPins)pinAt(t,0);
        for(let s=0;s<subs;s++){
          const time=t-dt+(s+1)*h;
          if(o.substepPins)pinAt(time,h);
          if(system.wind)pressure(time,h);
          for(let i=0;i<n;i++)if(W[i]){
            const p=read(X,i),k=system.wind?drag[i]:0;
            const wind=k?point(system.wind(p.x,p.y,p.z,time)):zero;
            const force=o.acceleration?.(i,time);
            write(P,i,p);
            write(X,i,I.integrate(p,read(V,i),point(gravity),wind,force?point(force):zero,k,clock));
          }
          solve(time,h2);
          collide(s);
          o.projectBatch?.(X,P,W,time);
          for(let i=0;i<n;i++)if(W[i]){
            const old=read(P,i);
            if(o.project){
              const next=o.project(i,xyz(read(X,i)),xyz(old),R[i],time);
              if(next)X.set(next,3*i);
            }
            write(V,i,I.pace(read(X,i),old,h));
          }
        }
      }
    };
    return system;
  }
  return {gust,sim,contactField,clothGrid,ropeLinks,fromFlow};
}
