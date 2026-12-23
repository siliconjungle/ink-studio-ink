module StudioGeometryPlanes;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

fn eps()->f64 {return 1e-8f64;}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}

// Stable polar order for both polygon caps and attributed triangle meshes.
// Compare full binary64 keys. Quantization can reorder nearly collinear cuts.
record Runs { ids:List<u32>,width:u32, }
fn merge(keys:List<f64>,runs:Runs)->Runs {
    let n=length(keys);
    let size=runs.width;
    var out:Buffer<u32>=Buffer.empty();
    var left:u32=0;
    var right:u32=size;
    var mid:u32=size;
    var end:u32=size*2;
    for i in indices(n) {
        if i==end {
            left=i;
            mid=i+size;
            right=mid;
            end=mid+size;
        }
        let a=runs.ids.at_or(left,0);
        let b=runs.ids.at_or(right,0);
        if left>=mid || (right<end && right<n && keys.at_or(b,0f64)<keys.at_or(a,0f64)) {
            out=out.push(b);
            right=right+1;
        } else {
            out=out.push(a);
            left=left+1;
        }
    }
    return Runs{ids:out.freeze(),width:size*2};
}
pub fn order(keys:List<f64>)->List<u32> {
    let start=Runs{ids:indices(length(keys)),width:1};
    return repeat_until(32,start,fn(s)=>s.width>=length(keys),fn(i)=>fn(s)=>merge(keys,s)).ids;
}
record Basis { center:r.Point,u:r.Point,v:r.Point, }
fn basis(points:List<r.Point>,normal:r.Point)->Basis {
    let weight=1f64/f64_from_u32(length(points));
    let center=foldl(points,r.zero(),fn(p)=>fn(sum)=>m.mad(sum,p,weight));
    let axis=if m.abs(normal.x)<0.8f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    let u=m.unit(r.cross(axis,normal));
    return Basis{center:center,u:u,v:r.cross(normal,u)};
}
fn angle(p:r.Point,b:Basis)->f64 {
    let d=r.sub(p,b.center);
    return math.atan2(r.dot(d,b.v),r.dot(d,b.u));
}
fn around(points:List<r.Point>,b:Basis)->List<u32> {
    return order(points.map(fn(p)=>angle(p,b)));
}

record Plane { normal:r.Point,offset:f64,id:u32, }
record Vertex { p:r.Point,id:u32, }
record Face { points:List<Vertex>,id:u32,cap:Bool,unchanged:Bool, }
record Shell { faces:List<Face>,next:u32, }
record Span { low:f64,high:f64, }
record Projection { face:Face,values:List<f64>,span:Span, }
record Polygon { kept:List<Vertex>,cuts:List<Vertex>,next:u32, }

