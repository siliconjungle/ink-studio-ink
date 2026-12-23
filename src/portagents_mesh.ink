module StudioMeshContacts;
import "portagents_observations.ink" as lexical;
import "rig.ink" as r;
import "geometry_spatial.ink" as b;
import "geometry_math.ink" as v;
import "geometry_contours.ink" as contour;
import "js_math.ink" as m;
import "portagents_contactmath.ink" as k;

fn eps()->f64 {return 1e-5f64;}
fn emptyBox()->b.Box {return b.box(r.zero(),r.zero());}
fn lower(a:r.Point,p:r.Point)->r.Point {return r.point(m.min(a.x,p.x),m.min(a.y,p.y),m.min(a.z,p.z));}
fn upper(a:r.Point,p:r.Point)->r.Point {return r.point(m.max(a.x,p.x),m.max(a.y,p.y),m.max(a.z,p.z));}
fn union(a:b.Box,p:b.Box)->b.Box {return b.box(lower(a.min,p.min),upper(a.max,p.max));}
fn span(a:r.Point,p:r.Point)->b.Box {return b.box(lower(a,p),upper(a,p));}
record Input {a:r.Point,b:r.Point,c:r.Point,group:u32,}
record Face {a:r.Point,b:r.Point,c:r.Point,n:r.Point,bounds:b.Box,group:u32,}
record Node {bounds:b.Box,items:List<u32>,skip:u32,}
record Index {faces:List<Face>,nodes:List<Node>,}
fn emptyFace()->Face {return Face{a:r.zero(),b:r.zero(),c:r.zero(),n:r.zero(),bounds:emptyBox(),group:0};}
fn face(index:Index,i:u32)->Face {return index.faces.at_or(i,emptyFace());}
fn node(index:Index,i:u32)->Node {return index.nodes.at_or(i,Node{bounds:emptyBox(),items:[],skip:0});}
pub fn triangles(rows:List<Input>)->List<Face> {
    var out:Buffer<Face>=Buffer.empty();
    for row in rows {
        let cross=r.cross(r.sub(row.b,row.a),r.sub(row.c,row.a));
        if v.len(cross)>=1e-12f64 {
            let bounds=union(span(row.a,row.b),b.box(row.c,row.c));
            out=out.push(Face{a:row.a,b:row.b,c:row.c,n:v.unit(cross),bounds:bounds,group:row.group});
        }
    }
    return out.freeze();
}
record Branch {bounds:b.Box,axis:u32,split:u32,}
pub fn branch(rows:List<b.Box>)->Branch {
    let bounds=foldl(rows,rows.at_or(0,emptyBox()),fn(row)=>fn(prev)=>union(prev,row));
    let size=r.sub(bounds.max,bounds.min);
    let axis:u32=if size.x>=size.y&&size.x>=size.z {0} else {if size.y>=size.z {1} else {2}};
    return Branch{bounds:bounds,axis:axis,split:if length(rows)<=8 {0} else {wrapping_shr(length(rows),1)}};
}
pub fn compare(alo:f64,ahi:f64,blo:f64,bhi:f64)->f64 {return k.compare(alo,ahi,blo,bhi);}
record Search {i:u32,hits:Buffer<u32>,}
fn visit(index:Index,area:b.Box,s:Search)->Search {
    let current=node(index,s.i);
    if !b.overlap(current.bounds,area) {return Search{i:current.skip,hits:s.hits};}
    var result:Buffer<u32>=s.hits;
    for id in current.items {
        if b.overlap(face(index,id).bounds,area) {result=result.push(id);}
    }
    return Search{i:s.i+1,hits:result};
}
pub fn query(index:Index,area:b.Box)->List<u32> {
    let initial=Search{i:0,hits:Buffer.empty()};
    let size=length(index.nodes);
    return repeat_until(size,initial,fn(s)=>s.i>=size,fn(i)=>fn(s)=>visit(index,area,s)).hits.freeze();
}
record Hit {valid:Bool,at:f64,grazing:Bool,}
fn miss()->Hit {return Hit{valid:false,at:0f64,grazing:false};}
fn triangleRay(t:Face,origin:r.Point,dir:r.Point,tolerance:f64)->Hit {
    let e1=r.sub(t.b,t.a);
    let e2=r.sub(t.c,t.a);
    let cross=r.cross(dir,e2);
    let det=r.dot(e1,cross);
    if m.abs(det)<1e-12f64 {return miss();}
    let d=r.sub(origin,t.a);
    let u=r.dot(d,cross)/det;
    if u< -1e-8f64||u>1.00000001f64 {return miss();}
    let q=r.cross(d,e1);
    let w=r.dot(dir,q)/det;
    if w< -1e-8f64||u+w>1.00000001f64 {return miss();}
    let along=r.dot(e2,q)/det;
    if !(along>= -tolerance&&along<=1f64+tolerance) {return miss();}
    return Hit{valid:true,at:k.fraction(along),grazing:k.grazing(u,w)};
}
fn unique(hits:List<u64>,size:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var last:f64= -1f64;
    for bits in hits.sort() {
        let t=f64_from_bits(bits);
        if last<0f64||(t-last)*size>eps() {out=out.push(t);}
        last=t;
    }
    return out.freeze();
}
record Cast {times:List<f64>,grazing:Bool,}
fn cast(index:Index,a:r.Point,end:r.Point)->Cast {
    let dir=r.sub(end,a);
    let size=v.len(dir);
    if size<eps() {return Cast{times:[],grazing:false};}
    var times:Buffer<u64>=Buffer.empty();
    var grazing:Bool=false;
    for id in query(index,b.expand(span(a,end),eps())) {
        let hit=triangleRay(face(index,id),a,dir,eps()/size);
        if hit.valid {times=times.push(f64_bits(hit.at));grazing=grazing||hit.grazing;}
    }
    return Cast{times:unique(times.freeze(),size),grazing:grazing};
}
pub fn crossings(index:Index,a:r.Point,end:r.Point)->List<f64> {return cast(index,a,end).times;}
record Ray {valid:Bool,id:u32,p:r.Point,distance:f64,}
pub fn raycast(index:Index,origin:r.Point,direction:r.Point,max:f64)->Ray {
    let size=v.len(direction);
    if max<eps()||size<eps()||length(index.nodes)==0 {return Ray{valid:false,id:0,p:r.zero(),distance:0f64};}
    let ray=r.scale(direction,max/size);
    var nearest:f64=2f64;
    var picked:u32=0;
    for id in query(index,b.expand(span(origin,r.add(origin,ray)),eps())) {
        let hit=triangleRay(face(index,id),origin,ray,eps()/max);
        if hit.valid&&hit.at<nearest {nearest=hit.at;picked=id;}
    }
    return Ray{valid:nearest<=1f64,id:picked,p:v.mad(origin,ray,nearest),distance:nearest*max};
}
fn inward(a:r.Point,end:r.Point,p:r.Point,n:r.Point)->Bool {
    return r.dot(r.cross(r.sub(end,a),r.sub(p,a)),n)>= -1e-5f64*eps();
}
fn on(t:Face,p:r.Point)->Bool {
    let d=r.dot(r.sub(p,t.a),t.n);
    if m.abs(d)>eps() {return false;}
    let q=v.mad(p,t.n,-d);
    return inward(t.a,t.b,q,t.n)&&inward(t.b,t.c,q,t.n)&&inward(t.c,t.a,q,t.n);
}
pub fn onSurface(index:Index,p:r.Point)->Bool {
    var found:Bool=false;
    for id in query(index,b.expand(b.box(p,p),eps())) {found=found||on(face(index,id),p);}
    return found;
}
fn directions()->List<r.Point> {
    return [r.point(1f64,0.371391f64,0.217173f64),r.point(0.431319f64,1f64,-0.273547f64),
        r.point(-0.293153f64,0.387431f64,1f64),r.point(-1f64,-0.515173f64,0.673193f64)];
}
// Return 2 for the surface so the JS boundary can preserve an arbitrary
// explicit boundaryInside value exactly.
pub fn contains(index:Index,p:r.Point)->u32 {
    let root=node(index,0).bounds;
    if length(index.nodes)==0||!b.contains(b.expand(root,eps()),p) {return 0;}
    if onSurface(index,p) {return 2;}
    let size=v.dist(root.min,root.max)*4f64+1f64;
    var done:Bool=false;
    var first:Bool=true;
    var parity:u32=0;
    for dir in directions() {
        if !done {
            let hits=cast(index,p,v.mad(p,v.unit(dir),size));
            if first||!hits.grazing {parity=length(hits.times)&1;}
            done=!hits.grazing;
            first=false;
        }
    }
    return parity;
}

