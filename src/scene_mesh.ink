module Studio.SceneMesh;
import "rig.ink" as r;
import "geometry_math.ink" as math;
import "geometry_mesh.ink" as geo;
import "geometry_profile.ink" as profile;
import "geometry_interchange.ink" as io;
import "geometry_spatial.ink" as space;
import "portscene_core.ink" as graph;
import "geometry_planes.ink" as planes;
import "geometry_sites.ink" as sites;
import "geometry_curve.ink" as curve;
import "geometry_delaunay.ink" as delaunay;
import "std:binary64_decimal" as decimal;

// par-geometry-base.js and par-geometry-mesh.js. Flat buffers follow K.mesh.
// Empty optional channels denote an absent attribute. Every mesh entering
// the graph crosses the same Float32 boundary as K.mesh.make.
record Mesh {
    pos:List<f64>,tri:List<u32>,vcol:List<f64>,tmat:List<u32>,mats:List<io.Material>,
    uvs:List<f64>,normals:List<f64>,
}
pub fn source(pos:List<f64>,tri:List<u32>)->Mesh {
    return Mesh{pos:pos,tri:tri,vcol:[],tmat:[],mats:[io.Material{name:"default",rgb:geo.defaultMaterial()}],uvs:[],normals:[]};
}
pub fn tint()->r.Point {return r.point(183f64/255f64,188f64/255f64,203f64/255f64);}
fn scalar(x:f64)->Bool {return x>= -1e6f64 && x<=1e6f64;}
fn vector(p:r.Point)->Bool {return scalar(p.x)&&scalar(p.y)&&scalar(p.z);}
fn channel(x:f64)->Bool {return x>=0f64 && x<=1f64;}
fn color(p:r.Point)->Bool {return channel(p.x)&&channel(p.y)&&channel(p.z);}
fn valid(a:List<f64>)->Bool {return foldl(a,true,fn(x)=>fn(ok)=>ok&&scalar(x));}
fn faces(ids:List<u32>,n:u32)->Bool {
    return repeat_until(quot_or(length(ids),3,0),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>
        distinct(ids.at_or(i*3,n),ids.at_or(i*3+1,n),ids.at_or(i*3+2,n),n));
}
fn distinct(a:u32,b:u32,c:u32,n:u32)->Bool {return a<n&&b<n&&c<n&&a!=b&&b!=c&&a!=c;}
fn zeros(n:u32)->List<u32> {let zero:u32=0;return buffer_fill(n,zero).freeze();}
fn channels(m:Mesh,n:u32,k:u32)->Bool {
    let count=length(m.mats);
    return count>0 && count<=65535 && foldl(m.mats,true,fn(mat)=>fn(ok)=>ok&&color(mat.rgb)) &&
        (length(m.tmat)==0 || (length(m.tmat)==k && foldl(m.tmat,true,fn(i)=>fn(ok)=>ok&&i<count))) &&
        (length(m.vcol)==0 || (length(m.vcol)==3*n && foldl(m.vcol,true,fn(x)=>fn(ok)=>ok&&channel(x)))) &&
        (length(m.uvs)==0 || (length(m.uvs)==2*n && valid(m.uvs))) &&
        (length(m.normals)==0 || (length(m.normals)==3*n && valid(m.normals)));
}
// KIT.mesh.make has no graph validity checks. In particular, open and
// empty meshes can be inspected before they are ready for indexed().
pub fn make(pos:List<f64>,tri:List<u32>,vcol:List<f64>,tmat:List<u32>,mats:List<io.Material>)->Mesh {
    let base=source(geo.make(pos),tri);
    let slots=if length(tmat)==0 {zeros(quot_or(length(tri),3,0))} else {tmat.map(fn(i)=>i & 65535)};
    return Mesh{..base,vcol:geo.make(vcol),tmat:slots,mats:if length(mats)==0 {base.mats} else {mats}};
}
record Info {tris:u32,verts:u32,lo:r.Point,hi:r.Point,open:f64,mats:List<String>,}
fn triples(data:List<f64>)->List<r.Point> {
    return profile.indices(quot_or(length(data),3,0)).map(fn(i)=>point(data,i));
}
pub fn info(m:Mesh)->Info {
    let b=geo.box(triples(m.pos));
    return Info{tris:quot_or(length(m.tri),3,0),verts:quot_or(length(m.pos),3,0),lo:b.min,hi:b.max,
        open:geo.openness(m.tri),mats:m.mats.map(fn(mat)=>mat.name)};
}
record Socket {id:String,p:r.Point,dir:r.Point,}
record Fitted {mesh:Mesh,sockets:List<Socket>,}
pub fn fit(m:Mesh,sockets:List<Socket>,at:r.Point,turn:f64,zUp:Bool,size:f64,ground:Bool)->Fitted {
    let fitted=geo.fit(triples(m.pos),sockets.map(fn(s)=>geo.Socket{p:s.p,dir:s.dir}),at,turn,zUp,size,ground);
    let updated=fitted.sockets.map_indexed(fn(i)=>fn(s)=>Socket{
        id:sockets.at_or(i,Socket{id:"",p:r.zero(),dir:r.zero()}).id,p:s.p,dir:s.dir});
    return Fitted{mesh:Mesh{..m,pos:flatten(fitted.positions)},sockets:updated};
}
pub fn indexed(m:Mesh)->Result<Mesh,String> {
    let n=quot_or(length(m.pos),3,0);
    let k=quot_or(length(m.tri),3,0);
    if n==0 || n>250000 || length(m.pos)!=3*n || length(m.tri)!=3*k || k>500000 || !faces(m.tri,n) {
        return Err("Expected a bounded indexed mesh");
    }
    if k==0 || !valid(m.pos) {return Err("Expected finite XYZ triangle geometry");}
    if !channels(m,n,k) {return Err("Invalid mesh material, color, normal or UV buffer");}
    let prepared=make(m.pos,m.tri,m.vcol,m.tmat,m.mats);
    return Ok(Mesh{..prepared,normals:geo.make(m.normals),uvs:geo.make(m.uvs)});
}
fn write(out:Buffer<f64>,p:r.Point)->Buffer<f64> {return out.push(p.x).push(p.y).push(p.z);}
fn flatten(points:List<r.Point>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for p in points {out=write(out,p);}
    return out.freeze();
}
// geometry.toKitMesh welds by exact position, deliberately dropping split
// corners. sceneGraphSupport.fromStream below preserves those corners.
pub fn solid(corners:List<r.Point>,rgb:r.Point)->Result<Mesh,String> {
    if !color(rgb) {return Err("Material resolver must return normalized RGB");}
    if length(corners)==0 {return Err("No zero surface found within the supplied bounds");}
    if rem_or(length(corners),3,0)!=0 {return Err("Expected finite XYZ triangle geometry");}
    let data=geo.weld(corners.map(fn(p)=>geo.roundPoint(p)));
    let mesh=source(flatten(data.positions),data.triangles);
    return Ok(Mesh{..mesh,tmat:zeros(quot_or(length(corners),3,0)),
        mats:[io.Material{name:"[\"\",\"default\"]",rgb:rgb}]});
}
fn build(shell:graph.Shell,rgb:r.Point)->Result<Mesh,String> {
    if shell.error!="" {return Err(shell.error);}
    return solid(shell.corners,rgb);
}
pub fn box(center:r.Point,half:r.Point,rgb:r.Point)->Result<Mesh,String> {
    if !vector(center)||!vector(half)||half.x<=0f64||half.y<=0f64||half.z<=0f64 {return Err("Box needs a center and positive half sizes");}
    return build(graph.boxShell(center,half),rgb);
}
pub fn tube(a:r.Point,b:r.Point,radius:f64,sides:u32,rgb:r.Point)->Result<Mesh,String> {
    if !vector(a)||!vector(b)||math.dist(a,b)<1e-7f64||!(radius>=1e-6f64&&radius<=1e4f64)||sides<3||sides>32 {
        return Err("Tube needs distinct endpoints, a positive radius and 3 to 32 sides");
    }
    return build(graph.tubeShell(a,b,radius,sides),rgb);
}
pub fn transform(raw:Mesh,t:r.Transform)->Result<Mesh,String> {
    let m=indexed(raw)?;
    let det=graph.determinant(t.axes);
    if det==0f64 || det-det!=0f64 {return Err("Mesh transform must be invertible");}
    let pos=graph.meshTriples(t,m.pos,quot_or(length(m.pos),3,0),false);
    let ns=graph.meshTriples(t,m.normals,quot_or(length(m.normals),3,0),true);
    if !valid(pos)||!valid(ns) {return Err("Mesh transform exceeds the coordinate budget");}
    return Ok(Mesh{..m,pos:geo.make(pos),normals:geo.make(ns),tri:graph.meshFaces(m.tri,length(m.tmat),det)});
}
fn fill(a:List<f64>,n:u32)->List<f64> {return if length(a)==0 {buffer_fill(n,0f64).freeze()} else {a};}
fn join(a:Mesh,b:Mesh,uv:Bool,ns:Bool)->Mesh {
    let start=quot_or(length(a.pos),3,0);
    let offset=length(a.mats);
    let n=length(b.pos);
    return Mesh{pos:a.pos.concat(b.pos),tri:a.tri.concat(b.tri.map(fn(i)=>i+start)),
        tmat:a.tmat.concat(b.tmat.map(fn(i)=>i+offset)),mats:a.mats.concat(b.mats),vcol:a.vcol.concat(b.vcol),
        uvs:if uv {a.uvs.concat(fill(b.uvs,quot_or(n,3,0)*2))} else {[]},
        normals:if ns {a.normals.concat(fill(b.normals,n))} else {[]}};
}
fn combine(a:Mesh,raw:Mesh,uv:Bool,ns:Bool)->Result<Mesh,String> {
    let b=indexed(raw)?;
    if length(a.pos)+length(b.pos)>750000 || length(a.tri)+length(b.tri)>1500000 || length(a.mats)+length(b.mats)>65535 {
        return Err("Merged mesh exceeds the geometry budget");
    }
    return Ok(join(a,b,uv,ns));
}
pub fn merge(inputs:List<Mesh>)->Result<Mesh,String> {
    if length(inputs)==0||length(inputs)>64 {return Err("Mesh merge expects 1 to 64 meshes");}
    let uv=foldl(inputs,false,fn(m)=>fn(on)=>on||length(m.uvs)>0);
    let ns=foldl(inputs,false,fn(m)=>fn(on)=>on||length(m.normals)>0);
    let empty=Mesh{..source([],[]),mats:[]};
    let init:Result<Mesh,String>=Ok(empty);
    let out=foldl(inputs,init,fn(m)=>fn(prev)=>prev.fold(fn(a)=>combine(a,m,uv,ns),fn(e)=>Err(e)))?;
    if length(out.vcol)>0 && length(out.vcol)!=length(out.pos) {
        return Err("Merged meshes need either vertex colors on all inputs or face materials on all inputs");
    }
    return Ok(out);
}

