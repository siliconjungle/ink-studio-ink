module StudioSceneGraph;
import "rig.ink" as r;
import "geometry_mesh.ink" as mesh;
import "geometry_grid.ink" as grid;
import "noise.ink" as noise;
import "portscene_raised.ink" as predicates;
import "portscene_sdf.ink" as sdf;
import "portscene_volume.ink" as rasterVolume;
import "portscene_density.ink" as density;
import "geometry_math.ink" as geo;
import "geometry_profile.ink" as profile;
import "geometry_planes.ink" as planes;
import "js_math.ink" as math;

pub fn remeshCounts(cells:u32,positions:u32,indices:u32)->density.Work {
    return density.remeshCounts(cells,positions,indices);
}
pub fn volumeMesh(g:rasterVolume.Grid)->rasterVolume.VolumeMesh {return rasterVolume.build(g);}
pub fn volumeBytes(rgb:r.Point)->r.Point {return rasterVolume.bytes(rgb);}
pub fn sdfPrimitive(kind:String,d:r.Point,rounding:f64)->sdf.Plan { return sdf.primitive(kind,d,rounding); }
pub fn sdfTransform(plan:sdf.Plan,pose:r.Transform)->sdf.Plan { return sdf.transform(plan,pose); }
pub fn sdfBound(plan:sdf.Plan)->sdf.Plan { return sdf.bound(plan); }
pub fn sdfTag(plan:sdf.Plan,paint:sdf.Paint)->sdf.Plan { return sdf.tag(plan,paint); }
pub fn sdfCombine(plans:List<sdf.Plan>,kind:String)->sdf.Plan { return sdf.combine(plans,kind); }
pub fn sdfEvaluate(plan:sdf.Plan,p:r.Point)->sdf.Hit { return sdf.evaluate(plan,p); }
pub fn sdfCatalog(labels:List<String>,fallback:String)->List<String> { return sdf.catalog(labels,fallback); }
pub fn sdfCharge(remaining:f64,work:f64)->f64 { return remaining-work; }
pub fn sceneLayers(definition:List<u32>,parameters:List<u32>,seed:u32,time:u32)->predicates.Layers {
    return predicates.sceneLayers(definition,parameters,seed,time);
}
pub fn knitCourse(row:f64,columns:u32,loop:List<r.Point>)->List<r.Point> {
    var knots:Buffer<r.Point>=Buffer.empty();
    for i in profile.indices(columns) {
        for v in loop {knots=knots.push(r.point(f64_from_u32(i)+v.x,row+v.y,v.z));}
    }
    return knots.push(r.point(f64_from_u32(columns),row+0.05f64,0f64)).freeze();
}
pub fn knitPoints(path:List<List<f64>>,columns:f64,rows:f64,radius:f64)->List<List<f64>> {
    return path.map(fn(p)=>predicates.knitPoint(p,columns,rows,radius));
}
pub fn station(u:f64,v:f64,w:f64,h:f64)->r.Point {return r.point((u-0.5f64)*w,(v-0.5f64)*h,0f64);}
pub fn yarnPoint(p:r.Point,n:r.Point,height:f64,lift:f64)->r.Point {return r.add(p,r.scale(n,height+lift));}
pub fn textileUV(i:f64,n:f64)->f64 {return (i+0.5f64)/n;}
pub fn stitchKnots(u:f64,v:f64,dx:f64,dy:f64,columns:f64,rows:f64,length:f64,radius:f64,arch:f64,samples:u32)->List<r.Point> {
    let scale=length/(2f64*math.hypot(dx,dy));
    let du=dx*scale/columns;
    let dv=dy*scale/rows;
    return profile.indices(samples+1).map(fn(i)=>stitchPoint(u,v,du,dv,radius,arch,f64_from_u32(i)/f64_from_u32(samples)));
}
fn stitchPoint(u:f64,v:f64,du:f64,dv:f64,radius:f64,arch:f64,t:f64)->r.Point {
    return r.point(u+du*(2f64*t-1f64),v+dv*(2f64*t-1f64),radius*(0.26f64+arch*geo.sin(r.pi()*t)));
}
pub fn weavePath(path:List<r.Point>,mx:f64,my:f64,width:f64,height:f64,flatness:f64)->List<r.Point> {
    return path.map(fn(p)=>r.point(r.sat((p.x+mx)/width),r.sat((p.y+my)/height),p.z*flatness));
}

