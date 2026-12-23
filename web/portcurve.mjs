import {fabric} from './portcurve-fabric.mjs';
import {point,xyz} from './geometry-values.mjs';
import {installCellular} from './portcurve-cellular.mjs';
import {filters} from './portcurve-filters.mjs';
import {cells} from './portcurve-cells.mjs';
import {plants} from './portcurve-plants.mjs';
import {props} from './portcurve-props.mjs';
import {visibility} from './portcurve-visibility.mjs';
import {paper} from './portcurve-paper.mjs';
import {competitive} from './portcurve-competitive.mjs';
import {contacts} from './portcurve-contacts.mjs';
import {streets} from './portcurve-streets.mjs';
import {installMotion} from './portcurve-motion.mjs';
import {routing} from './portcurve-routing.mjs';
import {paths} from './portcurve-paths.mjs';
import {lattice} from './portcurve-lattice.mjs';
import {cultures} from './portcurve-cultures.mjs';
import {ecology} from './portcurve-ecology.mjs';
import {sculpt} from './portcurve-sculpt.mjs';
import {sampling} from './portcurve-sampling.mjs';
import {learned} from './portcurve-neural.mjs';
import {sandpile} from './portcurve-sand.mjs';
import {installReaction} from './portcurve-reaction.mjs';
import {retainedCurves} from './portcurve-retained.mjs';
import {forms} from './portcurve-forms.mjs';
import {forms as growthForms} from './portcurve-growth.mjs';
import {forms as land} from './portcurve-land.mjs';
import {forms as stone} from './portcurve-stone.mjs';
import {numberValue as num} from './numeric-values.mjs';

const vector=p=>xyz(p).map(num);
const upAxis=[0,1,0];
function sample(n,fn){
  const out=[];
  for(let i=0;i<=n;i++)out.push(fn(i));
  return out;
}