// Intersect each triangle with the other plane, then intersect the two
// intervals on the common line. Keep the first representative of a point.
fn section(t:Face,other:Face)->List<r.Point> {
    let vertices=[t.a,t.b,t.c];
    let distances=vertices.map(fn(p)=>r.dot(r.sub(p,other.a),other.n));
    let tol=eps()*0.01f64;
    var all:Buffer<r.Point>=Buffer.empty();
    for i in 0..3 {
        let j=rem_or(i+1,3,0);
        let a=vertices.at_or(i,r.zero());
        let x=distances.at_or(i,0f64);
        let y=distances.at_or(j,0f64);
        if m.abs(x)<=tol {all=all.push(a);}
        if x*y<0f64 {all=all.push(v.lerp(a,vertices.at_or(j,r.zero()),x/(x-y)));}
    }
    let raw=all.freeze();
    var result:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    for p in raw {
        let duplicate=foldl(raw.take(i),false,fn(q)=>fn(seen)=>seen||v.dist(p,q)<tol);
        if !duplicate {result=result.push(p);}
        i=i+1;
    }
    return result.freeze();
}
record Segment {a:r.Point,end:r.Point,keyA:r.Point,keyB:r.Point,left:u32,right:u32,valid:Bool,}
fn blank()->Segment {
    return Segment{a:r.zero(),end:r.zero(),keyA:r.zero(),keyB:r.zero(),left:0,right:0,valid:false};
}
fn key(p:r.Point)->r.Point {return r.point(k.coord(p.x),k.coord(p.y),k.coord(p.z));}
fn low(values:List<f64>)->f64 {return foldl(values,values.at_or(0,0f64),fn(x)=>fn(y)=>m.min(x,y));}
fn high(values:List<f64>)->f64 {return foldl(values,values.at_or(0,0f64),fn(x)=>fn(y)=>m.max(x,y));}
fn intersection(a:Face,other:Face)->Segment {
    let axis=r.cross(a.n,other.n);
    if v.len(axis)<1e-7f64 {return blank();}
    let dir=v.unit(axis);
    let ap=section(a,other);
    let bp=section(other,a);
    if length(ap)<2||length(bp)<2 {return blank();}
    let ta=ap.map(fn(p)=>r.dot(p,dir));
    let tb=bp.map(fn(p)=>r.dot(p,dir));
    let lo=m.max(low(ta),low(tb));
    let hi=m.min(high(ta),high(tb));
    if hi-lo<eps() {return blank();}
    let origin=v.mad(ap.at_or(0,r.zero()),dir,-ta.at_or(0,0f64));
    let start=v.mad(origin,dir,lo);
    let end=v.mad(origin,dir,hi);
    return Segment{a:start,end:end,keyA:key(start),keyB:key(end),left:a.group,right:other.group,valid:true};
}
record Intersections {segments:List<Segment>,exceeded:Bool,}
pub fn intersections(a:Index,other:Index,maxPairs:u32)->Intersections {
    let bounds=node(other,0).bounds;
    if length(a.nodes)==0||length(other.nodes)==0||!b.overlap(node(a,0).bounds,bounds) {
        return Intersections{segments:[],exceeded:false};
    }
    let search=b.expand(bounds,eps());
    var considered:u32=0;
    var result:Buffer<Segment>=Buffer.empty();
    for t in a.faces {
        if considered<=maxPairs&&b.overlap(t.bounds,search) {
            for id in query(other,b.expand(t.bounds,eps())) {
                if considered<maxPairs {
                    let hit=intersection(t,face(other,id));
                    if hit.valid {result=result.push(hit);}
                }
                if considered<=maxPairs {considered=considered+1;}
            }
        }
    }
    return Intersections{segments:result.freeze(),exceeded:considered>maxPairs};
}
pub fn stitch(size:u32,links:List<contour.Link>)->List<List<u32>> {
    return contour.stitch(size,links).map(fn(path)=>path.indices);
}

