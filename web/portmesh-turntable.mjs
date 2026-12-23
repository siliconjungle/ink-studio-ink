import {point,xyz,axes} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function turntable(I,load){
  const gridABI=g=>({origin:point(g.min),dims:point(g.dims),cell:g.cell});
  const shapeOf=(grid,runs)=>({format,version:1,grid:{min:grid.min.slice(),dims:grid.dims.slice(),cell:grid.cell},runs});
  const unpackPoint=p=>xyz(p).map(numberValue);
  const format = 'ink-studio/turntable-shape', maxCells = 500000, maxPixels = 262144, maxViews = 12;
  const fail = message => { throw new RangeError('Turntable shape: ' + message); };
  const integer = (n, min, max) => Number.isInteger(n) && n >= min && n <= max;
  const vector = value => Array.isArray(value) && value.length === 3 &&
    Array.from(value).every(n => Number.isFinite(n) && Math.abs(n) <= 1e5);
  const product = dims => dims.reduce((total, n) => total * n, 1);
  const list = value => Array.isArray(value) || ArrayBuffer.isView(value) && !(value instanceof DataView);
  const name = value => typeof value === 'string' && /^[a-z0-9][a-z0-9_-]{0,63}$/.test(value);
  const viewport = camera => integer(camera?.width, 8, 1024) && integer(camera.height, 8, 1024) &&
    camera.width * camera.height <= maxPixels;

  function validateGrid(grid) {
    if (!vector(grid?.min) || !Array.isArray(grid.dims) || grid.dims.length !== 3 ||
        !Array.from(grid.dims).every(n => integer(n, 1, 256)) || product(grid.dims) > maxCells ||
        !Number.isFinite(grid.cell) || grid.cell < 0.001 || grid.cell > 1000) fail('invalid voxel grid');
    return grid;
  }

  function unpack(shape) {
    if (shape?.format !== format || shape.version !== 1) fail('expected a saved turntable shape');
    const grid = validateGrid(shape.grid), count = product(grid.dims), { runs } = shape;
    if (!Array.isArray(runs) || !runs.length || runs.length % 2 || runs.length > count + 1)
      fail('invalid occupied runs');
    let previousEnd = -1;
    for (let i = 0; i < runs.length; i += 2) {
      const start = runs[i], length = runs[i + 1], end = start + length;
      if (!integer(start, 0, count - 1) || !integer(length, 1, count) || start <= previousEnd || end > count)
        fail('invalid occupied runs');
      previousEnd = end;
    }
    return { grid, mask:I.decode(count,runs) };
  }

  function fromSdf(distance, { bounds, cell = 0.08 } = {}) {
    if (typeof distance !== 'function' || !vector(bounds?.min) || !vector(bounds.max) ||
        bounds.min.some((n, k) => n >= bounds.max[k])) fail('expected a distance function and finite growing bounds');
    const dims=unpackPoint(I.dimensions(point(bounds.min),point(bounds.max),Number(cell)));
    const grid=validateGrid({min:bounds.min,dims,cell}),n=product(dims),values=[];
    for(let i=0;i<n;i+=2048){
      const batch=I.samples(gridABI(grid),i,Math.min(2048,n-i));
      for(const p of batch){
        const value=distance(...unpackPoint(p));
        if(!Number.isFinite(value))fail('distance samples must be finite');
        values.push(value);
      }
    }
    const runs=I.pack(values);
    if(!runs.length)fail('source does not occupy a voxel at this resolution');
    return shapeOf(grid,runs);
  }
  function checkCamera(camera) {
    if (!viewport(camera) || !vector(camera.target) ||
        !Number.isFinite(camera.yaw) || !Number.isFinite(camera.pitch) || Math.abs(camera.pitch) > Math.PI / 2 ||
        !Number.isFinite(camera.scale) || camera.scale <= 0 || camera.scale > 1e6) fail('invalid orthographic view');
    return camera;
  }

  function camera(shape, { width = 96, height = 96, yaw = 0, pitch = 0 } = {}) {
    if (shape?.format !== format || shape.version !== 1) fail('expected a saved turntable shape');
    const { min, dims, cell } = validateGrid(shape.grid);
    if(!viewport({width,height}))fail('invalid orthographic view');
    const {target,scale}=I.frame(gridABI({min,dims,cell}),width,height);
    return checkCamera({target:unpackPoint(target),width,height,yaw,pitch,scale});
  }
  function pose(view){
    if(!Array.from(view).every(Number.isFinite))throw new RangeError('Camera lens: view matrix must be finite');
    const row=i=>point([view[i],view[i+4],view[i+8]]);
    return checked(I.pose({x:row(0),y:row(1),z:row(2)},point(view.slice(12,15))));
  }
  function checked(v){
    if(![v.offset,v.axes.x,v.axes.y,v.axes.z].every(p=>unpackPoint(p).every(Number.isFinite)))
      throw new RangeError('Camera lens: pose requires a finite eye and camera axes');
    if(!I.valid(v))throw new RangeError('Camera lens: pose axes must be right-handed and orthonormal');
    return v;
  }
  function perspective(camera) {
    const { view, width, height, tangent, clipNear, clipFar } = camera ?? {};
    if (!viewport(camera) || camera.ortho !== false || !list(view) || view.length !== 16 ||
        ![3, 7, 11].every(i => Math.abs(view[i]) <= 1e-8) || Math.abs(view[15] - 1) > 1e-8 ||
        !Number.isFinite(tangent) || tangent <= 0 || tangent > 1e3 ||
        !Number.isFinite(clipNear) || clipNear <= 0 || !Number.isFinite(clipFar) || clipFar <= clipNear)
      fail('expected a native perspective camera grid with a rigid view, lens, viewport and clip planes');
    const v=pose(view);
    if (!vector(unpackPoint(v.offset))) fail('camera eye exceeds the coordinate budget');
    return { width, height, view: Array.from(view), tangent, ortho: false, clipNear, clipFar };
  }

  function perspectiveCamera(camera, placement) {
    camera = perspective(camera);
    if (placement === undefined) return camera;
    const { position = [0, 0, 0], matrix = [1,0,0,0,1,0,0,0,1] } = placement;
    if (!vector(position) || !list(matrix) || matrix.length !== 9 || !Array.from(matrix).every(Number.isFinite))
      fail('part placement needs a position and a rigid 3×3 matrix');
    const v=checked(I.place(pose(camera.view),point(position),axes(matrix)));
    const [a,b,c]=[v.axes.x,v.axes.y,v.axes.z].map(unpackPoint);
    return perspective({...camera,view:[a[0],b[0],c[0],0,a[1],b[1],c[1],0,a[2],b[2],c[2],0,...unpackPoint(I.viewOffset(v)),1]});
  }

  function depthSettings(camera, { occluderDepth, depthBias = 0 } = {}) {
    if (!Number.isFinite(depthBias) || depthBias < 0 || depthBias > camera.clipFar ||
        occluderDepth !== undefined && (!list(occluderDepth) ||
          occluderDepth.length !== camera.width * camera.height ||
          !Array.from(occluderDepth).every(n => n === null || n === Infinity || Number.isFinite(n) && n > 0)))
      fail('occluder depth needs one positive axial depth or null per native pixel and a nonnegative bias');
    return { occluderDepth, depthBias };
  }

  function prepareOpenings(openings, camera) {
    if (!Array.isArray(openings) || openings.length > 32) fail('use up to 32 opening witnesses per view');
    const seen = new Set();
    const rows = Array.from(openings, ({ id, rect } = {}) => {
      const [x, y, w, h] = Array.isArray(rect) ? rect : [];
      if (!name(id) || seen.has(id) || rect?.length !== 4 || !integer(x, 0, camera.width - 1) ||
          !integer(y, 0, camera.height - 1) || !integer(w, 1, camera.width - x) || !integer(h, 1, camera.height - y))
        fail('opening witnesses need unique IDs and pixel rectangles inside the camera viewport');
      seen.add(id);
      return { id, rect: [x, y, w, h] };
    });
    const rects=rows.map(({rect:[x,y,w,h]})=>({x,y,w,h}));
    return {openings:rows,rects};
  }

  const bytes=a=>Uint8Array.from(a);
  const typed=image=>Object.fromEntries(Object.entries(image).filter(([,a])=>a.length).map(([k,a])=>[k,bytes(a)]));
  const budgetError='perspective traversal budget exceeded; reduce the view grid or voxel resolution';
  const zero=point([0,0,0]);
  const ortho=c=>({w:c.width,h:c.height,target:c.target?point(c.target):zero,scale:c.scale??0,yaw:c.yaw??0,pitch:c.pitch??0});
  const lens=(c,depth)=>({pose:depth?pose(c.view):{axes:{x:zero,y:zero,z:zero},offset:zero},
    w:c.width,h:c.height,tangent:depth?c.tangent:0,near:depth?c.clipNear:0,far:depth?c.clipFar:0,bias:depth?.depthBias??0,
    depth:Array.from(depth?.occluderDepth??[],d=>d==null||d===Infinity?0:d)});
  const none={requested:[],forbidden:[]};
  function observe(shape,camera,options){
    const {grid,mask}=unpack(shape);
    camera=perspective(camera);
    const result=I.observe(gridABI(grid),mask,lens(camera,depthSettings(camera,options)),
      {clear:[],target:[],votes:none},64e6);
    if(result.used>64e6)fail(budgetError);
    return typed(result.image);
  }
  function silhouette(shape,camera,options){
    if(camera?.view!==undefined)return observe(shape,camera,options).mask;
    const {grid,mask}=unpack(shape);
    return bytes(I.project(gridABI(grid),mask,ortho(checkCamera(camera)),[],none).image.mask);
  }
  function fit(prior,edits,{maxGrowth=4,review=false}={}){
    if(!Array.isArray(edits)||!integer(edits.length,2,maxViews)||!integer(maxGrowth,0,32))
      fail('use 2–12 views and a growth limit of 0–32 voxels');
    const {grid,mask}=unpack(prior);
    const ids=new Set(),slots=new Map();
    const slot=({id})=>{
      if(!slots.has(id))slots.set(id,slots.size);
      return slots.get(id);
    };
    const views=Array.from(edits,({camera,mask:target,id,occluderDepth,depthBias,openings}={},i)=>{
      const native=camera?.view!==undefined;
      if(native)id??='view-'+(i+1);
      if(id!==undefined&&(!name(id)||ids.has(id)))fail('view IDs must be unique');
      ids.add(id);
      if(!viewport(camera)||!list(target)||target.length!==camera.width*camera.height||
          Array.from(target).some(n=>n!==0&&n!==1))fail('each edit needs a matching binary mask');
      const view={id,camera,target:Array.from(target)};
      if(native){
        view.camera=perspective(camera);
        view.depth=depthSettings(camera,{occluderDepth,depthBias});
        Object.assign(view,prepareOpenings(openings??[],camera));
      }else{
        if(occluderDepth!==undefined||depthBias!==undefined||openings!==undefined)
          fail('occluders and opening witnesses need a native perspective camera grid');
        checkCamera(camera);
      }
      return view;
    });
    const shots=views.map(v=>({native:!!v.depth,target:v.target,ortho:ortho(v.camera),
      lens:lens(v.camera,v.depth),rects:v.rects??[],keys:v.openings?.map(slot)??[]}));
    const fit=I.fit(gridABI(grid),mask,shots,maxGrowth,slots.size,!!review);
    if(fit.error)fail([null,budgetError,
      'at least two views must differ by ten degrees, excluding opposite silhouettes',
      'edits leave no supported source voxels; check their alignment or use a closer prior'][fit.error]);
    const images=[];
    const reports=fit.views.map(({before,after,stats,checks,disagreement,clear},i)=>{
      const {id,camera:{width,height},openings}=views[i];
      if(review)images.push({id,width,height,before:bytes(before),...typed(after),disagreement:bytes(disagreement),
        ...(openings&&{protectedOpening:bytes(clear)})});
      const {occludedPixels,occludedRequests,...counts}=stats;
      const rows=openings?.map((opening,j)=>({...opening,...checks[j]}));
      return {...(id&&{id}),...counts,...(rows&&{occludedPixels,occludedRequests,openings:rows})};
    });
    const {retained,removed,added,runs}=fit;
    const names=[...slots.keys()];
    const openings=fit.shared.map((row,i)=>({id:names[i],ready:row.ready,
      views:row.views.map(({view,opening})=>({view:reports[view].id,...reports[view].openings[opening]}))}));
    return {shape:shapeOf(grid,runs),report:{retained,removed,added,views:reports,...(fit.native&&{openings})},
      ...(review&&{review:images})};
  }
  function proxy(shape,options){
    const {grid:{min,dims,cell},mask}=unpack(shape);
    return load('KIT.voxelSurface.fromMask')(bytes(mask),{min:[0,0,0],dims,size:[cell,cell,cell],origin:min,
      orientation:[0,0,0]},{mode:'slabs',...options});
  }
  return {fromSdf,camera,perspectiveCamera,observe,silhouette,fit,proxy};
}