export function curves(I){
  function line(a,b,n){
    n=n||8;
    return sample(n,i=>vector(I.blend(point(a),point(b),i/n)));
  }
  function arc(c,r,a,b,n,axis){
    n=n||16;
    const basis=I.plane(point(axis||upAxis));
    return sample(n,i=>vector(I.arc(point(c),basis,r,num(I.interval(a,b,i,n)))));
  }
  function circle(c,r,n,axis){return arc(c,r,0,2*Math.PI,n||24,axis);}
  function helix(c,r,h,turns,n){
    n=n||Math.ceil(turns*16);
    return sample(n,i=>vector(I.helix(point(c),r,h,turns,i/n)));
  }
  function spiral(c,a,b,turns,n){
    n=n||Math.ceil(turns*20);
    return sample(n,i=>vector(I.spiral(point(c),a,b,turns,i/n)));
  }
  function star(c,a,b,points){
    return sample(points*2,i=>vector(I.star(point(c),a,b,i,points*2)));
  }
  function bezier(a,b,c,d,n){
    n=n||16;
    return sample(n,i=>vector(I.bezier(point(a),point(b),point(c),point(d),i/n)));
  }
  function spline(pts,per){
    per=per||6;
    if(pts.length<3)return resample(pts,per*Math.max(1,pts.length-1));
    const out=[],P=i=>point(pts[Math.max(0,Math.min(pts.length-1,i))]);
    for(let i=0;i<pts.length-1;i++)
      for(let j=0;j<per;j++)out.push(vector(I.spline(P(i-1),P(i),P(i+1),P(i+2),j/per)));
    out.push(pts.at(-1).slice());
    return out;
  }
  // Keep individual segment lengths to avoid subtracting rounded cumulative distances.
  function measure(pts){
    const sizes=[],cum=[0];
    let total=0;
    for(let i=1;i<pts.length;i++){
      const size=num(I.distance(point(pts[i-1]),point(pts[i])));
      sizes.push(size);
      cum.push(total+=size);
    }
    return {sizes,cum,total};
  }
  function length(pts){return measure(pts).total;}
  function lookup(pts,{sizes,cum,total},t){
    const want=num(I.target(t,total));
    let lo=0,hi=sizes.length-1;
    if(hi<0)return pts[0].slice();
    while(lo<hi){
      const mid=(lo+hi)>>>1;
      if(cum[mid+1]>=want)hi=mid;
      else lo=mid+1;
    }
    return vector(I.segment(point(pts[lo]),point(pts[lo+1]),want,cum[lo],sizes[lo]));
  }
  function at(pts,t){return lookup(pts,measure(pts),t);}
  function resample(pts,n){
    let table;
    return sample(n,i=>lookup(pts,table??=measure(pts),i/n));
  }
  function trim(pts,a,b){
    const n=num(I.cuts(pts.length,a,b));
    let table;
    return sample(n,i=>lookup(pts,table??=measure(pts),num(I.interval(a,b,i,n))));
  }
  function frames(pts,up,closedHint){
    const {total,cum}=measure(pts),last=pts.length-1,P=i=>point(pts[i]);
    const closed=closedHint??(last>2&&num(I.distance(P(0),P(last)))<1e-8);
    const tangents=sample(last,i=>{
      const prev=P(Math.max(0,i-1)),next=P(Math.min(last,i+1));
      const join=closed&&(i===0||i===last);
      return I.tangent(join?P(last-1):prev,join?P(1):next,prev,P(i),next);
    });
    if(!tangents.length)throw new TypeError("Cannot read properties of undefined (reading 'map')");
    let normal=I.initial(point(up||upAxis),tangents[0]);
    const out=tangents.map((T,i)=>{
      if(i)normal=I.transport(tangents[i-1],T,normal);
      return {p:pts[i],T:vector(T),N:vector(normal),B:vector(I.binormal(T,normal)),t:total>0?cum[i]/total:0};
    });
    if(closed&&total>0){
      const angle=num(I.seam(tangents[0],normal,point(out[0].N)));
      for(const f of out){
        const T=point(f.T),N=I.closeNormal(T,point(f.N),angle*f.t);
        f.N=vector(N);
        f.B=vector(I.binormal(T,N));
      }
      for(const key of ['T','N','B'])out[last][key]=out[0][key].slice();
    }
    return out;
  }
  function noise(pts,amp,freq,seed){
    const fr=frames(pts),total=length(pts);
    return fr.map(f=>vector(I.noise(point(f.p),point(f.N),point(f.B),f.t,total,freq||2,seed||1,amp)));
  }
  function place(pts,o){
    o=o||{};
    const fr=frames(resample(pts,Math.max(8,pts.length*4)),o.up),total=length(pts);
    const a=(o.from||0)*total,b=(o.to===undefined?1:o.to)*total;
    const n=o.n||num(I.placeCount(a,b,o.gap||.5)),out=[];
    let seed=(o.seed||1)*9301+49297;
    for(let i=0;i<n;i++){
      const t=num(I.position(a,b,n,i,total||1)),f=t*(fr.length-1);
      const j=Math.min(fr.length-2,Math.floor(f)),u=f-j,A=fr[j],D=fr[j+1];
      const values=vector(I.blend(point(A.p),point(D.p),u));
      const p=A.p.map((_,k)=>values[k]);
      const angle=(o.roll||0)*i+(o.tilt?num(I.tilt(o.tilt[0],o.tilt[1],seed=num(I.randomStep(seed)))):0);
      const basis=I.orient(point(A.T),point(D.T),point(A.N),point(D.N),u,angle);
      const T=vector(basis.x),N=vector(basis.y),B=vector(basis.z);
      out.push({p,T,N,B,t,R:[...T,...N,...B]});
    }
    return out;
  }
  return {line,arc,circle,helix,spiral,star,bezier,spline,length,at,resample,trim,frames,noise,place};
}

