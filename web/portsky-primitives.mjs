const fields=new Set('id name blurb seed style palette roles finish light solids groups camera parts motion effects spare tap'.split(' '));
const shapeFields=new Set('kind id at r R h pts shape half rad stretch round part res surfaceId tags group carve ghost separate bump bumpPhase hold turn mat transform restAffine'.split(' '));
const shapes=new Set(['ground','ball','rock','box','torus','regular','tube','lathe']);
const particles=new Set(['dust','embers','smoke','sparks','rain']);
const simple=(v,keys)=>v===undefined||v&&typeof v==='object'&&Object.keys(v).every(k=>keys.has(k));
export function supported(s,env){
  return !env?.assemblyReview&&!env?.bakeCache&&simple(s,fields)&&Array.isArray(s?.solids)&&s.solids.length>0&&
    (s.style===undefined||typeof s.style==='string')&&
    simple(s.finish,new Set(['res','detail','dither','radius','liveSun','stipple','adaptiveSampling']))&&
    s.solids.every(a=>shapes.has(a?.kind)&&simple(a,shapeFields)&&(a.mat===undefined||typeof a.mat==='string'))&&
    (s.effects===undefined||Array.isArray(s.effects)&&s.effects.every(a=>particles.has(a?.do)||a?.do==='reveal'||a?.do==='wind'));
}

export function uniformSpace(I,load,s,frame){
  const t=load('KIT.diorama.solidTransform')(s.transform);
  if(!t)return null;
  const axes=frame(...t.rotation).flat(),pivot=t.pivot??s.at??[0,0,0];
  return {scale:t.scale,direction:v=>I.direction(axes,v),inverseDirection:v=>I.normal(axes,v),
    point:v=>I.project(v,pivot,t.translation,axes,t.scale),
    inverse:v=>I.unproject(v,pivot,t.translation,axes,t.scale)};
}
export function affineSpace(I,load,raw){
  if(raw===undefined)return null;
  const graph=load('KIT.sceneGraph'),distanceScale=load('KIT.procedural.transforms.distanceScale');
  const frame=graph.transform(raw),inverse=graph.inverse(frame);
  const scale=distanceScale({R:frame.matrix}),boundScale=1/distanceScale({R:inverse.matrix});
  if(!I.affineUsable(scale,boundScale))throw new RangeError('A sculpt affine needs usable distance and sampling scales');
  const norm=load('KIT.V.norm');
  return {affine:true,scale,boundScale,point:v=>graph.point(frame,v),inverse:v=>graph.point(inverse,v),
    direction:v=>I.normal(frame.matrix,v),inverseDirection:v=>norm(I.direction(frame.matrix,v)),
    pushNormal:v=>norm(I.direction(inverse.matrix,v))};
}

