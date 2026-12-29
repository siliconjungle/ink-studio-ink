module Studio.GeometryRoutesReserve;
import "geometry_routes_strips.ink" as strip;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "portfield_boundary.ink" as cells;
import "js_math.ink" as js;

record Frame {origin:p.UV,axis:p.UV,side:p.UV,}
fn frame(points:List<p.UV>)->Result<Frame,String> {
    let origin=p.get(points,0);
    var prev:p.UV=origin;
    var ok:Bool=true;
    for q in points.drop(1) {
        ok=ok && strip.distance(prev,q)>1e-8f64;
        prev=q;
    }
    if !ok {return Err("A return approach needs nonzero spans");}
    let delta=plan.sub(p.get(points,1),origin);
    let len=plan.size(delta);
    let axis=p.uv(delta.x/len,delta.y/len);
    return Ok(Frame{origin:origin,axis:axis,side:p.uv(-axis.y,axis.x)});
}
fn project(f:Frame,q:p.UV)->p.UV {
    let d=plan.sub(q,f.origin);
    return p.uv(plan.dot(d,f.axis),plan.dot(d,f.side));
}
fn lift(f:Frame,q:p.UV)->p.UV {
    return p.uv(f.origin.x+q.x*f.axis.x+q.y*f.side.x,f.origin.y+q.x*f.axis.y+q.y*f.side.y);
}
fn rectangle(lo:p.UV,hi:p.UV)->List<p.UV> {return [lo,p.uv(hi.x,lo.y),hi,p.uv(lo.x,hi.y)];}
record Region {occupied:List<List<p.UV>>,limits:p.Span,expanded:p.Span,entry:p.UV,outer:List<p.UV>,}
fn reserve(guide:List<p.UV>,width:f64,toe:f64,reach:f64)->Result<Region,String> {
    let n=length(guide);
    let last=p.get(guide,n-1);
    let delta=plan.sub(last,p.get(guide,n-2));
    let ratio=toe/plan.size(delta);
    let end=p.uv(last.x+delta.x*ratio,last.y+delta.y*ratio);
    var prev:p.UV=p.get(guide,0);
    var box:p.Span=cv.bounds(prev,prev);
    var occupied:Buffer<List<p.UV>>=Buffer.empty();
    var issue:String="";
    for q in guide.drop(1).take(n-2).concat([end]) {
        if issue=="" {
            let raw=strip.stripFootprint(prev,q,width,0f64);
            let polygon=raw.fold(fn(row)=>row,fn(err)=>[]);
            issue=raw.fold(fn(row)=>"",fn(err)=>err);
            for pt in polygon {box=cv.extend(box,pt);}
            occupied=occupied.push(polygon);
            prev=q;
        }
    }
    if issue!="" {return Err(issue);}
    let pad=p.uv(reach,reach);
    let lo=plan.sub(box.lo,pad);
    let hi=plan.add(box.hi,pad);
    return Ok(Region{occupied:occupied.freeze(),limits:box,expanded:p.Span{lo:lo,hi:hi},entry:p.uv(lo.x,0f64),outer:rectangle(lo,hi)});
}
record Exit {point:p.UV,barriers:List<List<p.UV>>,}
record Layout {entry:p.UV,pin:p.UV,occupied:List<List<p.UV>>,exits:List<Exit>,}
fn coord(q:p.UV,i:u32)->f64 {return if i==0 {q.x} else {q.y};}
fn change(q:p.UV,i:u32,value:f64)->p.UV {return if i==0 {p.uv(value,q.y)} else {p.uv(q.x,value)};}
fn freeExit(pin:p.UV,clearance:f64,reach:f64,start:Region,i:u32,side:f64)->Option<Exit> {
    let bound=if side<0f64 {start.limits.lo} else {start.limits.hi};
    let outer=if side<0f64 {start.expanded.lo} else {start.expanded.hi};
    let value=coord(pin,i);
    if side*(value-coord(bound,i))<clearance-1e-8f64 {return None;}
    if side*(value-coord(outer,i))>= -1e-8f64 {return Some(Exit{point:pin,barriers:[start.outer]});}
    let offset=value+side*reach;
    let lower=if side<0f64 {change(start.expanded.lo,i,offset)} else {start.expanded.lo};
    let upper=if side<0f64 {start.expanded.hi} else {change(start.expanded.hi,i,offset)};
    return Some(Exit{point:change(pin,i,offset),barriers:[rectangle(lower,upper)]});
}
fn exits(pin:p.UV,clearance:f64,reach:f64,start:Region)->Layout {
    var ends:Buffer<Exit>=Buffer.empty();
    for i in 0..2 {
        for sign in [-1f64,1f64] {
            let choice=freeExit(pin,clearance,reach,start,i,sign);
            if choice!=None {ends=ends.push(choice.fold(fn(x)=>x,fn(u)=>Exit{point:pin,barriers:[]}));}
        }
    }
    return Layout{entry:start.entry,pin:pin,occupied:start.occupied,exits:ends.freeze()};
}
fn incoming(f:Frame,local:List<p.UV>,pin:p.UV,start:Region,width:f64,toe:f64,reach:f64)->Result<Layout,String> {
    let guide=[pin].concat(local.drop(1).map(fn(pt)=>project(f,pt)));
    let end=frame(guide)?;
    let area=reserve(guide.map(fn(pt)=>project(end,pt)),width,toe,reach)?;
    let occupied=area.occupied.map(fn(ring)=>ring.map(fn(pt)=>lift(end,pt)));
    let outer=area.outer.map(fn(pt)=>lift(end,pt));
    let exit=Exit{point:lift(end,area.entry),barriers:[start.outer,outer]};
    return Ok(Layout{entry:start.entry,pin:pin,occupied:start.occupied.concat(occupied),exits:[exit]});
}