record Polygon {corners:List<geo.Corner>,material:u32,}
record Stream {polygons:List<Polygon>,mats:List<io.Material>,}
fn point(a:List<f64>,i:u32)->r.Point {
    return r.point(a.at_or(i*3,0f64),a.at_or(i*3+1,0f64),a.at_or(i*3+2,0f64));
}
fn corner(m:Mesh,i:u32,n:r.Point)->geo.Corner {
    return geo.Corner{p:point(m.pos,i),n:if length(m.normals)==0 {geo.roundPoint(n)} else {point(m.normals,i)},
        u:m.uvs.at_or(2*i,0f64),v:m.uvs.at_or(2*i+1,0f64)};
}
fn polygons(m:Mesh)->Stream {
    var out:Buffer<Polygon>=Buffer.empty();
    for i in profile.indices(length(m.tmat)) {
        let a=m.tri.at_or(i*3,0);
        let b=m.tri.at_or(i*3+1,0);
        let c=m.tri.at_or(i*3+2,0);
        let f=geo.face(point(m.pos,a),point(m.pos,b),point(m.pos,c));
        if f.emit {
            let corners=[corner(m,a,f.normal),corner(m,b,f.normal),corner(m,c,f.normal)];
            out=out.push(Polygon{corners:corners,material:m.tmat.at_or(i,0)});
        }
    }
    return Stream{polygons:out.freeze(),mats:m.mats};
}
pub fn toStream(raw:Mesh)->Result<Stream,String> {
    let m=indexed(raw)?;
    return Ok(polygons(m));
}
fn blank()->geo.Corner {return geo.Corner{p:r.zero(),n:r.zero(),u:0f64,v:0f64};}
record Output {pos:Buffer<f64>,ns:Buffer<f64>,uv:Buffer<f64>,ids:Buffer<u32>,}
fn emit(out:Output,a:geo.Corner,b:geo.Corner,c:geo.Corner,id:u32)->Output {
    if !geo.face(a.p,b.p,c.p).emit {return out;}
    return Output{pos:write(write(write(out.pos,a.p),b.p),c.p),ns:write(write(write(out.ns,a.n),b.n),c.n),
        uv:out.uv.push(a.u).push(a.v).push(b.u).push(b.v).push(c.u).push(c.v),ids:out.ids.push(id)};
}
fn center(cs:List<geo.Corner>)->geo.Corner {
    let sum=foldl(cs,blank(),fn(v)=>fn(s)=>geo.Corner{p:r.add(s.p,v.p),n:r.add(s.n,v.n),u:s.u+v.u,v:s.v+v.v});
    let n=f64_from_u32(length(cs));
    return geo.Corner{p:math.divide(sum.p,n),n:math.unit(math.divide(sum.n,n)),u:sum.u/n,v:sum.v/n};
}
fn fan(out:Output,poly:Polygon,closed:Bool)->Output {
    let cs=poly.corners;
    let n=length(cs);
    if n<3 {return out;}
    let interior=closed&&n>3;
    let pivot=if interior {center(cs)} else {cs.at_or(0,blank())};
    var state:Output=out;
    for i in profile.indices(if interior {n} else {n-2}) {
        let j=if interior {i} else {i+1};
        state=emit(state,pivot,cs.at_or(j,blank()),cs.at_or(rem_or(j+1,n,0),blank()),poly.material);
    }
    return state;
}
pub fn fromStream(stream:Stream,closed:Bool)->Result<Mesh,String> {
    let start=Output{pos:Buffer.empty(),ns:Buffer.empty(),uv:Buffer.empty(),ids:Buffer.empty()};
    let out=foldl(stream.polygons,start,fn(poly)=>fn(acc)=>fan(acc,poly,closed));
    let ids=out.ids.freeze();
    if length(ids)==0 {return Err("Geometry has no triangles");}
    return Ok(Mesh{pos:geo.make(out.pos.freeze()),tri:profile.indices(length(ids)*3),vcol:[],tmat:ids,
        mats:stream.mats,uvs:geo.make(out.uv.freeze()),normals:geo.make(out.ns.freeze())});
}

