module StudioGeometryProfile;
import "rig.ink" as r;
import "geometry_math.ink" as m;

record UV { x:f64,y:f64, }
fn uv(x:f64,y:f64)->UV { return UV{x:x,y:y}; }
fn length2(x:f64,y:f64)->f64 {
    let scale=r.max(m.abs(x),m.abs(y));
    if scale==0f64 { return 0f64; }
    let a=x/scale;
    let b=y/scale;
    return scale*sqrt(a*a+b*b);
}
fn sq()->f64 { return 0.7071067811865476f64; }
fn stairs(a:f64,b:f64,radius:f64,n:f64)->f64 {
    let s=radius/n;
    let u=b-radius;
    return r.min(r.min(a,b),0.5f64*(u+a+m.abs(m.mod(u-a+s,2f64*s)-s)));
}
fn columns(a:f64,b:f64,radius:f64,n:f64)->f64 {
    if !(a<radius && b<radius) { return r.min(a,b); }
    let c=radius*sqrt(2f64)/((n-1f64)*2f64+sqrt(2f64));
    let x=(a+b)*sq()-sq()*radius+c*sqrt(2f64);
    let raw=(b-a)*sq()+(if m.mod(n,2f64)==1f64 { c } else { 0f64 });
    let y=m.mod(raw+c,c*2f64)-c;
    return r.min(r.min(r.min(length2(x,y)-c,x),a),b);
}
fn rounded(a:f64,b:f64,radius:f64)->f64 {
    return r.min(-radius,r.max(a,b))+length2(r.max(radius+a,0f64),r.max(radius+b,0f64));
}
pub fn join(kind:String,a:f64,b:f64,radius:f64,n:f64)->f64 {
    if kind=="union" { return r.min(a,b); }
    if kind=="cut" { return r.max(a,-b); }
    if kind=="common" { return r.max(a,b); }
    if kind=="round" { return -rounded(-a,-b,radius); }
    if kind=="cutRound" { return rounded(a,-b,radius); }
    if kind=="commonRound" { return rounded(a,b,radius); }
    if kind=="chamfer" { return r.min(r.min(a,b),(a-radius+b)*sq()); }
    if kind=="cutChamfer" { return r.max(r.max(a,-b),(a+radius-b)*sq()); }
    if kind=="commonChamfer" { return r.max(r.max(a,b),(a+radius+b)*sq()); }
    if kind=="stairs" { return stairs(a,b,radius,n); }
    if kind=="cutStairs" { return -stairs(-a,b,radius,n); }
    if kind=="commonStairs" { return -stairs(-a,-b,radius,n); }
    if kind=="columns" { return columns(a,b,radius,n); }
    if kind=="cutColumns" { return -columns(-a,b,radius,n); }
    if kind=="pipe" { return length2(a,b)-radius; }
    if kind=="engrave" { return r.max(a,(a+radius-m.abs(b))*sq()); }
    let width=if n==0f64 { radius } else { n };
    if kind=="groove" { return r.max(a,r.min(a+radius,width-m.abs(b))); }
    return r.min(a,r.max(a-radius,m.abs(b)-width));
}
pub fn revolvePoint(c:r.Point,radius:f64,y:f64,angle:f64)->r.Point {
    return r.point(c.x+m.cos(angle)*radius,c.y+y,c.z+m.sin(angle)*radius);
}

