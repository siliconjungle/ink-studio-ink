module StudioGeometryTrim;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "geometry_mesh.ink" as mesh;
import "geometry_planes.ink" as planes;

fn eps()->f64 {return 1e-7f64;}
record Polygon { vertices:List<mesh.Corner>,group:u32,uv:Bool,normals:Bool, }
record Cut { polygons:List<Polygon>,corners:List<r.Point>, }
record Slice { polygon:Polygon,corners:List<r.Point>, }
record Triangle { a:mesh.Corner,b:mesh.Corner,c:mesh.Corner,group:u32,uv:Bool,normals:Bool, }
record CheckedPlane { valid:Bool,plane:planes.Plane, }

fn blank()->mesh.Corner {return mesh.Corner{p:r.zero(),n:r.zero(),u:0f64,v:0f64};}
fn normal(c:mesh.Corner)->mesh.Corner {return mesh.Corner{..c,n:m.unit(c.n)};}
fn mix(a:mesh.Corner,b:mesh.Corner,t:f64)->mesh.Corner {
    return mesh.Corner{p:m.mad(a.p,r.sub(b.p,a.p),t),n:m.mad(a.n,r.sub(b.n,a.n),t),
        u:r.mix(a.u,b.u,t),v:r.mix(a.v,b.v,t)};
}
pub fn plane(normal:r.Point,offset:f64)->CheckedPlane {
    let size=m.len(normal);
    let item=planes.Plane{normal:normal,offset:offset,id:0};
    if size<eps() {return CheckedPlane{valid:false,plane:item};}
    return CheckedPlane{valid:true,plane:planes.normalized(item)};
}
fn prune(vertices:List<mesh.Corner>)->List<mesh.Corner> {
    let kept=planes.indices(length(vertices)).filter(fn(i)=>i==0 ||
        m.dist(vertices.at_or(i,blank()).p,vertices.at_or(i-1,blank()).p)>eps());
    let n=length(kept);
    let closed=n>2 && m.dist(vertices.at_or(0,blank()).p,vertices.at_or(kept.at_or(n-1,0),blank()).p)<eps();
    let ids=if closed {kept.take(n-1)} else {kept};
    return ids.map(fn(i)=>vertices.at_or(i,blank()));
}
fn slice(poly:Polygon,plane:planes.Plane,closed:Bool)->Slice {
    let points=poly.vertices;
    var result:Buffer<mesh.Corner>=Buffer.empty();
    var cuts:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    for a in points {
        let b=points.at_or(rem_or(i+1,length(points),0),blank());
        let da=planes.signed(plane,a.p);
        let db=planes.signed(plane,b.p);
        if da<=eps() {result=result.push(a);}
        if (da<=eps())!=(db<=eps()) {
            let v=mix(a,b,math.max(0f64,math.min(1f64,da/(da-db))));
            result=result.push(normal(v));
            if closed {cuts=cuts.push(v.p);}
        }
        i=i+1;
    }
    return Slice{polygon:Polygon{..poly,vertices:prune(result.freeze())},corners:cuts.freeze()};
}
pub fn trim(input:List<Polygon>,plane:planes.Plane,closed:Bool)->Cut {
    var result:Buffer<Polygon>=Buffer.empty();
    var cuts:Buffer<r.Point>=Buffer.empty();
    for poly in input {
        let row=slice(poly,plane,closed);
        if length(row.polygon.vertices)>=3 {result=result.push(row.polygon);}
        for p in row.corners {cuts=cuts.push(p);}
    }
    return Cut{polygons:result.freeze(),corners:cuts.freeze()};
}
fn unique(input:List<r.Point>)->List<r.Point> {
    var points:Buffer<r.Point>=Buffer.empty();
    var n:u32=0;
    for p in input {
        var found:Bool=false;
        for i in planes.indices(n) {
            if !found && m.dist(points.at_or(i,r.zero()),p)<eps() {found=true;}
        }
        if !found {
            points=points.push(p);
            n=n+1;
        }
    }
    return points.freeze();
}
fn capPoint(p:r.Point,b:planes.Basis,n:r.Point)->mesh.Corner {
    let d=r.sub(p,b.center);
    return mesh.Corner{p:p,n:n,u:r.dot(d,b.u),v:r.dot(d,b.v)};
}
pub fn cap(input:List<r.Point>,normal:r.Point)->Polygon {
    let points=unique(input);
    let empty=Polygon{vertices:[],group:0,uv:true,normals:true};
    if length(points)<3 {return empty;}
    let basis=planes.basis(points,normal);
    let ids=planes.around(points,basis);
    return Polygon{..empty,vertices:ids.map(fn(i)=>capPoint(points.at_or(i,r.zero()),basis,normal))};
}
fn centroid(vertices:List<mesh.Corner>)->mesh.Corner {
    let sum=foldl(vertices,blank(),fn(a)=>fn(b)=>mesh.Corner{p:r.add(b.p,a.p),n:r.add(b.n,a.n),u:b.u+a.u,v:b.v+a.v});
    let n=f64_from_u32(length(vertices));
    return mesh.Corner{p:m.divide(sum.p,n),n:m.unit(m.divide(sum.n,n)),u:sum.u/n,v:sum.v/n};
}
fn triangle(poly:Polygon,a:mesh.Corner,b:mesh.Corner,c:mesh.Corner)->Triangle {
    return Triangle{a:a,b:b,c:c,group:poly.group,uv:poly.uv,normals:poly.normals};
}
// A centroid fan preserves all boundary subdivisions of a closed shell.
// Open surfaces keep the original vertex winding and UV seam order.
fn triangulate(poly:Polygon,closed:Bool,out:Buffer<Triangle>)->Buffer<Triangle> {
    let vertices=poly.vertices;
    let n=length(vertices);
    if n<3 {return out;}
    let center=closed&&n>3;
    let start=if center {centroid(vertices)} else {vertices.at_or(0,blank())};
    var result:Buffer<Triangle>=out;
    for j in planes.indices(if center {n} else {n-2}) {
        let i=if center {j} else {j+1};
        let b=vertices.at_or(i,blank());
        let c=vertices.at_or(rem_or(i+1,n,0),blank());
        result=result.push(triangle(poly,start,b,c));
    }
    return result;
}
pub fn triangles(input:List<Polygon>,closed:Bool)->List<Triangle> {
    var out:Buffer<Triangle>=Buffer.empty();
    for row in input {out=triangulate(row,closed,out);}
    return out.freeze();
}