record Attribute {name:String,domain:String,components:u32,samples:u32,}
record Measurement {bounds:space.Box,vertices:u32,faces:u32,triangles:u32,attributes:List<Attribute>,materialCount:u32,materials:List<String>,}
fn attribute(name:String,n:u32,k:u32)->Attribute {
    return Attribute{name:name,domain:if name=="material" {"face"} else {"vertex"},components:k,samples:n};
}
pub fn measure(raw:Mesh)->Result<Measurement,String> {
    let m=indexed(raw)?;
    let count=quot_or(length(m.pos),3,0);
    let k=length(m.tmat);
    let bounds=space.boxOf(profile.indices(count).map(fn(i)=>point(raw.pos,i)));
    var fields:List<Attribute>=[attribute("position",count,3)];
    if length(m.normals)>0 {fields=fields.concat([attribute("normal",count,3)]);}
    if length(m.uvs)>0 {fields=fields.concat([attribute("uv",count,2)]);}
    if length(m.vcol)>0 {fields=fields.concat([attribute("color",count,3)]);}
    if length(raw.tmat)>0 {fields=fields.concat([attribute("material",k,1)]);}
    return Ok(Measurement{bounds:bounds,vertices:count,faces:k,triangles:k,attributes:fields,
        materialCount:length(m.mats),materials:m.mats.take(64).map(fn(mat)=>mat.name)});
}