fn indices(n:u32)->List<u32> { return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i); }
fn vertex(k:u32,count:u32,a:f64,b:f64,rotation:f64,gear:Bool)->UV {
    let step=if gear { 0.5f64 } else { 0f64 };
    let angle=rotation+(f64_from_u32(k)+step)/f64_from_u32(count)*r.tau();
    let large=if gear { (k & 3)<2 } else { (k & 1)==0 };
    let radius=if large { a } else { b };
    return uv(m.cos(angle)*radius,m.sin(angle)*radius);
}
pub fn outline(count:u32,a:f64,b:f64,rotation:f64,gear:Bool)->List<UV> {
    return indices(count).map(fn(k)=>vertex(k,count,a,b,rotation,gear));
}
pub fn rect(width:f64,height:f64)->List<UV> {
    let x=width/2f64;
    let y=height/2f64;
    return [uv(-x,-y),uv(x,-y),uv(x,y),uv(-x,y)];
}
pub fn combine(outer:u32,holes:u32)->List<u32> { return indices(outer).concat(indices(holes).map(fn(i)=>i+outer)); }
record Span { lo:UV,hi:UV, }
fn extend(b:Span,p:UV)->Span {
    return Span{lo:uv(r.min(b.lo.x,p.x),r.min(b.lo.y,p.y)),hi:uv(r.max(b.hi.x,p.x),r.max(b.hi.y,p.y))};
}
fn span(loops:List<List<UV>>)->Span {
    let start=Span{lo:uv(1e9f64,1e9f64),hi:uv(-1e9f64,-1e9f64)};
    return foldl(loops,start,fn(path)=>fn(b)=>foldl(path,b,fn(p)=>fn(bounds)=>extend(bounds,p)));
}
pub fn fit(loops:List<List<UV>>,size:f64)->List<List<UV>> {
    let b=span(loops);
    let k=size/r.max(b.hi.x-b.lo.x,b.hi.y-b.lo.y);
    let x=(b.lo.x+b.hi.x)/2f64;
    let y=(b.lo.y+b.hi.y)/2f64;
    return loops.map(fn(path)=>path.map(fn(p)=>uv((p.x-x)*k,-(p.y-y)*k)));
}

// Store each edge once. The parity rule also supports disconnected shapes
// and holes with either winding order.
record Edge { a:UV,b:UV,dx:f64,dy:f64,squared:f64, }
fn edge(a:UV,b:UV)->Edge {
    let dx=b.x-a.x;
    let dy=b.y-a.y;
    return Edge{a:a,b:b,dx:dx,dy:dy,squared:dx*dx+dy*dy};
}
fn ring(points:List<UV>)->List<Edge> {
    let n=length(points);
    return points.map_indexed(fn(i)=>fn(p)=>edge(p,points.at_or(rem_or(i+1,n,0),p)));
}
pub fn edges(loops:List<List<UV>>)->List<Edge> {
    let result:Buffer<Edge>=Buffer.empty();
    return foldl(loops,result,fn(points)=>fn(out)=>foldl(ring(points),out,fn(e)=>fn(rows)=>rows.push(e))).freeze();
}
record Nearest { squared:f64,delta:UV,overflow:f64,inside:Bool, }
fn probe(e:Edge,p:UV,prior:Nearest,solid:Bool)->Nearest {
    let u=p.x-e.a.x;
    let v=p.y-e.a.y;
    let t=r.sat((u*e.dx+v*e.dy)/(if e.squared==0f64 { 1f64 } else { e.squared }));
    let x=u-t*e.dx;
    let y=v-t*e.dy;
    let dd=x*x+y*y;
    let dx=if solid { v/e.dy*e.dx } else { e.dx*v/e.dy };
    let flip=(e.a.y>p.y)!=(e.b.y>p.y) && p.x<dx+e.a.x;
    let sign=prior.inside!=flip;
    if dd<prior.squared { return Nearest{squared:dd,delta:uv(x,y),overflow:prior.overflow,inside:sign}; }
    let limit=if !is_finite(dd) { r.min(prior.overflow,length2(x,y)) } else { prior.overflow };
    return Nearest{..prior,inside:sign,overflow:limit};
}
pub fn distance(rows:List<Edge>,x:f64,y:f64,solid:Bool)->f64 {
    let p=uv(x,y);
    let inf=f64_from_bits(9218868437227405312);
    let start=Nearest{squared:if solid { 1e18f64 } else { inf },delta:uv(0f64,0f64),overflow:inf,inside:false};
    let q=foldl(rows,start,fn(e)=>fn(state)=>probe(e,p,state,solid));
    let d=if solid { sqrt(q.squared) } else { if is_finite(q.squared) { length2(q.delta.x,q.delta.y) } else { q.overflow } };
    return if q.inside { -d } else { d };
}

