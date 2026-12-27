module StudioAnimationNoodle;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_deform.ink" as d;

record Knot {c:r.Point,right:r.Point,back:r.Point,}
record Ribbon {knots:List<Knot>,lengths:List<f64>,span:f64,}
record Cross {index:u32,f:f64,x:f64,z:f64,end:f64,t:f64,}
record Axis {f:r.Matrix,span:f64,}
record Blend {index:u32,f:f64,}

pub fn axis(a:r.Point,b:r.Point,right:r.Point,explicit:Bool)->Axis {
    let dir=m.unit(r.sub(b,a));
    let u=d.basis(dir,right,explicit).x;
    return Axis{f:r.axes(u,dir,r.cross(u,dir)),span:m.dist(a,b)};
}
fn blend(n:u32,t:f64)->Blend {
    let v=t*f64_from_u32(n-1);
    let i=m.unsigned(r.min(f64_from_u32(n-2),floor(v)));
    return Blend{index:i,f:v-f64_from_u32(i)};
}
fn cat(a:f64,p:f64,q:f64,b:f64,u:f64)->f64 {
    return 0.5f64*(2f64*p+(-a+q)*u+(2f64*a-5f64*p+4f64*q-b)*u*u+(-a+3f64*p-3f64*q+b)*u*u*u);
}
pub fn spine_point(points:List<r.Point>,t:f64)->r.Point {
    let v=blend(length(points),r.sat(t));
    let i=v.index;
    let p=points.at_or(i,r.zero());
    let q=points.at_or(i+1,r.zero());
    let a=if i==0 {r.sub(r.scale(p,2f64),q)} else {points.at_or(i-1,r.zero())};
    let b=points.at_or(i+2,r.sub(r.scale(q,2f64),p));
    return r.point(cat(a.x,p.x,q.x,b.x,v.f),cat(a.y,p.y,q.y,b.y,v.f),cat(a.z,p.z,q.z,b.z,v.f));
}
fn pickup(values:List<f64>,t:f64)->f64 {
    let v=blend(length(values),t);
    return r.mix(values.at_or(v.index,0f64),values.at_or(v.index+1,0f64),v.f);
}
// Rotation-minimising frames. Rotate the previous right axis about the
// tangent change, then project it back into the next normal plane.
fn transport(old:r.Point,tan:r.Point,right:r.Point,rest:r.Point)->r.Point {
    let a=r.cross(old,tan);
    let s=m.len(a);
    let c=m.clamp(r.dot(old,tan),-1f64,1f64);
    var carried:r.Point=right;
    if s>1e-8f64 {
        let k=r.scale(a,1f64/s);
        let v=m.mad(r.scale(right,c),r.cross(k,right),s);
        carried=m.mad(v,k,r.dot(k,right)*(1f64-c));
    }
    return m.norm(m.mad(carried,tan,-r.dot(carried,tan)),rest);
}
pub fn build(rest:Axis,ctrl:List<r.Point>,n:u32)->Ribbon {
    let empty:Buffer<r.Point>=Buffer.empty();
    let samples=repeat_until(n+1,empty,fn(out)=>false,fn(i)=>fn(out)=>out.push(spine_point(ctrl,f64_from_u32(i)/f64_from_u32(n))));
    let pts=samples.freeze();
    var nodes:Buffer<Knot>=Buffer.empty();
    var lengths:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    var prev:r.Point=pts.at_or(0,r.zero());
    var old:r.Point=rest.f.y;
    var right:r.Point=rest.f.x;
    var i:u32=0;
    for p in pts {
        total=total+m.dist(p,prev);
        lengths=lengths.push(total);
        let tan=m.norm(r.sub(pts.at_or(i+1,p),prev),old);
        right=transport(old,tan,right,rest.f.x);
        nodes=nodes.push(Knot{c:p,right:right,back:m.norm(r.cross(right,tan),rest.f.z)});
        old=tan;
        prev=p;
        i=i+1;
    }
    return Ribbon{knots:nodes.freeze(),lengths:lengths.freeze(),span:r.max(1e-5f64,total)};
}
record Range {a:u32,b:u32,}
fn narrow(dist:List<f64>,at:f64,q:Range)->Range {
    let mid=m.unsigned(floor(f64_from_u32(q.a+q.b)*0.5f64));
    return if dist.at_or(mid,0f64)<at {Range{a:mid,b:q.b}} else {Range{a:q.a,b:mid}};
}
pub fn locate(axis:Axis,base:r.Point,p:r.Point,dist:List<f64>,span:f64)->Cross {
    let v=r.apply(axis.f,r.sub(p,base));
    let u=r.sat(v.y/axis.span);
    let target=u*span;
    let n=length(dist)-1;
    let q=repeat_until(32,Range{a:0,b:n},fn(q)=>q.b-q.a<=1,fn(i)=>fn(q)=>narrow(dist,target,q));
    let start=dist.at_or(q.a,0f64);
    let f=(target-start)/r.max(1e-10f64,dist.at_or(q.b,0f64)-start);
    return Cross{index:q.a,f:f,x:v.x,z:v.z,end:v.y-u*axis.span,t:(f64_from_u32(q.a)+f)/f64_from_u32(n)};
}
record Shape {stretch:f64,turn:f64,thickness:f64,volume:Bool,widths:List<f64>,twists:List<f64>,}
// A transported section can serve a complete ring of positions and
// normals. The two interpolated axes are normalized independently.
pub fn section(a:Knot,b:Knot,f:f64)->Knot {
    return Knot{c:m.lerp(a.c,b.c,f),right:m.unit(m.lerp(a.right,b.right,f)),back:m.unit(m.lerp(a.back,b.back,f))};
}
// Preserve the along-axis excess outside the two endpoint planes.
pub fn onSection(ring:Knot,x:f64,z:f64,excess:f64)->r.Point {
    let p=m.mad(m.mad(ring.c,ring.right,x),ring.back,z);
    return m.mad(p,r.cross(ring.back,ring.right),excess);
}
pub fn bend(first:r.Point,q:Cross,a:Knot,b:Knot,span:f64,rest:f64,s:Shape)->r.Point {
    let ring=section(a,b,q.f);
    let comp=if s.volume {sqrt(r.max(0.05f64,span*s.stretch/rest))} else {1f64};
    let angle=(pickup(s.twists,q.t)+s.turn)*r.pi()/180f64;
    let k=pickup(s.widths,q.t)*s.thickness/comp;
    let lx=(q.x*m.cos(angle)+q.z*m.sin(angle))*k;
    let lz=(-q.x*m.sin(angle)+q.z*m.cos(angle))*k;
    let c=m.lerp(first,ring.c,s.stretch);
    return onSection(Knot{..ring,c:c},lx,lz,q.end*s.stretch);
}
record Handle {p:r.Point,twist:f64,width:f64,}
pub fn lag(a:Handle,b:Handle,spring:f64)->Handle {
    let twist=a.twist+(a.twist-b.twist)*spring;
    let width=a.width+(a.width-b.width)*spring;
    return Handle{p:m.mad(a.p,r.sub(a.p,b.p),spring),twist:twist,width:m.clamp(width,0.03f64,8f64)};
}

