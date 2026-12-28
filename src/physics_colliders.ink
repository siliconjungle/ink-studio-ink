module StudioPhysicsColliders;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "physics_contacts.ink" as c;

// pu40-world-colliders.js. A compound owns one set of local parts. Neither
// the member order nor the edge order changes when the body is posed.
record Face {nodes:List<u32>,normal:r.Point,}
record Edge {a:u32,b:u32,}
record Primitive {points:List<r.Point>,faces:List<Face>,edges:List<Edge>,radius:f64,}
record Bounds {low:r.Point,high:r.Point,}
record Part {index:u32,shape:Primitive,vectors:List<r.Point>,bounds:Bounds,}
record Geometry {parts:List<Part>,bounds:Bounds,foot:u32,}
fn eps()->f64 {return 1e-8f64;}
fn negative(v:r.Point)->r.Point {return r.scale(v,-1f64);}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn front()->r.Point {return r.point(0f64,0f64,1f64);}
fn right()->r.Point {return r.point(1f64,0f64,0f64);}
fn face(nodes:List<u32>,n:r.Point)->Face {return Face{nodes:nodes,normal:n};}
fn empty()->Primitive {return Primitive{points:[],faces:[],edges:[],radius:0f64};}
fn edge(a:u32,b:u32)->Edge {return Edge{a:a,b:b};}
fn same(e:Edge,a:u32,b:u32)->Bool {return (e.a==a && e.b==b) || (e.a==b && e.b==a);}
fn next(nodes:List<u32>,i:u32)->u32 {return nodes.at_or(i+1,nodes.at_or(0,0));}