// Ear clipping preserves the input indices, including collinear boundary
// vertices when a cap has to reuse an existing side wall.
fn turn(a:UV,b:UV,c:UV)->f64 { return (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x); }
fn get(points:List<UV>,i:u32)->UV { return points.at_or(i,uv(0f64,0f64)); }
record Face { a:u32,b:u32,c:u32, }
fn corner(ids:List<u32>,i:u32)->Face {
    let n=length(ids);
    return Face{a:ids.at_or(if i==0 { n-1 } else { i-1 },0),b:ids.at_or(i,0),c:ids.at_or(rem_or(i+1,n,0),0)};
}
fn covered(points:List<UV>,face:Face,j:u32)->Bool {
    if j==face.a || j==face.b || j==face.c { return false; }
    let a=get(points,face.a);
    let b=get(points,face.b);
    let c=get(points,face.c);
    let v=get(points,j);
    return turn(a,b,v)>= -1e-10f64 && turn(b,c,v)>= -1e-10f64 && turn(c,a,v)>= -1e-10f64;
}
record Ear { index:u32,found:Bool,drop:Bool, }
fn selectEar(points:List<UV>,ids:List<u32>,keep:Bool,i:u32)->Ear {
    let f=corner(ids,i);
    let area=turn(get(points,f.a),get(points,f.b),get(points,f.c));
    let flat=m.abs(area)<1e-10f64;
    if flat { return Ear{index:i,found:!keep,drop:true}; }
    let blocked=area<0f64 || foldl(ids,false,fn(j)=>fn(hit)=>hit || covered(points,f,j));
    return Ear{index:i,found:!blocked,drop:false};
}
record Polygon { ids:List<u32>,faces:Buffer<Face>,ok:Bool, }
fn clip(points:List<UV>,keep:Bool,polygon:Polygon)->Polygon {
    let ids=polygon.ids;
    let ear=repeat_until(length(ids),Ear{index:0,found:false,drop:false},fn(s)=>s.found,
        fn(i)=>fn(s)=>selectEar(points,ids,keep,i));
    if !ear.found { return Polygon{..polygon,ok:false}; }
    let next=ids.take(ear.index).concat(ids.drop(ear.index+1));
    let out=if ear.drop { polygon.faces } else { polygon.faces.push(corner(ids,ear.index)) };
    return Polygon{ids:next,faces:out,ok:true};
}
record Cap { error:u32,faces:List<Face>, }
pub fn triangulate(points:List<UV>,keep:Bool)->Cap {
    let area=foldl(ring(points),0f64,fn(e)=>fn(sum)=>sum+e.a.x*e.b.y-e.a.y*e.b.x);
    let n=length(points);
    if m.abs(area)<1e-10f64 || n<3 { return Cap{error:1,faces:[]}; }
    let ids=indices(n).map(fn(i)=>if area<0f64 { n-i-1 } else { i });
    let blank=Polygon{ids:ids,faces:Buffer.empty(),ok:true};
    let end=repeat_until(n-3,blank,fn(p)=>!p.ok,fn(i)=>fn(p)=>clip(points,keep,p));
    if !end.ok { return Cap{error:2,faces:[]}; }
    return Cap{error:0,faces:end.faces.push(corner(end.ids,1)).freeze()};
}

