// Both callers have already resolved the field, pitch and domain. Retain
// Studio's callback timing after welding and its error on an empty surface.
export function polygonize(I,load,sample,bounds,{resolution,maxCells=30000,color=[.7,.7,.7],onModelingWork}){
  const surface=load('KIT.procedural.geometry.implicitSurface')(p=>sample(...p),bounds,
    {resolution:resolution??sample.h??.12,maxCells});
  if(!surface.positions.length)throw new RangeError('No zero surface found within the supplied bounds');
  const mesh=load('KIT.procedural.geometry.toKitMesh')(surface,()=>color);
  onModelingWork?.({kind:'remesh',counts:I.remeshCounts(surface.sampling.cells,mesh.pos.length,mesh.tri.length)});
  return mesh;
}