// p05-convex-clipping.js cuts the corner attributes in lockstep. This
// differs from the geometry-only plane solver's epsilon and touching rules.
fn intersection(a:geo.Corner,b:geo.Corner,t:f64)->geo.Corner {
    return geo.Corner{p:math.mad(a.p,r.sub(b.p,a.p),t),n:math.unit(math.mad(a.n,r.sub(b.n,a.n),t)),
        u:a.u+(b.u-a.u)*t,v:a.v+(b.v-a.v)*t};
}
fn clean(cs:List<geo.Corner>)->List<geo.Corner> {
    let keep=profile.indices(length(cs)).filter(fn(i)=>i==0 || math.dist(cs.at_or(i,blank()).p,cs.at_or(i-1,blank()).p)>1e-7f64);
    let n=length(keep);
    let points=keep.map(fn(i)=>cs.at_or(i,blank()));
    if n>2 && math.dist(points.at_or(0,blank()).p,points.at_or(n-1,blank()).p)<1e-7f64 {return points.take(n-1);}
    return points;
}
record Slice {polys:Buffer<Polygon>,cuts:List<r.Point>,}
fn cut(s:Slice,poly:Polygon,n:r.Point,offset:f64,closed:Bool)->Slice {
    let cs=poly.corners;
    var next:Buffer<geo.Corner>=Buffer.empty();
    var cuts:List<r.Point>=s.cuts;
    for i in profile.indices(length(cs)) {
        let a=cs.at_or(i,blank());
        let b=cs.at_or(rem_or(i+1,length(cs),0),blank());
        let da=r.dot(n,a.p)-offset;
        let db=r.dot(n,b.p)-offset;
        if da<=1e-7f64 {next=next.push(a);}
        if (da<=1e-7f64)!=(db<=1e-7f64) {
            let q=intersection(a,b,r.sat(da/(da-db)));
            next=next.push(q);
            if closed && !foldl(cuts,false,fn(p)=>fn(seen)=>seen||math.dist(p,q.p)<1e-7f64) {cuts=cuts.concat([q.p]);}
        }
    }
    let kept=clean(next.freeze());
    let ps=if length(kept)<3 {s.polys} else {s.polys.push(Polygon{..poly,corners:kept})};
    return Slice{polys:ps,cuts:cuts};
}
fn capCorner(p:r.Point,n:r.Point,b:planes.Basis)->geo.Corner {
    let d=r.sub(p,b.center);
    return geo.Corner{p:p,n:n,u:r.dot(d,b.u),v:r.dot(d,b.v)};
}
fn slice(rows:List<Polygon>,plane:planes.Plane,closed:Bool,id:u32)->List<Polygon> {
    let scale=math.len(plane.normal);
    let n=r.scale(plane.normal,1f64/scale);
    let start=Slice{polys:Buffer.empty(),cuts:[]};
    let s=foldl(rows,start,fn(row)=>fn(acc)=>cut(acc,row,n,plane.offset/scale,closed));
    let cuts=s.cuts;
    if length(cuts)<3 {return s.polys.freeze();}
    let b=planes.basis(cuts,n);
    let corners=planes.around(cuts,b).map(fn(i)=>capCorner(cuts.at_or(i,r.zero()),n,b));
    return s.polys.push(Polygon{corners:corners,material:id}).freeze();
}
pub fn capColor()->r.Point {return r.point(170f64/255f64,123f64/255f64,96f64/255f64);}
pub fn clip(raw:Mesh,limits:List<planes.Plane>,cap:Option<r.Point>)->Result<Mesh,String> {
    if length(limits)<1 || length(limits)>32 || !foldl(limits,true,fn(q)=>fn(ok)=>
        ok&&vector(q.normal)&&math.len(q.normal)>1e-7f64&&q.offset-q.offset==0f64) {
        return Err("Clipping needs planes with finite normals and offsets");
    }
    let m=indexed(raw)?;
    if length(m.vcol)>0 {return Err("Clipping requires mesh face materials");}
    let id=length(m.mats);
    let closed=cap!=None;
    if closed && id==65535 {return Err("Convex cap exceeds the material budget");}
    let rgb=cap.fold(fn(c)=>c,fn(unit)=>capColor());
    if !color(rgb) {return Err("Expected an RGB color in #rrggbb or normalized channels");}
    let mats=if closed {m.mats.concat([io.Material{name:"cap",rgb:rgb}])} else {m.mats};
    let rows=foldl(limits,polygons(m).polygons,fn(q)=>fn(ps)=>slice(ps,q,closed,id));
    return fromStream(Stream{polygons:rows,mats:mats},closed);
}