// Straight extrusions, spun profiles and cushions use the same sampled
// boundary. Build edge midpoints in author order before sampling cap rows.
record Shape {
    edges:List<Edge>,bounds:Span,center:r.Point,frame:r.Matrix,depth:f64,rounding:f64,width:f64,back:f64,
}
fn lattice(a:f64,b:f64,step:f64)->List<f64> {
    if step<=0f64 || b<a { return [a]; }
    let count=m.unsigned(ceil((b-a)/step)+2f64);
    var out:Buffer<f64>=Buffer.empty();
    var v:f64=a;
    for i in indices(count) {
        if v<=b { out=out.push(v); }
        v=v+step;
    }
    return out.freeze();
}
fn insideRadius(shape:Shape)->f64 {
    let lo=shape.bounds.lo;
    let hi=shape.bounds.hi;
    let xs=lattice(lo.x,hi.x,(hi.x-lo.x)/24f64);
    let ys=lattice(lo.y,hi.y,(hi.y-lo.y)/24f64);
    var radius:f64=0.001f64;
    for x in xs {
        for y in ys { radius=r.max(radius,-distance(shape.edges,x,y,true)); }
    }
    return radius;
}
pub fn shape(loops:List<List<UV>>,center:r.Point,frame:r.Matrix,depth:f64,rounding:f64,
    puff:Bool,width:f64,back:f64)->Shape {
    let base=Shape{edges:edges(loops),bounds:span(loops),center:center,frame:frame,depth:depth,
        rounding:rounding,width:width,back:back};
    if puff && width==0f64 { return Shape{..base,width:insideRadius(base)}; }
    return base;
}
record Ball { center:r.Point,radius:f64, }
pub fn bound(s:Shape,revolve:Bool)->Ball {
    let a=s.bounds.lo;
    let b=s.bounds.hi;
    if revolve {
        return Ball{center:r.point(s.center.x,s.center.y+(a.y+b.y)*0.5f64,s.center.z),
            radius:length2(b.x,(b.y-a.y)*0.5f64)};
    }
    let size=length2(r.max(m.abs(a.x),m.abs(b.x)),r.max(m.abs(a.y),m.abs(b.y)));
    return Ball{center:s.center,radius:length2(size,s.depth*0.5f64)};
}
fn thickness(s:Shape,inside:f64)->f64 {
    let t=1f64-r.min(inside,s.width)/s.width;
    return s.depth*0.5f64*sqrt(r.max(0f64,1f64-t*t));
}
pub fn shapeDistance(s:Shape,p:r.Point,revolve:Bool,puff:Bool)->f64 {
    let relative=r.sub(p,s.center);
    if revolve { return distance(s.edges,length2(relative.x,relative.z),relative.y,true); }
    let v=r.apply(s.frame,relative);
    let d=distance(s.edges,v.x,v.y,true);
    if puff {
        if d>=0f64 { return length2(d,v.z)*0.9f64; }
        let h=thickness(s,-d)*(if v.z<0f64 { s.back } else { 1f64 });
        return r.max(d*0.9f64,(m.abs(v.z)-h)*0.55f64);
    }
    let x=d+s.rounding;
    let y=m.abs(v.z)-s.depth/2f64+s.rounding;
    return r.min(r.max(x,y),0f64)+length2(r.max(x,0f64),r.max(y,0f64))-s.rounding;
}
fn world(s:Shape,x:f64,y:f64,z:f64)->r.Point {
    return m.mad(m.mad(m.mad(s.center,s.frame.x,x),s.frame.y,y),s.frame.z,z);
}
fn boundary(s:Shape,spacing:f64)->List<UV> {
    var out:Buffer<UV>=Buffer.empty();
    for e in s.edges {
        let n=r.max(1f64,ceil(length2(e.dx,e.dy)/spacing));
        for i in indices(m.unsigned(n)) {
            let t=f64_from_u32(i)+0.5f64;
            out=out.push(uv(e.a.x+e.dx*t/n,e.a.y+e.dy*t/n));
        }
    }
    return out.freeze();
}
fn turned(s:Shape,spacing:f64)->List<r.Point> {
    var row:u32=0;
    var out:Buffer<r.Point>=Buffer.empty();
    for edge in boundary(s,spacing) {
        if edge.x>=0.001f64 {
            row=row+1;
            let count=r.max(3f64,ceil(r.tau()*edge.x/spacing));
            for i in indices(m.unsigned(count)) {
                let angle=(f64_from_u32(i)+f64_from_u32(row & 1)*0.5f64)/count*r.tau();
                out=out.push(revolvePoint(s.center,edge.x,edge.y,angle));
            }
        }
    }
    return out.freeze();
}
fn sides(s:Shape,spacing:f64,puff:Bool)->List<r.Point> {
    let n=if puff { 1f64 } else { r.max(1f64,ceil(s.depth/spacing)) };
    let steps=indices(m.unsigned(n));
    var out:Buffer<r.Point>=Buffer.empty();
    for p in boundary(s,spacing) {
        for i in steps {
            let z= -s.depth/2f64+(f64_from_u32(i)+0.5f64)/n*s.depth;
            out=out.push(world(s,p.x,p.y,z));
        }
    }
    return out.freeze();
}
fn caps(s:Shape,spacing:f64,puff:Bool)->List<r.Point> {
    let xs=lattice(s.bounds.lo.x,s.bounds.hi.x,spacing);
    let ys=lattice(s.bounds.lo.y,s.bounds.hi.y,spacing*0.87f64);
    var out:Buffer<r.Point>=Buffer.empty();
    for x in xs {
        for y in ys {
            let d=distance(s.edges,x,y,true);
            if d<0f64 {
                let z=if puff { thickness(s,-d) } else { -s.depth*0.5f64 };
                out=out.push(world(s,x,y,z));
                out=out.push(world(s,x,y,if puff { -z*s.back } else { -z }));
            }
        }
    }
    return out.freeze();
}
pub fn shapeSamples(s:Shape,res:f64,revolve:Bool,puff:Bool)->List<r.Point> {
    if res<=0f64 { return []; }
    if revolve { return turned(s,res); }
    if puff { return caps(s,res*0.7f64,true).concat(sides(s,res*0.7f64,true)); }
    return sides(s,res,false).concat(caps(s,res,false));
}
pub fn skin(d:f64,size:f64,shell:Bool)->f64 {
    if shell { return m.abs(d)-size/2f64; }
    return d-size;
}
pub fn rough(d:f64,amount:f64)->f64 { return (d+amount)*0.8f64; }
record Plane { n:r.Point,d:f64, }
pub fn convex(planes:List<Plane>,p:r.Point,center:r.Point,rounding:f64)->f64 {
    let q=r.sub(p,center);
    return foldl(planes,-1e9f64,fn(plane)=>fn(best)=>r.max(best,r.dot(plane.n,q)-(plane.d-rounding)))-rounding;
}

