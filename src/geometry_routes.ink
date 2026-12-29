module StudioGeometryRoutes;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as poly;
import "geometry_spatial.ink" as spatial;
import "js_number.ink" as number;
import "js_math.ink" as math;
import "rig.ink" as r;

// Each section owns its local frame and cumulative distance. Keeping the
// original end vertex avoids a last-bit shift at the final sample.
record Segment {origin:r.Point,delta:r.Point,tangent:r.Point,side:r.Point,normal:r.Point,offset:f64,span:f64,}
record Route {sections:List<Segment>,vertices:List<r.Point>,bounds:spatial.Box,
    breaks:List<f64>,length:f64,error:u32,}
record Frame {point:r.Point,tangent:r.Point,side:r.Point,normal:r.Point,t:f64,segment:u32,distance:f64,}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn tolerance()->f64 {return 0.00000001f64;}
fn horizontal(x:f64,z:f64)->r.Point {return r.point(x,0f64,z);}
fn lift(p:r.Point,y:f64)->r.Point {return r.point(p.x,y,p.z);}
fn upward()->r.Point {return r.point(0f64,1f64,0f64);}
fn empty()->Segment {
    return Segment{origin:r.zero(),delta:r.zero(),tangent:r.zero(),side:r.zero(),normal:r.zero(),offset:0f64,span:0f64};
}
fn invalid(code:u32)->Route {
    return Route{sections:[],vertices:[],bounds:spatial.box(r.zero(),r.zero()),breaks:[],length:0f64,error:code};
}
fn cross_axis(t:r.Point,up:r.Point)->r.Point {
    let side=r.cross(up,t);
    if m.len(side)>=tolerance() {return m.unit(side);}
    let axis=if m.abs(t.x)<0.8f64 {horizontal(1f64,0f64)} else {horizontal(0f64,1f64)};
    return m.unit(r.cross(axis,t));
}
fn section(a:r.Point,b:r.Point,up:r.Point,start:f64)->Segment {
    let delta=r.sub(b,a);
    let size=m.len(delta);
    if !is_finite(size)||size<tolerance() {return empty();}
    let t=r.scale(delta,1f64/size);
    let side=cross_axis(t,up);
    return Segment{origin:a,delta:delta,tangent:t,side:side,normal:r.cross(t,side),offset:start,span:size};
}
pub fn polyline(points:List<r.Point>,up:r.Point)->Route {
    let n=length(points);
    if n<2||n>4097||m.len(up)<=tolerance()||!is_finite(m.len(up))||
        !foldl(points,true,fn(p)=>fn(ok)=>ok&&finite(p)) {return invalid(1);}
    let direction=m.unit(up);
    var rows:Buffer<Segment>=Buffer.empty();
    var prev:r.Point=points.at_or(0,r.zero());
    var total:f64=0f64;
    var valid:Bool=true;
    for p in points.drop(1) {
        let line=section(prev,p,direction,total);
        rows=rows.push(line);
        valid=valid&&line.span>0f64;
        total=total+line.span;
        prev=p;
    }
    if !valid||!is_finite(total) {return invalid(2);}
    let parts=rows.freeze();
    let size=total;
    let stops=parts.drop(1).map(fn(line)=>line.offset/size);
    return Route{sections:parts,vertices:points,bounds:spatial.boxOf(points),breaks:stops,length:size,error:0};
}