// A reusable bend keeps the transported frame and cumulative lengths
// separate from adjustable twist, width, stretch and volume controls.
record Noodle {from:r.Point,rest:Axis,path:Ribbon,shape:Shape,}
pub fn defaults()->Shape {
    return Shape{stretch:1f64,turn:0f64,thickness:1f64,volume:true,widths:[1f64,1f64],twists:[0f64,0f64]};
}
pub fn noodle(from:r.Point,to:r.Point,right:Option<r.Point>,points:List<r.Point>,samples:u32,s:Shape)->Result<Noodle,String> {
    if length(points)<2 || length(s.widths)<2 || length(s.twists)<2 || from==to {
        return Err("Expected a rest axis and at least two curve, width and twist controls");
    }
    let rest=axis(from,to,right.fold(fn(p)=>p,fn(unit)=>r.zero()),right!=None);
    let path=build(rest,points,choose(samples==0,64,samples));
    return Ok(Noodle{from:from,rest:rest,path:path,shape:s});
}
pub fn point(curve:Noodle,p:r.Point)->r.Point {
    let line=curve.path;
    let q=locate(curve.rest,curve.from,p,line.lengths,line.span);
    let first=line.knots.at_or(0,Knot{c:r.zero(),right:curve.rest.f.x,back:curve.rest.f.z});
    return bend(first.c,q,line.knots.at_or(q.index,first),line.knots.at_or(q.index+1,first),
        line.span,curve.rest.span,curve.shape);
}
pub fn pose(curve:Noodle,points:List<r.Point>)->List<r.Point> {
    return points.map(fn(p)=>point(curve,p));
}