fn square(v:f64)->f64 { return v*v; }
fn wrap(v:f64,cell:f64,skip:Bool)->f64 {
    if skip { return 0f64; }
    return square((m.frac(v/cell)-0.5f64)*2f64);
}
pub fn bubble(p:r.Point,d:f64,cell:f64,height:f64,fill:f64,flat:String)->f64 {
    let total=wrap(p.x,cell,flat=="x")+wrap(p.y,cell,flat=="y")+wrap(p.z,cell,flat=="z");
    let amount=1f64-total/(fill*fill);
    return (d-height*(if amount>0f64 { sqrt(amount) } else { 0f64 }))*0.7f64;
}
pub fn reach(height:f64,res:f64)->f64 { return r.max(1.5f64*res,height*0.12f64); }
pub fn minField(values:List<f64>)->f64 {
    if length(values)==1 { return values.at_or(0,1e9f64); }
    return foldl(values,1e9f64,fn(x)=>fn(acc)=>r.min(x,acc));
}

// The regular solids share the normal sets of their duals. Orient the
// supplied face axes before normalising the planes to their inscribed radius.
fn cyclic(a:f64,b:f64)->List<r.Point> {
    return [r.point(0f64,a,b),r.point(b,0f64,a),r.point(a,b,0f64)];
}
fn normals(kind:String)->List<r.Point> {
    if kind=="d4" {
        return [r.point(1f64,1f64,1f64),r.point(1f64,-1f64,-1f64),
            r.point(-1f64,1f64,-1f64),r.point(-1f64,-1f64,1f64)];
    }
    if kind=="d6" {
        return [r.point(1f64,0f64,0f64),r.point(-1f64,0f64,0f64),r.point(0f64,1f64,0f64),
            r.point(0f64,-1f64,0f64),r.point(0f64,0f64,1f64),r.point(0f64,0f64,-1f64)];
    }
    let sign=[1f64,-1f64];
    var cube:Buffer<r.Point>=Buffer.empty();
    var dual:Buffer<r.Point>=Buffer.empty();
    let phi=(1f64+sqrt(5f64))/2f64;
    for a in sign {
        for b in sign {
            for z in sign { cube=cube.push(r.point(a,b,z)); }
            for axis in cyclic(if kind=="d12" { a } else { a/phi },b*phi) { dual=dual.push(axis); }
        }
    }
    if kind=="d8" { return cube.freeze(); }
    if kind=="d12" { return dual.freeze(); }
    if kind=="d20" { return cube.freeze().concat(dual.freeze()); }
    return [];
}
pub fn regular(kind:String,radius:f64,basis:r.Matrix)->List<Plane> {
    let frame=r.transpose(basis);
    return normals(kind).map(fn(n)=>Plane{n:r.apply(frame,n),d:radius});
}