export function primitiveBuild(I,load,style,spec,env,request){
  const K=load('KIT'),{roles,finish,palette}=style;
  finish.look=K.authoring.looks.scene(finish.look,undefined);
  const B=(env.makeBuilder||load('makeBuilder'))(spec.seed===undefined?1:spec.seed,palette,undefined);
  const {measureBounds,trace,kind}=request;
  let S;
  const groups={},made={},bounds=new Map();
  function start(){
    S=K.sculpt((env.makeSculpt||load('makeSculpt'))(B,measureBounds?{measureBounds}:undefined));
    S.capturePaint=env.paintEvaporationCapture;
    S.sun=B.norm(style.sun);
    S.keepPartRenderSdf=env.retainPartRenderSdf===true||new Set();
    S.keepRenderSdf=env.retainRenderSdf===true||env.retainPartRenderSdf===true;
    S.captureAlbedo=Boolean(finish.liveSun);
    if(style.amb!==undefined)S.amb=style.amb;
    if(style.sky!==undefined)S.sky=style.sky;
    if(finish.res)S.res=finish.res;
    if(finish.stipple!==undefined)S.stipple=finish.stipple;
    if(finish.adaptiveSampling!==undefined)S.adaptiveSampling=finish.adaptiveSampling;
    for(const [key,value] of Object.entries(spec.groups||{}))groups[key]=S.grp(value.blend);
  }
  start();
  const rows=spec.solids.map((s,i)=>({i,moving:!!s.part,held:!!s.hold,carved:!!s.carve,
    wanted:!!request.ids?.has(s.id),trace:s.id!==undefined&&trace?.solid===s.id,position:s.kind==='ground'?[]:s.at??[]}));
  const plan=I.schedule(rows,kind);
  const rig=plan.bake?K.rig(B,S):null;
  function create(s,step){
    const o={...(s.res!==undefined&&{res:s.res}),objectId:s.part??s.id};
    if(s.id||s.part||s.surfaceId||s.tags?.length)o.target={...(s.id&&{entity:s.id}),...(s.part&&{part:s.part}),
      ...(s.surfaceId&&{surface:s.surfaceId}),...(s.tags?.length&&{tags:s.tags})};
    if(s.part){o.tag=s.part;o.whole=true;}
    if(s.group)Object.assign(o,groups[s.group]);
    if(s.carve)o.neg=true;
    if(s.ghost)o.ghost=true;
    if(s.separate)o.model={separate:true,name:s.id??s.part??s.kind};
    if(s.bump){o.bump=s.bump;if(s.bumpPhase!==undefined)o.bumpPhase=s.bumpPhase;}
    if(step.hold)o.hold=true;
    if(s.turn)o.ax=B.frame(...s.turn);
    const materialId=s.mat??'stone',mat={r:roles[materialId],materialId};
    const rd=s.round?{rd:s.round,...o}:o;
    let p;
    switch(s.kind){
      case 'ball':case 'rock':p=S[s.kind](s.at,s.r,mat,o);break;
      case 'box':p=S.box(s.at,s.half,mat,rd);break;
      case 'regular':p=S.regular(s.shape,s.at,s.r,mat,rd);break;
      case 'ground':p=S.ground(mat,{rad:s.rad||8,...(s.stretch&&{zs:s.stretch}),...o});break;
      case 'torus':p=S.torus(s.at,s.R,s.r,mat,o);break;
      case 'lathe':p=S.lathe(s.at,s.h,Array.isArray(s.r?.[0])?t=>K.kf(t,s.r.flat()):s.r,mat,o);break;
      case 'tube':p=S.tube(s.pts,...(Array.isArray(s.r)?[s.r[0],s.r[1]]:[s.r,s.r]),mat,o);break;
    }
    if(step.trace){
      if(trace.bumpPhases&&p?.bump)trace.bumpPhases.set(s,p.bumpPhase??p.g);
      trace.output={...p};
      trace.sockets={};
      if(trace.bumpPhases)trace.memberBumpPhases=[trace.bumpPhases.get(s)];
      trace.distance=(shape,point)=>S.psd(shape,...point);
      trace.materialAt=(point,normal)=>{
        const {materialId,generatedSurface}=S.materialAt(trace.output.mat,point,normal);
        return {role:materialId,chart:undefined,generatedSurface,paintIds:[]};
      };
    }
    return p;
  }
  const extents=[];
  function place(step){
    const s=spec.solids[step.i];
    const rigid=uniformSpace(I,load,s,B.frame),rest=affineSpace(I,load,s.restAffine);
    const track=!!(s.id&&(env.retainRenderSdf||env.retainPartRenderSdf));
    const make=()=>create(s,step);
    const placed=()=>rigid?S.transformSolids(rigid,make,track):make();
    const p=rest?S.transformSolids(rest,placed,track):placed();
    if(rest&&track&&p?.sd)p.modifierSpace=rigid?{
      point:v=>rest.point(rigid.point(v)),inverse:v=>rigid.inverse(rest.inverse(v)),
      direction:v=>rest.direction(rigid.direction(v)),inverseDirection:v=>rigid.inverseDirection(rest.inverseDirection(v))
    }:rest;
    if(plan.bake&&(rest||rigid)){
      const row=rows[step.i];
      if(p.geometryBounds){
        row.position=p.geometryBounds.min;
        extents.push({...row,position:p.geometryBounds.max});
      }else if(s.kind!=='ground'){
        row.position=p.bc??(s.at?I.translated(s.at,s.transform?.translation??[0,0,0]):[]);
      }
    }
    if(s.id)made[s.id]=p;
    if(step.bounds){
      const value=p&&S.geometryBound(p);
      bounds.set(s.id,value?{bounds:value,method:p.geometryBounds?'shape-envelope':'radius-envelope'}:
        {bounds:null,method:'unbounded'});
    }
  }
  if(kind==='model')return exportModel(I,load,K,B,spec,env,palette,request.options,plan.first,start,()=>S,place);
  for(const step of plan.first)place(step);
  if(plan.ready)S.ready();
  if(!plan.bake){
    if(kind==='bounds')return bounds;
    if(kind==='paintings')return [];
    if(kind==='receivers')return {field:S,frames:new Map(spec.solids.filter(s=>s.id).map(s=>[s.id,load('KIT.diorama.solidFrames.rest')(s)]))};
    return S;
  }
  S.bake();
  if(plan.second.length){
    for(const step of plan.second)place(step);
    S.bake();
  }
  const effects=spec.effects||[],pool=effects.some(e=>particles.has(e.do))||spec.tap?K.pool(B,spec.spare||600):null;
  const target=spec.solids.some(s=>s.transform||s.restAffine)?I.schedule(rows.concat(extents),kind).target:plan.target;
  const cam=Object.assign({target,dist:16,pitch:.16,yaw:.4,sway:.3},spec.camera);
  const W=B.finish(Object.assign({cam,detail:14,palName:typeof spec.style==='string'?spec.style:'Data',dither:.25,radius:9},
    finish,{made,spec,paletteRoles:roles,...(spec.light?.surfaceDirection!==undefined&&{surfaceLight:spec.light.surfaceDirection})}));
  if(pool)W.qualityParticleRanges=[{first:pool.first,count:pool.n}];
  if(!plan.second.length&&!effects.length&&!spec.tap)return W;
  const stage=K.stage(W);
  rig.bind(stage);
  const parts=[...new Set(plan.second.map(step=>spec.solids[step.i].part))],joints={},info=spec.parts||{};
  for(const name of parts){
    const box=rig.has(name)&&rig.box(name,null);
    joints[name]=info[name]?.joint||(box?.n?I.joint(box.lo,box.hi):[0,0,0]);
  }
  const ids=new Map(parts.map((p,i)=>[p,i+1]));
  const order=I.order(parts.map(p=>ids.get(info[p]?.parent)??0)).map(i=>parts[i]);
  if(parts.length)stage.add({update(dt,t){
    poseParts(I,K,B,rig,order,joints,info,spec,t);
    rig.apply();
  }});
  const ps=pool?attachParticles(I,K,stage,pool,spec,effects,roles):null;
  const reveal=effects.find(e=>e.do==='reveal');
  if(reveal)stage.add(K.fx.reveal(stage,{auto:true,dur:reveal.dur||1.4,block:reveal.block||.6}));
  W.lab={rig,ps,lit:null,parts,joints};
  return W;
}