pub fn normalLength(p:r.Point)->f64 {return m.len(p);}
fn normalized(plane:Plane)->Plane {
    let size=m.len(plane.normal);
    return Plane{..plane,normal:r.scale(plane.normal,1f64/size),offset:plane.offset/size};
}
fn signed(plane:Plane,p:r.Point)->f64 {return r.dot(plane.normal,p)-plane.offset;}
fn emptySpan()->Span {return Span{low:math.infinity(),high: -math.infinity()};}
fn extend(span:Span,d:f64)->Span {return Span{low:math.min(span.low,d),high:math.max(span.high,d)};}
fn combine(a:Span,b:Span)->Span {return Span{low:math.min(a.low,b.low),high:math.max(a.high,b.high)};}
fn project(face:Face,plane:Plane)->Projection {
    let values=face.points.map(fn(q)=>signed(plane,q.p));
    let span=foldl(values,emptySpan(),fn(d)=>fn(s)=>extend(s,d));
    return Projection{face:face,values:values,span:span};
}
fn rangeOf(rows:List<Projection>)->Span {
    return foldl(rows,emptySpan(),fn(row)=>fn(s)=>combine(s,row.span));
}
fn blank()->Vertex {return Vertex{p:r.zero(),id:0};}
fn cut(row:Projection,start:u32,collect:Bool)->Polygon {
    let points=row.face.points;
    let ds=row.values;
    if row.span.high<=eps() {
        let touches=collect && row.span.high>= -eps();
        let on:List<Vertex>=if touches {
            indices(length(points)).filter(fn(i)=>m.abs(ds.at_or(i,0f64))<=eps()).map(fn(i)=>points.at_or(i,blank()))
        } else {[]};
        return Polygon{kept:points,cuts:on,next:start};
    }
    if row.span.low>= -eps() {return Polygon{kept:[],cuts:[],next:start};}
    var kept:Buffer<Vertex>=Buffer.empty();
    var cuts:Buffer<Vertex>=Buffer.empty();
    var next:u32=start;
    var i:u32=0;
    for p in points {
        let j=rem_or(i+1,length(points),0);
        let a=ds.at_or(i,0f64);
        let b=ds.at_or(j,0f64);
        if a<=eps() {kept=kept.push(p);}
        if collect && m.abs(a)<=eps() {cuts=cuts.push(p);}
        if (a< -eps() && b>eps()) || (a>eps() && b< -eps()) {
            let q=points.at_or(j,blank());
            let v=Vertex{p:m.mad(p.p,r.sub(q.p,p.p),a/(a-b)),id:next};
            next=next+1;
            kept=kept.push(v);
            if collect {cuts=cuts.push(v);}
        }
        i=i+1;
    }
    return Polygon{kept:kept.freeze(),cuts:cuts.freeze(),next:next};
}
fn same(a:r.Point,b:r.Point)->Bool {
    return m.abs(a.x-b.x)<=eps() && m.abs(a.y-b.y)<=eps() && m.abs(a.z-b.z)<=eps();
}
fn unique(vertices:List<Vertex>)->List<Vertex> {
    var found:Buffer<Vertex>=Buffer.empty();
    var n:u32=0;
    for p in vertices {
        var seen:Bool=false;
        for i in indices(n) {
            if same(found.at_or(i,blank()).p,p.p) {seen=true;}
        }
        if !seen {
            found=found.push(p);
            n=n+1;
        }
    }
    return found.freeze();
}
fn capFace(corners:List<Vertex>,plane:Plane)->Face {
    let points=corners.map(fn(c)=>c.p);
    let sorted=around(points,basis(points,m.unit(plane.normal)));
    return Face{points:sorted.map(fn(i)=>corners.at_or(i,blank())),id:plane.id,cap:true,unchanged:false};
}
fn clipped(shell:Shell,plane:Plane,closed:Bool)->Shell {
    let rows=shell.faces.map(fn(face)=>project(face,plane));
    let span=rangeOf(rows);
    if closed && span.high<=eps() {return shell;}
    if closed && span.low>= -eps() {return Shell{faces:[],next:shell.next};}
    var faces:Buffer<Face>=Buffer.empty();
    var cuts:Buffer<Vertex>=Buffer.empty();
    var next:u32=shell.next;
    for row in rows {
        let result=cut(row,next,closed);
        next=result.next;
        if length(result.kept)>=3 {
            faces=faces.push(Face{..row.face,points:result.kept,unchanged:row.face.unchanged&&row.span.high<=eps()});
        }
        for v in result.cuts {cuts=cuts.push(v);}
    }
    let corners=unique(cuts.freeze());
    if length(corners)>=3 {faces=faces.push(capFace(corners,plane));}
    return Shell{faces:faces.freeze(),next:next};
}
pub fn clip(input:Shell,planes:List<Plane>,closed:Bool)->List<Face> {
    return foldl(planes,input,fn(plane)=>fn(shell)=>clipped(shell,plane,closed)).faces;
}

// Subtraction publishes one exterior slice per intersected plane. A
// completely disjoint keepout returns the original shell by identity.
record Parts { shells:List<List<Face>>,original:Bool,over:Bool,valid:Bool, }
record Work { rest:Shell,parts:Buffer<List<Face>>,original:Bool,valid:Bool, }
fn withinLimits(shell:Shell)->Bool {
    if length(shell.faces)<4 || length(shell.faces)>1024 {return false;}
    return foldl(shell.faces,true,fn(f)=>fn(ok)=>ok&&length(f.points)<=512);
}
fn subtractPlane(work:Work,raw:Plane)->Work {
    let plane=normalized(raw);
    let span=rangeOf(work.rest.faces.map(fn(face)=>project(face,plane)));
    if span.low>= -eps() {return Work{..work,original:true};}
    if span.high<=eps() {return work;}
    if !withinLimits(work.rest) {return Work{..work,valid:false};}
    let reverse=Plane{..plane,normal:r.scale(plane.normal,-1f64),offset: -plane.offset};
    let outside=clipped(work.rest,reverse,true);
    let inside=clipped(Shell{..work.rest,next:outside.next},plane,true);
    let parts=if length(outside.faces)>0 {work.parts.push(outside.faces)} else {work.parts};
    return Work{rest:inside,parts:parts,original:length(inside.faces)==0,valid:true};
}
pub fn subtract(input:Shell,planes:List<Plane>,budget:u32)->Parts {
    let initial=Work{rest:input,parts:Buffer.empty(),original:length(planes)==0,valid:true};
    let fallback=Plane{normal:r.zero(),offset:0f64,id:0};
    let end=repeat_until(length(planes),initial,fn(w)=>w.original||!w.valid,
        fn(i)=>fn(w)=>subtractPlane(w,planes.at_or(i,fallback)));
    let parts=end.parts.freeze();
    return Parts{shells:parts,original:end.original,over:length(parts)>budget,valid:end.valid};
}