record Facet { index:u32, n:r.Point,d:f64,u:r.Point,v:r.Point,c:r.Point,radius:f64, }
record Poly { planes:List<Plane>,faces:List<Facet>,center:r.Point,radius:f64, }
fn extent(i:u32,f:Plane,planes:List<Plane>)->f64 {
    var best:f64=1e9f64;
    var j:u32=0;
    for g in planes {
        let k=r.dot(f.n,g.n);
        if i!=j && k<=0.999f64 {
            let dist=(g.d-k*f.d)/sqrt(1f64-k*k);
            if dist>0f64 && dist<best { best=dist; }
        }
        j=j+1;
    }
    return best;
}
fn facet(i:u32,p:Plane,c:r.Point,planes:List<Plane>)->Facet {
    let u=if m.abs(p.n.y)>0.98f64 { r.point(1f64,0f64,0f64) } else { m.unit(r.cross(r.point(0f64,1f64,0f64),p.n)) };
    return Facet{index:i,n:p.n,d:p.d,u:u,v:r.cross(p.n,u),c:m.mad(c,p.n,p.d),radius:extent(i,p,planes)};
}
pub fn poly(c:r.Point,planes:List<Plane>)->Poly {
    let rows=planes.map(fn(p)=>Plane{n:m.unit(p.n),d:p.d});
    let faces=rows.map_indexed(fn(i)=>fn(p)=>facet(i,p,c,rows));
    let bound=foldl(faces,0f64,fn(f)=>fn(a)=>r.max(a,length2(f.d,f.radius*2.2f64)));
    return Poly{planes:rows,faces:faces,center:c,radius:bound};
}
fn interior(f:Facet,p:r.Point,polyhedron:Poly,res:f64)->Bool {
    let rel=r.sub(p,polyhedron.center);
    return foldl(polyhedron.faces,true,fn(g)=>fn(ok)=>ok && (g.index==f.index || r.dot(g.n,rel)-g.d<=res*0.3f64));
}
pub fn polySamples(polyhedron:Poly,res:f64)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    if res<=0f64 { return []; }
    for f in polyhedron.faces {
        let limit=m.unsigned(ceil(f.radius*2.4f64/res));
        let steps=indices(limit*2+1);
        for i in steps {
            for j in steps {
                let a=(f64_from_u32(i)-f64_from_u32(limit)+f64_from_u32((j+limit)&1)*0.5f64)*res;
                let b=(f64_from_u32(j)-f64_from_u32(limit))*res*0.87f64;
                let q=m.mad(m.mad(f.c,f.u,a),f.v,b);
                if interior(f,q,polyhedron,res) { out=out.push(q); }
            }
        }
    }
    return out.freeze();
}

