import {point,xyz,axes,rows,bounds,box as packBox} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const unpack=v=>xyz(v).map(numberValue);
export function shapes(I){
  const far=1e9;
  function all(){return {sd:()=>I.allDistance(),c:[0,0,0],reach:far};}
  function sphere(c,r){
    const s={c,r,sd:(x,y,z)=>numberValue(I.sphere(x,y,z,Array.from(s.c),s.r)),get reach(){return s.r;}};
    return s;
  }
  function box(c,h,rd){
    const s={c,h,rd:rd||0,sd:(x,y,z)=>numberValue(I.box(x,y,z,Array.from(s.c),Array.from(s.h),s.rd)),
      get reach(){return numberValue(I.magnitude(point(s.h)));}};
    return s;
  }
  function capsule(a,b,r){
    const s={a,b,r,get c(){return unpack(I.center(point(s.a),point(s.b)));},
      sd:(x,y,z)=>numberValue(I.capsule({x,y,z},point(s.a),point(s.b),s.r)),
      get reach(){return numberValue(I.reach(point(s.a),point(s.b),s.r));}};
    return s;
  }
  function plane(n,d){
    const s={n:unpack(I.unit(point(n))),d,c:[0,0,0],reach:far,
      sd:(x,y,z)=>numberValue(I.plane(x,y,z,Array.from(s.n),s.d))};
    return s;
  }
  function cone(apex,axis,ang){
    const s={c:apex,axis:unpack(I.unit(point(axis))),ang,reach:far,
      sd:(x,y,z)=>numberValue(I.cone({x,y,z},point(s.c),point(s.axis),s.ang))};
    return s;
  }
  return {all,sphere,box,capsule,plane,cone};
}

