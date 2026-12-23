import {point,xyz} from './geometry-values.mjs';
import {record,crossesWinding} from './portmesh-subdivision.mjs';

export function limitSurface(I,topology,read,run,freeze){
  function layout(doc){
    const index=rows=>new Map(rows.map(({id},i)=>[id,i]));
    const faces=index(doc.faces),vertices=index(doc.vertices);
    const corners=new Map(doc.faces.flatMap(f=>f.corners.map(c=>[c.id,c])));
    const edges=topology.inspect(doc).edges;
    for(const {uses} of edges){
      if(uses.length>2 || uses.length===2 && crossesWinding(...uses,corners))
        throw new RangeError('Limit surface queries need manifold edges and consistent winding');
    }
    const g=I.relations(vertices.size,edges.map(e=>e.vertices.map(id=>vertices.get(id))),
      doc.faces.map(f=>f.corners.map(c=>vertices.get(c.vertex))),edges.map(e=>e.uses.map(u=>faces.get(u.face))));
    return {faces,cage:{g,p:doc.vertices.map(v=>point(v.position)),crease:edges.map(e=>e.crease??0)}};
  }

  return function queryLimitSurface(source,request){
    if(!record(request,['samples','levels','positionTolerance','normalTolerance']))
      throw new TypeError('Use a quad limit surface query with UV samples');
    const {samples,levels=3,positionTolerance=.001,normalTolerance=2}=request;
    let doc=read(source),scene=layout(doc);
    if(!Array.isArray(samples)||!samples.length||samples.length>256||
        !Number.isSafeInteger(levels)||levels<0||levels>3||
        ![positionTolerance,normalTolerance].every(n=>Number.isFinite(n)&&n>=0)||normalTolerance>180)
      throw new RangeError('Use 1–256 sample points, zero to three refinement levels, and finite tolerances');
    const zero=point([0,0,0]);
    let active=Array.from(samples,(row,index)=>{
      if(!record(row,['face','uv'])||typeof row.face!=='string'||doc.faces[scene.faces.get(row.face)]?.corners.length!==4||
          !Array.isArray(row.uv)||row.uv.length!==2||!Array.from(row.uv).every(n=>Number.isFinite(n)&&n>=0&&n<=1))
        throw new RangeError('Limit surface samples need an existing quad and a UV pair in [0,1]');
      return {index,face:row.face,uv:{x:row.uv[0],y:row.uv[1]},prior:{position:zero,normal:zero}};
    });
    const output=[],revision=topology.revision(doc);
    let stopped;
    for(let level=0;active.length;level++){
      const queries=active.map(({face,uv,prior})=>({face:scene.faces.get(face),uv,prior}));
      const results=I.sampleLimits(scene.cage,queries,level===0,positionTolerance,normalTolerance);
      const pending=[];
      for(const [i,{value,normal,regular,converged,positionDelta,normalDelta,child}] of results.entries()){
        const {index,face}=active[i];
        output[index]={...samples[index],position:xyz(value.position),normal:normal?xyz(value.normal):null,
          method:regular?'regular-bicubic':'refined-limit-estimate',refinement:level,converged,
          positionDelta:positionDelta<0?null:positionDelta,normalDelta:normalDelta<0?null:normalDelta};
        if(!converged)pending.push({index,face,prior:value,child});
      }
      active=pending;
      if(!active.length||level>=levels)break;
      if(!I.refineBudget(doc.faces.map(f=>f.corners.length))){stopped='subdivision-budget';break;}
      const children=new Map(active.map(item=>[item.face,[]]));
      doc=run(doc,1,(_,lineage)=>{
        for(const {from,to} of lineage.faces)children.get(from)?.push(to);
      });
      for(const item of active){
        item.face=children.get(item.face)[item.child.index];
        item.uv=item.child.uv;
      }
      scene=layout(doc);
    }
    return freeze({format:'ink-studio/mesh-limit-surface',version:1,revision,levels,positionTolerance,normalTolerance,
      converged:!active.length,...(stopped&&{stopped}),samples:output});
  };
}