record Solid {index:Index,boundary:Bool,}
record Run {points:List<r.Point>,first:u32,lo:f64,last:u32,hi:f64,after:List<u32>,}
record Clip {active:Bool,points:Buffer<r.Point>,tip:r.Point,first:u32,lo:f64,last:u32,hi:f64,runs:Buffer<Run>,}
fn close(s:Clip,after:List<u32>)->Clip {
    let points=s.points.freeze();
    var runs:Buffer<Run>=s.runs;
    if length(points)>1 {
        runs=runs.push(Run{points:points,first:s.first,lo:s.lo,last:s.last,hi:s.hi,after:after});
    }
    return Clip{active:false,points:Buffer.empty(),tip:r.zero(),first:0,lo:0f64,last:0,hi:0f64,runs:runs};
}
fn extend(old:Clip,a:r.Point,p:r.Point,i:u32,lo:f64,hi:f64)->Clip {
    let s=if old.active&&v.dist(old.tip,a)>eps()*2f64 {close(old,[])} else {old};
    let tip=if s.active {s.tip} else {a};
    let append=v.dist(tip,p)>eps();
    let start=if s.active {s.points} else {buffer([a])};
    return Clip{active:true,points:if append {start.push(p)} else {start},tip:if append {p} else {tip},
        first:if s.active {s.first} else {i},lo:if s.active {s.lo} else {lo},last:i,hi:hi,runs:s.runs};
}
fn solidAt(solids:List<Solid>,i:u32)->Solid {
    return solids.at_or(i,Solid{index:Index{faces:[],nodes:[]},boundary:true});
}
fn blockers(solids:List<Solid>,ids:List<u32>,mid:r.Point)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for id in ids {
        let s=solidAt(solids,id);
        let status=contains(s.index,mid);
        if status==1||(status==2&&s.boundary) {out=out.push(id);}
    }
    return out.freeze();
}
record Cuts {ids:List<u32>,times:List<f64>,}
fn candidates(solids:List<Solid>,a:r.Point,p:r.Point,size:f64)->Cuts {
    let region=b.expand(span(a,p),eps());
    var ids:Buffer<u32>=Buffer.empty();
    var times:Buffer<u64>=buffer([f64_bits(0f64),f64_bits(1f64)]);
    var i:u32=0;
    for s in solids {
        if length(s.index.nodes)>0&&b.overlap(region,node(s.index,0).bounds) {
            ids=ids.push(i);
            for t in crossings(s.index,a,p) {times=times.push(f64_bits(t));}
        }
        i=i+1;
    }
    return Cuts{ids:ids.freeze(),times:unique(times.freeze(),size)};
}
fn clipLine(solids:List<Solid>,a:r.Point,p:r.Point,i:u32,old:Clip)->Clip {
    let size=v.dist(a,p);
    if size<eps() {return old;}
    let cuts=candidates(solids,a,p,size);
    var s:Clip=old;
    var lo:f64=0f64;
    for hi in cuts.times.drop(1) {
        let blocked=blockers(solids,cuts.ids,v.lerp(a,p,(lo+hi)/2f64));
        if length(blocked)>0 {
            if s.active {s=close(s,blocked);}
        } else {s=extend(s,v.lerp(a,p,lo),v.lerp(a,p,hi),i,lo,hi);}
        lo=hi;
    }
    return s;
}
pub fn clipCurve(points:List<r.Point>,input:List<Solid>,names:List<List<u32>>)->List<Run> {
    let ids=lexical.order(names);
    let solids=ids.map(fn(i)=>solidAt(input,i));
    var s:Clip=Clip{active:false,points:Buffer.empty(),tip:r.zero(),first:0,lo:0f64,last:0,hi:0f64,runs:Buffer.empty()};
    var i:u32=0;
    for p in points.drop(1) {
        s=clipLine(solids,points.at_or(i,r.zero()),p,i,s);
        i=i+1;
    }
    let runs=close(s,[]).runs.freeze();
    return runs.map(fn(run)=>Run{points:run.points,first:run.first,lo:run.lo,last:run.last,hi:run.hi,
        after:run.after.map(fn(i)=>ids.at_or(i,0))});
}

