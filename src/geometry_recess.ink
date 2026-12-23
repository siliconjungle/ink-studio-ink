module StudioGeometryRecess;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as g;
import "geometry_planes.ink" as order;
import "geometry_exterior.ink" as ext;
import "js_math.ink" as math;

record Surface {outer:List<p.Edge>,inner:List<p.Edge>,pivot:p.UV,back:f64,front:f64,floor:f64,}
record Band {outer:p.UV,inner:p.UV,}
record Build {surface:Surface,bands:List<Band>,min:r.Point,max:r.Point,error:String,}
record Radial {bands:List<Band>,error:String,}
record Face {vertices:List<r.Point>,surface:String,}
fn empty()->p.UV {return p.uv(0f64,0f64);}
fn fail(message:String)->Build {
    let blank=Surface{outer:[],inner:[],pivot:empty(),back:0f64,front:0f64,floor:0f64};
    return Build{surface:blank,bands:[],min:r.zero(),max:r.zero(),error:message};
}
fn ring(points:List<p.UV>,pivot:p.UV,general:Bool)->g.Ring {
    if general {return ext.simple(points);}
    if length(points)<3||length(points)>256 {return g.reject("Recessed profiles need 3 to 256 finite points per ring");}
    let local=points.map(fn(q)=>g.sub(q,pivot));
    let turns=p.ring(local).map(fn(e)=>g.cross(e.a,e.b));
    let reverse=turns.at_or(0,0f64)<0f64;
    if length(turns.filter(fn(t)=>!is_finite(t)||m.abs(t)<=g.eps()||(t<0f64)!=reverse))>0 {
        return g.reject("Profile center must see every edge from inside");
    }
    let vertices=if reverse {g.reverse(local)} else {local};
    let sweep=foldl(p.ring(vertices),0f64,fn(e)=>fn(s)=>s+math.atan2(g.cross(e.a,e.b),g.dot(e.a,e.b)));
    if m.abs(sweep-r.tau())>1e-6f64 {return g.reject("Recessed profile edges must make one turn around the center");}
    return g.Ring{points:vertices,error:""};
}
fn nested()->String {return "Recess must lie strictly inside the exterior profile";}
fn touching(e:p.Edge,edges:List<p.Edge>)->Bool {return length(edges.filter(fn(f)=>ext.touch(e,f)))>0;}
fn containment(s:Surface)->String {
    if length(s.inner.filter(fn(e)=>p.distance(s.outer,e.a.x,e.a.y,false)>= -g.eps()))>0 {return nested();}
    if length(s.outer.filter(fn(e)=>touching(e,s.inner)))>0 {return "Recess and exterior profile cannot touch";}
    return "";
}
fn direction(q:p.UV)->f64 {
    let theta=math.atan2(q.y,q.x);
    return if theta<0f64 {theta+r.tau()} else {theta};
}
fn stations(s:Surface)->List<f64> {
    let theta=s.outer.concat(s.inner).map(fn(e)=>direction(e.a));
    let sorted=order.order(theta).map(fn(i)=>theta.at_or(i,0f64));
    let ids=p.indices(length(sorted)).filter(fn(i)=>i==0||sorted.at_or(i,0f64)-sorted.at_or(i-1,0f64)>g.eps());
    let angles=ids.map(fn(i)=>sorted.at_or(i,0f64));
    let last=length(angles)-1;
    return if angles.at_or(0,0f64)+r.tau()-angles.at_or(last,0f64)<=g.eps() {angles.take(last)} else {angles};
}
record Hit {point:p.UV,found:Bool,}
fn hit(e:p.Edge,d:p.UV)->Hit {
    let empty=Hit{point:empty(),found:false};
    let denom=g.cross(d,ext.delta(e));
    if denom<=0f64 {return empty;}
    let t=g.cross(e.a,d)/denom;
    if t< -g.eps()||t>1f64+g.eps() {return empty;}
    if t<=g.eps() {return Hit{point:e.a,found:true};}
    if t>=1f64-g.eps() {return Hit{point:e.b,found:true};}
    return Hit{point:p.uv(e.a.x+e.dx*t,e.a.y+e.dy*t),found:true};
}
fn ray(edges:List<p.Edge>,d:p.UV)->Hit {
    let blank=p.edge(empty(),empty());
    let start=Hit{point:empty(),found:false};
    return repeat_until(length(edges),start,fn(h)=>h.found,fn(i)=>fn(h)=>hit(edges.at_or(i,blank),d));
}
fn radial(s:Surface)->Radial {
    var bands:Buffer<Band>=Buffer.empty();
    var error:String="";
    for theta in stations(s) {
        if error=="" {
            let d=p.uv(math.cos(theta),math.sin(theta));
            let a=ray(s.outer,d);
            let b=ray(s.inner,d);
            if !a.found||!b.found {error="Profile ray must meet its boundary";}
            else {if g.size(a.point)<=g.size(b.point)+g.eps() {error=nested();}}
            bands=bands.push(Band{outer:g.add(a.point,s.pivot),inner:g.add(b.point,s.pivot)});
        }
    }
    return Radial{bands:bands.freeze(),error:error};
}
fn at(q:p.UV,z:f64)->r.Point {return r.point(q.x,q.y,z);}
fn bounds(points:List<p.UV>,s:Surface,bands:List<Band>)->Build {
    var lo:p.UV=p.get(points,0);
    var hi:p.UV=lo;
    for q in points {
        lo=p.uv(math.min(lo.x,q.x),math.min(lo.y,q.y));
        hi=p.uv(math.max(hi.x,q.x),math.max(hi.y,q.y));
    }
    return Build{surface:s,bands:bands,min:at(lo,s.back),max:at(hi,s.front),error:""};
}
pub fn build(outline:List<p.UV>,recess:List<p.UV>,pivot:p.UV,general:Bool,span:p.UV,inset:f64)->Build {
    if inset<=g.eps()||span.y-span.x-inset<=g.eps() {
        return fail("A recessed profile needs a finite center, an ordered span and backing thickness");
    }
    let outer=ring(outline,pivot,general);
    if outer.error!="" {return fail(outer.error);}
    let inner=ring(recess,pivot,general);
    if inner.error!="" {return fail(inner.error);}
    let s=Surface{outer:p.ring(outer.points),inner:p.ring(inner.points),pivot:pivot,back:span.x,front:span.y,floor:span.y-inset};
    if ext.badDistance(s.outer)||ext.badDistance(s.inner) {return fail("Profile edges must have a finite length");}
    let chart=if general {Radial{bands:[],error:containment(s)}} else {radial(s)};
    if chart.error!="" {return fail(chart.error);}
    return bounds(outline,s,chart.bands);
}
fn gap(edges:List<p.Edge>,pivot:p.UV,q:r.Point)->f64 {
    return p.distance(edges,q.x-pivot.x,q.y-pivot.y,false);
}
pub fn distance(s:Surface,q:r.Point)->f64 {
    let side=gap(s.outer,s.pivot,q);
    let hole=gap(s.inner,s.pivot,q);
    let wall=math.max(side,s.back-q.z);
    return math.max(math.max(wall,q.z-s.front),math.min(-hole,q.z-s.floor));
}
fn sq(x:f64)->f64 {return x*x;}
fn zero(x:f64)->f64 {return math.max(0f64,x);}
pub fn surfaceAt(s:Surface,q:r.Point)->String {
    let side=gap(s.outer,s.pivot,q);
    let hole=gap(s.inner,s.pivot,q);
    let outside=zero(side);
    let front=q.z-s.front;
    let back=s.back-q.z;
    let recess=s.floor-q.z;
    let scores=[sq(front)+sq(math.max(outside,-hole)),sq(back)+sq(outside),sq(recess)+sq(zero(hole)),
        sq(side)+sq(zero(math.max(front,back))),sq(hole)+sq(zero(math.max(front,recess)))];
    let names=["front","back","recess-back","outer-wall","reveal"];
    var best:u32=0;
    for i in 1..5 {if scores.at_or(i,0f64)<scores.at_or(best,0f64) {best=i;}}
    return names.at_or(best,"front");
}