// Height samples are supplied by the authored world. The subdivision
// decision and retained side of each root bracket stay in Ink.
record Sample { vertex:mesh.Corner,d:f64, }
record Edge { a:u32,b:u32,cross:Bool, }
record Plan { split:List<mesh.Corner>,children:List<List<u32>>,path:List<Edge>, }
record Probe { low:f64,high:f64,remaining:u32,vertex:mesh.Corner, }
fn missing()->Sample {return Sample{vertex:blank(),d:0f64};}
pub fn sample(vertex:mesh.Corner,height:f64)->Sample {
    return Sample{vertex:vertex,d:vertex.p.y-height};
}
fn span(a:Sample,b:Sample)->f64 {return math.hypot(a.vertex.p.x-b.vertex.p.x,a.vertex.p.z-b.vertex.p.z);}
fn path(input:List<Sample>,whole:Bool)->List<Edge> {
    var edges:Buffer<Edge>=Buffer.empty();
    var i:u32=0;
    for a in input {
        let j=rem_or(i+1,3,0);
        let b=input.at_or(j,missing());
        if whole || a.d>=0f64 {edges=edges.push(Edge{a:i,b:j,cross:false});}
        if !whole && (a.d<0f64)!=(b.d<0f64) {edges=edges.push(Edge{a:i,b:j,cross:true});}
        i=i+1;
    }
    return edges.freeze();
}
pub fn plan(input:List<Sample>,slope:f64,resolution:f64,depth:u32)->Plan {
    let a=input.at_or(0,missing());
    let b=input.at_or(1,missing());
    let c=input.at_or(2,missing());
    let reach=math.max(span(a,b),math.max(span(b,c),span(c,a)));
    let margin=slope*reach;
    let empty=Plan{split:[],children:[],path:[]};
    if math.min(a.d,math.min(b.d,c.d))>=margin {return Plan{..empty,path:path(input,true)};}
    if math.max(a.d,math.max(b.d,c.d))<= -margin {return empty;}
    if margin>0f64 && reach>resolution && depth<24 {
        let mid=[mix(a.vertex,b.vertex,0.5f64),mix(b.vertex,c.vertex,0.5f64),mix(c.vertex,a.vertex,0.5f64)];
        return Plan{split:mid,children:[[0,3,5],[3,1,4],[5,4,2],[3,4,5]],path:[]};
    }
    return Plan{..empty,path:path(input,false)};
}
pub fn edge(a:Sample,b:Sample,slope:f64)->Probe {
    let flat=slope==0f64;
    let t=if flat {a.d/(a.d-b.d)} else {0.5f64};
    return Probe{low:0f64,high:1f64,remaining:if flat {0} else {18},vertex:mix(a.vertex,b.vertex,t)};
}
pub fn advance(a:Sample,b:Sample,probe:Probe,height:f64)->Probe {
    let mid=(probe.low+probe.high)/2f64;
    let keep=a.d>=0f64;
    let sameSide=(probe.vertex.p.y-height>=0f64)==keep;
    let low=if sameSide {mid} else {probe.low};
    let high=if sameSide {probe.high} else {mid};
    let t=if probe.remaining>1 {(low+high)/2f64} else {if keep {low} else {high}};
    return Probe{low:low,high:high,remaining:probe.remaining-1,vertex:mix(a.vertex,b.vertex,t)};
}
pub fn heightTriangles(vertices:List<mesh.Corner>)->List<Triangle> {
    let poly=Polygon{vertices:vertices.map(fn(v)=>normal(v)),group:0,uv:true,normals:true};
    return triangulate(poly,false,Buffer.empty()).freeze();
}
