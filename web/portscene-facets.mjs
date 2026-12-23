import {point,xyz} from './geometry-values.mjs';

// Evaluate a signed field in its oriented, anisotropic lattice. Both extractors
// return indexed triangles in lattice space for conversion back to world XYZ.
export function facets(I,{KIT:K},{A,range}){
  const G=K.procedural.geometry;
  const fail=message=>{throw new RangeError('Facets: '+message);};
  const vec=p=>Array.isArray(p)&&p.length===3&&p.every(n=>range(n,-1e6,1e6));
  const num=(x,a,b,label)=>{if(!range(x,a,b))fail('invalid '+label);};
  const budget=(x,max,label)=>{
    if(!Number.isSafeInteger(x))fail('invalid '+label);
    num(x,1,max,label);
  };
  function fromSdf(
    source,
    {
      bounds,
      size = 0.3,
      orientation = [0, 0, 0],
      origin,
      method = 'dualContour',
      iso = 0,
      refine = 2,
      maxCells = 150000,
      maxSamples = 2000000,
      maxFacets = 50000,
      maxVertices = 100000,
      normal
    } = {}
  ) {
    const fn=source;
    if (!fn || !vec(bounds?.min) || !vec(bounds?.max) || bounds.min.some((v, i) => v >= bounds.max[i]))
      fail('expected a signed field and ordered bounds');
    const cell = typeof size === 'number' ? [size, size, size] : size;
    if (!vec(cell) || cell.some(v => v < 0.0001 || v > 1e4) || Math.max(...cell) / Math.min(...cell) > 32)
      fail('expected positive facet sizes with aspect ratio at most 32');
    if (!['dualContour', 'surfaceNets'].includes(method) || (normal !== undefined && typeof normal !== 'function'))
      fail('invalid extraction method/normal');
    budget(maxCells, 1000000, 'cell budget');
    budget(maxSamples, 14000000, 'sample budget');
    budget(maxFacets, 500000, 'facet budget');
    budget(maxVertices, 1000000, 'vertex budget');
    num(iso, -1e6, 1e6, 'iso value');
    num(refine, 0, 8, 'refinement');
    if (!Number.isInteger(refine)) fail('invalid refinement');
    if(!vec(orientation))fail('expected XYZ orientation in radians');
    const axes=I.rotation(point(orientation.map(Math.cos)),point(orientation.map(Math.sin)));
    const originPoint=origin??bounds.min.map((v,i)=>I.center(v,bounds.max[i]));
    if(!vec(originPoint))fail('invalid grid origin');
    const at=point(originPoint),step=point(cell);
    const local=p=>xyz(I.facetLocal(axes,at,step,point(p)));
    const world=p=>xyz(I.facetWorld(axes,at,step,point(p)));
    const corners = Array.from({ length: 8 }, (_, j) =>
        local([0, 1, 2].map(i => (j & (1 << i) ? bounds.max[i] : bounds.min[i])))
      ),
      domain = {
        min: [0, 1, 2].map(i => Math.min(...corners.map(p => p[i]))),
        max: [0, 1, 2].map(i => Math.max(...corners.map(p => p[i])))
      };
    const extracted = G[method]((x, y, z) => fn(...world([x, y, z])), domain, {
      cell: 1,
      iso,
      refine,
      maxCells,
      maxSamples,
      latticeBounds: { min: domain.min.map(Math.floor), max: domain.max.map(Math.ceil) },
      ...(normal && {
        normal: (x, y, z) => {
          const n = normal(...world([x, y, z]));
          if (!vec(n) || Math.hypot(...n) < 1e-12) fail('invalid normal');
          return xyz(I.facetNormal(axes,step,point(n)));
        }
      })
    });
    if(extracted.triangles.length>maxFacets)fail('invalid geometry or facet/vertex budget exceeded');
    return K.facets.fromMesh({points:extracted.points.map(world),triangles:extracted.triangles}, {
      maxFacets,
      maxVertices,
      stats: {
        method,
        cells: extracted.work.cells,
        samples: extracted.work.samples,
        activeCells: extracted.work.active,
        size: cell.slice(),
        orientation: orientation.slice()
      }
    });
  }
  A.facetedSDF=function facetedSDF(source,{bounds,time=0,appearance={},...options}={}){
    const sample=K.procedural.sceneGraph.sdfSampler(source,time);
    const value=fromSdf(sample,{...options,bounds:A.sdfExtent(source,bounds)});
    return {value,mesh:K.facets.toMesh(value,appearance)};
  };
}