pub fn box(half:r.Point)->Primitive {
    let x=half.x;
    let y=half.y;
    let z=half.z;
    let vertices=[r.point(-x,-y,-z),r.point(x,-y,-z),r.point(x,y,-z),r.point(-x,y,-z),
        r.point(-x,-y,z),r.point(x,-y,z),r.point(x,y,z),r.point(-x,y,z)];
    let faces=[face([0,3,2,1],negative(front())),face([4,5,6,7],front()),face([0,1,5,4],negative(up())),
        face([1,2,6,5],right()),face([2,3,7,6],up()),face([3,0,4,7],negative(right()))];
    let edges=[edge(0,3),edge(3,2),edge(2,1),edge(1,0),edge(4,5),edge(5,6),edge(6,7),edge(7,4),
        edge(1,5),edge(4,0),edge(2,6),edge(3,7)];
    return Primitive{points:vertices,faces:faces,edges:edges,radius:0f64};
}
pub fn capsule(a:r.Point,b:r.Point,radius:f64)->Primitive {
    return Primitive{points:[a,b],radius:radius,edges:[edge(0,1)],faces:[]};
}
fn transform(p:Primitive,position:r.Point,rotation:r.Matrix)->Primitive {
    let vertices=p.points.map(fn(v)=>r.add(position,r.apply(rotation,v)));
    let normals=p.faces.map(fn(f)=>face(f.nodes,r.apply(rotation,f.normal)));
    return Primitive{..p,points:vertices,faces:normals};
}
pub fn offsetBox(half:r.Point,at:r.Point,turn:f64)->Primitive {
    return transform(box(half),at,g.rot(up(),turn));
}
fn at(points:List<r.Point>,i:u32)->r.Point {return points.at_or(i,r.zero());}
fn vertex(points:List<r.Point>,ids:List<u32>,i:u32)->r.Point {return at(points,ids.at_or(i,0));}
fn distinct(points:List<r.Point>)->Bool {
    var seen:List<r.Point>=[];
    var ok:Bool=true;
    for p in points {
        if !is_finite(p.x) || !is_finite(p.y) || !is_finite(p.z) {ok=false;}
        for q in seen {if c.square(r.sub(p,q))==0f64 {ok=false;}}
        seen=seen.concat([p]);
    }
    return ok;
}
fn has(rows:List<u32>,key:u32)->Bool {return foldl(rows,false,fn(i)=>fn(found)=>found || i==key);}
fn boundary(points:List<r.Point>,f:Face)->Bool {
    var ok:Bool=true;
    var seen:List<u32>=[];
    for i in f.nodes {
        let a=at(points,i);
        let side=r.sub(at(points,next(f.nodes,length(seen))),a);
        if i>=length(points) || has(seen,i) || g.len(side)<=eps() {ok=false;}
        for j in f.nodes {
            if r.dot(r.cross(side,r.sub(at(points,j),a)),f.normal)< -eps() {ok=false;}
        }
        seen=seen.concat([i]);
    }
    return ok;
}
fn polygon(points:List<r.Point>,ids:List<u32>,center:r.Point)->Face {
    if length(ids)<3 || length(ids)>24 {return face([],r.zero());}
    let a=vertex(points,ids,0);
    let b=vertex(points,ids,1);
    let d=vertex(points,ids,2);
    let n=g.norm(r.cross(r.sub(b,a),r.sub(d,b)),r.zero());
    let sign=r.dot(n,r.sub(a,center));
    if g.abs(sign)<=eps() {return face([],r.zero());}
    let outward=if sign<0f64 {negative(n)} else {n};
    let ordered=if sign<0f64 {ids.map_indexed(fn(i)=>fn(_)=>ids.at_or(length(ids)-1-i,0))} else {ids};
    let q=face(ordered,outward);
    var ok:Bool=boundary(points,q);
    for p in points {if r.dot(outward,r.sub(p,a))>eps() {ok=false;}}
    for i in ids {if g.abs(r.dot(outward,r.sub(at(points,i),a)))>eps() {ok=false;}}
    return if ok {q} else {face([],r.zero())};
}
fn joined(links:List<Edge>,n:u32)->Bool {
    let seed:List<u32>=[0];
    let seen=repeat_until(n,seed,fn(rows)=>length(rows)==n,fn(i)=>fn(rows)=>expand(rows,links));
    return length(seen)==n;
}
fn expand(rows:List<u32>,links:List<Edge>)->List<u32> {
    var result:List<u32>=rows;
    for e in links {
        if has(result,e.a) && !has(result,e.b) {result=result.concat([e.b]);}
        if has(result,e.b) && !has(result,e.a) {result=result.concat([e.a]);}
    }
    return result;
}
fn linked(links:List<Edge>,a:u32,b:u32)->Bool {
    return foldl(links,false,fn(e)=>fn(found)=>found || same(e,a,b));
}
pub fn convex(points:List<r.Point>,polygons:List<List<u32>>)->Result<Primitive,String> {
    let n=length(points);
    if n<4 || n>24 || length(polygons)<4 || length(polygons)>32 || !distinct(points) {return Err("Invalid bounded convex collider");}
    let center=r.scale(foldl(points,r.zero(),fn(v)=>fn(a)=>r.add(a,v)),1f64/f64_from_u32(n));
    let faces=polygons.map(fn(ids)=>polygon(points,ids,center));
    return shell(points,faces);
}
fn shell(points:List<r.Point>,faces:List<Face>)->Result<Primitive,String> {
    var links:List<Edge>=[];
    var paired:List<Edge>=[];
    var ok:Bool=true;
    for f in faces {
        if length(f.nodes)==0 {ok=false;}
        var k:u32=0;
        for i in f.nodes {
            let j=next(f.nodes,k);
            if linked(paired,i,j) {ok=false;}
            if linked(links,i,j) {paired=paired.concat([edge(i,j)]);}
            else {links=links.concat([edge(i,j)]);}
            k=k+1;
        }
    }
    if !ok || length(paired)!=length(links) || !joined(links,length(points)) {return Err("A convex collider needs a closed convex shell");}
    return Ok(Primitive{points:points,faces:faces,edges:links,radius:0f64});
}