fn pose(line:Segment,fraction:f64,t:f64,index:u32,d:f64)->Frame {
    return Frame{point:m.mad(line.origin,line.delta,fraction),tangent:line.tangent,side:line.side,
        normal:line.normal,t:t,segment:index,distance:d};
}
record Window {low:u32,high:u32,}
fn narrow(lines:List<Segment>,x:f64,w:Window)->Window {
    if w.low>=w.high {return w;}
    let i=wrapping_shr(w.low+w.high,1);
    let line=lines.at_or(i,empty());
    if line.offset+line.span<x {return Window{..w,low:i+1};}
    return Window{..w,high:i};
}
pub fn sample(route:Route,value:f64)->Frame {
    let t=r.sat(value);
    let x=t*route.length;
    let first=Window{low:0,high:length(route.sections)-1};
    let slot=repeat(12,first,fn(i)=>fn(w)=>narrow(route.sections,x,w)).low;
    let line=route.sections.at_or(slot,empty());
    let frame=pose(line,r.sat((x-line.offset)/line.span),t,slot,0f64);
    if t==1f64 {return Frame{..frame,point:route.vertices.at_or(length(route.vertices)-1,r.zero())};}
    return frame;
}
record Projection {d:f64,slot:u32,fraction:f64,}
fn better(prior:Projection,p:r.Point,line:Segment,slot:u32)->Projection {
    let fraction=r.sat(r.dot(r.sub(p,line.origin),line.tangent)/line.span);
    let d=m.len(r.sub(p,m.mad(line.origin,line.delta,fraction)));
    if slot==0||d<prior.d {return Projection{d:d,slot:slot,fraction:fraction};}
    return prior;
}
pub fn closest(route:Route,p:r.Point)->Frame {
    var best:Projection=Projection{d:0f64,slot:0,fraction:0f64};
    var i:u32=0;
    for line in route.sections {
        best=better(best,p,line,i);
        i=i+1;
    }
    let line=route.sections.at_or(best.slot,empty());
    let t=(line.offset+best.fraction*line.span)/route.length;
    return pose(line,best.fraction,t,best.slot,best.d);
}

// Use the checked entry points for user-supplied coordinates. Renderers
// that already hold a valid route and normalized coordinates use sample.
pub fn sampleAt(route:Route,value:f64)->Result<Frame,String> {
    if route.error!=0 || length(route.sections)==0 {return Err("Invalid route");}
    if !is_finite(value) {return Err("Route sampling needs a finite arc coordinate");}
    return Ok(sample(route,value));
}
pub fn project(route:Route,p:r.Point)->Result<Frame,String> {
    if route.error!=0 || length(route.sections)==0 {return Err("Invalid route");}
    if !finite(p) {return Err("Route projection needs a finite point");}
    return Ok(closest(route,p));
}