function growth(I,dice){
  const direction=v=>vector(I.direction(point(v)));
  const step=(p,d,t)=>vector(I.advance(point(p),point(d),t));
  function gradient(sd,[x,y,z]){
    const e=.02;
    const xp=sd(x+e,y,z),xm=sd(x-e,y,z),yp=sd(x,y+e,z),ym=sd(x,y-e,z);
    const zp=sd(x,y,z+e),zm=sd(x,y,z-e);
    return vector(I.gradient(point([xp,yp,zp]),point([xm,ym,zm])));
  }
  function arrange(kind,n,o){
    o=o||{};
    const {r=1}=o,out=[];
    const emit=({p,dir,size,t})=>out.push({p:vector(p),dir:vector(dir),up:[0,1,0],s:num(size),t:num(t)});
    if(kind==='spiral'){
      for(let i=0;i<n;i++)emit(I.domeBud(i,n,r,o.dome||0,o.tilt||0));
    }else if(kind==='whorl'||kind==='rosette'){
      const rings=o.rings||3,per=o.per||(kind==='whorl'?Math.max(1,Math.round(n/rings)):6);
      const {rise=.3,twist=.5/per,lift=.25,open=.7}=o;
      for(let k=0;k<rings;k++)for(let j=0;j<per;j++)
        emit(kind==='whorl'?I.whorl(k,j,rings,per,r,rise,twist,o.taper||0,lift,o.close||0):I.rosette(k,j,rings,per,r,open));
    }else throw Error('K.grow.arrange: no arrangement called '+kind+' (spiral, whorl, rosette)');
    return out;
  }
  function put(fr,at,yaw,scale){
    const rotate=v=>vector(I.yaw(point(v),yaw||0)),k=scale===undefined?1:scale;
    return {p:step(at,rotate(fr.p),k),dir:rotate(fr.dir),up:fr.up,s:fr.s*k,t:fr.t};
  }
  function ray(S,from,dir,far){
    const d=direction(dir);
    let t=0;
    for(let i=0;i<300&&t<(far||30);i++){
      const p=step(from,d,t),h=S.sdf(...p);
      if(h<.003)return {p,n:gradient(S.sdf,p),d:t};
      t=num(I.rayStep(t,h));
    }
    return null;
  }
  function scatterIn(S,sd,o){
    o=o||{};
    const R=dice(o.seed||31),b=o.box,out=[],gap=o.gap||.1,want=o.n||30;
    for(let i=0;i<want*30&&out.length<want;i++){
      const p=vector(I.randomPoint(point([b[0],b[2],b[4]]),point([b[1],b[3],b[5]]),point([R(),R(),R()])));
      if(sd(...p)>-(o.margin||0)||out.some(q=>num(I.distance(point(q),point(p)))<gap))continue;
      out.push(p);
    }
    return out;
  }
  function scatter(S,o){
    o=o||{};
    S.ready();
    const R=dice(o.seed||7),out=[],want=o.n||60,{gap=.5,top=12}=o;
    const slope=o.slope||[.8,1],size=o.size||[1,1],sun=S.sun;
    for(let i=0;i<want*12&&out.length<want;i++){
      const b=o.box,d=o.disc||[0,0,6];
      const [x,,z]=vector(b?I.randomPoint(point([b[0],0,b[2]]),point([b[1],0,b[3]]),point([R(),0,R()])):
        I.disc(d[0],d[1],d[2],R(),R()));
      const keep=R(),sz=R(),yw=R();
      if(o.where&&keep>o.where(x,z))continue;
      const y=S.heightAt(x,z,top,o.depth||30);
      if(y>1e8||y< -1e8||o.height&&(y<o.height[0]||y>o.height[1]))continue;
      const p=[x,y,z],n=gradient(S.sdf,p);
      if(n[1]<slope[0]||n[1]>slope[1])continue;
      let lit=1,t=.1;
      for(let k=0;k<24&&t<10;k++){
        const h=S.sdf(...vector(I.sunlight(point(p),point(n),point(sun),t)));
        if(h<.01){lit=0;break;}
        lit=num(I.shade(lit,h,t));
        t=num(I.shadowStep(t,h));
      }
      if(o.shade&&(lit<o.shade[0]||lit>o.shade[1]))continue;
      if(out.some(q=>I.crowd(point(p),point(q.p),gap,q.s)))continue;
      out.push({p,n,s:num(I.interval(size[0],size[1],sz,1)),yaw:yw*2*Math.PI,sun:lit});
    }
    return out;
  }
  function branch(o){
    o=o||{};
    const R=dice(o.seed||11),limbs=[],tips=[],segs=o.segs||5,forks=o.forks||2;
    const {spread=.65,shrink=.68,lean=.3,droop=.08,wobble=.25,depth:maxDepth=3}=o;
    const light=point(direction(o.light||upAxis)),margin=o.margin||.35;
    function grow(p,d,len,r,depth){
      const pts=[p.slice()],stride=len/segs,thin=depth/Math.max(1,maxDepth);
      let q=p.slice(),dir=direction(d);
      for(let i=0;i<segs;i++){
        let v=I.shoot(point(dir),light,lean,wobble,point([R(),R(),R()]),droop,thin);
        if(o.sdf){
          const ahead=step(q,dir,stride),h=o.sdf(...ahead);
          if(h<margin)v=I.avoid(v,point(gradient(o.sdf,ahead)),h,margin);
        }
        dir=vector(I.direction(v));
        q=step(q,dir,stride);
        pts.push(q.slice());
      }
      const r1=r*(depth===maxDepth?.35:shrink);
      limbs.push({pts,r0:r,r1,depth});
      if(depth>=maxDepth){tips.push({p:q,dir,r:r1});return;}
      const start=R(),nf=forks+(R()<(o.extra||.25)?1:0);
      for(let i=0;i<nf;i++){
        const next=vector(I.forkDir(point(dir),start,i,nf,R(),spread,R()));
        grow(q,next,num(I.forkLength(len,shrink,R())),r1,depth+1);
      }
    }
    grow(o.at||[0,0,0],o.dir||upAxis,o.len||2.2,o.r||.16,0);
    return {limbs,tips};
  }
  return {arrange,put,ray,scatterIn,scatter,branch};
}