fn smaller(a:r.Point,b:r.Point)->r.Point {return r.point(r.min(a.x,b.x),r.min(a.y,b.y),r.min(a.z,b.z));}
fn larger(a:r.Point,b:r.Point)->r.Point {return r.point(r.max(a.x,b.x),r.max(a.y,b.y),r.max(a.z,b.z));}
fn merge(a:Bounds,b:Bounds)->Bounds {return Bounds{low:smaller(a.low,b.low),high:larger(a.high,b.high)};}
fn bounds(p:Primitive)->Bounds {
    let initial=at(p.points,0);
    let lo=foldl(p.points,initial,fn(v)=>fn(prev)=>smaller(prev,v));
    let hi=foldl(p.points,initial,fn(v)=>fn(prev)=>larger(prev,v));
    let pad=r.point(p.radius,p.radius,p.radius);
    return Bounds{low:r.sub(lo,pad),high:r.add(hi,pad)};
}
pub fn half(parts:List<Primitive>)->r.Point {
    var result:r.Point=r.zero();
    for shape in parts {
        let range=bounds(shape);
        result=larger(result,larger(negative(range.low),range.high));
    }
    return result;
}
fn directed(vectors:List<r.Point>,a:r.Point,b:r.Point)->List<r.Point> {
    let d=r.sub(b,a);
    if c.square(d)<=eps()*eps() {return vectors;}
    let v=g.norm(d,r.zero());
    let known=foldl(vectors,false,fn(u)=>fn(found)=>found || g.abs(r.dot(u,v))>1f64-1e-12f64);
    return if known {vectors} else {vectors.concat([v])};
}
fn piece(shape:Primitive,i:u32)->Part {
    let points=shape.points;
    let vectors:List<r.Point>=[];
    let axes=foldl(shape.edges,vectors,fn(e)=>fn(rows)=>directed(rows,at(points,e.a),at(points,e.b)));
    return Part{index:i,shape:shape,vectors:axes,bounds:bounds(shape)};
}
fn zeroBounds()->Bounds {return Bounds{low:r.zero(),high:r.zero()};}
fn vacant()->Part {return Part{index:0,shape:empty(),vectors:[],bounds:zeroBounds()};}
pub fn nothing()->Geometry {return Geometry{parts:[],bounds:zeroBounds(),foot:0};}
// KIT.world.colliders.geometry
pub fn geometry(shapes:List<Primitive>,position:r.Point,rotation:r.Matrix)->Geometry {
    let parts=shapes.map_indexed(fn(i)=>fn(p)=>piece(transform(p,position,rotation),i));
    let first=parts.at_or(0,vacant());
    let full=foldl(parts,first.bounds,fn(p)=>fn(total)=>merge(total,p.bounds));
    let lowest=foldl(parts,first,fn(p)=>fn(q)=>if p.bounds.low.y<q.bounds.low.y {p} else {q});
    return Geometry{parts:parts,bounds:full,foot:lowest.index};
}
pub fn shifted(b:Bounds,d:r.Point)->Bounds {return Bounds{low:r.add(b.low,d),high:r.add(b.high,d)};}
pub fn stretched(b:Bounds,d:r.Point)->Bounds {return merge(b,shifted(b,d));}
pub fn intersects(a:Bounds,b:Bounds)->Bool {
    return a.low.x<=b.high.x+eps() && a.high.x>=b.low.x-eps() &&
        a.low.y<=b.high.y+eps() && a.high.y>=b.low.y-eps() &&
        a.low.z<=b.high.z+eps() && a.high.z>=b.low.z-eps();
}
pub fn midpoint(a:Bounds,b:Bounds)->r.Point {
    return r.scale(r.add(larger(a.low,b.low),smaller(a.high,b.high)),0.5f64);
}
fn greatest(a:c.Gap,b:c.Gap)->c.Gap {return if b.gap>a.gap {b} else {a};}
fn sat(a:Part,b:Part,offset:r.Point)->c.Gap {
    let l=a.shape;
    let h=b.shape;
    var best:c.Gap=c.Gap{gap:-1e280f64,normal:r.zero()};
    for f in l.faces.concat(h.faces) {best=greatest(best,c.separation(l.points,h.points,l.radius,h.radius,f.normal,offset));}
    for u in a.vectors {
        for v in b.vectors {
            let cross=r.cross(u,v);
            if g.len(cross)>eps() {
                best=greatest(best,c.separation(l.points,h.points,l.radius,h.radius,g.norm(cross,r.zero()),offset));
            }
        }
    }
    return best;
}
fn planes(p:Primitive)->List<c.Plane> {
    return p.faces.map(fn(f)=>c.Plane{p:vertex(p.points,f.nodes,0),n:f.normal});
}
fn nearest(a:c.Pair,b:c.Pair)->c.Pair {return if b.d2<a.d2 {b} else {a};}
fn boundaryPair(p:r.Point,q:r.Point,other:Primitive)->c.Pair {
    var best:c.Pair=c.Pair{a:p,b:q,d2:1e280f64};
    let vertices=other.points;
    for f in other.faces {
        let rim=f.nodes.map(fn(i)=>at(vertices,i));
        best=nearest(best,c.near_face(p,rim,f.normal));
        best=nearest(best,c.near_face(q,rim,f.normal));
    }
    for e in other.edges {
        best=nearest(best,c.segments(p,q,at(vertices,e.a),at(vertices,e.b)));
    }
    return best;
}
fn rounded(a:Part,b:Part,offset:r.Point)->c.Gap {
    let p=r.add(at(a.shape.points,0),offset);
    let q=r.add(at(a.shape.points,1),offset);
    let other=b.shape;
    if length(other.faces)>0 && c.clip_ray(planes(other),p,r.sub(q,p),1f64).hit {return sat(a,b,offset);}
    let pair=if length(other.faces)>0 {boundaryPair(p,q,other)}
        else {c.segments(p,q,at(other.points,0),at(other.points,1))};
    return c.radial(pair,a.shape.radius+other.radius,a.vectors.at_or(0,r.zero()),b.vectors.at_or(0,r.zero()));
}
fn separation(a:Part,b:Part,offset:r.Point)->c.Gap {
    if length(a.shape.faces)==0 {return rounded(a,b,offset);}
    if length(b.shape.faces)==0 {
        let inv=rounded(b,a,negative(offset));
        return c.Gap{gap:inv.gap,normal:negative(inv.normal)};
    }
    return sat(a,b,offset);
}
record Contact {hit:Bool,a:u32,b:u32,time:f64,gap:f64,normal:r.Point,limited:Bool,}
pub fn missing()->Contact {return Contact{hit:false,a:0,b:0,time:0f64,gap:0f64,normal:r.zero(),limited:false};}
// KIT.world.colliders.contact
pub fn contact(a:Geometry,b:Geometry)->Contact {
    var best:Contact=missing();
    for l in a.parts {
        for h in b.parts {
            if intersects(l.bounds,h.bounds) {
                let d=separation(l,h,r.zero());
                if d.gap<=eps() && (!best.hit || d.gap<best.gap) {
                    best=Contact{hit:true,a:l.index,b:h.index,time:0f64,gap:d.gap,normal:d.normal,limited:false};
                }
            }
        }
    }
    return best;
}
fn untilContact(l:Part,h:Part,d:r.Point,k:u32,prev:Contact)->Contact {
    let step=separation(l,h,r.scale(d,prev.time));
    let approach=r.dot(d,step.normal);
    if approach<=eps() {return Contact{..prev,time:2f64};}
    if step.gap<=eps() || k==47 {
        return Contact{hit:true,a:l.index,b:h.index,time:prev.time,gap:step.gap,normal:step.normal,limited:step.gap>eps()};
    }
    return Contact{..prev,time:prev.time+step.gap/approach};
}
fn sweepPair(l:Part,h:Part,d:r.Point,best:Contact,slide:Bool)->Contact {
    let wide=stretched(l.bounds,d);
    if slide && (wide.low.y>=h.bounds.high.y-eps() || wide.high.y<=h.bounds.low.y+eps()) {return best;}
    if !intersects(wide,h.bounds) {return best;}
    let hit=repeat_until(48,missing(),fn(q)=>q.hit || q.time>1f64 || (best.hit && q.time>=best.time),
        fn(k)=>fn(q)=>untilContact(l,h,d,k,q));
    return if hit.hit {hit} else {best};
}
// KIT.world.colliders.sweep
pub fn sweep(a:Geometry,b:Geometry,d:r.Point,slide:Bool)->Contact {
    var best:Contact=missing();
    for l in a.parts {
        for h in b.parts {best=sweepPair(l,h,d,best,slide);}
    }
    return best;
}