// kb-mesh.js M.toObj. Products of Float32 components and 100000 fit
// exactly in binary64. Round the magnitude (negative ties go away from
// zero), then use the shortest representation like unary + on toFixed(5).
fn text(x:f64)->String {return decimal.finite(x).fold(fn(s)=>s,fn(unit)=>"0");}
fn component(x:f64)->String {
    let v=floor(math.abs(x)*100000f64+0.5f64)/100000f64;
    return text(if x<0f64&&v>0f64 {-v} else {v});
}
fn triple(p:r.Point)->String {
    return string_concat(component(p.x),string_concat(" ",string_concat(component(p.y),string_concat(" ",component(p.z)))));
}
fn vertexLine(m:Mesh,i:u32)->String {
    let p=string_concat("v ",triple(point(m.pos,i)));
    let c=if length(m.vcol)==0 {""} else {string_concat(" ",triple(point(m.vcol,i)))};
    return string_concat(p,string_concat(c,"\n"));
}
fn faceLine(m:Mesh,row:io.ObjFace)->String {
    let name=m.mats.at_or(row.material,io.Material{name:"",rgb:r.zero()}).name;
    let header=if row.announce {string_concat("usemtl ",string_concat(name,"\n"))} else {""};
    let ids=foldl(row.corners,"f",fn(x)=>fn(line)=>string_concat(line,string_concat(" ",text(x))));
    return string_concat(header,string_concat(ids,"\n"));
}
fn pairs(lines:List<String>)->List<String> {
    return profile.indices(quot_or(length(lines)+1,2,0)).map(fn(i)=>string_concat(lines.at_or(2*i,""),lines.at_or(2*i+1,"")));
}
pub fn toObj(raw:Mesh)->Result<String,String> {
    let m=indexed(raw)?;
    let vs=profile.indices(quot_or(length(m.pos),3,0)).map(fn(i)=>vertexLine(m,i));
    let fs=io.faceLines(m.tri,m.tmat).map(fn(row)=>faceLine(m,row));
    let lines=repeat_until(20,vs.concat(fs),fn(rows)=>length(rows)<=1,fn(i)=>fn(rows)=>pairs(rows));
    return Ok(lines.at_or(0,""));
}

