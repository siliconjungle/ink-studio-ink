module StudioPortfieldTopology;
import "rig.ink" as r;
import "geometry_profile.ink" as g;
import "portfield_attributes.ink" as a;
import "portfield_sample.ink" as s;

// Preserve authored edge order. Shared edges introduced by polygon rings are
// appended in face/corner order, with orientation-independent endpoint keys.
record Edge {lo:u32,hi:u32,point:r.Point,}
record Face {point:r.Point,corners:List<u32>,boundary:List<u32>,}
record Triangle {f:u32,vertices:List<u32>,corners:List<u32>,}
record Layout {edges:List<Edge>,faces:List<Face>,triangles:List<Triangle>,}
record Edges {keys:Map<u64,u32>,rows:Buffer<Edge>,size:u32,last:u32,}
fn key(x:u32,y:u32)->u64 {return word_widen_u32_to_u64(x)*4294967296+word_widen_u32_to_u64(y);}
fn add(q:Edges,x:u32,y:u32,p:List<r.Point>,authored:Bool)->Edges {
    let lo=if x<y {x} else {y};
    let hi=if x<y {y} else {x};
    let k=key(lo,hi);
    let index=q.keys.get_or(k,q.size);
    if !authored && index<q.size {return Edges{..q,last:index};}
    let row=Edge{lo:lo,hi:hi,point:a.midpoint(p.at_or(x,r.zero()),p.at_or(y,r.zero()))};
    return Edges{keys:q.keys.set(k,q.size),rows:q.rows.push(row),size:q.size+1,last:q.size};
}
fn fan(f:u32,ids:List<u32>,start:u32,i:u32)->Triangle {
    return Triangle{f:f,vertices:[ids.at_or(0,0),ids.at_or(i+1,0),ids.at_or(i+2,0)],corners:[start,start+i+1,start+i+2]};
}
pub fn layout(points:List<r.Point>,rings:List<List<u32>>,initial:List<List<u32>>,edgeData:Bool,triangulate:Bool)->Layout {
    var edges:Edges=Edges{keys:Map.empty(),rows:Buffer.empty(),size:0,last:0};
    for pair in initial {edges=add(edges,pair.at_or(0,0),pair.at_or(1,0),points,true);}
    let init=Build{edges:edges,rows:Buffer.empty(),triangles:Buffer.empty(),face:0,offset:0};
    let q=foldl(rings,init,fn(row)=>fn(state)=>insert(state,row,points,edgeData,triangulate));
    return Layout{edges:q.edges.rows.freeze(),faces:q.rows.freeze(),triangles:q.triangles.freeze()};
}
record Build {edges:Edges,rows:Buffer<Face>,triangles:Buffer<Triangle>,face:u32,offset:u32,}
fn insert(q:Build,ring:List<u32>,points:List<r.Point>,edgeData:Bool,triangulate:Bool)->Build {
    var edges:Edges=q.edges;
    var triangles:Buffer<Triangle>=q.triangles;
    let ids=g.indices(length(ring));
    var boundary:Buffer<u32>=Buffer.empty();
    if edgeData {
        for i in ids {
            edges=add(edges,ring.at_or(i,0),ring.at_or(i+1,ring.at_or(0,0)),points,false);
            boundary=boundary.push(edges.last);
        }
    }
    if triangulate && length(ring)>2 {
        for i in g.indices(length(ring)-2) {triangles=triangles.push(fan(q.face,ring,q.offset,i));}
    }
    let center=a.mean(ring.map(fn(id)=>points.at_or(id,r.zero())));
    let start=q.offset;
    let row=Face{point:center,corners:ids.map(fn(i)=>start+i),boundary:boundary.freeze()};
    return Build{edges:edges,rows:q.rows.push(row),triangles:triangles,face:q.face+1,offset:start+length(ring)};
}
record Surface {points:List<r.Point>,faces:List<List<u32>>,areas:List<r.Point>,normals:List<r.Point>,neighbors:List<List<u32>>,}
record Adjacency {seen:Map<u64,Bool>,rows:Buffer<List<u32>>,sum:Buffer<r.Point>,}
fn connect(q:Adjacency,x:u32,y:u32)->Adjacency {
    let k=key(x,y);
    if q.seen.get_or(k,false) {return q;}
    let ids=q.rows.at_or(x,[]).concat([y]);
    return Adjacency{..q,seen:q.seen.set(k,true),rows:q.rows.set(x,ids)};
}
fn corner(q:Adjacency,x:u32,y:u32,z:u32,area:r.Point)->Adjacency {
    let normal=r.add(q.sum.at_or(x,r.zero()),area);
    return connect(connect(Adjacency{..q,sum:q.sum.set(x,normal)},x,y),x,z);
}
fn normal(p:r.Point)->r.Point {
    let len=s.length3(p);
    return if len>0f64 {r.scale(p,1f64/len)} else {r.point(0f64,1f64,0f64)};
}
fn area(points:List<r.Point>,ids:List<u32>)->r.Point {
    let x=points.at_or(ids.at_or(0,0),r.zero());
    let y=points.at_or(ids.at_or(1,0),r.zero());
    let z=points.at_or(ids.at_or(2,0),r.zero());
    return r.cross(r.sub(y,x),r.sub(z,x));
}
fn triangle(ids:List<u32>,i:u32)->List<u32> {return [ids.at_or(i*3,0),ids.at_or(i*3+1,0),ids.at_or(i*3+2,0)];}
fn surface(points:List<r.Point>,ids:List<u32>)->Surface {
    let faces=g.indices(quot_or(length(ids),3,0)).map(fn(i)=>triangle(ids,i));
    var q:Adjacency=Adjacency{seen:Map.empty(),rows:buffer_fill(length(points),[]),sum:buffer_fill(length(points),r.zero())};
    var areas:Buffer<r.Point>=Buffer.empty();
    for f in faces {
        let n=area(points,f);
        areas=areas.push(n);
        if s.length3(n)>=1e-18f64 {
            let x=f.at_or(0,0);
            let y=f.at_or(1,0);
            let z=f.at_or(2,0);
            q=corner(q,x,y,z,n);
            q=corner(q,y,x,z,n);
            q=corner(q,z,x,y,n);
        }
    }
    return Surface{points:points,faces:faces,areas:areas.freeze(),normals:q.sum.freeze().map(fn(p)=>normal(p)),neighbors:q.rows.freeze()};
}
