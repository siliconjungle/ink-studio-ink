import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function stippling(I){
  const prepared=new WeakSet(),cache=new WeakMap();
  const color = v => {
    if (typeof v === 'string' && /^#[\da-f]{6}$/i.test(v)) v = [1, 3, 5].map(i => parseInt(v.slice(i, i + 2), 16));
    return Object.freeze(vec(v, 'color').map(v => num(v, 0, 255, 'RGB byte')));
  };
  function prepare(raw) {
    if (raw === false || raw === undefined) return null;
    if (prepared.has(raw)) return raw;
    if (raw && typeof raw === 'object' && cache.has(raw)) return cache.get(raw);
    const original = raw;
    if (raw === true) raw = {};
    const keys = [
      'style',
      'spacing',
      'fine',
      'coarse',
      'size',
      'radiusLimit',
      'density',
      'curvature',
      'silhouetteBand',
      'views',
      'light',
      'ambient',
      'toneDensity',
      'ink',
      'paper',
      'palette',
      'normalThreshold',
      'seed',
      'zones',
      'importance',
      'shadowSteps',
      'shadowDistance',
      'maxCandidates',
      'maxMarks',
      'maxChecks',
      'maxProbes'
    ];
    if (!raw || Object.getPrototypeOf(raw) !== Object.prototype || Object.keys(raw).some(k => !keys.includes(k)))
      throw new TypeError('Stippling: invalid settings');
    const {
      style = 'ink',
      spacing = 0.08,
      fine = 0.65,
      coarse = 2.5,
      size = [0.1, 0.42],
      radiusLimit = 0.45,
      density = 1,
      curvature = 0.13,
      silhouetteBand = 0.25,
      views = [],
      light = [-0.45, 0.8, 0.55],
      ambient = 0.2,
      toneDensity = 0.6,
      ink = '#173b51',
      paper = '#f5ead0',
      palette = ['#17536b', '#328794', '#a1bba0', '#eeb16d', '#d6694b'],
      normalThreshold = 0.2,
      seed = 1,
      zones = [],
      importance,
      shadowSteps = 6,
      shadowDistance = 2,
      maxCandidates = 100000,
      maxMarks = 30000,
      maxChecks = 2000000,
      maxProbes = 1000000
    } = raw;
    if (
      !['ink', 'pointillism'].includes(style) ||
      !Array.isArray(size) ||
      size.length !== 2 ||
      size[1] < size[0] ||
      !Array.isArray(views) ||
      views.length > 16 ||
      !Array.isArray(zones) ||
      zones.length > 64 ||
      !Array.isArray(palette) ||
      !palette.length ||
      palette.length > 32 ||
      (importance !== undefined && typeof importance !== 'function')
    )
      throw new TypeError('Stippling: invalid style, views, marks or detail authoring');
    const p = {
      style,
      spacing: num(spacing, 0.0001, 1000, 'spacing'),
      fine: num(fine, 0.25, 1, 'fine'),
      coarse: num(coarse, 1, 8, 'coarse'),
      radiusLimit: num(radiusLimit, 0.05, 2, 'radius limit'),
      size: Object.freeze(size.map(v => num(v, 0.025, 0.8, 'mark size'))),
      density: num(density, 0.1, 4, 'density'),
      curvature: num(curvature, 0.005, 1, 'curvature'),
      silhouetteBand: num(silhouetteBand, 0.01, 1, 'silhouette band'),
      views: Object.freeze(views.map(v => Object.freeze(xyz(unit(point(vec(v, 'view'))))))),
      light: Object.freeze(xyz(unit(point(vec(light, 'light'))))),
      ambient: num(ambient, 0, 1, 'ambient'),
      toneDensity: num(toneDensity, 0, 1, 'tone density'),
      ink: color(ink),
      paper: paper === false ? false : color(paper),
      palette: Object.freeze(palette.map(color)),
      normalThreshold: num(normalThreshold, -1, 1, 'normal threshold'),
      seed: num(seed, 0, 4294967295, 'seed'),
      importance,
      shadowSteps: num(shadowSteps, 0, 32, 'shadow steps'),
      shadowDistance: num(shadowDistance, 0, 1000, 'shadow distance')
    };
    for (const [key, value, limit] of [
      ['maxCandidates', maxCandidates, 1000000],
      ['maxMarks', maxMarks, 1000000],
      ['maxChecks', maxChecks, 20000000],
      ['maxProbes', maxProbes, 10000000]
    ]) {
      p[key] = num(value, 1, limit, key);
      if (!Number.isInteger(value)) throw new RangeError('Stippling: budgets must be integers');
    }
    if (!Number.isInteger(seed) || !Number.isInteger(shadowSteps))
      throw new RangeError('Stippling: seed and step count must be integers');
    p.zones = Object.freeze(
      zones.map(z => {
        if (!z || Object.keys(z).some(k => !['at', 'radius', 'strength'].includes(k)))
          throw new TypeError('Stippling: invalid detail zone');
        return Object.freeze({
          at: Object.freeze(vec(z.at, 'zone center')),
          radius: num(z.radius, 0.0001, 1e6, 'zone radius'),
          strength: num(z.strength ?? 1, 0, 1, 'zone strength')
        });
      })
    );
    Object.freeze(p);
    prepared.add(p);
    if (original && typeof original === 'object') cache.set(original, p);
    return p;
  }

  function num(v,a,b,key){
    if(!Number.isFinite(v)||!I.within(v,a,b))throw new RangeError('Stippling: invalid '+key);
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
  return {prepare,hash,paint,features,measure,sample};
}