export function pieces(I,load,faces){
  const EPS=1e-7,convexParts=new WeakSet();
  const vector=p=>Array.isArray(p)&&p.length===3&&p.every(Number.isFinite);
  const builder=()=>load('KIT.procedural.geometry.builder')();
  const packPlanes=planes=>planes.map(p=>({normal:point(p.normal),offset:p.offset}));
  function convex(vertices,polygons,meta={}){
    if(!Array.isArray(vertices)||vertices.length<4||vertices.length>256||!vertices.every(vector)||
      !Array.isArray(polygons)||polygons.length<4)throw Error('Construction pieces need finite convex vertices and faces');
    const info=Object.assign({owner:'',key:'body',material:'default'},meta);
    const invalid=polygons.findIndex(ids=>!Array.isArray(ids)||ids.length<3||
      ids.some(i=>!Number.isInteger(i)||i<0||i>=vertices.length));
    const result=I.convex(vertices.map(point),invalid<0?polygons:polygons.slice(0,invalid));
    for(const face of result.shell){
      if(face.error===1)throw Error('Degenerate construction face');
      if(face.error===2)throw Error('Construction faces must enclose a convex volume');
    }
    if(invalid>=0)throw Error('Invalid construction face');
    if(!result.valid)throw Error('Construction pieces need nonzero enclosed volume');
    const planes=result.planes.map(p=>({normal:unpack(p.normal),offset:numberValue(p.offset)}));
    let mesh;
    function meshOf(){
      if(mesh)return mesh;
      const out=builder(),tag={owner:info.owner,surface:info.key,material:info.material};
      for(const row of I.mesh(result.shell))out.triangle(...row.points.map(unpack),tag,row.uv);
      return mesh=out.finish();
    }
    const distance=p=>numberValue(I.field(packPlanes(planes),point(p)));
    const contains=(p,tolerance=.002)=>distance(p)<-tolerance;
    function intersections(origin,dir,max=10000){
      return I.clip(packPlanes(planes),point(origin),point(dir),max).map(h=>({
        distance:h.t,n:planes[h.i].normal,p:unpack(h.pt),part:info.key,material:info.material}));
    }
    function sample(spacing,emit){
      if(!Number.isFinite(spacing)||spacing<=0||typeof emit!=='function')
        throw Error('Construction sampling needs positive spacing and a callback');
      const {positions}=meshOf();
      for(let i=0;i<positions.length;i+=9){
        const plan=I.samplePlan([0,3,6].map(j=>point(positions.slice(i+j,i+j+3))),spacing);
        for(let k=0;k<=plan.rows;k++)for(const p of I.sampleRow(plan,spacing,k))emit(unpack(p));
      }
    }
    const part=Object.assign({},info,{bounds:bounds(result.bounds),planes,distance,contains,intersections,sample});
    Object.defineProperty(part,'mesh',{enumerable:true,get:meshOf});
    convexParts.add(part);
    return Object.freeze(part);
  }
  function box(center,half,frame,meta){
    if(!vector(center)||!vector(half)||half.some(v=>v<=0)||!Array.isArray(frame)||frame.length!==9||
        !frame.every(Number.isFinite)||Math.abs(I.determinant(axes(frame)))<EPS)
      throw Error('Boxes need positive dimensions and a nonsingular frame');
    return convex(I.corners(point(center),point(half),axes(frame)).map(unpack),faces,meta);
  }
  const span=(spec,meta)=>box(unpack(spec.o),unpack(spec.h),rows(spec.axes).map(numberValue),meta);
  function beam(a,b,width,depth,meta){
    if(!vector(a)||!vector(b)||I.distance(point(a),point(b))<EPS||![width,depth].every(v=>Number.isFinite(v)&&v>0))
      throw Error('Beams need distinct finite ends and positive dimensions');
    return span(I.beam(point(a),point(b),width,depth),meta);
  }
  function uprightSpan(a,b,{width,height,up=[0,1,0],extension=0}={},meta){
    if(!vector(a)||!vector(b)||!vector(up)||I.magnitude(point(up))<EPS||
      ![width,height].every(v=>Number.isFinite(v)&&v>0)||!Number.isFinite(extension)||extension<0)
      throw Error('An upright span needs finite endpoints, positive dimensions and nonnegative extension');
    const spec=I.upright(point(a),point(b),width,height,point(up),extension);
    if(spec.run<EPS)throw Error('An upright span needs a nonzero run across its up axis');
    return span(spec,meta);
  }
  function tube(a,b,radius,meta={},sides=8){
    if(!vector(a)||!vector(b)||I.distance(point(a),point(b))<EPS||!Number.isFinite(radius)||radius<=0||
        !Number.isInteger(sides)||sides<3||sides>32)
      throw Error('Tubes need distinct finite ends, a positive radius and 3..32 sides');
    const t=I.tube(point(a),point(b),radius,sides);
    return convex(t.ps.map(unpack),t.fs,meta);
  }
  const asPoint=point,boundsOf=ps=>bounds(I.envelope(ps.map(point)));
  const bucket=(pt,delta,cell)=>xyz(I.bucket(point(pt),delta,cell));
  const A={spatial:Object.fromEntries(['contains','overlap','rayBox'].map(k=>[k,(...args)=>load('KIT.procedural.spatial.'+k)(...args)]))};
  function union(pieces) {
    if (!Array.isArray(pieces) || !pieces.length) throw new Error('A construction union needs pieces');
    const bounds = boundsOf(pieces.flatMap(p => [p.bounds.min, p.bounds.max]));
    const order = new Map(pieces.map((part,i) => [part.key,i]));
    if (order.size !== pieces.length)
      throw new Error('Construction unions need unique piece keys');
    const cell = I.cell(packBox(bounds)),
      grid = new Map(),
      large = [];
    let assignments = 0;
    const key = (x, y, z) => x + '/' + y + '/' + z;
    for (const part of pieces) {
      const lo = bucket(part.bounds.min,-EPS,cell),
        hi = bucket(part.bounds.max,EPS,cell),
        count = (hi[0] - lo[0] + 1) * (hi[1] - lo[1] + 1) * (hi[2] - lo[2] + 1);
      if (count > 4096 || assignments + count > 100000) {
        large.push(part);
        continue;
      }
      assignments += count;
      for (let x = lo[0]; x <= hi[0]; x++)
        for (let y = lo[1]; y <= hi[1]; y++)
          for (let z = lo[2]; z <= hi[2]; z++) {
            const k = key(x, y, z);
            if (!grid.has(k)) grid.set(k, []);
            grid.get(k).push(part);
          }
    }
    function hidden(exclude, point, tolerance = 0.002) {
      const candidates = grid.get(key(...bucket(point,0,cell)));
      if (candidates) for (const p of candidates)
        if (p.key !== exclude && A.spatial.contains(p.bounds, point) &&
            (p.contains ? p.contains(point, tolerance) : p.distance(point) < -tolerance)) return true;
      for (const p of large)
        if (p.key !== exclude && A.spatial.contains(p.bounds, point) &&
            (p.contains ? p.contains(point, tolerance) : p.distance(point) < -tolerance)) return true;
      return false;
    }
    function nearby(min, max) {
      const lo=bucket(min,-EPS,cell),hi=bucket(max,EPS,cell),
        cells=(hi[0]-lo[0]+1)*(hi[1]-lo[1]+1)*(hi[2]-lo[2]+1);
      if(cells>=pieces.length)return pieces;
      const candidates=new Set(large);
      for(let x=lo[0];x<=hi[0];x++)for(let y=lo[1];y<=hi[1];y++)for(let z=lo[2];z<=hi[2];z++){
        const bucket=grid.get(key(x,y,z));
        if(bucket)for(const part of bucket)candidates.add(part);
      }
      return candidates;
    }
    function clearanceWithin(point,reach){
      if(!vector(point)||!Number.isFinite(reach)||reach<0)
        throw new Error('Clearance needs a finite point and nonnegative reach');
      const min=point.map(v=>v-reach),max=point.map(v=>v+reach);
      let result=Infinity;
      for(const part of nearby(min,max)){
        const b=part.bounds;
        const gap=I.gap(packBox(b),asPoint(point));
        if(gap>reach)continue;
        const d=part.distance(point);
        result=Math.min(result,gap?Math.max(d,gap):d);
      }
      return result;
    }
    function faceOcclusion(exclude,points,tolerance=.002){
      if(!Array.isArray(points)||points.length<3||!points.every(vector)||!Number.isFinite(tolerance)||tolerance<0)
        throw new Error('Face occlusion needs finite corners and nonnegative depth');
      const region=boundsOf(points),candidates=[];
      for(const part of nearby(region.min,region.max)){
        if(part.key===exclude||!A.spatial.overlap(part.bounds,region))continue;
        // Every point on the face stays outside this plane if all its
        // corners do. Account for the tolerance used by the point query.
        if(convexParts.has(part)&&I.occlusion(packPlanes(part.planes),points.map(point),tolerance))continue;
        candidates.push(part);
      }
      if(!candidates.length)return null;
      return point=>{
        for(const part of candidates)if(A.spatial.contains(part.bounds,point)&&
          (part.contains?part.contains(point,tolerance):part.distance(point)<-tolerance))return true;
        return false;
      };
    }
    function raycast(origin,direction,max=10000){
      if(!vector(origin)||!vector(direction)||I.magnitude(point(direction))<EPS||!Number.isFinite(max)||max<=0)
        throw new Error('Construction rays need finite vectors and positive reach');
      const dir=unpack(I.unit(point(direction))),end=unpack(I.mad(point(origin),point(dir),max)),hits=[];
      const region=boundsOf([origin,end]);
      for(const part of nearby(region.min,region.max)){
        if(A.spatial.rayBox(part.bounds,origin,dir,max)!==null)hits.push(...part.intersections(origin,dir,max));
      }
      hits.sort((a,b)=>a.distance-b.distance||order.get(a.part)-order.get(b.part));
      return hits.find(hit=>!hidden(hit.part,hit.p,EPS*10))||null;
    }
    // Project a bounded strip of convex material onto the segment's 0..1
    // domain. Clipping in two coordinates detects gaps between sample points.
    function projectedIntervals(a,b,direction,{outward,inward}={}){
      if(!vector(a)||!vector(b)||!vector(direction)||I.magnitude(point(direction))<EPS||
         ![outward,inward].every(value=>Number.isFinite(value)&&value>=0))
        throw new Error('Projected intervals need finite endpoints, a direction and nonnegative reaches');
      const n=I.unit(point(direction)),intervals=[];
      const region=boundsOf([a,b].flatMap(v=>[-inward,outward].map(k=>unpack(I.mad(point(v),n,k)))));
      for(const part of nearby(region.min,region.max)){
        if(!A.spatial.overlap(part.bounds,region))continue;
        const {x,y}=I.interval(packPlanes(part.planes),point(a),point(b),n,-inward,outward);
        if(x<=y)intervals.push([x,y]);
      }
      intervals.sort((a,b)=>a[0]-b[0]||a[1]-b[1]);
      const merged=[];
      for(const [start,end] of intervals){
        const last=merged.at(-1);
        if(last&&start<=last[1]+EPS)last[1]=Math.max(last[1],end);
        else merged.push([start,end]);
      }
      return merged;
    }
    return {
      bounds,
      hidden,
      faceOcclusion,
      clearanceWithin,
      contains(point, tolerance = 0.002) {
        if (!vector(point) || !Number.isFinite(tolerance) || tolerance < 0)
          throw new Error('Containment needs a finite point and nonnegative depth');
        return hidden(null, point, tolerance);
      },
      distance(point) {
        let d = Infinity;
        for (const part of pieces) {
          if (d < 0 && !A.spatial.contains(part.bounds, point)) continue;
          d = Math.min(d, part.distance(point));
        }
        return d;
      },
      raycast,
      projectedIntervals,
      mesh() {
        const out = builder();
        for (const p of pieces) out.append(p.mesh);
        return out.finish();
      }
    };
  }
  return {box,beam,convex,uprightSpan,tube,union};
}