function attachParticles(I,K,stage,pool,spec,effects,roles){
  const winds=effects.filter(e=>e.do==='wind');
  const flow=winds.length?K.flow.sum(...winds.map(w=>w.swirl?
    K.flow.sum(K.flow.wind(w.v),K.flow.curl(.35,w.swirl)):K.flow.wind(w.v))):undefined;
  const ps=K.particles(stage,pool,{flow,ground:()=>0});
  const timers=effects.map(()=>0);
  function colors(e,role){
    const m=e.colours===undefined?role:e.colours;
    return (typeof m==='string'?roles[m]:m.ramp||roles[m.role]).slice().reverse();
  }
  stage.add({
    update(dt,t){
      effects.forEach((e,i)=>{
        if(e.do!=='rain'&&(!ps[e.do]||!e.at))return;
        const {remaining,count:n}=I.advance(dt,{rain:e.do==='rain',rate:e.rate??60,remaining:timers[i],every:e.every||.5,count:e.n??3});
        timers[i]=remaining;
        if(!n)return;
        if(e.do==='rain')ps.rain(e.box,n,colors(e,'water'));
        if(e.do==='dust')ps.dust(e.at,n,colors(e,'earth'),e.spread);
        if(e.do==='embers')ps.embers(e.at,n,colors(e,'ember'));
        if(e.do==='smoke')ps.smoke(e.at,n,colors(e,'dark'));
        if(e.do==='sparks')ps.sparks(e.at,n,colors(e,'glow'),e.dir||null,e.speed);
      });
    },
    poke(hit){
      if(!hit||!spec.tap)return;
      const t=spec.tap,c=colors(t,t.do==='dust'?'earth':'ember'),n=t.n||12;
      if(t.do==='dust')ps.dust(hit.p,n,c,1.5);
      else if(t.do==='embers')ps.embers(hit.p,n,c);
      else ps.sparks(hit.p,n,c,null,4);
    }
  });
  stage.add(ps);
  return ps;
}

