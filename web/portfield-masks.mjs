import {numberValue} from './numeric-values.mjs';
export function installMasks({ink,load,provide}){
  const I=ink('portfield_masks'),prefix='KIT.procedural.';
  function profile(points){
    if(points.length<3||points.length>4096||!points.every(point))
      throw Error('A profile needs 3 to 4096 finite planar points');
    const row=I.profile(points);
    if(row.error===1)throw Error('Profile edges must have a finite length');
    if(row.error===2)throw Error('A profile needs at least three nonzero edges');
    return row;
  }
  const freeze=value=>load(prefix+'data.freeze')(value);
  const point=p=>Array.isArray(p)&&p.length===2&&p.every(Number.isFinite);
  function pathMask(paths,{facets=4}={}){
    if(!Array.isArray(paths)||paths.length>1024||!Number.isSafeInteger(facets)||facets<2||facets>16)
      throw new Error('Path masks need bounded paths and 2 to 16 facets per cap');
    const holes=[],signed=[];
    let stations=0;
    for(const {points,radius} of paths){
      if(!Array.isArray(points)||!points.length||(stations+=points.length)>32768||
          !points.every(point)||!Number.isFinite(radius)||radius<=1e-8)
        throw new Error('Path masks need finite chart points and positive radii');
      for(const ring of I.paths(points,radius,facets)){
        holes.push(ring);
        signed.push(profile(ring));
      }
    }
    function distance(x,y){
      return numberValue(I.distance(signed,x,y,false));
    }
    return Object.freeze({holes:freeze(holes),distance});
  }
  function fieldMask(sample,{bounds,cell=.08,maxCells=12000}={}){
    if(typeof sample!=='function'||!Array.isArray(bounds?.min)||!Array.isArray(bounds?.max)||
       bounds.min.length!==2||bounds.max.length!==2||
       !bounds.min.every((v,i)=>Number.isFinite(v)&&Number.isFinite(bounds.max[i])&&v<bounds.max[i])||
       !Number.isFinite(cell)||cell<1e-6)
      throw Error('A surface mask needs a signed field, finite bounds and sample spacing');
    const min=I.pad(bounds.min,-cell),max=I.pad(bounds.max,cell);
    const paths=load(prefix+'contours.march')((u,v)=>{
      const limit=I.limit(bounds.min,bounds.max,u,v);
      if(limit>0)return limit;
      const value=sample(u,v);
      return value===Infinity?cell:Number.isFinite(value)?I.bounded(limit,value):Math.max(limit,value);
    },{bounds:{min,max},cell,maxCells});
    const rings=paths.filter(path=>path.closed&&path.points.length>=4).map(path=>I.reduceRing(path.points,cell));
    if(!rings.length)return null;
    const contours=rings.map(profile);
    let holes;
    if(rings.length===1&&I.convex(rings[0]))holes=[rings[0]];
    else{
      const mesh=load(prefix+'geometry.triangulatePolygon')(rings);
      holes=mesh.triangles.map(face=>face.map(i=>mesh.points[i]));
    }
    const {x,y,u,v}=I.extent(rings.flat());
    const distance=(a,b)=>numberValue(I.distance(contours,a,b,true));
    return freeze({bounds:{min:[x,y],max:[u,v]},rings,holes,distance});
  }
  provide(prefix+'surfaceCells.pathMask',pathMask);
  provide(prefix+'surfaceCells.fieldMask',fieldMask);
}
