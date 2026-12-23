import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function stippling(I,{prepare}){
  function num(v,a,b,key){
    if(!Number.isFinite(v)||v<a||v>b)throw new RangeError('Stippling: invalid '+key);
    return v;
  }
  function vec(v,key){
    if(!Array.isArray(v)||v.length!==3||!v.every(x=>Number.isFinite(x)&&Math.abs(x)<=1e6))
      throw new TypeError('Stippling: invalid '+key);
    return v.slice();
  }
  function unit(n){
    const l=I.length3(n);
    if(l<1e-9)throw new RangeError('Stippling: normal must be nonzero');
    return I.normalize(n,l);
  }
  function hash(position,seed=1){return I.hash(point(position),seed);}
  function paint(definition,rgb,position){
    const p=prepare(definition);
    if(p.style==='ink')return p.ink;
    const c=point(vec(rgb,'source color')),colors=p.palette.map(point);
    let best=Infinity,first=0;
    colors.forEach((color,i)=>{
      const d=I.colorError(c,color);
      if(d<best){best=d;first=i;}
    });
    let second=first,t=0;
    colors.forEach((color,i)=>{
      if(i===first)return;
      const {x:den,y:w,z:error}=I.pigment(c,colors[first],color);
      if(den&&error<best){best=error;second=i;t=w;}
    });
    return p.palette[I.dither(point(position),p.seed,t)?second:first];
  }
  function features(definition,candidate){
    const p=prepare(definition);
    if(!p)throw new TypeError('Stippling: expected settings');
    const position=vec(candidate.position,'position'),n=unit(point(vec(candidate.normal,'normal')));
    const normal=xyz(n),base=num(candidate.spacing??p.spacing,0.0001,1000,'candidate spacing');
    num(candidate.curvature??0,0,1e6,'curvature');
    const lit=num(candidate.light??I.lighting(p.ambient,I.facing(n,point(p.light)),1),0,1,'light');
    const edge=p.views.reduce((v,view)=>I.maximum(v,I.silhouette(n,point(view),p.silhouetteBand)),0);
    let importance=I.detail(num(candidate.curvature??0,0,1e6,'curvature sample'),p.curvature,edge,
      num(candidate.detail??0,0,1,'detail'));
    for(const z of p.zones)
      importance=I.maximum(importance,I.zone(point(position),point(z.at),z.radius,z.strength));
    if(p.importance){
      const value=p.importance(Object.freeze({...candidate,position:Object.freeze(position.slice()),
        normal:Object.freeze(normal.slice())}));
      importance=I.maximum(importance,num(value,0,1,'importance callback'));
    }
    const {x:tone,y:spacing,z:radius}=I.sizes(base,lit,importance,p.coarse,p.fine,p.density,p.toneDensity,
      p.radiusLimit,...p.size);
    return {position,normal,importance,tone,spacing,radius};
  }
  function measure(definition,field,position,normal,step){
    const p=prepare(definition);
    if(!p||typeof field!=='function')throw new TypeError('Stippling: measurement needs a profile and signed field');
    const n=unit(point(vec(normal,'normal'))),at=point(vec(position,'position'));
    num(step,0.00001,10000,'probe step');
    const u=unit(I.tangent(n)),v=I.cross(n,u),d=field(...xyz(at));
    let curvature=0,visibility=1;
    for(const axis of [u,v])for(const sign of [-1,1]){
      const sample=field(...xyz(I.probe(at,axis,step,sign)));
      if(!Number.isFinite(sample))throw new Error('Stippling: signed field returned a nonfinite distance');
      curvature=numberValue(I.bend(curvature,sample,d,step));
    }
    const light=point(p.light),nd=I.facing(n,light);
    if(nd>0&&p.shadowDistance)for(let j=1;j<=p.shadowSteps;j++){
      const t=I.ray(step,p.shadowDistance,j,p.shadowSteps);
      const h=field(...xyz(I.shadow(at,n,step,light,t)));
      if(!Number.isFinite(h))throw new Error('Stippling: shadow field returned a nonfinite distance');
      visibility=I.visibility(visibility,h,t);
      if(visibility<=0)break;
    }
    return {curvature,light:I.lighting(p.ambient,nd,visibility)};
  }
  function sample(candidates,definition=true){
    const p=prepare(definition);
    if(!p||!Array.isArray(candidates)||candidates.length>p.maxCandidates)
      throw new RangeError('Stippling: candidate budget exceeded or invalid candidates');
    const marks=[],stats={candidates:candidates.length,accepted:0,rejected:0,checks:0,meanImportance:0,
      minSpacing:Infinity,maxSpacing:0};
    if(!candidates.length)return {marks,stats};
    const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];
    const rows=candidates.map((candidate,index)=>{
      const f=features(p,candidate);
      f.position.forEach((x,k)=>{
        lo[k]=I.minimum(lo[k],x);
        hi[k]=I.maximum(hi[k],x);
      });
      const pos=point(f.position);
      return {...f,index,pos,n:point(f.normal),rank:I.rank(pos,p.seed,f.importance),group:candidate.group};
    });
    rows.sort((a,b)=>a.rank-b.rank||a.pos.x-b.pos.x||a.pos.y-b.pos.y||a.pos.z-b.pos.z||a.index-b.index);
    const node=box=>({box,radius:0,items:[]});
    const root=node(I.cube(point(lo),point(hi),p.spacing));
    function insert(branch,row,depth=0){
      branch.radius=I.maximum(branch.radius,I.divide(row.spacing,2));
      if((!branch.children&&branch.items.length<12)||depth>=20){
        branch.items.push(row);
        return;
      }
      if(!branch.children){
        branch.children=Array.from({length:8},(_,i)=>node(I.child(branch.box,i)));
        const items=branch.items;
        branch.items=[];
        for(const item of items)insert(branch,item,depth);
      }
      insert(branch.children[I.octant(branch.box,row.pos)],row,depth+1);
    }
    function check(){
      if(++stats.checks>p.maxChecks)throw new RangeError('Stippling: neighbor work budget exceeded');
    }
    function conflict(branch,row){
      check();
      if(I.outside(branch.box,row.pos,row.spacing,branch.radius))return false;
      if(branch.children)return branch.children.some(child=>conflict(child,row));
      return branch.items.some(item=>{
        check();
        return row.group===item.group&&I.conflict(row.pos,item.pos,row.n,item.n,row.spacing,item.spacing,p.normalThreshold);
      });
    }
    for(const row of rows){
      if(conflict(root,row)){stats.rejected++;continue;}
      if(marks.length>=p.maxMarks)throw new RangeError('Stippling: mark budget exceeded');
      insert(root,row);
      const {index,spacing,radius,importance,tone}=row;
      marks.push(Object.freeze({index,spacing,radius,importance,tone}));
      stats.meanImportance=I.add(stats.meanImportance,importance);
      stats.minSpacing=I.minimum(stats.minSpacing,spacing);
      stats.maxSpacing=I.maximum(stats.maxSpacing,spacing);
    }
    stats.accepted=marks.length;
    stats.meanImportance=I.divide(stats.meanImportance,marks.length||1);
    if(!marks.length)stats.minSpacing=0;
    return Object.freeze({marks:Object.freeze(marks),stats:Object.freeze(stats)});
  }
  return {hash,paint,features,measure,sample};
}