function poseParts(I,K,B,rig,order,joints,info,spec,t){
  for(const p of order){
    const tracks=[];
    for(const m of spec.motion||[]){
      if(m.part!==p)continue;
      const axis=B.norm(m.axis||[0,1,0]),keyed=!!m.keys&&m.do!=='spin';
      tracks.push({axis,kind:m.do,keyed,key:keyed?K.kf(t%m.loop,m.keys):0,speed:m.speed??1,
        phase:m.phase||0,period:m.period||3,amount:m.amount??.3});
    }
    const j=joints[p],pose=I.pose(t,tracks,j),parent=info[p]?.parent;
    if(parent)rig.child(p,parent,pose.basis,j,j);
    else rig.set(p,pose.basis,j,pose.point);
  }
}

function exportModel(I,load,K,B,spec,env,palette,options,steps,start,sculpt,place){
  const {duration=4,fps=30,resolution,method,bounds,targetTriangles}=options;
  const groups=new Map(),info=spec.parts||{};
  const member=(s,i)=>({i,ground:s.kind==='ground',ghost:!!s.ghost,separate:!!s.separate,carve:!!s.carve,res:s.res??Infinity});
  const rows=spec.solids.map(member);
  for(const i of I.group(rows,resolution??.08,false).indices){
    const key=spec.solids[i].part||null;
    if(!groups.has(key))groups.set(key,[]);
    groups.get(key).push(rows[i]);
  }
  if(!groups.size)throw Error('The diorama contains no finite model geometry');
  const names=[],visiting=new Set();
  function parentFirst(name){
    if(visiting.has(name))throw Error('Scene rig has a parent cycle at '+name);
    if(names.includes(name))return;
    visiting.add(name);
    const parent=info[name]?.parent;
    if(parent){
      if(!groups.has(parent))throw Error('Missing export geometry for part '+parent);
      parentFirst(parent);
    }
    names.push(name);
    visiting.delete(name);
  }
  for(const key of groups.keys())if(key!==null)parentFirst(key);
  const rig=names.length?load('KIT.diorama.build')({...spec},env).lab.rig:undefined;
  const meshes=[],joints=[],pivots={};
  for(const name of [null,...names]){
    if(!groups.has(name))continue;
    const group=I.group(groups.get(name),resolution??.08,name!==null);
    start();
    for(const i of group.indices)place(steps[i]);
    const S=sculpt(),rest=(name===null?bounds:undefined)??(group.body?S.modelBounds(group.detail*2):undefined);
    const detail=resolution===undefined&&name===null&&rest?I.detail(rest.min,rest.max,group.detail):group.detail;
    const mesh=K.model.fromSculpt(S,{name:name??spec.id,palette,resolution:detail,method,bounds:rest,targetTriangles});
    const surfaceSources=[];
    if(name===null){
      if(mesh)meshes.push(...K.model.mapModelMeshes(mesh,p=>({...p,surfaceSources,static:true})));
      continue;
    }
    const index=joints.length,box=rig.box(name),parent=info[name]?.parent;
    const head=pivots[name]=info[name]?.joint||(box?I.joint(box.lo,box.hi):mesh?.points?.[0]??[0,0,0]);
    joints.push({name,parent:parent?names.indexOf(parent):null,head,tail:I.tail(head,box?box.hi[1]-box.lo[1]:.1)});
    if(mesh)meshes.push(...K.model.mapModelMeshes(mesh,p=>({...p,surfaceSources,weights:p.points.map(()=>[[index,1]])})));
  }
  const animations=names.length&&spec.motion?.length?K.model.sampleClips([{name:'Scene motion',duration,fps,
    pose:time=>poseParts(I,K,B,rig,names,pivots,info,spec,time)}],(pose,time)=>{
      pose(time);
      return names.map(name=>{
        const i=rig.names.indexOf(name);
        if(i<0)throw Error('Splat rig has no part '+name);
        return Array.from(rig.M.slice(i*12,i*12+12));
      });
    }):[];
  return {meshes,joints,animations};
}
