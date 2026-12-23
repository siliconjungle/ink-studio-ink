import {point,xyz,box} from './geometry-values.mjs';

export function voxelNodes(I,{load},{A,facets,integer,vector},value){
  const known=new WeakSet(),faceLimit=250000;
  const fail=message=>{throw new RangeError('Voxel surface: '+message);};
  const vec=p=>vector(p,3);
  const budget=(n,max,label)=>{if(!integer(n,1,max))fail('invalid '+label+' budget');};
  function sampleGrid(
    source,
    {
      bounds,
      size = 0.2,
      mode = 'cubes',
      axis = 1,
      side = 1,
      thickness = 0.12,
      orientation = [0, 0, 0],
      origin = [0, 0, 0],
      iso = 0,
      closed = false,
      gap = 0,
      maxCells = 200000,
      maxSamples = 200000,
      maxBlocks = 30000,
      maxFaces = 180000
    } = {}
  ) {
    budget(maxCells, 2000000, 'cell');
    budget(maxSamples, 2000000, 'sample');
    budget(maxBlocks, 100000, 'block');
    budget(maxFaces, faceLimit, 'face');
    if (typeof source !== 'function' && typeof source?.sd !== 'function')
      fail('expected a distance function or held SDF');
    const sample = typeof source === 'function' ? source : (x, y, z) => source.sd(x, y, z);
    if (
      !bounds ||
      !vec(bounds.min) ||
      !vec(bounds.max) ||
      bounds.min.some((n, k) => n >= bounds.max[k]) ||
      !vec(origin) ||
      !vec(orientation) ||
      !Number.isFinite(iso) ||
      !integer(axis, 0, 2) ||
      ![-1, 1].includes(side) ||
      !Number.isFinite(thickness) ||
      thickness < 0.001 ||
      thickness > 1e4 ||
      !['cubes', 'columns', 'slabs', 'relief'].includes(mode) ||
      typeof closed !== 'boolean' ||
      !Number.isFinite(gap) ||
      gap < 0 ||
      gap > 0.8
    )
      fail('invalid sampling options');
    size = typeof size === 'number' ? [size, size, size] : size;
    if (!vec(size) || size.some(n => n < 0.001 || n > 1e4)) fail('invalid cell size');

    const axes=I.rotation(point(orientation.map(Math.cos)),point(orientation.map(Math.sin)));
    const at=point(origin),step=point(size),domain=box(bounds);
    const grid=I.volume(I.lattice(axes,at,step,domain.min,domain.max));
    const {cells}=grid;
    if(!Number.isSafeInteger(cells)||cells>maxCells||cells>maxSamples)
      fail('cell/sample budget exceeded before sampling');
    const occupied=new Uint8Array(cells);
    let samples=0;
    for(let i=0;i<cells;i+=1024){
      const sites=I.sites(axes,at,step,grid,domain,i,Math.min(cells-i,1024));
      const values=sites.map(({world})=>sample(world.x,world.y,world.z));
      const mask=I.occupancy(values,iso);
      sites.forEach(({index},j)=>{occupied[index]=mask[j];});
      samples+=sites.length;
    }
    const plan=load('KIT.voxelSurface.fromMask')(occupied,
      {min:xyz(grid.min),dims:xyz(grid.dims),size,origin,orientation},
      {mode,axis,side,thickness,closed,gap,maxBlocks,maxFaces,samples});
    known.add(plan);
    return plan;
  }
  function surface(plan){
    const vertices=plan.faces.flatMap(f=>f.points),faces=I.voxelTriangles(plan.faces.length);
    return facets.compile(vertices,faces,{maxFacets:500000,maxVertices:1000000});
  }
  function paint(plan, options) {
    const { color, grouping, ...rest } = options;
    if (grouping !== undefined && grouping !== 'block' && grouping !== 'normal') fail('grouping is block or normal');
    return {
      ...rest,
      object: options.object ?? 'voxel-surface',
      material: options.material ?? 'block-surface',
      grouping: grouping === 'normal' ? 'normal' : f => plan.blocks[plan.faces[I.blockFace(Number(f.id))].block].id,
      ...(color !== undefined && {
        color:
          typeof color === 'function'
            ? f => {
                const face = plan.faces[I.blockFace(Number(f.id))];
                return color(plan.blocks[face.block], face);
              }
            : color
      })
    };
  }

  function world(input, options = {}) {
      const { appearance = {}, background = '#101e2c', camera, ...settings } = options;
      if (typeof background !== 'string' || !/^#[\da-f]{6}$/i.test(background)) fail('expected #RRGGBB background');
      const B = load('makeBuilder')(1, [parseInt(background.slice(1), 16), 0xffffff]);
      if(known.has(input))facets.drawPlan(B,surface(input),paint(input,appearance));
      else load('KIT.voxelSurface.draw')(B,input,appearance);
      return B.finish({
        radius: 100,
        dither: 0,
        fog: { c: 0, start: 1, max: 0 },
        look: { pixelSize: 1, clean: 1, splatCoverage: 'continuous' },
        ...(camera && { cam: camera }),
        ...settings
      });
  }
  value('sdf.voxels',({source,options},ctx)=>{
    const {bounds,time=ctx.time,...rest}=options;
    return sampleGrid(A.sdfSampler(source,time),{...rest,bounds:bounds??A.sdfExtent(source)});
  });
  value('voxels.mesh',({source,options})=>{
    // Only fromMask can create the trusted native block identity. Delegate
    // validation of external/serialized plans to the owner of that WeakSet.
    if(!known.has(source))return load('KIT.voxelSurface.toMesh')(source,options);
    return facets.toMesh(surface(source),paint(source,options===undefined?{}:options));
  });
  value('voxels.world',({source,options})=>world(source,options));
}