// p48-delaunay.js triangulatePolygon. Preserve the original vertex order
// and winding, stripping only the explicit closing vertex of each ring.
record PolygonMesh {points:List<List<f64>>,triangles:List<sites.Triangle>,constraints:List<sites.Edge>,work:sites.Work,}
record Rings {points:Buffer<List<f64>>,sizes:Buffer<u32>,count:u32,error:String,}
fn ring(s:Rings,raw:List<List<f64>>)->Rings {
    if s.error!="" {return s;}
    let n=length(raw);
    if n<3||n>6001||!foldl(raw,true,fn(p)=>fn(ok)=>ok&&length(p)==2&&valid(p)) {
        return Rings{..s,error:"Polygon rings need at least three finite planar points"};
    }
    let k=if raw.at_or(0,[])==raw.at_or(n-1,[]) {n-1} else {n};
    if k<3||s.count+k>6000 {return Rings{..s,error:"Polygon exceeds its point budget"};}
    let points=foldl(raw.take(k),s.points,fn(p)=>fn(out)=>out.push(p));
    return Rings{points:points,sizes:s.sizes.push(k),count:s.count+k,error:""};
}
pub fn triangulatePolygon(rings:List<List<List<f64>>>,maxChecks:u32,maxFlips:u32)->Result<PolygonMesh,String> {
    if length(rings)==0||length(rings)>1024 {return Err("Polygon triangulation needs boundary rings");}
    let initial=Rings{points:Buffer.empty(),sizes:Buffer.empty(),count:0,error:""};
    let data=foldl(rings,initial,fn(raw)=>fn(s)=>ring(s,raw));
    if data.error!="" {return Err(data.error);}
    if maxChecks==0||maxChecks>60000000||maxFlips==0||maxFlips>200000 {
        return Err("Delaunay needs finite planar points, valid constraint indices and work limits");
    }
    let d=sites.Domain{points:data.points.freeze(),maxChecks:maxChecks,maxFlips:maxFlips};
    let result=delaunay.polygon(d,data.sizes.freeze());
    if result.work.error!="" {return Err(result.work.error);}
    return Ok(PolygonMesh{points:d.points,triangles:result.triangles,constraints:result.fixed,work:result.work});
}
pub fn triangulate(rings:List<List<List<f64>>>,z:f64,rgb:r.Point)->Result<Mesh,String> {
    if !scalar(z) {return Err("Invalid triangulation Z coordinate");}
    let data=triangulatePolygon(rings,16000000,30000)?;
    if !color(rgb) {return Err("Expected an RGB color in #rrggbb or normalized channels");}
    let pts=data.points.map(fn(p)=>r.point(p.at_or(0,0f64),p.at_or(1,0f64),z));
    var ids:Buffer<u32>=Buffer.empty();
    for t in data.triangles {ids=ids.push(t.a).push(t.b).push(t.c);}
    return indexed(Mesh{..source(flatten(pts),ids.freeze()),mats:[io.Material{name:"surface",rgb:rgb}]});
}