export function installCells({ink,provide,load}){
  const api=cells(ink('portcurve_cells'),load);
  const register=(name,fn,partial=false)=>provide('KIT.cellular.'+name,fn,{partial});
  for(const [key,fn] of Object.entries(api.rules))register('rules.'+key,fn,key==='cyclic');
  register('create',api.create,true);
  register('graph.create',api.graph.create,true);
  register('graph.rules.pulse',api.graph.rules.pulse,true);
  for(const [key,fn] of Object.entries(api.domain))register('domain.'+key,fn,true);
  // Scene group construction and ordered tube calls are host operations.
  provide('KIT.grow.limbs',function limbs(S,grown,mat,o){
    o=o||{};
    const group=Object.assign(S.grp(o.melt===undefined?.08:o.melt),o);
    for(const limb of grown.limbs)S.tube(limb.pts,limb.r0,limb.r1,mat,group);
  },{partial:true});
  return api.rules.margolus;
}

export function installFilters({ink,provide,load}){
  const api=filters(ink('portcurve_filters'),load);
  provide('KIT.cellular.continuous.create',api.create,{partial:true});
  return api.compile;
}

export function install(studio){
  installCore(studio,installCells(studio),installFilters(studio));
  installSampling(studio);
  installForms(studio,'forms');
  installForms(studio,'stone');
  installForms(studio,'land');
  installForms(studio,'growth');
  installNeural(studio);
  installRetained(studio);
  installPipe(studio);
  installPlants(studio);
  installProps(studio);
  installVisibility(studio);
  installPaper(studio);
  installCompetitive(studio);
  installDifferential(studio);
  installStreets(studio);
  installMotion(studio);
  installRouting(studio);
  installFabric(studio);
  installLattice(studio);
  installCultures(studio);
  installEcology(studio);
  installPaths(studio);
  installSculpt(studio);
  installReaction(studio);
  studio.provide('KIT.cellular.sandpile.create',sandpile(studio.ink('portcurve_sand')).create);
}

export function installSculpt({ink,provide,load}){
  const api=sculpt(ink('portcurve_sculpt'),load);
  const prefix='KIT.procedural.forms.';
  for(const [name,fn] of Object.entries(api))provide(prefix+name,fn);
  provide(prefix+'loft.point',api.loft.point);
  provide(prefix+'loft.mesh',api.loft.mesh,{partial:true});
}

export function installPaths({ink,provide,load}){
  const api=paths(ink('portcurve_paths'),load);
  for(const [name,fn] of Object.entries(api))provide('KIT.procedural.routes.'+name,fn,{partial:name==='network'});
}

export function installEcology({ink,provide,load}){
  const api=ecology(ink('portcurve_ecology'),load);
  for(const [name,fn] of Object.entries(api))provide('KIT.procedural.growth.'+name,fn);
}

export function installCultures({ink,provide,load}){
  provide('KIT.procedural.growth.grayScott.create',cultures(ink('portcurve_cultures'),load).create,{partial:true});
}

export function installLattice({ink,provide,load}){
  provide('KIT.procedural.growth.aggregate',lattice(ink('portcurve_lattice'),load).aggregate);
}