// Preserve first occurrence of every surface pair and endpoint, even when
// several differently rounded intersections share an endpoint key.
record Route {surface:u32,paths:List<List<u32>>,}
record Nodes {source:List<u32>,ids:List<u32>,}
fn sameKey(a:List<u32>,other:List<u32>)->Bool {
    if length(a)!=length(other) {return false;}
    return repeat_until(length(a),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>a.at_or(i,0)==other.at_or(i,0));
}
fn nodes(keys:List<List<u32>>,refs:List<u32>)->Nodes {
    var ids:Buffer<u32>=buffer_fill(length(keys),0);
    var source:Buffer<u32>=Buffer.empty();
    var prior:List<u32>=[];
    var count:u32=0;
    for i in lexical.order(keys) {
        let key=keys.at_or(i,[]);
        if count==0||!sameKey(prior,key) {
            count=count+1;
            source=source.push(refs.at_or(i,0));
            prior=key;
        }
        ids=ids.set(i,count-1);
    }
    return Nodes{source:source.freeze(),ids:ids.freeze()};
}
fn route(segments:List<u32>,keys:List<List<u32>>)->Route {
    var refs:Buffer<u32>=Buffer.empty();
    for i in segments {refs=refs.push(i*2).push(i*2+1);}
    let values=refs.freeze();
    let points=nodes(values.map(fn(i)=>keys.at_or(i,[])),values);
    let links=segments.map_indexed(fn(i)=>fn(unused)=>contour.Link{a:points.ids.at_or(i*2,0),b:points.ids.at_or(i*2+1,0)});
    let paths=stitch(length(points.source),links);
    return Route{surface:segments.at_or(0,0),paths:paths.map(fn(path)=>path.map(fn(i)=>points.source.at_or(i,0)))};
}
pub fn routes(surfaces:List<List<u32>>,keys:List<List<u32>>)->List<Route> {
    var grouped:Buffer<Route>=buffer_fill(length(surfaces),Route{surface:0,paths:[]});
    var prior:List<u32>=[];
    var group:Buffer<u32>=Buffer.empty();
    for i in lexical.order(surfaces) {
        let key=surfaces.at_or(i,[]);
        if !sameKey(prior,key)&&length(prior)>0 {
            let r0=route(group.freeze(),keys);
            grouped=grouped.set(r0.surface,r0);
            group=Buffer.empty();
        }
        group=group.push(i);
        prior=key;
    }
    if length(prior)>0 {
        let last=route(group.freeze(),keys);
        grouped=grouped.set(last.surface,last);
    }
    return grouped.freeze().filter(fn(row)=>length(row.paths)>0);
}