// proc.path (par-generate-layout.js). Length is that of the generated
// curve before resampling. A closed result never repeats the first site.
record Path {points:List<List<f64>>,closed:Bool,arcLength:f64,}
record PathOptions {closed:Bool,mode:String,steps:u32,samples:Option<u32>,}
pub fn pathOptions()->PathOptions {return PathOptions{closed:false,mode:"spline",steps:8,samples:None};}
fn pathPoints(input:List<r.Point>,o:PathOptions)->List<r.Point> {
    let n=length(input);
    let loop=if o.closed {input.concat(input.take(1))} else {input};
    if o.mode!="spline"||n<=2 {return loop;}
    if !o.closed {return curve.spline(input,o.steps);}
    let extended=[input.at_or(n-1,r.zero())].concat(input).concat(input.take(2));
    let all=curve.spline(extended,o.steps);
    return profile.indices(n*o.steps+1).map(fn(i)=>all.at_or(o.steps+i,r.zero()));
}
fn pathValid(ps:List<List<f64>>,dim:u32,o:PathOptions)->Bool {
    let n=length(ps);
    let low:u32=if o.closed {3} else {2};
    return n>=low&&n<=4096&&(dim==2||dim==3)&&(o.mode=="linear"||o.mode=="spline")&&
        o.steps>0&&o.steps<=128&&n*o.steps<=100000&&o.samples.fold(fn(k)=>k>=low&&k<=16384,fn(unit)=>true)&&
        foldl(ps,true,fn(row)=>fn(ok)=>ok&&length(row)==dim&&foldl(row,true,fn(x)=>fn(q)=>q&&is_finite(x)));
}
pub fn path(ps:List<List<f64>>,o:PathOptions)->Result<Path,String> {
    let dim=length(ps.at_or(0,[]));
    if !pathValid(ps,dim,o) {return Err("Path needs a bounded list of consistently planar or spatial points");}
    let input=ps.map(fn(v)=>r.point(v.at_or(0,0f64),v.at_or(1,0f64),v.at_or(2,0f64)));
    let points=pathPoints(input,o);
    let extent=curve.arcLength(points);
    if !is_finite(extent)||extent==0f64 {return Err("Path must have finite nonzero length");}
    let samples=o.samples.fold(fn(k)=>k,fn(unit)=>0);
    if samples*length(points)>12000000 {return Err("Path resampling exceeds its work budget");}
    let q=if samples==0 {points} else {curve.resample(points,if o.closed {samples} else {samples-1})};
    let out=if o.closed {q.take(length(q)-1)} else {q};
    return Ok(Path{closed:o.closed,points:out.map(fn(p)=>[p.x,p.y,p.z].take(dim)),arcLength:extent});
}

