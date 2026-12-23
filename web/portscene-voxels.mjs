import {point,xyz,box,bounds,axes as matrix} from './geometry-values.mjs';

export function voxelNodes(I,{load},{A,facets,integer,vector},value,{provide,ink}){
  let blocksInk;
  const kernel=()=>blocksInk??=ink('portscene_blocks');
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

    const axes=I.rotationAngles(point(orientation));
    const at=point(origin),step=point(size),domain=box(bounds);
    const grid=I.volume(I.lattice(axes,at,step,domain.min,domain.max));
    const {cells}=grid;
    if(!Number.isSafeInteger(cells)||cells>maxCells||cells>maxSamples)
      fail('cell/sample budget exceeded before sampling');
    const occupied=new Uint8Array(cells);
    let samples=0;
    for(let i=0;i<cells;i+=1024){
      const sites=I.sites(axes,at,step,grid,domain,i,Math.min(cells-i,1024));
      const values=sites.map(({world})=>{
        const d=sample(world.x,world.y,world.z);
        if(!Number.isFinite(d))fail('distance sample must be finite');
        return d;
      });
      const mask=I.occupancy(values,iso);
      sites.forEach(({index},j)=>{occupied[index]=mask[j];});
      samples+=sites.length;
    }
    return fromMask(occupied,{min:xyz(grid.min),dims:xyz(grid.dims),size,origin,orientation},
      {mode,axis,side,thickness,closed,gap,maxBlocks,maxFaces,samples});
  }
  function freeze(value){
    if(value&&typeof value==='object'){
      for(const child of Object.values(value))freeze(child);
      Object.freeze(value);
    }
    return value;
  }
  const lattice=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(Number.isSafeInteger);
  function validateGrid(grid){
    if(!grid||!vec(grid.origin)||!vec(grid.orientation)||!vec(grid.size)||grid.size.some(n=>n<.001||n>1e4)||
        !lattice(grid.min)||!lattice(grid.dims)||
        !grid.dims.every((n,k)=>integer(n,1,2000000)&&Number.isSafeInteger(grid.min[k]+n))||
        kernel().cells(point(grid.dims))>2000000)fail('invalid block grid');
  }
  function fromMask(occupied,grid,{mode='cubes',axis=1,side=1,thickness=.12,closed=false,gap=0,
      maxBlocks=30000,maxFaces=180000,samples=0}={}){
    const B=kernel();
    validateGrid(grid);
    budget(maxBlocks,100000,'block');
    const {min,dims,size,origin,orientation}=grid,cells=B.cells(point(dims));
    if(!(occupied instanceof Uint8Array)||occupied.length!==cells||occupied.some(n=>n>1)||
        !['cubes','columns','slabs','relief'].includes(mode)||!integer(axis,0,2)||![-1,1].includes(side)||
        !Number.isFinite(thickness)||thickness<.001||thickness>1e4)fail('invalid voxel mask or block options');
    const layout=frame(grid,closed,gap);
    const packed=B.blocks(layout,occupied,mode,axis,side>0,thickness,maxBlocks);
    if(packed.length>maxBlocks)fail('block budget exceeded');
    budget(maxFaces,faceLimit,'face');
    if(typeof closed!=='boolean'||!Number.isFinite(gap)||gap<0||gap>.8)fail('invalid block plan');
    if(!integer(samples,0,cells))fail('invalid sample count');
    const copy={min:min.slice(),dims:dims.slice(),size:size.slice(),origin:origin.slice(),orientation:orientation.slice()};
    return compile(layout,copy,packed,occupied,{mode,closed,gap,maxFaces,samples,cells});
  }
  function frame({min,dims,size,origin,orientation},closed,gap){
    return {min:point(min),dims:point(dims),size:point(size),origin:point(origin),
      axes:I.rotationAngles(point(orientation)),
      closed:closed===true,gap:Number.isFinite(gap)?gap:0};
  }
  // Serialized plans can contain edited blocks and stale faces. Only the
  // authored spans, IDs, and grid drive reconstruction.
  function validate(input){
    if(known.has(input))return input;
    if(input?.format!=='ink-studio/voxel-surface'||input.version!==1)fail('expected a voxel surface');
    const {grid,blocks,mode='cubes',closed=false,gap=0}=input;
    validateGrid(grid);
    if(!Array.isArray(blocks)||blocks.length>100000||!['cubes','columns','slabs','relief'].includes(mode)||
        typeof closed!=='boolean'||!Number.isFinite(gap)||gap<0||gap>.8)fail('invalid block plan');
    const B=kernel(),cells=B.cells(point(grid.dims)),{samples=0}=input.stats??{};
    if(!integer(samples,0,cells))fail('invalid sample count');
    const ids=new Set(),layout=frame(grid,closed,gap),zero=point([0,0,0]);
    const spans=Array.from(blocks,b=>{
      if(!b||typeof b.id!=='string'||!b.id.length||b.id.length>180||ids.has(b.id)||!vec(b.index)||!vec(b.span)||
        !b.index.every((n,k)=>integer(n,0,grid.dims[k]-1))||!b.span.every((n,k)=>integer(n,1,grid.dims[k]-b.index[k])))
        return {index:zero,span:zero,valid:false};
      ids.add(b.id);
      return {index:point(b.index),span:point(b.span),valid:true};
    });
    const restored=B.restore(layout,spans);
    if(restored.error===1)fail('invalid or overlapping block');
    if(restored.error===2)fail('overlapping blocks');
    return compile(layout,grid,restored.blocks,restored.occupied,{mode,closed,gap,maxFaces:faceLimit,samples,cells},blocks);
  }
  function compile(layout,grid,packed,occupied,{mode,closed,gap,maxFaces,samples,cells},authored){
    const blocks=packed.map((row,i)=>{
      const index=xyz(row.index),span=xyz(row.span);
      if(!vec(index)||!vec(span))fail('invalid or overlapping block');
      const id=authored?authored[i].id:xyz(row.label).join('/')+':'+span.join('/');
      return {id,index,span,center:xyz(row.center),half:xyz(row.half)};
    });
    const result=kernel().surface(layout,packed,occupied,!authored&&mode==='relief',maxFaces);
    if(result.error===1)fail('face budget exceeded');
    if(result.error===2)fail('face exceeds the native surface coordinate range');
    const faces=result.faces.map(({block,normal,points})=>({block,normal:xyz(normal),points:points.map(xyz)}));
    const plan=freeze({format:'ink-studio/voxel-surface',version:1,mode,closed,gap,
      grid,
      blocks,faces,bounds:faces.length?bounds(result.bounds):null,
      stats:{cells,samples,blocks:blocks.length,faces:faces.length,splats:result.splats}});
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
      const plan=validate(input);
      facets.drawPlan(B,surface(plan),paint(plan,appearance));
      return B.finish({
        radius: 100,
        dither: 0,
        fog: { c: 0, start: 1, max: 0 },
        look: { pixelSize: 1, clean: 1, splatCoverage: 'continuous' },
        ...(camera && { cam: camera }),
        ...settings
      });
  }
  function toMesh(input,options={}){
    const plan=validate(input);
    return facets.toMesh(surface(plan),paint(plan,options));
  }
  function draw(builder,source,options={}){
    const input=validate(source);
    const surfacePlan=surface(input),appearance=paint(input,options);
    if(!builder?.dab)throw new RangeError('Facets: draw needs a native builder');
    const first=builder.count();
    facets.drawPlan(builder,surfacePlan,appearance);
    const end=builder.count(),B=kernel(),ranges=B.ranges(input.blocks.length,input.faces.map(f=>f.block),first);
    const blocks=input.blocks.map(({id,center,half},i)=>({id,center,half,ids:B.ids(ranges[i].first,ranges[i].count)}));
    return {first,end,ids:B.ids(first,end-first),closed:input.closed||input.gap>0,blocks,stats:input.stats};
  }
  function requireClosed(batch) {
    if (!batch?.closed || !Array.isArray(batch.blocks)) fail('independent blocks require closed:true (or gap>0)');
  }
  function groups(batch, { prefix = 'block', ...options } = {}) {
    requireClosed(batch);
    if (typeof prefix !== 'string' || !prefix.length || prefix.length > 60) fail('invalid block group prefix');
    if (Object.hasOwn(options, 'id') || Object.hasOwn(options, 'ids') || Object.hasOwn(options, 'selector'))
      fail('group identity is supplied by block ranges');
    return kernel().nonempty(batch.blocks.map(b=>b.ids.length)).map(i=>{
      const b=batch.blocks[i];
      return {...options,id:prefix+'/'+b.id,ids:b.ids.slice()};
    });
  }
  function bind(world, batch, { pose } = {}) {
    if (typeof pose !== 'function') fail('a block pose callback is required');
    requireClosed(batch);
    if (!batch.blocks.length || batch.blocks.length > 65535) fail('block rigs need 1 to 65535 blocks');
    const B=kernel(),matrices=new Float32Array(batch.blocks.length*12);
    const parts=batch.blocks.map(b=>Array.from(b.ids));
    const rig=load('KIT.bones.bind')(world,{
      ids:parts.flat(),bid:Float32Array.from(B.blockIds(parts.map(row=>row.length))),M:matrices,
      pose(time) {
        batch.blocks.forEach((block, k) => {
          const t = pose(block, time, k) ?? {},
            R = t.rotation ?? [1,0,0,0,1,0,0,0,1],
            scale = t.scale ?? 1,
            translation = t.translation ?? [0, 0, 0];
          if (!Array.isArray(R) && !ArrayBuffer.isView(R)) fail('invalid block rotation');
          if (
            R.length !== 9 ||
            !Array.from(R).every(Number.isFinite) ||
            !vec(translation) ||
            !Number.isFinite(scale) ||
            scale < 0.001 ||
            scale > 100
          )
            fail('invalid block transform');
          matrices.set(B.blockPose(matrix(R),scale,point(block.center),point(translation)),k*12);
        });
      }
    });
    return rig;
  }
  const methods={fromSdf:sampleGrid,fromMask,draw,toMesh,world,groups,bind};
  for(const [name,fn] of Object.entries(methods))
    provide('KIT.voxelSurface.'+name,fn,{partial:!['fromMask','fromSdf','groups'].includes(name)});
  value('sdf.voxels',({source,options},ctx)=>{
    const {bounds,time=ctx.time,...rest}=options;
    return sampleGrid(A.sdfSampler(source,time),{...rest,bounds:bounds??A.sdfExtent(source)});
  });
  value('voxels.mesh',({source,options})=>toMesh(source,options));
  value('voxels.world',({source,options})=>world(source,options));
}