fn cellError(id:u32)->String {
    if id==1 {return "Surface cells need a nonzero polygon area";}
    if id==2 {return "Surface cell polygons need distinct vertices";}
    if id==3 {return "Surface cell polygons need nonzero edges";}
    if id==4 {return "Surface cell clip polygons must be convex";}
    return "Surface cell clipping exceeds its work budget";
}
fn valid(row:List<p.UV>)->Bool {return hull.ring(row,3,128);}
fn malformed()->String {return "Surface cells need 3 to 128 finite chart points per polygon";}
fn overlaps(a:p.UV,b:p.UV,width:f64,occupied:List<List<p.UV>>)->Result<Bool,String> {
    let polygon=strip.stripFootprint(a,b,width,0f64)?;
    if length(polygon)==0 {return Ok(false);}
    let cell=polygon.map(fn(q)=>strip.coords(q));
    var issue:String="";
    var hit:Bool=false;
    for boundary in occupied {
        if !hit && issue=="" {
            if !valid(boundary) || !valid(polygon) {issue=malformed();}
            else {
                let result=cells.clip(boundary.map(fn(q)=>strip.coords(q)),[cell]);
                if result.error!=0 {issue=cellError(result.error);}
                hit=length(result.pieces)>0;
            }
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(hit);
}

// A lead must clear the entire expanded obstacle. This test includes a
// parallel overlap along a mask edge and ignores a single-point contact.
record Mask {origin:p.UV,planes:List<cells.Plane>,}
fn mask(polygon:List<p.UV>)->Result<Mask,String> {
    if !valid(polygon) {return Err(malformed());}
    let cell=cells.convex(polygon.map(fn(q)=>strip.coords(q)));
    if cell.error!=0 {return Err(cellError(cell.error));}
    return Ok(Mask{origin:p.get(cell.vertices,0),planes:cell.planes});
}
fn cut(a:p.UV,b:p.UV,mask0:Mask)->Bool {
    let rel=plan.sub(a,mask0.origin);
    let delta=plan.sub(b,a);
    var lo:f64=0f64;
    var hi:f64=1f64;
    for plane in mask0.planes {
        if lo<hi {
            let normal=p.uv(plane.dy,-plane.dx);
            let high=plan.dot(normal,plan.sub(plane.a,mask0.origin));
            let x=plan.dot(rel,normal);
            let dx=plan.dot(delta,normal);
            if m.abs(dx)<1e-8f64 {
                if x>high {hi=0f64;}
            } else {
                let t=(high-x)/dx;
                if dx>0f64 {hi=js.min(hi,t);}
                else {lo=js.max(lo,t);}
            }
        }
    }
    return hi-lo>1e-8f64;
}
fn blocked(a:p.UV,b:p.UV,masks:List<Mask>)->Bool {
    return foldl(masks,false,fn(mask0)=>fn(hit)=>hit || cut(a,b,mask0));
}
