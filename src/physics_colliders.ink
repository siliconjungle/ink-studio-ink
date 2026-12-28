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
record Bend {half:r.Point,axis:u32,offsets:List<r.Point>,position:r.Point,rotation:r.Matrix,}
record Geometry {position:r.Point,rotation:r.Matrix,bend:Option<Bend>,id:String,material:String,parts:List<Part>,bounds:Bounds,foot:u32,}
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
fn bounded(v:r.Point)->Bool {
    return g.abs(v.x)<=10000f64 && g.abs(v.y)<=10000f64 && g.abs(v.z)<=10000f64;
}
fn direction(side:r.Point,forward:r.Point,i:u32)->r.Point {
    let theta=r.pi()*f64_from_u32(i)*0.125f64;
    return r.add(r.scale(side,g.cos(theta)),r.scale(forward,g.sin(theta)));
}
fn ring(directions:List<r.Point>,center:r.Point,radius:f64)->List<r.Point> {
    return directions.map(fn(v)=>g.mad(center,v,radius));
}
fn dome(a:r.Point,b:r.Point,radius:f64)->List<r.Point> {
    let axis=g.norm(r.sub(b,a),up());
    let side=g.perp(axis);
    let forward=r.cross(axis,side);
    let directions=buffer_fill(16,0).freeze().map_indexed(fn(i)=>fn(q)=>direction(side,forward,i));
    var points:List<r.Point>=ring(directions,a,radius);
    for i in 0..4 {
        let angle=r.pi()*f64_from_u32(i)*0.125f64;
        let center=g.mad(b,axis,radius*g.sin(angle));
        points=points.concat(ring(directions,center,radius*g.cos(angle)));
    }
    return points.concat([g.mad(b,axis,radius)]);
}
fn facet(points:List<r.Point>,nodes:List<u32>)->Face {
    let a=vertex(points,nodes,0);
    let x=r.sub(vertex(points,nodes,1),a);
    let y=r.sub(vertex(points,nodes,2),a);
    return face(nodes,g.norm(r.cross(x,y),up()));
}
// The original flat foot is a closed 16-sided prism and four dome bands.
// Keeping the faces (including their order) preserves rim misses and exact
// facet normals. A shortened rounded segment changes the supporting plane.
pub fn flatCapsule(a:r.Point,b:r.Point,radius:f64)->Result<Primitive,String> {
    if !bounded(a) || !bounded(b) || g.dist(a,b)<eps() || !is_finite(radius) || radius<0.005f64 || radius>10000f64 {
        return Err("Invalid flat-bottom capsule");
    }
    let points=dome(a,b,radius);
    let bottom=buffer_fill(16,0).freeze().map_indexed(fn(i)=>fn(q)=>15-i);
    var faces:Buffer<Face>=buffer([facet(points,bottom)]);
    for row in 0..4 {
        for i in 0..16 {
            let j:u32=if i==15 {0} else {i+1};
            let k=row*16;
            faces=faces.push(facet(points,[k+i,k+j,k+j+16,k+i+16]));
        }
    }
    for i in 0..16 {
        let j:u32=if i==15 {0} else {i+1};
        faces=faces.push(facet(points,[64+i,64+j,80]));
    }
    return shell(points,faces.freeze());
}
fn distinct(points:List<r.Point>)->Bool {
    var seen:List<r.Point>=[];
    var ok:Bool=true;
    for p in points {
        if !bounded(p) {ok=false;}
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
pub fn nothing()->Geometry {return Geometry{position:r.zero(),rotation:r.identity(),bend:None,id:"",material:"",parts:[],bounds:zeroBounds(),foot:0};}
// Ground, cloth and impulse measurements only need the extrema of a
// transformed member. Do not build the separating axes for those queries.
record Envelope {bounds:Bounds,foot:u32,}
pub fn extent(p:Primitive,position:r.Point,rotation:r.Matrix)->Bounds {
    let vertices=p.points.map(fn(v)=>r.add(position,r.apply(rotation,v)));
    return bounds(Primitive{..p,points:vertices});
}
pub fn envelope(shapes:List<Primitive>,position:r.Point,rotation:r.Matrix)->Envelope {
    let bounds=shapes.map(fn(p)=>extent(p,position,rotation));
    let start=Envelope{bounds:bounds.at_or(0,zeroBounds()),foot:0};
    return repeat_until(length(bounds),start,fn(q)=>false,
        fn(i)=>fn(q)=>include(q,bounds.at_or(i,zeroBounds()),i));
}
fn include(prev:Envelope,b:Bounds,i:u32)->Envelope {
    return Envelope{bounds:merge(prev.bounds,b),foot:if b.low.y<prev.bounds.low.y {i} else {prev.foot}};
}
// KIT.world.colliders.geometry
pub fn geometry(shapes:List<Primitive>,position:r.Point,rotation:r.Matrix)->Geometry {
    let parts=shapes.map_indexed(fn(i)=>fn(p)=>piece(transform(p,position,rotation),i));
    let first=parts.at_or(0,vacant());
    let full=foldl(parts,first.bounds,fn(p)=>fn(total)=>merge(total,p.bounds));
    let lowest=foldl(parts,first,fn(p)=>fn(q)=>if p.bounds.low.y<q.bounds.low.y {p} else {q});
    return Geometry{position:position,rotation:rotation,bend:None,id:"",material:"",parts:parts,bounds:full,foot:lowest.index};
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
fn compareAxis(a:Primitive,b:Primitive,axis:r.Point,offset:r.Point,best:c.Gap)->c.Gap {
    return greatest(best,c.separation(a.points,b.points,a.radius,b.radius,axis,offset));
}
fn crossAxis(a:Primitive,b:Primitive,cross:r.Point,offset:r.Point,best:c.Gap)->c.Gap {
    if g.len(cross)<=eps() {return best;}
    return compareAxis(a,b,g.norm(cross,r.zero()),offset,best);
}
fn sat(a:Part,b:Part,offset:r.Point)->c.Gap {
    let seed=c.Gap{gap:-1e280f64,normal:r.zero()};
    let faces=foldl(a.shape.faces.concat(b.shape.faces),seed,fn(f)=>fn(best)=>compareAxis(a.shape,b.shape,f.normal,offset,best));
    return foldl(a.vectors,faces,fn(u)=>fn(row)=>foldl(b.vectors,row,fn(v)=>fn(best)=>
        crossAxis(a.shape,b.shape,r.cross(u,v),offset,best)));
}
fn planes(p:Primitive)->List<c.Plane> {
    return p.faces.map(fn(f)=>c.Plane{p:vertex(p.points,f.nodes,0),n:f.normal});
}
fn nearest(a:c.Pair,b:c.Pair)->c.Pair {return if b.d2<a.d2 {b} else {a};}
fn boundaryPair(p:r.Point,q:r.Point,other:Primitive)->c.Pair {
    let seed=c.Pair{a:p,b:q,d2:1e280f64};
    let vertices=other.points;
    let faces=foldl(other.faces,seed,fn(f)=>fn(best)=>closestEnds(p,q,f,vertices,best));
    return foldl(other.edges,faces,fn(e)=>fn(best)=>nearest(best,c.segments(p,q,at(vertices,e.a),at(vertices,e.b))));
}
fn closestEnds(p:r.Point,q:r.Point,f:Face,vertices:List<r.Point>,best:c.Pair)->c.Pair {
    let first=projectEnd(best,p,f,vertices);
    return projectEnd(first,q,f,vertices);
}
fn inside(p:r.Point,f:Face,vertices:List<r.Point>,i:u32)->Bool {
    let a=vertex(vertices,f.nodes,i);
    let b=at(vertices,next(f.nodes,i));
    return r.dot(r.cross(r.sub(b,a),r.sub(p,a)),f.normal)>= -eps();
}
// An endpoint outside the face projects onto an edge. The segment pass
// below tests every edge against the whole axis, including both endpoints.
fn projectEnd(best:c.Pair,p:r.Point,f:Face,vertices:List<r.Point>)->c.Pair {
    let offset=r.dot(f.normal,r.sub(p,vertex(vertices,f.nodes,0)));
    if offset*offset>=best.d2 {return best;}
    let q=g.mad(p,f.normal,-offset);
    if !repeat_until(length(f.nodes),true,fn(valid)=>!valid,fn(i)=>fn(valid)=>inside(q,f,vertices,i)) {return best;}
    return nearest(best,c.pair(p,q));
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
    return foldl(a.parts,missing(),fn(l)=>fn(row)=>foldl(b.parts,row,fn(h)=>fn(best)=>contactPair(l,h,best)));
}
fn contactPair(l:Part,h:Part,best:Contact)->Contact {
    if !intersects(l.bounds,h.bounds) {return best;}
    let d=separation(l,h,r.zero());
    if d.gap<=eps() && (!best.hit || d.gap<best.gap) {
        return Contact{hit:true,a:l.index,b:h.index,time:0f64,gap:d.gap,normal:d.normal,limited:false};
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
    if c.square(d)<=eps()*eps() {return missing();}
    return foldl(a.parts,missing(),fn(l)=>fn(row)=>foldl(b.parts,row,fn(h)=>fn(best)=>sweepPair(l,h,d,best,slide)));
}

fn partDistance(part:Part,point:r.Point,fast:Bool)->f64 {
    let shape=part.shape;
    let points=shape.points;
    if length(shape.faces)==0 {return c.capsule_distance(point,at(points,0),at(points,1),shape.radius);}
    let plane=c.plane_distance(planes(shape),point);
    if fast || plane<=0f64 {return plane;}
    var best:f64=1e280f64;
    for f in shape.faces {
        let rim=f.nodes.map(fn(i)=>at(points,i));
        let q=c.near_face(point,rim,f.normal);
        best=r.min(best,q.d2);
    }
    return sqrt(best);
}
// KIT.world.colliders.distance
// Rest distance avoids internal segment caps. Outside, the precise query
// still measures the closest point of the deformed surface.
fn offsetAt(b:Bend,p:r.Point)->r.Point {
    let u=r.sat(0.5f64+0.5f64*c.dim(p,b.axis)/c.dim(b.half,b.axis))*f64_from_u32(length(b.offsets)-1);
    let i=u32_from_f64(floor(u)).fold(fn(k)=>k,fn(e)=>0);
    let a=at(b.offsets,i);
    return g.mad(a,r.sub(at(b.offsets,i+1),a),u-floor(u));
}
pub fn bendPoint(b:Bend,p:r.Point)->r.Point {return r.add(p,offsetAt(b,p));}
pub fn unbend(b:Bend,p:r.Point)->r.Point {return r.sub(p,offsetAt(b,p));}
fn restGap(b:Bend,p:r.Point)->f64 {
    return c.box_distance(unbend(b,r.apply(r.transpose(b.rotation),r.sub(p,b.position))),b.half);
}
pub fn distance(shape:Geometry,p:r.Point,fast:Bool)->f64 {
    if shape.bend!=None {
        let d=shape.bend.fold(fn(b)=>restGap(b,p),fn(e)=>1e280f64);
        if d<=0f64 || fast {return d;}
    }
    return foldl(shape.parts,1e280f64,fn(part)=>fn(best)=>r.min(best,partDistance(part,p,fast)));
}
pub fn identified(id:String,material:String,shapes:List<Primitive>,position:r.Point,rotation:r.Matrix)->Geometry {
    return Geometry{..geometry(shapes,position,rotation),id:id,material:material};
}
record Entry {id:String,material:String,part:u32,ray:c.Ray,}
fn ordered(hits:List<Entry>,q:Entry)->List<Entry> {
    let i:u32=repeat_until(length(hits),0,fn(k)=>hits.at_or(k,q).ray.t>q.ray.t,fn(k)=>fn(v)=>v+1);
    return hits.take(i).concat([q]).concat(hits.drop(i));
}
fn cast(part:Part,from:r.Point,axis:r.Point,span:f64)->c.Ray {
    let shape=part.shape;
    if length(shape.faces)>0 {return c.clip_ray(planes(shape),from,axis,span);}
    return c.ray_capsule(at(shape.points,0),at(shape.points,1),shape.radius,from,axis,span);
}
fn buried(shape:Geometry,index:u32,point:r.Point)->Bool {
    return foldl(shape.parts,false,fn(p)=>fn(hit)=>hit || (p.index!=index && partDistance(p,point,true)< -eps()));
}
// KIT.world.colliders.ray
pub fn ray(shape:Geometry,from:r.Point,axis:r.Point,span:f64)->List<Entry> {
    var result:List<Entry>=[];
    for part in shape.parts {
        let hit=cast(part,from,axis,span);
        if hit.hit && r.dot(hit.normal,axis)< -eps() && !buried(shape,part.index,hit.point) {
            result=ordered(result,Entry{id:shape.id,material:shape.material,part:part.index,ray:hit});
        }
    }
    return result;
}
// KIT.world.colliders.columns
pub fn columns(shape:Geometry,x:f64,z:f64,low:f64,high:f64)->List<Entry> {
    return ray(shape,r.point(x,high,z),negative(up()),high-low);
}

fn bentPoint(b:Bend,p:r.Point,i:u32)->r.Point {
    let j=if c.dim(p,b.axis)>0f64 {i+1} else {i};
    let v=(2f64*f64_from_u32(j)/f64_from_u32(length(b.offsets)-1)-1f64)*c.dim(b.half,b.axis);
    let q=if b.axis==0 {r.point(v,p.y,p.z)} else {if b.axis==1 {r.point(p.x,v,p.z)} else {r.point(p.x,p.y,v)}};
    return r.add(q,at(b.offsets,j));
}
fn bentFace(points:List<r.Point>,f:Face)->Face {
    let n=facet(points,f.nodes).normal;
    return face(f.nodes,if r.dot(n,f.normal)<0f64 {negative(n)} else {n});
}
fn section(b:Bend,base:Primitive,i:u32)->Primitive {
    let points=base.points.map(fn(p)=>bentPoint(b,p,i));
    return Primitive{..base,points:points,faces:base.faces.map(fn(f)=>bentFace(points,f))};
}
fn sections(b:Bend)->List<Primitive> {
    let base=box(b.half);
    return b.offsets.take(length(b.offsets)-1).map_indexed(fn(i)=>fn(p)=>section(b,base,i));
}
pub fn beam(id:String,material:String,b:Bend)->Result<Geometry,String> {
    if b.axis>2 || length(b.offsets)<2 || !(b.half.x>0f64 && b.half.y>0f64 && b.half.z>0f64) {
        return Err("Invalid bent box sections");
    }
    let parts=sections(b);
    return Ok(Geometry{..identified(id,material,parts,b.position,b.rotation),bend:Some(b)});
}

// Recover the painted face normal from the slope of the current segment.
pub fn restNormal(b:Bend,p:r.Point,n:r.Point)->r.Point {
    let extent=c.dim(b.half,b.axis);
    let count=f64_from_u32(length(b.offsets)-1);
    let span=2f64*extent/count;
    let u=r.min(count-1f64,r.max(0f64,floor((c.dim(p,b.axis)+extent)/span)));
    let i=g.unsigned(u);
    let slope=r.dot(n,r.sub(at(b.offsets,i+1),at(b.offsets,i)))/span;
    let direction=if b.axis==0 {right()} else {if b.axis==1 {up()} else {front()}};
    return g.mad(n,direction,slope);
}

// pu40 sweepTurn. Bound the travel by the furthest participating vertex.
// A yaw can slide over a supporting surface. Tilting can hit it.
record TurnPair {left:Part,against:List<Part>,radius:f64,}
fn turnReach(p:r.Point,pivot:r.Point,upright:Bool)->f64 {
    let d=r.sub(p,pivot);
    return if upright {g.len(r.point(d.x,0f64,d.z))} else {g.len(d)};
}
fn turnCandidate(l:Part,h:Part,path:Bounds,d:r.Point,upright:Bool)->Bool {
    let b=h.bounds;
    if upright && (l.bounds.low.y+r.min(0f64,d.y)>=b.high.y-eps() ||
        l.bounds.high.y+r.max(0f64,d.y)<=b.low.y+eps()) {return false;}
    if !upright && (path.low.y>b.high.y || path.high.y<b.low.y) {return false;}
    return path.low.x<=b.high.x && path.low.z<=b.high.z && path.high.x>=b.low.x && path.high.z>=b.low.z;
}
fn turnPair(p:Part,pivot:r.Point,b:Geometry,d:r.Point,upright:Bool)->TurnPair {
    let radius=p.shape.radius+foldl(p.shape.points,0f64,fn(v)=>fn(old)=>r.max(old,turnReach(v,pivot,upright)));
    let extent=r.point(radius,radius,radius);
    let path=stretched(Bounds{low:r.sub(pivot,extent),high:r.add(pivot,extent)},d);
    let rows=b.parts.filter(fn(h)=>turnCandidate(p,h,path,d,upright));
    return TurnPair{left:p,against:rows,radius:radius};
}
fn leastGap(l:Part,h:Part,best:Contact)->Contact {
    let q=separation(l,h,r.zero());
    if best.hit && best.gap<=q.gap {return best;}
    return Contact{hit:true,a:l.index,b:h.index,time:0f64,gap:q.gap,normal:q.normal,limited:false};
}
fn turned(pair:TurnPair,offset:r.Point,rot:r.Matrix,initial:Bool,best:Contact)->Contact {
    let l=if initial {pair.left} else {piece(transform(pair.left.shape,offset,rot),pair.left.index)};
    return foldl(pair.against,best,fn(h)=>fn(old)=>leastGap(l,h,old));
}
fn sweepTurn(a:Geometry,b:Geometry,d:r.Point,axis:r.Point,angle:f64,upright:Bool)->Contact {
    let pairs=a.parts.map(fn(p)=>turnPair(p,a.position,b,d,upright)).filter(fn(p)=>length(p.against)>0);
    if length(pairs)==0 {return missing();}
    let reach=foldl(pairs,0f64,fn(p)=>fn(old)=>r.max(old,p.radius));
    let travel=g.len(d)+reach*g.abs(angle);
    var t:f64=0f64;
    var k:u32=0;
    var result:Contact=missing();
    while t<1f64 && !result.hit limit 64 {
        let rot=g.rot(axis,angle*t);
        let offset=r.sub(g.mad(a.position,d,t),r.apply(rot,a.position));
        let first=t==0f64;
        let q=foldl(pairs,missing(),fn(p)=>fn(old)=>turned(p,offset,rot,first,old));
        if q.gap<=eps() || k==63 {result=Contact{..q,time:t,limited:q.gap>eps()};}
        else {t=if travel>0f64 {t+q.gap/travel} else {1f64};}
        k=k+1;
    }
    return result;
}
pub fn sweepYaw(a:Geometry,b:Geometry,d:r.Point,angle:f64)->Contact {
    return sweepTurn(a,b,d,up(),angle,true);
}
pub fn sweepRotation(a:Geometry,b:Geometry,d:r.Point,target:r.Matrix)->Contact {
    let q=g.axisAngle(r.multiply(target,r.transpose(a.rotation)));
    if q.angle==0f64 {return sweep(a,b,d,true);}
    return sweepTurn(a,b,d,q.axis,q.angle,turnReach(q.axis,r.zero(),true)<eps());
}

// Authored colliders retain bounds on source dimensions. The unchecked
// primitives above also serve internal geometry with already posed vertices.
record Local {parts:List<Primitive>,half:r.Point,}
pub fn localBox(size:r.Point,center:r.Point,turn:f64)->Result<Primitive,String> {
    if !bounded(center) || !bounded(size) || !is_finite(turn) ||
        size.x<0.005f64 || size.y<0.005f64 || size.z<0.005f64 {return Err("Invalid box collider");}
    return Ok(offsetBox(size,center,turn));
}
pub fn localCapsule(a:r.Point,b:r.Point,radius:f64,flat:Bool)->Result<Primitive,String> {
    if flat {return flatCapsule(a,b,radius);}
    if !bounded(a) || !bounded(b) || !(radius>=0.005f64 && radius<=10000f64) {return Err("Invalid capsule collider");}
    return Ok(capsule(a,b,radius));
}
pub fn local(rows:List<Result<Primitive,String>>)->Result<Local,String> {
    if length(rows)==0 || length(rows)>12 {return Err("Invalid bounded collider compound");}
    let parts=rows.map(fn(row)=>row.fold(fn(p)=>p,fn(e)=>empty()));
    if !foldl(parts,true,fn(p)=>fn(ok)=>ok && length(p.points)>0) {return Err("Invalid collider part");}
    return Ok(Local{parts:parts,half:half(parts)});
}