// par-geometry-scramble.js. Selection order, explicit replay validation
// and face-local random draws use the same unmodified donor mesh.
record Selection {faces:Option<List<u32>>,donors:Option<List<u32>>,edits:Option<List<graph.Edit>>,}
record Limits {maxFaces:u32,amount:f64,lo:f64,hi:f64,seed:u32,bounds:Option<space.Box>,}
record Changed {value:Mesh,report:graph.Scrambled,}
pub fn selection()->Selection {return Selection{faces:None,donors:None,edits:None};}
pub fn limits(maxDisplacement:f64)->Limits {
    return Limits{maxFaces:128,amount:0.12f64,lo:0f64,hi:maxDisplacement,seed:0,bounds:None};
}
fn selected(items:Option<List<u32>>,count:u32,name:String)->Result<graph.Selection,String> {
    let ids=items.fold(fn(v)=>v,fn(unit)=>[]).sort();
    if length(ids)>count||!foldl(ids,true,fn(i)=>fn(ok)=>ok&&i<count) {return Err(string_concat("Invalid mesh scramble ",name));}
    let duplicate=repeat_until(length(ids),false,fn(ok)=>ok,fn(i)=>fn(ok)=>i>0&&ids.at_or(i,0)==ids.at_or(i-1,0));
    if duplicate {return Err(string_concat("Duplicate mesh scramble ",name));}
    return Ok(graph.Selection{all:items==None,ids:ids});
}
fn redirected(m:Mesh,o:Limits,chosen:Selection,edits:List<graph.Edit>,b:space.Box)->Result<Changed,String> {
    let n=quot_or(length(m.pos),3,0);
    let faces=selected(chosen.faces,length(m.tmat),"faces")?;
    let donors=selected(chosen.donors,n,"donors")?;
    let points=profile.indices(n).map(fn(i)=>point(m.pos,i));
    let s=graph.Scramble{points:points,tri:m.tri,lo:o.lo,hi:o.hi};
    let result=graph.scramble(s,faces,donors,b.min,b.max,chosen.edits!=None,edits,o.maxFaces,o.amount,o.seed);
    if result.error==1 {return Err("Invalid mesh corner edit or multiple edits on a face");}
    if result.error==2 {return Err("Corner edit exceeds displacement limits or degenerates the face");}
    return Ok(Changed{value:Mesh{..m,tri:result.indices},report:result});
}
pub fn scrambleIndices(sourceMesh:Mesh,o:Limits,chosen:Selection)->Result<Changed,String> {
    let edits=chosen.edits.fold(fn(rows)=>rows,fn(unit)=>[]).map(fn(e)=>graph.Edit{..e,valid:e.valid&&e.corner<3});
    if !(o.amount>=0f64&&o.amount<=1f64&&o.hi>=1e-6f64&&o.hi<=4e6f64&&o.lo>=0f64&&o.lo<=o.hi)||
        o.maxFaces>4096||length(edits)>o.maxFaces {
        return Err("Mesh scramble needs a bounded face count, amount and maximum displacement");
    }
    let m=indexed(sourceMesh)?;
    let extent=r.point(1e6f64,1e6f64,1e6f64);
    let b=o.bounds.fold(fn(q)=>q,fn(unit)=>space.Box{min:r.scale(extent,-1f64),max:extent});
    if !vector(b.min)||!vector(b.max)||!(b.min.x<b.max.x&&b.min.y<b.max.y&&b.min.z<b.max.z) {
        return Err("Expected finite increasing XYZ bounds");
    }
    return redirected(m,o,chosen,edits,b);
}

// kb-mesh gltfTransforms.trs. Authored matrices take precedence over TRS.
record NodeTransform {matrix:Option<List<f64>>,translation:Option<r.Point>,rotation:Option<List<f64>>,scale:Option<r.Point>,}
pub fn nodeMatrix(node:NodeTransform)->List<f64> {
    return node.matrix.fold(fn(m)=>m,fn(u)=>geo.trs(node.translation.fold(fn(t)=>t,fn(v)=>r.zero()),
        node.rotation.fold(fn(q)=>q,fn(v)=>[0f64,0f64,0f64,1f64]),node.scale.fold(fn(s)=>s,fn(v)=>r.point(1f64,1f64,1f64))));
}