export function installVisibility({ink,provide,load}){
  const api=visibility({...ink('portcurve_visibility'),...ink('portcurve_bands')},load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.procedural.routes.'+key,fn,{partial:key!=='fitHeightBands'});
}

export function installFabric({ink,provide,load}){
  const {surface,textile}=fabric({...ink('portcurve_fabric'),...ink('portcurve_weights')},load);
  for(const key of ['create','inspect','edit','mesh','sample'])
    provide('KIT.procedural.rationalSurface.'+key,surface[key],{partial:true});
  for(const [key,fn] of Object.entries(textile))provide('KIT.textile.'+key,fn,{partial:true});
}

export function installRouting({ink,provide,load}){
  const {projected,...api}=routing({...ink('portcurve_routing'),...ink('portcurve_transport')},load);
  for(const [key,fn] of Object.entries(api))provide('KIT.procedural.routes.'+key,fn,{partial:true});
  provide('KIT.procedural.routes.projected.create',projected.create,{partial:true});
}

export function installStreets({ink,provide,load}){
  const api=streets({...ink('portcurve_streets'),...ink('portcurve_strips')},load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.procedural.routes.'+key,fn,{partial:!['tensor','stripFootprint','stripJoin'].includes(key)});
}

export function installDifferential({ink,provide,load}){
  const api=contacts({...ink('portcurve_contacts'),...ink('portcurve_differential')},load);
  for(const key of ['curve','shell'])provide('KIT.procedural.growth.differential.'+key,api[key],{partial:true});
}

export function installCompetitive({ink,provide,load}){
  provide('KIT.procedural.growth.competitive',competitive(ink('portcurve_competitive'),load),{partial:true});
}

export function installPaper({ink,provide,load}){
  for(const [key,fn] of Object.entries(paper(ink('portcurve_paper'),load)))
    provide('KIT.paper.'+key,fn,{partial:key!=='finish'});
}

export function installProps({ink,provide,load}){
  const {starter,...api}=props(ink('portcurve_props'),load);
  for(const [key,fn] of Object.entries(api))provide('KIT.props.'+key,fn,{partial:true});
  for(const key of ['with','only'])provide('KIT.props.starter.'+key,starter[key],{partial:true});
  const partial=new Set(['stones','mushrooms','stump','litter','pot','log']);
  for(const [key,prop] of Object.entries(starter.props))
    provide('KIT.props.starter.props.'+key+'.make',prop.make,{partial:partial.has(key)});
}

export function installPlants({ink,provide,load}){
  const api=plants(ink('portcurve_plants'),load);
  for(const [name,fn] of Object.entries(api))provide('KIT.procedural.growth.'+name,fn,{partial:name!=='turtle'});
}

export function installPipe({ink,provide}){
  const I=ink('portcurve_shared');
  provide('KIT.procedural.growth.pipe',function pipe(nodes,{tipRadius=.025,exponent=2.3}={}){
    if(!Array.isArray(nodes)||!nodes.length||nodes.length>200000||!Number.isFinite(tipRadius)||
      tipRadius<=1e-8||tipRadius>1e6||!Number.isFinite(exponent)||exponent<.75||exponent>12)
      throw Error('Pipe taper needs a bounded parent forest and a positive tip radius and exponent');
    const parents=nodes.map((node,i)=>{
      if(!Number.isSafeInteger(node?.parent)||node.parent< -1||node.parent>=i)
        throw Error('Pipe taper parents must precede their children');
      return node.parent;
    });
    for(const parent of parents)if(parent===undefined)throw TypeError("Cannot read properties of undefined (reading 'parent')");
    return Object.freeze(I.pipe(parents,tipRadius,exponent));
  });
}

export function installRetained({ink,provide,load}){
  let api;
  function resolve(){
    if(!api){
      const curve={};
      for(const name of ['adaptive','path','closest','curvature'])curve[name]=load('KIT.curve.'+name);
      api=retainedCurves(ink('portcurve_retained'),{curve,procedural:load('KIT.procedural'),
        V:load('KIT.V'),M:load('KIT.M'),Q:load('KIT.Q'),get anim(){return load('KIT.anim');}});
    }
    return api;
  }
  for(const key of ['create','compile','revision','inspect','plan']){
    const fn=['compile','plan'].includes(key)?
      (doc,argument)=>resolve().retained[key](doc,argument):doc=>resolve().retained[key](doc);
    provide('KIT.curve.retained.'+key,fn,{partial:true});
  }
  provide('KIT.curve.bend.create',(doc,request)=>resolve().bend.create(doc,request),{partial:true});
}

export function installNeural({ink,provide,load}){
  const api=learned(ink('portcurve_neural'),load);
  provide('KIT.cellular.learned.compile',api.compile);
  provide('KIT.cellular.learned.create',api.create,{partial:true});
}

export function installForms({ink,provide,load},group){
  const factory={forms,stone,land,growth:growthForms}[group];
  const I=ink('portcurve_'+group);
  const host={
    get curve(){return load('KIT.curve');},get grow(){return load('KIT.grow');},
    get sweep(){return load('KIT.sweep');},get form(){return load('KIT.form');},
    tex:{noise:(scale,octaves=3)=>(x,y,z)=>num(I.texture(scale,octaves,x,y,z))},
    sdfgrid(sd,lo,hi,h){
      const [xs,ys,zs]=lo.map((v,i)=>I.coordinates(v,hi[i],h));
      const values=new Float32Array(xs.length*ys.length*zs.length);
      let i=0;
      for(const z of zs)for(const y of ys)for(const x of xs)values[i++]=sd(x,y,z);
      return {at(x,y,z){
        const {offsets,u,v,w}=I.locate(lo,h,xs.length,ys.length,zs.length,x,y,z);
        return num(I.interpolate(offsets.map(index=>values[index]),u,v,w));
      }};
    }
  };
  // The five stone/terrain adapters now use Ink texture and grid kernels, but
  // still orchestrate sampling in JS. Keep their partial status until batched.
  const partial=new Set(['rosette','coral','shingle','geode','flowstone','strata','arch','hoodoo','leaves','vine']);
  for(const [name,fn] of Object.entries(factory(I,host)))
    provide((group==='growth'?'KIT.grow.':'KIT.form.')+name,fn,{partial:partial.has(name)});
}

export function installSampling({ink,provide,load}){
  // Resolve sibling Ink services after the bridge has finished binding its branches.
  const curve={frames:(...args)=>load('KIT.curve.frames')(...args)};
  Object.defineProperty(curve,'retained',{get:()=>load('KIT.curve.retained')});
  const host={
    curve,
    get V(){return load('KIT.V');},get M(){return load('KIT.M');},
    get Q(){return load('KIT.Q');},get clamp(){return load('KIT.clamp');},
    get procedural(){return load('KIT.procedural');},get poly2(){return load('KIT.poly2');}
  };
  let api;
  const names=['path','create','recursive','adaptive','interpolate','closest','curvature','drawOnPath','text',
    'clothoid','torusKnot','lissajous','logSpiral','superellipse','flower','archimedeanSpiral','fermatSpiral',
    'cycloid','epitrochoid','hypotrochoid','koch','dragon','hilbert','peano'];
  // Frozen graph identity lives in procedural.data's WeakSet. Retained definitions
  // and glyph outlines also need the package services until those ports land.
  for(const name of names){
    const fn=(...args)=>(api??=sampling(ink('portcurve_sampling'),host))[name](...args);
    Object.defineProperty(fn,'length',{value:['closest','curvature','drawOnPath','text'].includes(name)?2:
      ['path','create','recursive','adaptive','interpolate'].includes(name)?1:0});
    provide('KIT.curve.'+name,fn,{partial:true});
  }
}

export function installCore({ink,provide,load,original},margolus,compile){
  const I=ink('portcurve_core');
  installCellular(I,provide,original,margolus,compile);
  for(const [name,fn] of Object.entries(growth(I,seed=>load('KIT.grow.dice')(seed))))provide('KIT.grow.'+name,fn);
  for(const [name,fn] of Object.entries(curves(I)))provide('KIT.curve.'+name,fn);
  provide('KIT.form.pipeRadii',function pipeRadii(nodes,tip,exponent){
    const radii=new Float32Array(nodes.length);
    for(let i=nodes.length-1;i>=0;i--){
      if(!nodes[i].kids)radii[i]=tip;
      const parent=nodes[i].parent;
      if(parent>=0)radii[parent]=num(I.pipe(radii[parent],radii[i],exponent));
    }
    return radii;
  });
  provide('KIT.cellular.domain.rules.diffusion',function diffusion({channel='value',rate=1}={}){
    if(typeof channel!=='string'||!/^[A-Za-z][\w-]{0,47}$/.test(channel)||['prototype','constructor'].includes(channel)
        ||!Number.isFinite(rate)||rate<=0)throw new RangeError('Cellular domain: diffusion needs a channel and a positive rate');
    return ({state,inputs,dt})=>{
      const before=state[channel];
      if(!Number.isFinite(before))throw new RangeError('Cellular domain: diffusion channel must exist in the state');
      const weight=inputs.reduce((s,v)=>s+v.edge.weight,0);
      if(!weight)return state;
      const mean=inputs.reduce((s,v)=>num(I.weighted(s,v.state[channel],v.edge.weight,weight)),0);
      return {...state,[channel]:num(I.diffuse(before,mean,rate,dt))};
    };
  });
}