// kv-form convex clips an oversized square on each plane. Unlike poly,
// these faces use their clipped lower corner as the sampling origin.
record Patch {n:r.Point,u:r.Point,v:r.Point,o:r.Point,vertices:List<r.Point>,}
record Hull {planes:List<Plane>,patches:List<Patch>,radius:f64,}
fn direction(n:r.Point)->r.Point {
    let size=m.len(n);
    return if size>0f64 {m.divide(n,size)} else {n};
}
fn sliceFace(vertices:List<r.Point>,plane:Plane)->List<r.Point> {
    let n=direction(plane.n);
    var out:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    for a in vertices {
        i=i+1;
        let b=vertices.at_or(i,vertices.at_or(0,r.zero()));
        let sa=r.dot(n,a)-plane.d;
        let sb=r.dot(n,b)-plane.d;
        if sa<=0f64 {out=out.push(a);}
        if (sa<=0f64)!=(sb<=0f64) {out=out.push(m.lerp(a,b,sa/(sa-sb)));}
    }
    return out.freeze();
}
fn patch(f:Plane,i:u32,planes:List<Plane>,big:f64)->Patch {
    let n=direction(f.n);
    let up=if m.abs(n.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let u=direction(r.cross(up,n));
    let v=r.cross(n,u);
    let o=r.scale(n,f.d);
    let a=m.mad(o,u,-big);
    let b=m.mad(o,u,big);
    var poly:List<r.Point>=[m.mad(a,v,-big),m.mad(b,v,-big),m.mad(b,v,big),m.mad(a,v,big)];
    var j:u32=0;
    for plane in planes {
        if i!=j && length(poly)>0 {poly=sliceFace(poly,plane);}
        j=j+1;
    }
    return Patch{n:n,u:u,v:v,o:o,vertices:poly};
}
pub fn hull(input:List<Plane>)->Hull {
    let planes=input.map(fn(p)=>Plane{..p,n:direction(p.n)});
    let big=foldl(planes,0f64,fn(p)=>fn(far)=>r.max(far,m.abs(p.d)))*4f64+1f64;
    let patches=planes.map_indexed(fn(i)=>fn(p)=>patch(p,i,planes,big)).filter(fn(f)=>length(f.vertices)>=3);
    var radius:f64=0f64;
    for f in patches {
        for q in f.vertices {radius=r.max(radius,m.len(q));}
    }
    return Hull{planes:planes,patches:patches,radius:radius+0.02f64};
}
fn limits(face:Patch)->Span {
    var lo:UV=uv(1e9f64,1e9f64);
    var hi:UV=uv(-1e9f64,-1e9f64);
    for q in face.vertices {
        let x=r.dot(face.u,q);
        let y=r.dot(face.v,q);
        lo=uv(r.min(lo.x,x),r.min(lo.y,y));
        hi=uv(r.max(hi.x,x),r.max(hi.y,y));
    }
    return Span{lo:lo,hi:hi};
}
fn patchSamples(face:Patch,planes:List<Plane>,res:f64)->List<r.Point> {
    let span=limits(face);
    let o=r.scale(face.n,r.dot(face.n,face.o));
    var row:u32=0;
    var out:Buffer<r.Point>=Buffer.empty();
    for y in lattice(span.lo.y,span.hi.y+res*0.5f64,res*0.87f64) {
        let start=span.lo.x+f64_from_u32(row&1)*res*0.5f64;
        for x in lattice(start,span.hi.x+res*0.5f64,res) {
            let q=m.mad(m.mad(o,face.u,x),face.v,y);
            if convex(planes,q,r.zero(),0f64)<=res*0.35f64 {out=out.push(q);}
        }
        row=row+1;
    }
    return out.freeze();
}
pub fn hullSamples(body:Hull,res:f64)->List<r.Point> {
    if res<=0f64 {return [];}
    var out:Buffer<r.Point>=Buffer.empty();
    for f in body.patches {
        for point in patchSamples(f,body.planes,res) {out=out.push(point);}
    }
    return out.freeze();
}