fn triangle(a:r.Point,b:r.Point,c:r.Point,key:String)->Face {return Face{vertices:[a,b,c],surface:key};}
fn outerWall(a:p.UV,b:p.UV,s:Surface)->Face {
    return Face{vertices:[at(a,s.front),at(a,s.back),at(b,s.back),at(b,s.front)],surface:"outer-wall"};
}
fn reveal(a:p.UV,b:p.UV,s:Surface)->Face {
    return Face{vertices:[at(a,s.front),at(b,s.front),at(b,s.floor),at(a,s.floor)],surface:"reveal"};
}
pub fn radialFaces(s:Surface,bands:List<Band>)->List<Face> {
    var faces:Buffer<Face>=Buffer.empty();
    var i:u32=0;
    for a in bands {
        i=i+1;
        let b=bands.at_or(rem_or(i,length(bands),0),a);
        let front=[at(a.outer,s.front),at(b.outer,s.front),at(b.inner,s.front),at(a.inner,s.front)];
        faces=faces.push(Face{vertices:front,surface:"front"});
        faces=faces.push(outerWall(a.outer,b.outer,s));
        faces=faces.push(reveal(a.inner,b.inner,s));
        faces=faces.push(triangle(at(s.pivot,s.back),at(b.outer,s.back),at(a.outer,s.back),"back"));
        faces=faces.push(triangle(at(s.pivot,s.floor),at(a.inner,s.floor),at(b.inner,s.floor),"recess-back"));
    }
    return faces.freeze();
}
fn cap(points:List<p.UV>,tris:List<p.Face>,z:f64,key:String,reverse:Bool,prior:Buffer<Face>)->Buffer<Face> {
    var out:Buffer<Face>=prior;
    for tri in tris {
        let a=at(p.get(points,tri.a),z);
        let b=at(p.get(points,tri.b),z);
        let c=at(p.get(points,tri.c),z);
        out=out.push(if reverse {triangle(a,c,b,key)} else {triangle(a,b,c,key)});
    }
    return out;
}
pub fn capped(s:Surface,front:List<p.Face>,back:List<p.Face>,inside:List<p.Face>)->List<Face> {
    let outer=s.outer.map(fn(e)=>e.a);
    let inner=s.inner.map(fn(e)=>e.a);
    let first=cap(outer.concat(inner),front,s.front,"front",false,Buffer.empty());
    let second=cap(outer,back,s.back,"back",true,first);
    var out:Buffer<Face>=cap(inner,inside,s.floor,"recess-back",false,second);
    for e in s.outer {out=out.push(outerWall(e.a,e.b,s));}
    for e in s.inner {out=out.push(reveal(e.a,e.b,s));}
    return out.freeze();
}
