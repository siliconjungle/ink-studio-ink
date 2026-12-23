import {point,xyz,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';
import {outlinePoints} from './geometry-outlines.mjs';

const uv=([x,y])=>({x,y});
const ring=edges=>edges.map(({a})=>[a.x,a.y]);
const vector3=q=>xyz(q).map(numberValue);
const faces=cap=>cap.triangles.map(([a,b,c])=>({a,b,c}));

export function recessedProfiles(module,grid,data,builder,triangulate){
  const I=module.functions,G=grid.functions;
  function emitBatch({jobs,over},emit){
    if(jobs.length){
      const page=retained(grid,jobs,jobs.length>=64)('page');
      let cursor={job:0,i:0,j:0};
      while(cursor.job<jobs.length){
        const result=page(cursor);
        for(const q of result.points)emit(vector3(q));
        cursor=result.cursor;
      }
    }
    if(over)throw new RangeError('Profile sampling exceeds its work budget');
  }
  return function recessedProfile({outline,recess,center=[0,0],span,inset}){
    if(center!==null&&!vector(center,2)||!vector(span,2)||!Number.isFinite(inset))
      throw Error('A recessed profile needs a finite center, an ordered span and backing thickness');
    const general=center===null,limit=general?1024:256;
    const result=I.build(outlinePoints(outline,limit),outlinePoints(recess,limit),
      uv(center??[0,0]),general,uv(span),inset);
    if(result.error)throw Error(result.error);
    const {surface,bands}=result;
    const bind=retained(module,surface,surface.outer.length+surface.inner.length>=8);
    const bounds=data.freeze({min:vector3(result.min),max:vector3(result.max)});
    const distance=p=>numberValue(bind('distance')(point(p)));
    const surfaceAt=p=>bind('surfaceAt')(point(p));
    let polygons;
    function buildFaces(){
      if(polygons)return polygons;
      if(!general)return polygons=I.radialFaces(surface,bands);
      const outer=ring(surface.outer),inner=ring(surface.inner);
      return polygons=I.capped(surface,faces(triangulate([outer,inner])),
        faces(triangulate([outer])),faces(triangulate([inner])));
    }
    function mesh(meta,surfaces){
      const out=builder();
      const overrides=surfaces&&Object.fromEntries(Object.entries(surfaces).map(([key,value])=>[key,{...meta,...value}]));
      for(const face of buildFaces()){
        const vertices=face.vertices.map(vector3),info=overrides?.[face.surface]??meta;
        if(vertices.length===3)out.triangle(...vertices,info);
        else out.quad(...vertices,info);
      }
      return out.finish();
    }
    function sample(spacing,emit){
      if(!Number.isFinite(spacing)||spacing<=0||typeof emit!=='function')
        throw Error('Profile sampling needs positive spacing and a callback');
      if(!general)return emitBatch(G.radial(buildFaces(),spacing),emit);
      let progress={stage:0,row:0,used:0};
      while(progress.stage<4){
        const batch=G.grid(surface,spacing,progress);
        emitBatch(batch,emit);
        progress=batch.progress;
      }
    }
    return Object.freeze({bounds,distance,surfaceAt,mesh,sample});
  };
}