pub fn facing2(a:List<f64>,b:List<f64>,c:List<f64>)->f64 {
    return predicates.orient(a,b,c);
}
pub fn incircle(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->f64 {
    return predicates.circle(a,b,c,d);
}
pub fn mean3(a:f64,b:f64,c:f64)->f64 { return (a+b+c)/3f64; }
pub fn voxelTriangles(count:u32)->List<List<u32>> {
    var out:Buffer<List<u32>>=Buffer.empty();
    for i in profile.indices(count) {
        let n=i*4;
        out=out.push([n,n+1,n+2]).push([n,n+2,n+3]);
    }
    return out.freeze();
}
pub fn occupancy(samples:List<f64>,iso:f64)->List<u32> {
    return samples.map(fn(d)=>if d<=iso {1} else {0});
}
pub fn blockFace(index:f64)->f64 {return floor(index/2f64);}
pub fn packedBytes(rgb:r.Point)->f64 {return rgb.x*65536f64+rgb.y*256f64+rgb.z;}
pub fn paperBackground(rgb:r.Point)->f64 {return floor(rgb.x)*65536f64+floor(rgb.y)*256f64+rgb.z;}
pub fn reliefCount(lo:f64,hi:f64,cell:f64)->f64 {return 0f64-floor(0f64-(hi-lo+2f64*cell)/cell);}
pub fn reliefLevel(level:f64,distance:f64)->f64 {return level-(-distance);}
pub fn sheetTriangles(total:f64,count:f64,cap:f64,solid:Bool)->f64 {
    if solid {return total+(cap*2f64+count*2f64);}
    return total+cap;
}
record Ring { points:List<profile.UV>,area:f64,valid:Bool, }
fn close2(a:profile.UV,b:profile.UV)->Bool {return math.hypot(a.x-b.x,a.y-b.y)<1e-9f64;}
pub fn ringData(points:List<profile.UV>,size:u32)->Ring {
    let zero=profile.uv(0f64,0f64);
    let count=if close2(points.at_or(0,zero),points.at_or(size-1,zero)) {size-1} else {size};
    var out:Buffer<profile.UV>=Buffer.empty();
    var sum:f64=0f64;
    var valid:Bool=count>=3;
    for i in profile.indices(count) {
        let a=points.at_or(i,zero);
        let b=points.at_or(rem_or(i+1,count,0),zero);
        valid=valid && !close2(a,b);
        sum=sum+a.x*b.y-a.y*b.x;
        out=out.push(a);
    }
    return Ring{points:out.freeze(),valid:valid && geo.abs(sum/2f64)>=1e-9f64,area:sum/2f64};
}
fn inRing(points:List<profile.UV>,p:profile.UV)->Bool {
    let first=points.at_or(0,p);
    var last:profile.UV=first;
    var hit:Bool=false;
    for a in points {
        if crosses(p.x,p.y,a.x,a.y,last.x,last.y) {hit= !hit;}
        last=a;
    }
    return hit!=crosses(p.x,p.y,first.x,first.y,last.x,last.y);
}
pub fn reverseRings(rings:List<Ring>)->List<Bool> {
    let indexed=rings.map_indexed(fn(i)=>fn(row)=>i);
    var reverse:Buffer<Bool>=Buffer.empty();
    for i in indexed {
        let empty=Ring{points:[],area:0f64,valid:false};
        let ring=rings.at_or(i,empty);
        let p=ring.points.at_or(0,profile.uv(0f64,0f64));
        var ccw:Bool=true;
        for j in indexed {
            if i!=j && inRing(rings.at_or(j,empty).points,p) {ccw= !ccw;}
        }
        reverse=reverse.push((ring.area>0f64)!=ccw);
    }
    return reverse.freeze();
}
pub fn packed(rgb:r.Point)->f64 { return (byte(rgb.x)*256f64+byte(rgb.y))*256f64+byte(rgb.z); }
pub fn colorDistance(a:r.Point,b:r.Point)->f64 {
    let d=r.sub(a,b);
    return r.dot(d,d);
}
pub fn rampSlot(level:f64,count:f64)->f64 {
    return r.min(r.max(floor(level*count),0f64),count-1f64);
}
pub fn facetChannel(a:f64,b:f64,c:f64)->f64 { return (a+b+c)*255f64/3f64; }
pub fn addArea(total:f64,length:f64)->f64 { return total+0.5f64*length; }
record Bake { work:f64, triangles:f64, cells:f64, }
pub fn bakeCost(total:Bake,facets:Bool,indices:f64,area:f64,resolution:f64,cells:f64)->Bake {
    let count=indices/3f64;
    let work=if facets { count } else { area/(0.8f64*(resolution*resolution)) };
    let n=cells+7f64;
    let cost=if facets { 0f64 } else { n*n*n };
    return Bake{work:total.work+work,triangles:total.triangles+count,cells:total.cells+cost};
}
pub fn bakeAllowed(total:Bake)->Bool {
    return total.work<=220000f64 && total.triangles<=180000f64 && total.cells<=12000000f64;
}
pub fn sceneRadius(distance:f64)->f64 { return r.max(0.5f64,distance/2f64); }
pub fn sceneDistance(radius:f64)->f64 { return r.max(1f64,radius*3.65f64); }
// Interleave the authored coverage plane in bounded batches. Channel
// coercion follows Uint8Array assignment at the JavaScript boundary.
pub fn packFrame(rgb:List<u32>,alpha:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for a in alpha {
        out=out.push(rgb.at_or(i,0)).push(rgb.at_or(i+1,0)).push(rgb.at_or(i+2,0)).push(a);
        i=i+3;
    }
    return out.freeze();
}
pub fn crosses(x:f64,y:f64,ax:f64,ay:f64,bx:f64,by:f64)->Bool {
    return (ay>y)!=(by>y) && x<(bx-ax)*(y-ay)/(by-ay)+ax;
}

pub fn seedFor(units:List<u32>,seed:u32)->u32 {
    return foldl(units,seed,fn(c)=>fn(h)=>(h^c)*16777619);
}
pub fn draw(seed:u32,index:u32)->f64 { return noise.fraction(noise.random_word(seed,index)); }
pub fn gridCoordinates(x:u32,y:u32,n:u32)->List<f64> { return grid.coordinates(x,y,0,n); }
pub fn gridTriangles(x:u32,n:u32)->List<u32> { return grid.triangles(x,0,n,false); }
pub fn validFace(ids:List<f64>,size:f64)->Bool {
    return foldl(ids,true,fn(i)=>fn(ok)=>ok && i>=0f64 && i<size && floor(i)==i);
}
pub fn weld(points:List<r.Point>)->mesh.Indexed { return mesh.weld(points); }
pub fn centroid(vertices:List<r.Point>,size:f64)->r.Point {
    return r.scale(foldl(vertices,r.zero(),fn(p)=>fn(sum)=>r.add(sum,p)),1f64/size);
}
pub fn faceCross(a:r.Point,b:r.Point,c:r.Point)->r.Point {
    return r.cross(r.sub(b,a),r.sub(c,a));
}
pub fn outward(n:r.Point,at:r.Point,center:r.Point)->Bool {
    return r.dot(n,r.sub(at,center))>=0f64;
}
pub fn planeOffset(n:r.Point,p:r.Point)->f64 { return r.dot(n,p); }
pub fn scale(v:r.Point,s:f64)->r.Point { return r.scale(v,s); }
pub fn cutCenter(points:List<r.Point>,size:f64)->r.Point {
    return foldl(points,r.zero(),fn(v)=>fn(sum)=>r.add(sum,r.scale(v,1f64/size)));
}
pub fn average(points:List<r.Point>,size:f64)->r.Point {
    return divide(foldl(points,r.zero(),fn(v)=>fn(sum)=>r.add(sum,v)),size);
}
record ClipVertex { p:r.Point, uv:r.Point, n:r.Point, }
record EdgeTest { inside:Bool, crossing:Bool, t:f64, }
pub fn edgeTest(a:r.Point,b:r.Point,n:r.Point,d:f64)->EdgeTest {
    let da=r.dot(n,a)-d;
    let db=r.dot(n,b)-d;
    let inside=da<=1e-7f64;
    let crossing=inside!=(db<=1e-7f64);
    return EdgeTest{inside:inside,crossing:crossing,t:if crossing { r.sat(da/(da-db)) } else { 0f64 }};
}
fn lerp(a:r.Point,b:r.Point,t:f64)->r.Point { return r.add(a,r.scale(r.sub(b,a),t)); }
pub fn cut(a:ClipVertex,b:ClipVertex,t:f64)->ClipVertex {
    return ClipVertex{p:lerp(a.p,b.p,t),uv:lerp(a.uv,b.uv,t),n:lerp(a.n,b.n,t)};
}
pub fn project(p:r.Point,center:r.Point,x:r.Point,y:r.Point)->r.Point {
    let q=r.sub(p,center);
    return r.point(r.dot(q,x),r.dot(q,y),0f64);
}
pub fn cutAxis(n:r.Point)->r.Point {
    let refAxis=if n.x > -0.8f64 && n.x<0.8f64 { r.identity().x } else { r.identity().y };
    return r.cross(refAxis,n);
}

// Attributed meshes use a larger clipping tolerance than bare planar faces.
// Preserve UV seams at corners while sharing geometry's stable angular sort.
record ClipFace { material:u32,vertices:List<ClipVertex>, }
record Clipped { faces:List<ClipFace>,cuts:List<r.Point>, }
record Trimmed { face:ClipFace,cuts:List<r.Point>, }
fn blankCorner()->ClipVertex {return ClipVertex{p:r.zero(),uv:r.zero(),n:r.zero()};}
fn unitDirection(v:r.Point)->r.Point {return normalize(v,magnitude(v));}
fn cornerAt(v:List<ClipVertex>,i:u32)->ClipVertex {return v.at_or(i,blankCorner());}
fn initClip(row:ClipFace,hasNormals:Bool)->ClipFace {
    let v=row.vertices;
    let cross=faceCross(cornerAt(v,0).p,cornerAt(v,1).p,cornerAt(v,2).p);
    if magnitude(cross)<1e-8f64*1e-8f64 {return ClipFace{..row,vertices:[]};}
    if hasNormals {return row;}
    let n=roundedPoint(unitDirection(cross));
    return ClipFace{..row,vertices:v.map(fn(q)=>ClipVertex{..q,n:n})};
}
pub fn clipFaces(rows:List<ClipFace>,hasNormals:Bool)->List<ClipFace> {
    return rows.map(fn(row)=>initClip(row,hasNormals)).filter(fn(row)=>length(row.vertices)>0);
}
fn trimCorners(output:List<ClipVertex>)->List<ClipVertex> {
    var kept:Buffer<ClipVertex>=Buffer.empty();
    var i:u32=0;
    var previous:r.Point=r.zero();
    for v in output {
        if i==0 || magnitude(r.sub(v.p,previous))>1e-7f64 {kept=kept.push(v);}
        previous=v.p;
        i=i+1;
    }
    let points=kept.freeze();
    let n=length(points);
    if n>2 && magnitude(r.sub(cornerAt(points,0).p,cornerAt(points,n-1).p))<1e-7f64 {
        return profile.indices(n-1).map(fn(k)=>cornerAt(points,k));
    }
    return points;
}
fn trimFace(row:ClipFace,n:r.Point,d:f64,closed:Bool)->Trimmed {
    var output:Buffer<ClipVertex>=Buffer.empty();
    var cuts:Buffer<r.Point>=Buffer.empty();
    let count=length(row.vertices);
    for i in profile.indices(count) {
        let a=cornerAt(row.vertices,i);
        let b=cornerAt(row.vertices,rem_or(i+1,count,0));
        let edge=edgeTest(a.p,b.p,n,d);
        if edge.inside {output=output.push(a);}
        if edge.crossing {
            let v=cut(a,b,edge.t);
            output=output.push(ClipVertex{..v,n:unitDirection(v.n)});
            if closed {cuts=cuts.push(v.p);}
        }
    }
    return Trimmed{face:ClipFace{..row,vertices:trimCorners(output.freeze())},cuts:cuts.freeze()};
}
pub fn clipBatch(rows:List<ClipFace>,normal:r.Point,offset:f64,closed:Bool)->Clipped {
    let size=magnitude(normal);
    let n=r.scale(normal,1f64/size);
    var faces:Buffer<ClipFace>=Buffer.empty();
    var cuts:Buffer<r.Point>=Buffer.empty();
    for row in rows {
        let trimmed=trimFace(row,n,offset/size,closed);
        if length(trimmed.face.vertices)>=3 {faces=faces.push(trimmed.face);}
        for p in trimmed.cuts {cuts=cuts.push(p);}
    }
    return Clipped{faces:faces.freeze(),cuts:cuts.freeze()};
}
fn uniqueCuts(points:List<r.Point>)->List<r.Point> {
    var result:Buffer<r.Point>=Buffer.empty();
    var size:u32=0;
    for p in points {
        var found:Bool=false;
        for i in profile.indices(size) {
            if !found && magnitude(r.sub(result.at_or(i,r.zero()),p))<1e-7f64 {found=true;}
        }
        if !found {result=result.push(p);size=size+1;}
    }
    return result.freeze();
}
pub fn clipCap(points:List<r.Point>,normal:r.Point,material:u32)->List<ClipFace> {
    let cuts=uniqueCuts(points);
    if length(cuts)<3 {return [];}
    let n=r.scale(normal,1f64/magnitude(normal));
    let center=cutCenter(cuts,f64_from_u32(length(cuts)));
    let x=unitDirection(cutAxis(n));
    let y=r.cross(n,x);
    let vertices=cuts.map(fn(p)=>ClipVertex{p:p,n:n,uv:project(p,center,x,y)});
    let order=planes.order(vertices.map(fn(v)=>math.atan2(v.uv.y,v.uv.x)));
    return [ClipFace{material:material,vertices:order.map(fn(i)=>cornerAt(vertices,i))}];
}
fn meanCorner(points:List<ClipVertex>)->ClipVertex {
    let size=f64_from_u32(length(points));
    let p=average(points.map(fn(v)=>v.p),size);
    let uv=average(points.map(fn(v)=>v.uv),size);
    let n=unitDirection(average(points.map(fn(v)=>v.n),size));
    return ClipVertex{p:p,uv:uv,n:n};
}
record Triangles { corners:List<ClipVertex>,materials:List<u32>, }
pub fn clipTriangles(faces:List<ClipFace>,closed:Bool)->Triangles {
    var corners:Buffer<ClipVertex>=Buffer.empty();
    var materials:Buffer<u32>=Buffer.empty();
    for face in faces {
        let v=face.vertices;
        let n=length(v);
        let fan=closed && n>3;
        let a=if fan {meanCorner(v)} else {cornerAt(v,0)};
        let count=if fan {n} else {n-2};
        for i in profile.indices(count) {
            let j=if fan {i} else {i+1};
            let b=cornerAt(v,j);
            let c=cornerAt(v,rem_or(j+1,n,0));
            if magnitude(faceCross(a.p,b.p,c.p))>=1e-8f64*1e-8f64 {
                corners=corners.push(a).push(b).push(c);
                materials=materials.push(face.material);
            }
        }
    }
    return Triangles{corners:corners.freeze(),materials:materials.freeze()};
}
record Halfspace {normal:r.Point,offset:f64,}
fn nextPlane(batches:List<List<ClipFace>>,plane:Halfspace,closed:Bool,material:u32)->List<List<ClipFace>> {
    var next:Buffer<List<ClipFace>>=Buffer.empty();
    var cuts:Buffer<r.Point>=Buffer.empty();
    for rows in batches {
        let result=clipBatch(rows,plane.normal,plane.offset,closed);
        if length(result.faces)>0 {next=next.push(result.faces);}
        for p in result.cuts {cuts=cuts.push(p);}
    }
    if closed {
        let cap=clipCap(cuts.freeze(),plane.normal,material);
        if length(cap)>0 {next=next.push(cap);}
    }
    return next.freeze();
}
pub fn clipGeometry(input:List<List<ClipFace>>,halfspaces:List<Halfspace>,closed:Bool,material:u32,hasNormals:Bool)->List<Triangles> {
    let start=input.map(fn(rows)=>clipFaces(rows,hasNormals));
    let faces=foldl(halfspaces,start,fn(plane)=>fn(batches)=>nextPlane(batches,plane,closed,material));
    return faces.map(fn(rows)=>clipTriangles(rows,closed));
}
fn curve(a:f64,b:f64,t:f64)->f64 {
    let s=1f64-t;
    return t*(3f64*s*s*a+3f64*s*t*b+t*t);
}
pub fn bezier(x1:f64,y1:f64,x2:f64,y2:f64,progress:f64)->f64 {
    var t:f64=progress;
    var active:Bool=true;
    var solved:Bool=false;
    for i in 0..8 {
        if active {
            let s=1f64-t;
            let err=curve(x1,x2,t)-progress;
            if err > -1e-4f64 && err<1e-4f64 { solved=true; active=false; }
            else {
                let slope=3f64*(s*s*x1+2f64*s*t*(x2-x1)+t*t*(1f64-x2));
                t=t-err/slope;
                active=t>0f64 && t<1f64;
            }
        }
    }
    if solved { return curve(y1,y2,t); }
    var lo:f64=0f64;
    var hi:f64=1f64;
    for i in 0..24 {
        t=(lo+hi)*0.5f64;
        if curve(x1,x2,t)<progress { lo=t; } else { hi=t; }
    }
    return curve(y1,y2,t);
}
pub fn progress(a:f64,b:f64,t:f64)->f64 { return (t-a)/(b-a); }
pub fn blendKey(a:f64,b:f64,t:f64)->f64 { return (1f64-t)*a+t*b; }
pub fn smoothKey(t:f64)->f64 { return t*t*(3f64-2f64*t); }
pub fn enclosed(vertices:List<r.Point>,face:List<r.Point>,n:r.Point,offset:f64)->Bool {
    let eps=1e-7f64*10f64;
    let inside=foldl(vertices,true,fn(p)=>fn(ok)=>ok && r.dot(n,p)<=offset+eps);
    return inside && foldl(face,true,fn(p)=>fn(ok)=>ok && within(r.dot(n,p)-offset,-eps,eps));
}
pub fn planeInside(n:r.Point,p:r.Point,offset:f64)->Bool { return r.dot(n,p)<offset-1e-7f64; }
fn rotate(axis:r.Point,c:f64,s:f64)->r.Matrix {
    let t=1f64-c;
    let x=axis.x;
    let y=axis.y;
    let z=axis.z;
    return r.axes(r.point(t*x*x+c,t*x*y-s*z,t*x*z+s*y),
        r.point(t*x*y+s*z,t*y*y+c,t*y*z-s*x),r.point(t*x*z-s*y,t*y*z+s*x,t*z*z+c));
}
pub fn rotation(c:r.Point,s:r.Point)->r.Matrix {
    let basis=r.identity();
    let xy=r.multiply(rotate(basis.y,c.y,s.y),rotate(basis.x,c.x,s.x));
    return r.multiply(rotate(basis.z,c.z,s.z),xy);
}
pub fn localAxes(c:r.Point,s:r.Point,size:r.Point)->r.Matrix {
    return r.multiply(rotation(c,s),r.diagonal(size.x,size.y,size.z));
}
pub fn rotationAngles(a:r.Point)->r.Matrix {
    let c=r.point(math.cos(a.x),math.cos(a.y),math.cos(a.z));
    let s=r.point(math.sin(a.x),math.sin(a.y),math.sin(a.z));
    return rotation(c,s);
}
pub fn eulerAxes(a:r.Point,size:r.Point)->r.Matrix {
    return r.multiply(rotationAngles(a),r.diagonal(size.x,size.y,size.z));
}
pub fn fieldOfView(focal:f64,sensor:f64)->f64 {return predicates.fieldOfView(focal,sensor);}
pub fn focalLength(fov:f64,sensor:f64)->f64 {return predicates.focalLength(fov,sensor);}
record Lens { fov:f64,focalLength:f64,sensorHeight:f64, }
pub fn sceneLens(sensor:f64,changeSensor:Bool,fov:f64,hasFov:Bool,focal:f64,hasFocal:Bool)->Lens {
    let resolved=if hasFocal {fieldOfView(focal,sensor)} else {
        if changeSensor && !hasFov {fieldOfView(focalLength(defaultFov(),24f64),sensor)} else {fov}
    };
    return Lens{fov:resolved,sensorHeight:sensor,focalLength:focalLength(resolved,sensor)};
}
fn mappedNormal(m:r.Matrix,n:r.Point)->r.Point {
    if magnitude(n)<=1e-9f64 {return r.zero();}
    let q=r.apply(m,n);
    return normalize(q,magnitude(q));
}
pub fn meshTriples(pose:r.Transform,data:List<f64>,count:u32,normals:Bool)->List<f64> {
    let matrix=if normals {normalMatrix(pose.axes,determinant(pose.axes))} else {pose.axes};
    var out:Buffer<f64>=Buffer.empty();
    for index in profile.indices(count) {
        let i=index*3;
        let p=r.point(data.at_or(i,0f64),data.at_or(i+1,0f64),data.at_or(i+2,0f64));
        let q=if normals {mappedNormal(matrix,p)} else {r.place(pose,p)};
        out=out.push(q.x).push(q.y).push(q.z);
    }
    return out.freeze();
}
pub fn meshFaces(ids:List<u32>,count:u32,det:f64)->List<u32> {
    if det>=0f64 {return ids;}
    var out:Buffer<u32>=Buffer.empty();
    for index in profile.indices(count) {
        let i=index*3;
        out=out.push(ids.at_or(i,0)).push(ids.at_or(i+2,0)).push(ids.at_or(i+1,0));
    }
    return out.freeze();
}
fn product(a:r.Point,b:r.Point)->r.Point { return r.point(a.x*b.x,a.y*b.y,a.z*b.z); }
pub fn facetWorld(axes:r.Matrix,at:r.Point,cell:r.Point,p:r.Point)->r.Point {
    return r.add(at,r.apply(axes,product(p,cell)));
}
pub fn facetLocal(axes:r.Matrix,at:r.Point,cell:r.Point,p:r.Point)->r.Point {
    let q=r.apply(r.transpose(axes),r.sub(p,at));
    return r.point(q.x/cell.x,q.y/cell.y,q.z/cell.z);
}
pub fn facetNormal(axes:r.Matrix,cell:r.Point,n:r.Point)->r.Point {
    return product(r.apply(r.transpose(axes),n),cell);
}

record Facet { id:u32, indices:List<u32>, normal:r.Point, center:r.Point, area:f64, }
pub fn compileFacets(points:List<r.Point>,faces:List<List<u32>>)->List<Facet> {
    var out:Buffer<Facet>=Buffer.empty();
    var id:u32=0;
    for ids in faces {
        let a=points.at_or(ids.at_or(0,0),r.zero());
        let b=points.at_or(ids.at_or(1,0),r.zero());
        let c=points.at_or(ids.at_or(2,0),r.zero());
        let cross=faceCross(a,b,c);
        let length=geo.len(cross);
        if length>1e-12f64 {
            let center=r.scale(r.add(a,r.add(b,c)),1f64/3f64);
            out=out.push(Facet{id:id,indices:ids,center:center,normal:r.scale(cross,1f64/length),area:length/2f64});
        }
        id=id+1;
    }
    return out.freeze();
}
pub fn facetGroup(p:r.Point,quant:f64,spatial:Bool)->r.Point {
    let q=divide(p,quant);
    if spatial {return r.point(floor(q.x),floor(q.y),floor(q.z));}
    return r.point(rounded(q.x),rounded(q.y),rounded(q.z));
}
fn tintChannel(v:f64,gain:f64)->f64 {return r.max(0f64,r.min(255f64,rounded(v*gain)));}
pub fn facetTint(n:r.Point,light:r.Point,ambient:f64,steps:f64,emissive:Bool,variation:f64,hash:u32,rgb:r.Point)->r.Point {
    let dot=r.max(0f64,r.dot(n,light));
    let tone=if steps==1f64 {0.5f64} else {rounded(dot*(steps-1f64))/(steps-1f64)};
    let lighting=if emissive {1f64} else {ambient+(1f64-ambient)*tone};
    let gain=lighting*(1f64-variation+2f64*variation*(f64_from_u32(wrapping_shr(hash,8))/16777215f64));
    return r.point(tintChannel(rgb.x,gain),tintChannel(rgb.y,gain),tintChannel(rgb.z,gain));
}
record PaletteState { ids:Map<u32,u32>, count:u32, slots:Buffer<u32>, first:Buffer<u32>, }
record PaletteEntry { key:u32, index:u32, }
fn assignMaterial(state:PaletteState,item:PaletteEntry)->PaletteState {
    let id=state.ids.get_or(item.key,state.count);
    let slots=state.slots.push(id);
    if id<state.count {return PaletteState{..state,slots:slots};}
    return PaletteState{ids:state.ids.set(item.key,id),count:id+1,slots:slots,first:state.first.push(item.index)};
}
record Palette { slots:List<u32>, first:List<u32>, }
pub fn facetPalette(colors:List<r.Point>)->Palette {
    let items=colors.map_indexed(fn(i)=>fn(c)=>PaletteEntry{index:i,key:geo.unsigned(c.x*65536f64+c.y*256f64+c.z)});
    let init=PaletteState{ids:Map.empty(),count:0,slots:Buffer.empty(),first:Buffer.empty()};
    let p=foldl(items,init,fn(item)=>fn(s)=>assignMaterial(s,item));
    return Palette{slots:p.slots.freeze(),first:p.first.freeze()};
}

record Domain { min:r.Point,max:r.Point, }
pub fn lattice(axes:r.Matrix,origin:r.Point,size:r.Point,lo:r.Point,hi:r.Point)->Domain {
    let first=facetLocal(axes,origin,size,lo);
    var low:r.Point=first;
    var high:r.Point=first;
    for i in 1..8 {
        let p=r.point(if (i&1)==0 {lo.x} else {hi.x},if (i&2)==0 {lo.y} else {hi.y},if (i&4)==0 {lo.z} else {hi.z});
        let q=facetLocal(axes,origin,size,p);
        low=r.point(lower(low.x,q.x),lower(low.y,q.y),lower(low.z,q.z));
        high=r.point(upper(high.x,q.x),upper(high.y,q.y),upper(high.z,q.z));
    }
    return Domain{min:low,max:high};
}
record Volume { min:r.Point,dims:r.Point,cells:f64, }
pub fn volume(domain:Domain)->Volume {
    let a=domain.min;
    let b=domain.max;
    let lo=r.point(floor(a.x),floor(a.y),floor(a.z));
    let dims=r.sub(r.point(0f64-floor(0f64-b.x),0f64-floor(0f64-b.y),0f64-floor(0f64-b.z)),lo);
    return Volume{min:lo,dims:dims,cells:dims.x*dims.y*dims.z};
}
record Site { index:u32, world:r.Point, }
pub fn sites(axes:r.Matrix,origin:r.Point,size:r.Point,volumeInfo:Volume,box:Domain,start:u32,count:u32)->List<Site> {
    let w=geo.unsigned(volumeInfo.dims.x);
    let h=geo.unsigned(volumeInfo.dims.y);
    var out:Buffer<Site>=Buffer.empty();
    for j in profile.indices(count) {
        let i=start+j;
        let row=quot_or(i,w,0);
        let p=r.point(f64_from_u32(rem_or(i,w,0)),f64_from_u32(rem_or(row,h,0)),f64_from_u32(quot_or(row,h,0)));
        let local=r.add(r.add(p,volumeInfo.min),r.point(0.5f64,0.5f64,0.5f64));
        let q=facetWorld(axes,origin,size,local);
        if within(q.x,box.min.x,box.max.x) && within(q.y,box.min.y,box.max.y) && within(q.z,box.min.z,box.max.z) {
            out=out.push(Site{index:i,world:q});
        }
    }
    return out.freeze();
}
pub fn combineFrames(a:r.Transform,b:r.Transform)->r.Transform {
    return r.Transform{axes:r.multiply(a.axes,b.axes),offset:r.place(a,b.offset)};
}
pub fn rasterShape(w:f64,h:f64,channels:f64,size:f64)->Bool {
    return w>0f64 && h>0f64 && w*h<=9007199254740991f64 && channels>=1f64 && channels<=4f64 && w*h*channels==size;
}

pub fn within(n:f64,lo:f64,hi:f64)->Bool { return n>=lo && n<=hi; }
pub fn channel(n:f64)->f64 { return n/255f64; }
pub fn countFor(size:f64,width:f64)->f64 { return size*width; }
pub fn rebase(index:f64,base:f64)->f64 { return index+base; }
pub fn fits(vertices:f64,added:f64,indices:f64,more:f64,materials:f64,extra:f64)->Bool {
    return vertices+added<=250000f64 && indices+more<=1500000f64 && materials+extra<=65535f64;
}
pub fn triangles(total:f64,corners:f64)->f64 { return total+corners-2f64; }
pub fn width(lo:f64,hi:f64)->f64 { return hi-lo; }
pub fn center(lo:f64,hi:f64)->f64 { return (hi+lo)/2f64; }
pub fn lower(a:f64,b:f64)->f64 {
    if a==0f64 && b==0f64 { return -(-a + -b); }
    return r.min(a,b);
}
pub fn upper(a:f64,b:f64)->f64 {
    if a==0f64 && b==0f64 { return a+b; }
    return r.max(a,b);
}
pub fn delta(a:r.Point,b:r.Point)->r.Point { return r.sub(a,b); }
record Plane { n:r.Point,offset:f64, }
record Shell { error:String,corners:List<r.Point>, }
fn badShell(message:String)->Shell {return Shell{error:message,corners:[]};}
fn magnitude(p:r.Point)->f64 {return math.hypot_all([p.x,p.y,p.z]);}
fn roundedPoint(p:r.Point)->r.Point {return r.point(math.fround(p.x),math.fround(p.y),math.fround(p.z));}
record Oriented { face:List<r.Point>,size:u32,n:r.Point,offset:f64,error:String, }
fn orientFace(points:List<r.Point>,ids:List<u32>,center:r.Point)->Oriented {
    var failure:String="";
    let vertices=ids.map(fn(index)=>points.at_or(index,r.zero()));
    let a=vertices.at_or(0,r.zero());
    let cross=faceCross(a,vertices.at_or(1,r.zero()),vertices.at_or(2,r.zero()));
    let size=magnitude(cross);
    if size<1e-7f64 {failure="Degenerate construction face";}
    let normal=normalize(cross,size);
    let flip=!outward(normal,a,center);
    let n=if flip {r.scale(normal,-1f64)} else {normal};
    let zero:u32=0;
    let len=foldl(ids,zero,fn(i)=>fn(total)=>total+1);
    let face=if flip {profile.indices(len).map(fn(i)=>vertices.at_or(len-1-i,r.zero()))} else {vertices};
    let start=face.at_or(0,r.zero());
    let offset=planeOffset(n,start);
    if failure=="" && !enclosed(points,face,n,offset) {failure="Construction faces must enclose a convex volume";}
    return Oriented{face:face,size:len,n:n,offset:offset,error:failure};
}
record Assembly { planes:List<Plane>,unique:u32,corners:Buffer<r.Point>,failure:String, }
fn fan(info:Oriented,buf:Buffer<r.Point>)->Buffer<r.Point> {
    let face=info.face;
    let start=face.at_or(0,r.zero());
    var corners:Buffer<r.Point>=buf;
    for i in profile.indices(info.size-2) {
        let b=face.at_or(i+1,r.zero());
        let c=face.at_or(i+2,r.zero());
        if magnitude(faceCross(start,b,c))>=1e-8f64*1e-8f64 {
            corners=corners.push(roundedPoint(start)).push(roundedPoint(b)).push(roundedPoint(c));
        }
    }
    return corners;
}
fn attach(s:Assembly,info:Oriented)->Assembly {
    if s.failure!="" {return s;}
    if info.error!="" {return Assembly{..s,failure:info.error};}
    let seen=foldl(s.planes,false,fn(p)=>fn(found)=>found || (magnitude(r.sub(p.n,info.n))<1e-7f64 && math.abs(p.offset-info.offset)<1e-7f64));
    let corners=fan(info,s.corners);
    if seen {return Assembly{..s,corners:corners};}
    let plane=Plane{n:info.n,offset:info.offset};
    return Assembly{planes:s.planes.concat([plane]),unique:s.unique+1,corners:corners,failure:""};
}
fn shell(points:List<r.Point>,count:u32,faces:List<List<u32>>)->Shell {
    let center=centroid(points,f64_from_u32(count));
    let initial=Assembly{planes:[],unique:0,corners:Buffer.empty(),failure:""};
    let state=foldl(faces,initial,fn(ids)=>fn(s)=>attach(s,orientFace(points,ids,center)));
    if state.failure!="" {return badShell(state.failure);}
    if state.unique<4 || !foldl(state.planes,true,fn(p)=>fn(ok)=>ok && planeInside(p.n,center,p.offset)) {
        return badShell("Construction pieces need nonzero enclosed volume");
    }
    return Shell{error:"",corners:state.corners.freeze()};
}
pub fn boxShell(center:r.Point,half:r.Point)->Shell {
    var vertices:Buffer<r.Point>=Buffer.empty();
    for z in [-1f64,1f64] {
        vertices=vertices.push(boxCorner(center,half,-1f64,-1f64,z)).push(boxCorner(center,half,1f64,-1f64,z))
            .push(boxCorner(center,half,1f64,1f64,z)).push(boxCorner(center,half,-1f64,1f64,z));
    }
    return shell(vertices.freeze(),8,[[0,3,2,1],[4,5,6,7],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7]]);
}
pub fn tubeShell(start:r.Point,end:r.Point,radius:f64,sides:u32)->Shell {
    let direction=r.sub(end,start);
    let axis=normalize(direction,magnitude(direction));
    let t=tangent(axis);
    let x=normalize(t,magnitude(t));
    let y=perpendicular(axis,x);
    let ids=profile.indices(sides);
    var vertices:Buffer<r.Point>=Buffer.empty();
    for p in [start,end] {
        for i in ids {
            let a=angle(f64_from_u32(i),f64_from_u32(sides));
            vertices=vertices.push(ring(p,x,y,radius,geo.cos(a),geo.sin(a)));
        }
    }
    var polygons:Buffer<List<u32>>=Buffer.empty();
    polygons=polygons.push(ids).push(ids.map(fn(i)=>i+sides));
    for i in ids {
        let j=if i+1==sides {0} else {i+1};
        polygons=polygons.push([i,j,j+sides,i+sides]);
    }
    return shell(vertices.freeze(),sides*2,polygons.freeze());
}
pub fn boxCorner(center:r.Point,half:r.Point,x:f64,y:f64,z:f64)->r.Point {
    return r.add(center,r.apply(r.identity(),r.point(x*half.x,y*half.y,z*half.z)));
}
pub fn tangent(axis:r.Point)->r.Point {
    let up=if axis.y > -0.9f64 && axis.y < 0.9f64 { r.point(0f64,1f64,0f64) } else { r.point(1f64,0f64,0f64) };
    return r.cross(up,axis);
}
pub fn perpendicular(a:r.Point,b:r.Point)->r.Point { return r.cross(a,b); }
pub fn angle(i:f64,sides:f64)->f64 { return i*2f64*r.pi()/sides; }
pub fn ring(p:r.Point,x:r.Point,y:r.Point,radius:f64,c:f64,s:f64)->r.Point {
    return r.add(p,r.add(r.scale(x,radius*c),r.scale(y,radius*s)));
}
pub fn defaultFov()->f64 { return 38f64*r.pi()/180f64; }
pub fn lensRatio(sensor:f64,value:f64)->f64 { return sensor/2f64/value; }
pub fn consistent(a:f64,b:f64)->Bool { return a-b<1e-10f64 && b-a<1e-10f64; }
pub fn validFov(f:f64)->Bool { return f>0f64 && f<r.pi(); }
pub fn normalize(v:r.Point,length:f64)->r.Point {
    if length>1e-9f64 { return r.point(v.x/length,v.y/length,v.z/length); }
    return r.point(0f64,1f64,0f64);
}
pub fn determinant(m:r.Matrix)->f64 { return r.dot(m.x,r.cross(m.y,m.z)); }
fn divide(v:r.Point,d:f64)->r.Point { return r.point(v.x/d,v.y/d,v.z/d); }
pub fn normalMatrix(m:r.Matrix,d:f64)->r.Matrix {
    return r.axes(divide(r.cross(m.y,m.z),d),divide(r.cross(m.z,m.x),d),divide(r.cross(m.x,m.y),d));
}
pub fn position(t:r.Transform,p:r.Point)->r.Point { return r.place(t,p); }
pub fn direction(m:r.Matrix,n:r.Point)->r.Point { return r.apply(m,n); }

