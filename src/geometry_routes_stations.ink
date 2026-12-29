module Studio.GeometryRoutesStations;
import "geometry_routes.ink" as r;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "js_math.ink" as js;
import "rig.ink" as v;

// World-space sections are shared by strip vertices, sampled offsets,
// camera targets and props. Distances are measured along the source path.
record Section {distance:f64,point:v.Point,width:f64,edge:v.Point,}
record Track {length:f64,rows:List<Section>,}
record Sample {distance:f64,point:v.Point,width:f64,}
fn issue(text:String)->String {return string_concat("Projected route: ",text);}
fn widths(keys:List<p.UV>,total:f64)->Result<List<p.UV>,String> {
    let error=issue("width needs positive values at increasing distances");
    if length(keys)<1 || length(keys)>4096 {return Err(error);}
    var previous:f64=-1f64;
    var valid:Bool=true;
    for k in keys {
        valid=valid && is_finite(k.x) && is_finite(k.y) && k.x>previous && k.x>=0f64 && k.x<=total && k.y>0f64;
        previous=k.x;
    }
    if !valid {return Err(error);}
    let first=keys.at_or(0,p.uv(0f64,0f64));
    let last=keys.at_or(length(keys)-1,first);
    let start=if first.x==0f64 {keys} else {[p.uv(0f64,first.y)].concat(keys)};
    return Ok(if last.x==total {start} else {start.concat([p.uv(total,last.y)])});
}
fn corners(points:List<v.Point>,total:f64)->Buffer<f64> {
    var out:Buffer<f64>=Buffer.empty();
    if length(points)<3 {return out;}
    var distance:f64=0f64;
    var before:v.Point=points.at_or(0,v.zero());
    for point in points.drop(1).take(length(points)-2) {
        distance=distance+m.dist(before,point);
        if distance<total {out=out.push(distance);}
        before=point;
    }
    return out;
}
fn stations(total:f64,points:Option<List<v.Point>>,table:List<p.UV>,step:Option<f64>,tolerance:f64)->Result<List<p.UV>,String> {
    let count=step.fold(fn(d)=>ceil(total/d),fn(u)=>if points==None {128f64} else {1f64});
    if !step.fold(fn(d)=>is_finite(d) && d>0f64,fn(u)=>true) || count>4096f64 {
        return Err(issue("segment spacing exceeds the route budget"));
    }
    let bends=points.fold(fn(ps)=>corners(ps,total),fn(u)=>Buffer.empty());
    var keys:Buffer<p.UV>=Buffer.empty();
    for key in table {keys=keys.push(key);}
    let kept=merge(total,keys,bends,m.unsigned(js.max(1f64,count)),tolerance);
    if length(kept)>4097 {return Err(issue("a route can have up to 4096 segments"));}
    return Ok(kept);
}
// Merge the three ordered sequences in one pass, retaining only the
// first distance in each tolerance window.
fn merge(total:f64,keys:Buffer<p.UV>,bends:Buffer<f64>,steps:u32,tolerance:f64)->List<p.UV> {
    var i:u32=1;
    var j:u32=0;
    var k:u32=1;
    var out:Buffer<p.UV>=Buffer.empty();
    let zero=p.uv(0f64,0f64);
    out=out.push(keys.at_or(0,zero));
    var prior:f64=0f64;
    for tick in p.indices(keys.len()-2+bends.len()+steps-1) {
        let key=keys.at_or(i,p.uv(total,0f64)).x;
        let bend=bends.at_or(j,total);
        let interval=if k==steps {total} else {f64_from_u32(k)*total/f64_from_u32(steps)};
        let d=js.min(interval,js.min(key,bend));
        if d==key {i=i+1;}
        else {if d==bend {j=j+1;} else {k=k+1;}}
        if d-prior>tolerance && total-d>tolerance {
            out=out.push(width(keys.at_or(i-1,zero),keys.at_or(i,zero),d));
            prior=d;
        }
    }
    return out.push(width(keys.at_or(keys.len()-2,zero),keys.at_or(keys.len()-1,zero),total)).freeze();
}
record Pair {lo:u32,hi:u32,}
fn narrow(pair:Pair,at:fn(u32)->f64,d:f64)->Pair {
    let mid=wrapping_shr(pair.lo+pair.hi,1);
    return if at(mid)<=d {Pair{..pair,lo:mid}} else {Pair{..pair,hi:mid}};
}
fn bracket(n:u32,at:fn(u32)->f64,d:f64)->Pair {
    let start=Pair{lo:0,hi:n-1};
    return repeat_until(14,start,fn(pair)=>pair.hi-pair.lo<=1,fn(i)=>fn(pair)=>narrow(pair,at,d));
}
fn width(a:p.UV,b:p.UV,d:f64)->p.UV {
    return p.uv(d,v.mix(a.y,b.y,(d-a.x)/(b.x-a.x)));
}
fn sides(rows:List<Section>,first:Section)->Buffer<v.Point> {
    var out:Buffer<v.Point>=Buffer.empty();
    var last:v.Point=first.point;
    var valid:Bool=true;
    for row in rows.drop(1) {
        let side=v.cross(r.upward(),v.sub(row.point,last));
        let run=m.len(side);
        valid=valid && is_finite(run) && run>0f64;
        if valid {out=out.push(v.scale(side,1f64/run));}
        last=row.point;
    }
    return out;
}
fn blank()->Section {return Section{point:v.zero(),distance:0f64,width:0f64,edge:v.zero()};}
fn join(rows:List<Section>,tolerance:f64)->Result<List<Section>,String> {
    let first=rows.at_or(0,blank());
    let last=rows.at_or(length(rows)-1,first);
    let sectionSides=sides(rows,first);
    if sectionSides.len()!=length(rows)-1 {return Err(issue("each segment needs a horizontal heading"));}
    let closed=m.dist(first.point,last.point)<=tolerance;
    if closed && first.width!=last.width {return Err(issue("a closed route needs matching widths at its seam"));}
    let head=sectionSides.at_or(0,v.zero());
    let tail=sectionSides.at_or(sectionSides.len()-1,v.zero());
    var prev:v.Point=if closed {tail} else {head};
    var i:u32=0;
    var out:Buffer<Section>=Buffer.empty();
    var valid:Bool=true;
    for row in rows {
        let next=sectionSides.at_or(i,if closed {head} else {tail});
        let sum=v.add(prev,next);
        valid=valid && m.len(sum)>1e-6f64;
        let axis=m.unit(sum);
        let edge=v.scale(axis,row.width/2f64/js.max(0.5f64,v.dot(axis,next)));
        out=out.push(Section{..row,edge:edge});
        prev=next;
        i=i+1;
    }
    if !valid {return Err(issue("a route cannot reverse direction at a single station"));}
    return Ok(out.freeze());
}
pub fn track(total:f64,points:Option<List<v.Point>>,keys:List<p.UV>,step:Option<f64>,at:fn(f64)->v.Point)->Result<Track,String> {
    if !is_finite(total) || total<=0f64 || points.fold(fn(ps)=>length(ps)>4097,fn(u)=>false) {
        return Err(issue("supply a sampled path or XYZ points"));
    }
    let table=widths(keys,total)?;
    let tolerance=js.min(1e-7f64,total*1e-9f64);
    let distances=stations(total,points,table,step,tolerance)?;
    let raw=distances.map(fn(k)=>Section{distance:k.x,point:at(k.x/total),width:k.y,edge:v.zero()});
    if !foldl(raw,true,fn(row)=>fn(ok)=>ok && r.finite(row.point)) {return Err(issue("path samples must return finite XYZ points"));}
    let sections=join(raw,tolerance)?;
    return Ok(Track{length:total,rows:sections});
}
fn crossSection(point:v.Point,edge:v.Point,across:f64,lift:f64)->v.Point {
    return v.point(point.x+edge.x*across,point.y+lift,point.z+edge.z*across);
}
pub fn sample(path:Track,distance:f64,offset:f64,elevation:f64)->Result<Sample,String> {
    if !is_finite(distance) || !is_finite(offset) || !is_finite(elevation) {
        return Err(issue("route samples need finite distance, offset and elevation"));
    }
    let d=js.max(0f64,js.min(path.length,distance));
    let pair=bracket(length(path.rows),fn(i)=>path.rows.at_or(i,blank()).distance,d);
    let a=path.rows.at_or(pair.lo,blank());
    let b=path.rows.at_or(pair.hi,blank());
    let t=(d-a.distance)/(b.distance-a.distance);
    let span=v.mix(a.width,b.width,t);
    let point=crossSection(m.lerp(a.point,b.point,t),m.lerp(a.edge,b.edge,t),2f64*offset/span,elevation);
    if !r.finite(point) {return Err(issue("route sample exceeds the finite world range"));}
    return Ok(Sample{point:point,distance:d,width:span});
}