fn wrap(x:f64)->f64 {return number.remainder(number.remainder(x,1f64)+1f64,1f64);}
fn vertex(points:List<r.Point>,index:u32)->r.Point {
    return points.at_or(rem_or(index,length(points),0),r.zero());
}
fn signed_area(points:List<r.Point>)->f64 {
    var area:f64=0f64;
    var i:u32=0;
    for a in points {
        let b=vertex(points,i+1);
        area=area+a.x*b.z-a.z*b.x;
        i=i+1;
    }
    return area;
}
record Edge {normal:r.Point,error:u32,}
fn edge(points:List<r.Point>,p:r.Point,next:r.Point,sign:f64)->Edge {
    let x=next.x-p.x;
    let z=next.z-p.z;
    let size=math.hypot(x,z);
    if size<tolerance() {return Edge{normal:r.zero(),error:4};}
    let normal=horizontal(sign*z/size,sign*(-x)/size);
    let outside=foldl(points,false,fn(q)=>fn(bad)=>bad||r.dot(r.sub(q,p),normal)>tolerance());
    return Edge{normal:normal,error:if outside {5} else {0}};
}
record Outline {points:List<r.Point>,error:u32,}
fn shifted(p:r.Point,before:r.Point,after:r.Point,offset:f64)->Edge {
    let denom=1f64+before.x*after.x+before.z*after.z;
    if offset!=0f64&&denom<0.0008f64 {return Edge{normal:r.zero(),error:6};}
    let q=horizontal(p.x+offset*(before.x+after.x)/denom,p.z+offset*(before.z+after.z)/denom);
    return Edge{normal:q,error:0};
}
fn outline(points:List<r.Point>,offset:f64)->Outline {
    let area=signed_area(points);
    if m.abs(area)<tolerance() {return Outline{points:[],error:3};}
    let edges=points.map_indexed(fn(i)=>fn(p)=>edge(points,p,vertex(points,i+1),math.sign(area)));
    let error:u32=foldl(edges,0,fn(e)=>fn(code)=>if code!=0 {code} else {e.error});
    if error!=0 {return Outline{points:[],error:error};}
    let normals=edges.map(fn(e)=>e.normal);
    let n=length(points);
    let corners=points.map_indexed(fn(i)=>fn(p)=>shifted(p,vertex(normals,i+n-1),vertex(normals,i),offset));
    let fail:u32=foldl(corners,0,fn(c)=>fn(code)=>if code!=0 {code} else {c.error});
    return Outline{points:corners.map(fn(c)=>c.normal),error:fail};
}
fn corners(route:Route,start:f64,distance:f64,positive:Bool)->List<f64> {
    let breaks=[0f64].concat(route.breaks);
    let candidates=breaks.map(fn(t)=>if positive {wrap(t-start)} else {wrap(start-t)});
    let stops=candidates.filter(fn(x)=>x>tolerance()&&x<distance-tolerance());
    let keys=stops.map_indexed(fn(i)=>fn(x)=>spatial.SortKey{value:x,rank:f64_from_u32(i),slot:i});
    let ordered=spatial.order(keys).map(fn(i)=>stops.at_or(i,0f64));
    return [0f64].concat(ordered).concat([distance]);
}
record Travel {a:Frame,b:Frame,first:f64,last:f64,distance:f64,forward:Bool,}
fn waypoint(route:Route,travel:Travel,x:f64)->r.Point {
    let t=wrap(travel.a.t+(if travel.forward {x} else {-x}));
    let p=if x==0f64 {travel.a.point} else {
        if x==travel.distance {travel.b.point} else {sample(route,t).point}
    };
    return lift(p,travel.first+(travel.last-travel.first)*x/travel.distance);
}
fn around(route:Route,start:r.Point,end:r.Point,mode:String)->Route {
    let a=closest(route,lift(start,0f64));
    let b=closest(route,lift(end,0f64));
    let forward=wrap(b.t-a.t);
    let backward=1f64-forward;
    let positive=mode=="forward"||(mode=="shortest"&&forward<=backward)||(mode=="longest"&&forward>backward);
    let travel=if positive {forward} else {backward};
    if travel<=tolerance() {
        if m.abs(end.y-start.y)<=tolerance() {return invalid(7);}
        return polyline([lift(a.point,start.y),lift(a.point,end.y)],upward());
    }
    let route_data=Travel{a:a,b:b,first:start.y,last:end.y,distance:travel,forward:positive};
    let stops=corners(route,a.t,travel,positive);
    return polyline(stops.map(fn(x)=>waypoint(route,route_data,x)),upward());
}
pub fn perimeter(vertices:List<r.Point>,start:r.Point,end:r.Point,offset:f64,mode:String)->Route {
    if length(vertices)<3||length(vertices)>256||!finite(start)||!finite(end)||!(offset>=0f64&&offset<=1e4f64)||
        !(mode=="shortest"||mode=="longest"||mode=="forward"||mode=="backward") ||
        !foldl(vertices,true,fn(p)=>fn(ok)=>ok&&m.abs(p.x)<=1e6f64&&m.abs(p.z)<=1e6f64) {return invalid(1);}
    let shape=outline(vertices.map(fn(p)=>horizontal(p.x,p.z)),offset);
    if shape.error!=0 {return invalid(shape.error);}
    let route=polyline(shape.points.concat(shape.points.take(1)),upward());
    if route.error!=0 {return route;}
    return around(route,start,end,mode);
}

record Piece {index:u32,start:f64,end:f64,size:f64,span:f64,first:f64,last:f64,middle:f64,}
record Span {pieces:List<Piece>,error:u32,}
fn piece(i:u32,n:u32,a:f64,b:f64,size:f64,gap:f64,inset:f64)->Piece {
    let step=(b-a)/f64_from_u32(n);
    let x=a+f64_from_u32(i)*step;
    let y=if i+1==n {b} else {a+f64_from_u32(i+1)*step};
    return Piece{index:i,start:x,end:y,size:size,span:size-gap,first:x+inset,last:y-inset,middle:(x+y)/2f64};
}
pub fn layout(total:f64,pitch:f64,gap:f64,mode:String,from:f64,to:f64,left:f64,right:f64,budget:u32)->Span {
    let a=math.max(from,left);
    let b=math.min(to,right);
    if b<=a {return Span{pieces:[],error:0};}
    let size=(b-a)*total;
    let raw=size/pitch;
    let count=math.max(1f64,if mode=="floor" {floor(raw)} else {if mode=="round" {number.round(raw)} else {ceil(raw)}});
    if count>f64_from_u32(budget)||count>4096f64 {return Span{pieces:[],error:1};}
    let width=size/count;
    if gap>=width {return Span{pieces:[],error:2};}
    let n=m.unsigned(count);
    let inset=gap/(2f64*total);
    return Span{pieces:poly.indices(n).map(fn(i)=>piece(i,n,a,b,width,gap,inset)),error:0};
}