// The donor search uses a bounded random walk in adjacent grid cells.
// Reject nearly collinear triangles using the relative squared area.
pub fn displacement(a:r.Point,b:r.Point,prev:r.Point,next:r.Point,lo:f64,hi:f64)->f64 {
    let offset=r.sub(next,prev);
    let d=r.dot(offset,offset);
    if d==0f64 || d<lo*lo || d>hi*hi { return 0f64; }
    let u=r.sub(a,next);
    let v=r.sub(b,next);
    let normal=r.cross(u,v);
    if r.dot(normal,normal)<=r.dot(u,u)*r.dot(v,v)*1e-16f64 { return 0f64; }
    return sqrt(d);
}
// Studio maps over Float32Array slices, including for integer grid sites.
pub fn cell(n:f64,size:f64)->f64 { return math.fround(floor(n/size)); }
pub fn pick(start:f64,end:f64,dice:f64)->f64 { return start+floor(dice*(end-start)); }
pub fn attempts(limit:f64,amount:f64,count:f64)->f64 {
    let neg=0f64-amount*count;
    let whole=floor(neg);
    return r.min(limit,0f64-whole);
}
pub fn replaceCandidate(dice:f64,matches:f64)->Bool { return dice*matches<1f64; }

pub fn ordered(a:f64,b:f64)->Bool { return a<b; }
record Copy { ix:u32,iy:u32,iz:u32,position:r.Point, }
pub fn repeats(nx:u32,ny:u32,nz:u32,step:r.Point,center:r.Point)->List<Copy> {
    var result:Buffer<Copy>=Buffer.empty();
    for k in profile.indices(nx*ny*nz) {
        let ix=rem_or(k,nx,0);
        let iy=rem_or(quot_or(k,nx,0),ny,0);
        let iz=quot_or(k,nx*ny,0);
        let x=repeatAxis(f64_from_u32(ix),f64_from_u32(nx),step.x,center.x);
        let y=repeatAxis(f64_from_u32(iy),f64_from_u32(ny),step.y,center.y);
        let z=repeatAxis(f64_from_u32(iz),f64_from_u32(nz),step.z,center.z);
        result=result.push(Copy{ix:ix,iy:iy,iz:iz,position:r.point(x,y,z)});
    }
    return result.freeze();
}
record SliceGrid { dims:r.Point,step:r.Point,origin:r.Point,xAxis:Bool,yAxis:Bool,width:u32, }
pub fn sliceGrid(lo:r.Point,hi:r.Point,w:u32,h:u32,n:u32,axis:String)->SliceGrid {
    let dims=r.point(f64_from_u32(w),f64_from_u32(h),f64_from_u32(n));
    let span=r.sub(hi,lo);
    let a=if axis=="x" {span.z} else {span.x};
    let b=if axis=="y" {span.z} else {span.y};
    let c=if axis=="x" {span.x} else {if axis=="y" {span.y} else {span.z}};
    let step=r.point(a/dims.x,b/dims.y,c/dims.z);
    return SliceGrid{dims:dims,step:step,origin:r.scale(r.add(hi,lo),0.5f64),xAxis:axis=="x",yAxis:axis=="y",width:w};
}
fn sliceSite(g:SliceGrid,i:u32,z:f64)->r.Point {
    let cell=r.point(f64_from_u32(rem_or(i,g.width,0)),f64_from_u32(quot_or(i,g.width,0)),z);
    return slicePoint(cell,g.dims,g.step,g.origin,g.xAxis,g.yAxis);
}
pub fn sliceSites(g:SliceGrid,start:u32,n:u32,z:f64)->List<r.Point> {
    return profile.indices(n).map(fn(i)=>sliceSite(g,start+i,z));
}
record Swatch { id:u32,rgb:r.Point, }
record SliceColor { rgb:r.Point,owner:u32,material:u32, }
record SliceBatch { data:List<f64>,owners:List<u32>,paints:List<u32>,valid:Bool, }
fn labelIndex(labels:List<String>,name:String)->u32 {
    var index:u32=0;
    var result:u32=0;
    for label in labels {
        if label==name {result=index;}
        index=index+1;
    }
    return result;
}
fn slicePaint(hit:sdf.Hit,palette:List<Swatch>,base:r.Point,objects:List<String>,materials:List<String>)->SliceColor {
    let rgb=foldl(palette,base,fn(v)=>fn(color)=>if v.id==hit.paint.pigment {v.rgb} else {color});
    return SliceColor{rgb:rgb,owner:labelIndex(objects,hit.paint.objectId),material:labelIndex(materials,hit.paint.materialId)};
}
// The slice budget (131072 sites) and analytic plan limit (15 work units)
// guarantee this loop stays within both native sampling budgets.
pub fn sliceBatch(plan:sdf.Plan,g:SliceGrid,start:u32,n:u32,z:f64,level:f64,palette:List<Swatch>,base:r.Point,
    objects:List<String>,materials:List<String>)->SliceBatch {
    var data:Buffer<f64>=Buffer.empty();
    var owners:Buffer<u32>=Buffer.empty();
    var paints:Buffer<u32>=Buffer.empty();
    var valid:Bool=true;
    for i in profile.indices(n) {
        let hit=sdf.evaluate(plan,sliceSite(g,start+i,z));
        if !is_finite(hit.value) {valid=false;}
        if hit.value>level {
            data=data.push(0f64).push(0f64).push(0f64).push(0f64);
            owners=owners.push(0);
            paints=paints.push(0);
        } else {
            let item=slicePaint(hit,palette,base,objects,materials);
            data=data.push(byte(item.rgb.x)).push(byte(item.rgb.y)).push(byte(item.rgb.z)).push(255f64);
            owners=owners.push(item.owner);
            paints=paints.push(item.material);
        }
    }
    return SliceBatch{data:data.freeze(),owners:owners.freeze(),paints:paints.freeze(),valid:valid};
}
pub fn repeatAxis(n:f64,count:f64,spacing:f64,center:f64)->f64 {
    return center+(n-(count-1f64)/2f64)*spacing;
}
pub fn reflection(plane:f64)->f64 { return 2f64*plane; }
pub fn slicePoint(p:r.Point,dims:r.Point,step:r.Point,origin:r.Point,xAxis:Bool,yAxis:Bool)->r.Point {
    let x=(p.x+0.5f64-dims.x/2f64)*step.x;
    let y=(dims.y/2f64-p.y-0.5f64)*step.y;
    let z=(p.z+0.5f64-dims.z/2f64)*step.z;
    return orient(x,y,z,origin,xAxis,yAxis);
}
pub fn epsilon(radius:f64,w:f64,h:f64)->f64 {
    return r.min(0.0012f64,radius/r.max(w,h)*0.28f64);
}
pub fn focal(h:f64,tangent:f64,dist:f64)->f64 { return h/(2f64*tangent*dist); }
pub fn advance(distance:f64,sd:f64,eps:f64,stepScale:f64)->f64 {
    return distance+r.max(eps*0.3f64,r.max(sd,-sd)*stepScale);
}
pub fn rayPoint(origin:r.Point,heading:r.Point,at:f64)->r.Point {
    return r.add(origin,r.scale(heading,at));
}
pub fn ambientBin(level:f64,steps:f64)->f64 { return rounded(r.sat(level)*steps); }
pub fn sunFacing(normal:r.Point,heading:r.Point)->f64 { return r.max(0f64,r.dot(normal,heading)); }
record Lighting { heading:r.Point, facing:f64, reach:f64, }
pub fn localLight(normal:r.Point,delta:r.Point,distance:f64,eps:f64,line:Bool,emitter:r.Point,twoSided:Bool)->Lighting {
    let heading=r.scale(delta,1f64/distance);
    let incidence= -r.dot(emitter,heading);
    let orientation=if twoSided { r.max(incidence,-incidence) } else { r.max(0f64,incidence) };
    let cosine=r.dot(normal,heading);
    let facing=if line { cosine } else { cosine*orientation };
    return Lighting { heading:heading, facing:facing, reach:distance-eps*2f64, };
}
pub fn gain(facing:f64,distance:f64,radius:f64,intensity:f64)->f64 {
    let falloff=1f64-distance/radius;
    return facing*(falloff*falloff)*intensity;
}
pub fn shade(level:f64,pigment:f64,steps:f64)->f64 {
    let resolved=if steps>0f64 { rounded(r.sat(level)*steps)/steps } else { r.sat(level) };
    return rounded(255f64*r.sat(pigment*(0.23f64+resolved*1.05f64)));
}
pub fn pixel(x:f64,y:f64,w:f64,h:f64)->f64 { return (h-1f64-y)*w+x; }
pub fn cornerKey(a:f64,b:f64,c:f64,w:f64,h:f64)->f64 {
    return (c*(h+1f64)+b)*(w+1f64)+a;
}
pub fn voxel(p:r.Point,dims:r.Point,step:r.Point,origin:r.Point,xAxis:Bool,yAxis:Bool)->r.Point {
    let v=r.sub(p,r.scale(dims,0.5f64));
    let x=v.x*step.x;
    let y=v.y*step.y;
    let z=v.z*step.z;
    return orient(x,y,z,origin,xAxis,yAxis);
}
fn orient(x:f64,y:f64,z:f64,origin:r.Point,xAxis:Bool,yAxis:Bool)->r.Point {
    if xAxis { return r.add(r.point(z,y,-x),origin); }
    if yAxis { return r.add(r.point(x,z,-y),origin); }
    return r.add(r.point(x,y,z),origin);
}
pub fn ratio(a:f64,b:f64)->f64 { return a/b; }
pub fn textureV(y:f64,h:f64)->f64 { return 1f64-y/h; }
fn rounded(n:f64)->f64 {
    let integral=floor(n);
    if n-integral>=0.5f64 { return integral+1f64; }
    return integral;
}
pub fn byte(n:f64)->f64 { return rounded(n*255f64); }
// A parent index equal to the bone count terminates a chain. Consume each
// chain backwards for parent-first traversal, preserving authored sibling order.
record BoneOrder { seen:Map<u32,u32>,order:List<u32>,valid:Bool, }
fn visitBone(state:BoneOrder,first:u32,parents:List<u32>,ids:List<u32>,n:u32)->BoneOrder {
    if !state.valid || state.seen.get_or(first,0)!=0 {return state;}
    var pending:List<u32>=[];
    var seen:Map<u32,u32>=state.seen;
    var next:u32=first;
    for i in ids {
        if next<n && seen.get_or(next,0)==0 {
            pending=[next].concat(pending);
            seen=seen.set(next,first+1);
            next=parents.at_or(next,n+1);
        }
    }
    let valid=next==n || (next<n && seen.get_or(next,0)!=first+1);
    return BoneOrder{seen:seen,order:state.order.concat(pending),valid:valid};
}
pub fn boneOrder(parents:List<u32>,n:u32)->List<u32> {
    let ids=profile.indices(n);
    let initial=BoneOrder{seen:Map.empty(),order:[],valid:true};
    let result=foldl(ids,initial,fn(i)=>fn(state)=>visitBone(state,i,parents,ids,n));
    return if result.valid {result.order} else {[]};
}
record SpriteGrid {points:List<List<f64>>,triangles:List<u32>,}
pub fn spriteGrid(nx:u32,ny:u32,w:f64,h:f64)->SpriteGrid {
    let n=(nx+1)*(ny+1);
    let uv=gridCoordinates(nx,ny,n);
    let points=profile.indices(n).map(fn(i)=>[math.fround(uv.at_or(2*i,0f64)*w),math.fround(uv.at_or(2*i+1,0f64)*h)]);
    return SpriteGrid{points:points,triangles:gridTriangles(nx,nx*ny)};
}
record Bone { index:u32,u:f64,v:f64,a:f64,b:f64, }
record Weight { index:u32,value:f64, }
record Nearest { a:Weight,b:Weight,c:Weight,d:Weight, }
fn insertBone(row:Nearest,item:Weight)->Nearest {
    if item.value<row.a.value {return Nearest{a:item,b:row.a,c:row.b,d:row.c};}
    if item.value<row.b.value {return Nearest{..row,b:item,c:row.b,d:row.c};}
    if item.value<row.c.value {return Nearest{..row,c:item,d:row.c};}
    if item.value<row.d.value {return Nearest{..row,d:item};}
    return row;
}
pub fn weights(row:List<Weight>)->List<Weight> {
    let total=foldl(row,0f64,fn(item)=>fn(sum)=>sum+item.value);
    var out:Buffer<Weight>=Buffer.empty();
    for item in row {
        if item.value>0f64 {out=out.push(Weight{..item,value:item.value/total});}
    }
    return out.freeze();
}
fn bindPoint(p:List<f64>,bones:List<Bone>,k:u32,s:f64)->List<Weight> {
    let empty=Weight{index:96,value:1e30f64};
    let initial=Nearest{a:empty,b:empty,c:empty,d:empty};
    let x=p.at_or(0,0f64);
    let y=p.at_or(1,0f64);
    let row=foldl(bones,initial,fn(b)=>fn(state)=>insertBone(state,Weight{index:b.index,value:boneDistance(x,y,b.u,b.v,b.a,b.b)}));
    let selected=[row.a,row.b,row.c,row.d];
    var chosen:Buffer<Weight>=Buffer.empty();
    for i in profile.indices(k) {
        let v=selected.at_or(i,empty);
        if v.index<96 {chosen=chosen.push(Weight{..v,value:influence(s,v.value)});}
    }
    return weights(chosen.freeze());
}
pub fn bindPoints(points:List<List<f64>>,bones:List<Bone>,k:u32,s:f64)->List<List<Weight>> {
    return points.map(fn(p)=>bindPoint(p,bones,k,s));
}
pub fn boneDistance(x:f64,y:f64,u:f64,v:f64,a:f64,b:f64)->f64 {
    let dx=a-u;
    let dy=b-v;
    let d=dx*dx+dy*dy;
    let along=if d>0f64 { r.sat(((x-u)*dx+(y-v)*dy)/d) } else { 0f64 };
    let px=x-u-dx*along;
    let py=y-v-dy*along;
    return px*px+py*py;
}
pub fn influence(s:f64,d:f64)->f64 { return 1f64/(s*s+d); }
pub fn offset(t:r.Transform,p:r.Point,translation:r.Point)->r.Point {
    return r.add(translation,r.sub(p,r.place(t,p)));
}
pub fn blend(sum:r.Point,t:r.Transform,p:r.Point,weight:f64)->r.Point {
    return r.add(sum,r.scale(r.place(t,p),weight));
}
record Joint { index:u32,parent:u32,pivot:r.Point,tip:r.Point,translation:r.Point,angle:f64,scale:f64, }
record Placed { frame:r.Transform,pivot:r.Point,tip:r.Point, }
fn jointFrame(j:Joint,parent:r.Transform)->r.Transform {
    let axes=eulerAxes(r.point(0f64,0f64,j.angle),r.point(j.scale,j.scale,1f64));
    let local=r.Transform{axes:axes,offset:r.zero()};
    let pose=r.Transform{..local,offset:offset(local,j.pivot,j.translation)};
    return if j.parent==96 {pose} else {combineFrames(parent,pose)};
}
pub fn placeJoints(joints:List<Joint>)->List<Placed> {
    var frames:Map<u32,r.Transform>=Map.empty();
    var out:Buffer<Placed>=Buffer.empty();
    for j in joints {
        let frame=jointFrame(j,frames.get_or(j.parent,r.Transform{axes:r.identity(),offset:r.zero()}));
        out=out.push(Placed{frame:frame,pivot:r.place(frame,j.pivot),tip:r.place(frame,j.tip)});
        frames=frames.set(j.index,frame);
    }
    return out.freeze();
}
record SkinSite { point:r.Point,weights:List<Weight>, }
fn skinSite(site:SkinSite,frames:List<r.Transform>)->List<f64> {
    let identity=r.Transform{axes:r.identity(),offset:r.zero()};
    let p=foldl(site.weights,r.zero(),fn(w)=>fn(sum)=>blend(sum,frames.at_or(w.index,identity),site.point,w.value));
    return [p.x,p.y];
}
pub fn skinSites(sites:List<SkinSite>,frames:List<r.Transform>)->List<List<f64>> {
    return sites.map(fn(site)=>skinSite(site,frames));
}
pub fn spriteUV(points:List<List<f64>>,width:f64,height:f64)->List<List<f64>> {
    return points.map(fn(p)=>[p.at_or(0,0f64)/width,p.at_or(1,0f64)/height]);
}
pub fn sunDirection(p:r.Point)->r.Point {return normalize(p,magnitude(p));}
record LightDefaults { shape:String,size:List<f64>,point:Bool, }
pub fn lightDefaults(kind:String)->LightDefaults {
    if kind=="point" {return LightDefaults{shape:"line",size:[0.005f64,0.005f64],point:true};}
    return LightDefaults{shape:kind,size:[1f64,0.6f64],point:false};
}
record PoseKey {time:f64,angle:f64,x:f64,y:f64,scale:f64,mode:String,curve:List<f64>,}
record PoseSample {angle:f64,x:f64,y:f64,scale:f64,}
fn principal(a:f64)->f64 {return math.atan2(math.sin(a),math.cos(a));}
// Each of at most 4096 keys adds at most pi radians. Subtract powers
// of two times the period to match the signed JS remainder exactly.
fn signedTurn(angle:f64)->f64 {
    let tau=2f64*r.pi();
    if math.abs(angle)<tau {return angle;}
    var divisor:f64=tau*2048f64;
    var rest:f64=math.abs(angle);
    for i in 0..12 {
        if rest>=divisor {rest=rest-divisor;}
        divisor=divisor*0.5f64;
    }
    return if angle<0f64 {-rest} else {rest};
}
fn keyTime(key:PoseKey)->u64 {return f64_bits(math.abs(key.time));}
pub fn poseKeys(rows:List<PoseKey>,first:PoseKey)->List<PoseKey> {
    // Non-negative finite timestamps have the same order as unsigned bits.
    let times=rows.map(fn(row)=>keyTime(row)).sort();
    var index:Map<u64,PoseKey>=Map.empty();
    for row in rows {index=index.set(keyTime(row),row);}
    var out:Buffer<PoseKey>=Buffer.empty();
    var last:f64= -1f64;
    var angle:f64=0f64;
    var valid:Bool=true;
    for id in times {
        let key=index.get_or(id,first);
        if key.time==last {valid=false;}
        last=key.time;
        angle=angle+principal(principal(key.angle)-signedTurn(angle));
        out=out.push(PoseKey{..key,angle:angle});
    }
    if !valid {return [];}
    return out.freeze();
}
fn easePose(a:PoseKey,t:f64)->f64 {
    let mode=a.mode;
    if mode=="smooth" {return smoothKey(t);}
    if mode=="step" {return if t==1f64 {1f64} else {0f64};}
    if mode=="step-start" {return if t==0f64 {0f64} else {1f64};}
    if mode=="in-sine" {return 1f64-math.cos(t*r.pi()/2f64);}
    if mode=="out-sine" {return math.sin(t*r.pi()/2f64);}
    if mode=="in-out-sine" {return (1f64-math.cos(r.pi()*t))/2f64;}
    if mode=="linear" {return t;}
    let c=a.curve;
    return bezier(c.at_or(0,0f64),c.at_or(1,0f64),c.at_or(2,0f64),c.at_or(3,0f64),t);
}
pub fn poseAt(keys:List<PoseKey>,first:PoseKey,last:u32,time:f64)->PoseSample {
    let t=math.max(first.time,math.min(keys.at_or(last,first).time,time));
    var lo:u32=0;
    var hi:u32=last;
    for i in 0..12 {
        if hi-lo>1 {
            let mid=quot_or(lo+hi,2,0);
            if keys.at_or(mid,first).time<=t {lo=mid;} else {hi=mid;}
        }
    }
    let a=keys.at_or(lo,first);
    let b=keys.at_or(hi,first);
    let u=if t==a.time {0f64} else {if t==b.time {1f64} else {easePose(a,progress(a.time,b.time,t))}};
    let angle=if u==0f64 {a.angle} else {if u==1f64 {b.angle} else {blendKey(a.angle,b.angle,u)}};
    let scale=if u==0f64 {a.scale} else {if u==1f64 {b.scale} else {math.exp(blendKey(math.log(a.scale),math.log(b.scale),u))}};
    return PoseSample{angle:angle,x:blendKey(a.x,b.x,u),y:blendKey(a.y,b.y,u),scale:scale};
}
pub fn poseValid(angle:f64,x:f64,y:f64,scale:f64)->Bool {
    return within(angle,-1e6f64,1e6f64) && within(x,-1e6f64,1e6f64) && within(y,-1e6f64,1e6f64) && within(scale,0.001f64,100f64);
}

// Mesh corner redirection. The explicit replay path and the randomized
// search both evaluate displacements against the unedited index buffer.
record Scramble {points:List<r.Point>,tri:List<u32>,lo:f64,hi:f64,}
record Edit {face:u32,corner:u32,vertex:u32,valid:Bool,}
record Change {face:u32,corner:u32,from:u32,to:u32,displacement:f64,}
record Scrambled {indices:List<u32>,changes:List<Change>,eligibleFaces:u32,attemptedFaces:u32,
    changedFaces:u32,largestDisplacement:f64,error:u32,}
record Chosen {changes:List<Change>,error:u32,}
fn emptyChange()->Change {return Change{face:0,corner:0,from:0,to:0,displacement:0f64};}
fn redirect(s:Scramble,f:u32,k:u32,id:u32)->Change {
    let offset=f*3;
    let prev=s.tri.at_or(offset+k,0);
    let a=s.tri.at_or(offset+rem_or(k+1,3,0),0);
    let b=s.tri.at_or(offset+rem_or(k+2,3,0),0);
    if id==prev || id==a || id==b {return emptyChange();}
    let d=displacement(s.points.at_or(a,r.zero()),s.points.at_or(b,r.zero()),
        s.points.at_or(prev,r.zero()),s.points.at_or(id,r.zero()),s.lo,s.hi);
    return Change{face:f,corner:k,from:prev,to:id,displacement:d};
}
fn replay(s:Scramble,faces:List<u32>,donors:List<u32>,edits:List<Edit>)->Chosen {
    var allowed:Map<u32,Bool>=Map.empty();
    var permitted:Map<u32,Bool>=Map.empty();
    for f in faces {allowed=allowed.set(f,true);}
    for d in donors {permitted=permitted.set(d,true);}
    var error:u32=0;
    var result:Buffer<Change>=Buffer.empty();
    for e in edits {
        if error==0 {
            if !e.valid || !allowed.get_or(e.face,false) || !permitted.get_or(e.vertex,false) {error=1;}
            if error==0 {
                let edit=redirect(s,e.face,e.corner,e.vertex);
                if edit.displacement==0f64 {error=2;}
                allowed=allowed.set(e.face,false);
                result=result.push(edit);
            }
        }
    }
    return Chosen{changes:result.freeze(),error:error};
}
fn seedOrOne(value:u32)->u32 {return if value==0 {1} else {value};}
// Face IDs have at most six decimal digits. Append those digits to the
// seed for "mesh-index:" in the same order as its JS decimal spelling.
fn faceSeed(prefix:u32,face:u32)->u32 {
    var seed:u32=prefix;
    let divisors:List<u32>=[100000,10000,1000,100,10,1];
    for divisor in divisors {
        if face>=divisor || divisor==1 {
            let digit=rem_or(quot_or(face,divisor,0),10,0);
            seed=(seed^(48+digit))*16777619;
        }
    }
    return seedOrOne(seed);
}
fn selectedFaces(faces:List<u32>,n:u32,seed:u32)->List<u32> {
    var rows:Buffer<u32>=buffer(faces);
    var result:Buffer<u32>=Buffer.empty();
    for i in profile.indices(n) {
        rows=rows.swap(i,i+noise.shuffle_index(noise.random_word(seed,i),length(faces)-i));
        result=result.push(rows.at_or(i,0));
    }
    return result.freeze();
}
fn donorCell(p:r.Point,size:f64)->r.Point {
    return r.point(cell(p.x,size),cell(p.y,size),cell(p.z,size));
}
fn adjacentCell(p:r.Point,i:u32)->r.Point {
    return r.point(p.x+f64_from_u32(rem_or(i,3,0))-1f64,
        p.y+f64_from_u32(rem_or(quot_or(i,3,0),3,0))-1f64,p.z+f64_from_u32(quot_or(i,9,0))-1f64);
}
record CellRange {p:r.Point,start:u32,count:u32,}
fn lookupCell(bucket:List<CellRange>,p:r.Point)->CellRange {
    return foldl(bucket,CellRange{p:p,start:0,count:0},fn(row)=>fn(found)=>
        if row.p.x==p.x && row.p.y==p.y && row.p.z==p.z {row} else {found});
}
record Reservoir {best:Change,matches:u32,index:u32,}
fn probeDonors(s:Scramble,face:u32,corner:u32,seed:u32,prior:Reservoir,cellRange:CellRange,ids:List<u32>)->Reservoir {
    if cellRange.count==0 {return prior;}
    let start=noise.shuffle_index(noise.random_word(seed,prior.index),cellRange.count);
    var index:u32=prior.index+1;
    var matches:u32=prior.matches;
    var best:Change=prior.best;
    for i in profile.indices(16) {
        if i<cellRange.count {
            let slot=cellRange.start+rem_or(start+i,cellRange.count,0);
            let edit=redirect(s,face,corner,ids.at_or(slot,0));
            if edit.displacement!=0f64 {
                matches=matches+1;
                if replaceCandidate(draw(seed,index),f64_from_u32(matches)) {best=edit;}
                index=index+1;
            }
        }
    }
    return Reservoir{best:best,matches:matches,index:index};
}
// Group donors by exact cell identity and vertex ID. Sorting a packed pair
// avoids repeated list concatenation for dense cells. Hash collisions share
// only a lookup bucket, never their vertex ranges.
record DonorGrid {table:Map<u64,List<CellRange>>,ids:List<u32>,}
fn donorGrid(s:Scramble,donors:List<u32>)->DonorGrid {
    let cells=mesh.weld(donors.map(fn(i)=>donorCell(s.points.at_or(i,r.zero()),s.hi)));
    let sorted=donors.map_indexed(fn(i)=>fn(id)=>word_widen_u32_to_u64(cells.triangles.at_or(i,0))*4294967296+
        word_widen_u32_to_u64(id)).sort();
    let ids=sorted.map(fn(pair)=>word_narrow_u64_to_u32(pair));
    var table:Map<u64,List<CellRange>>=Map.empty();
    var start:u32=0;
    var end:u32=0;
    for pair in sorted {
        end=end+1;
        let group=wrapping_shr(pair,32);
        if end==length(sorted) || wrapping_shr(sorted.at_or(end,0),32)!=group {
            let p=cells.positions.at_or(word_narrow_u64_to_u32(group),r.zero());
            let key=mesh.key(p);
            let bucket=table.get_or(key,[]);
            table=table.set(key,bucket.concat([CellRange{p:p,start:start,count:end-start}]));
            start=end;
        }
    }
    return DonorGrid{table:table,ids:ids};
}
record Search {gridData:DonorGrid,changes:Buffer<Change>,}
fn searchOne(s:Scramble,face:u32,prefix:u32,search:Search)->Search {
    let probes=profile.indices(81);
    let seed=faceSeed(prefix,face);
    let first=noise.shuffle_index(noise.random_word(seed,0),3);
    var state:Reservoir=Reservoir{best:emptyChange(),matches:0,index:1};
    var complete:Bool=false;
    var center:r.Point=r.zero();
    for i in probes {
        if !complete {
            let corner=rem_or(first+quot_or(i,27,0),3,0);
            let slot=rem_or(i,27,0);
            if slot==0 {
                let from=s.tri.at_or(face*3+corner,0);
                center=donorCell(s.points.at_or(from,r.zero()),s.hi);
            }
            let p=adjacentCell(center,slot);
            let row=lookupCell(search.gridData.table.get_or(mesh.key(p),[]),p);
            state=probeDonors(s,face,corner,seed,state,row,search.gridData.ids);
            if slot==26 && state.matches>0 {complete=true;}
        }
    }
    if complete {return Search{..search,changes:search.changes.push(state.best)};}
    return search;
}
fn randomEdits(s:Scramble,faces:List<u32>,donors:List<u32>,prefix:u32)->Chosen {
    let initial=Search{gridData:donorGrid(s,donors),changes:Buffer.empty()};
    let result=foldl(faces,initial,fn(face)=>fn(search)=>searchOne(s,face,prefix,search));
    return Chosen{changes:result.changes.freeze(),error:0};
}
fn applyEdits(s:Scramble,chosen:Chosen,eligible:u32,total:u32)->Scrambled {
    let ids=chosen.changes.map(fn(c)=>c.face).sort();
    var rows:Map<u32,Change>=Map.empty();
    var indices:Buffer<u32>=buffer(s.tri);
    var largest:f64=0f64;
    for c in chosen.changes {
        rows=rows.set(c.face,c);
        indices=indices.set(c.face*3+c.corner,c.to);
        largest=math.max(largest,c.displacement);
    }
    var changes:Buffer<Change>=Buffer.empty();
    for id in ids {changes=changes.push(rows.get_or(id,emptyChange()));}
    return Scrambled{indices:indices.freeze(),changes:changes.freeze(),eligibleFaces:eligible,
        attemptedFaces:total,changedFaces:length(ids),largestDisplacement:largest,error:chosen.error};
}
record Selection {all:Bool,ids:List<u32>,}
pub fn scramble(s:Scramble,facesIn:Selection,donorsIn:Selection,min:r.Point,max:r.Point,
                explicit:Bool,edits:List<Edit>,limit:u32,amount:f64,seed:u32)->Scrambled {
    let inside=s.points.map(fn(p)=>p.x>=min.x && p.x<=max.x && p.y>=min.y && p.y<=max.y && p.z>=min.z && p.z<=max.z);
    let faceIds=if facesIn.all {profile.indices(quot_or(length(s.tri),3,0))} else {facesIn.ids.sort()};
    let eligible=faceIds.filter(fn(f)=>inside.at_or(s.tri.at_or(f*3,0),false)
        && inside.at_or(s.tri.at_or(f*3+1,0),false) && inside.at_or(s.tri.at_or(f*3+2,0),false));
    let n=length(eligible);
    let total=geo.unsigned(attempts(f64_from_u32(limit),amount,f64_from_u32(n)));
    if !explicit && total==0 {return applyEdits(s,Chosen{changes:[],error:0},n,0);}
    let donorIds=if donorsIn.all {profile.indices(length(s.points))} else {donorsIn.ids};
    let donors=donorIds.filter(fn(i)=>inside.at_or(i,false));
    if explicit {return applyEdits(s,replay(s,eligible,donors,edits),n,length(edits));}
    // Hash the shared label, then the suffixes in mesh-index-selection and mesh-index:<face>.
    let label=seedFor([109,101,115,104,45,105,110,100,101,120],seed);
    let select=seedOrOne(seedFor([45,115,101,108,101,99,116,105,111,110],label));
    let prefix=seedFor([58],label);
    let faces=selectedFaces(eligible,total,select);
    return applyEdits(s,randomEdits(s,faces,donors,prefix),n,total);
}
