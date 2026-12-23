module StudioGeometryLinks;

import "geometry_recipes.ink" as recipes;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "rig.ink" as r;

record Measurement {spans:List<f64>,distance:f64,}
fn eps()->f64 {return 1e-8f64;}
pub fn measure(points:List<r.Point>)->Measurement {
    var spans:Buffer<f64>=Buffer.empty();
    var previous:r.Point=points.at_or(0,r.zero());
    var total:f64=0f64;
    for p in points.drop(1) {
        let d=m.dist(previous,p);
        total=total+d;
        spans=spans.push(d);
        previous=p;
    }
    return Measurement{spans:spans.freeze(),distance:total};
}
fn factor(distance:f64,size:f64)->f64 {
    if distance<=eps() {return 1f64;}
    return math.max(1f64,size/distance);
}

// Solve for the sag of the installed eight-section path. Using the
// continuous parabola's arc integral would miss its sampled length.
fn arc(stops:List<f64>,chord:f64,h:f64)->f64 {
    var s:f64=stops.at_or(0,0f64);
    var total:f64=0f64;
    for t in stops.drop(1) {
        let rise=4f64*h*(t*(1f64-t)-s*(1f64-s));
        total=total+math.hypot(chord*(t-s),rise);
        s=t;
    }
    return total;
}
fn sag(stops:List<f64>,chord:f64,size:f64)->f64 {
    var low:f64=0f64;
    var high:f64=size*0.5f64;
    for i in 0..24 {
        let h=(low+high)*0.5f64;
        if arc(stops,chord,h)<size {low=h;} else {high=h;}
    }
    return (low+high)*0.5f64;
}
fn span(a:r.Point,b:r.Point,chord:f64,size:f64,down:r.Point)->List<r.Point> {
    if chord<=eps()||size-chord<=eps() {return [a,b];}
    let axis=r.scale(r.sub(b,a),1f64/chord);
    let d=m.norm(m.mad(down,axis,-r.dot(down,axis)),m.perp(axis));
    let stops=recipes.spanFractions();
    let h=sag(stops,chord,size);
    return stops.map(fn(t)=>m.mad(m.lerp(a,b,t),d,4f64*h*t*(1f64-t)));
}
fn trim(path:List<r.Point>,low:f64,high:f64)->List<r.Point> {
    let sizes=measure(path);
    if sizes.distance<=eps()||high-low<=eps() {return [];}
    var run:f64=0f64;
    var i:u32=0;
    var first:Bool=true;
    var out:Buffer<r.Point>=Buffer.empty();
    for size in sizes.spans {
        let a=math.max(run,low*sizes.distance);
        let b=math.min(run+size,high*sizes.distance);
        if b-a>eps() {
            let from=path.at_or(i,r.zero());
            let to=path.at_or(i+1,r.zero());
            if first {
                out=out.push(m.lerp(from,to,(a-run)/size));
                first=false;
            }
            out=out.push(m.lerp(from,to,(b-run)/size));
        }
        run=run+size;
        i=i+1;
    }
    return out.freeze();
}
record Sample {point:r.Point,borrow:Bool,}
pub fn sample(a:r.Point,b:r.Point,chord:f64,distance:f64,size:f64,down:r.Point,fraction:f64)->Sample {
    let path=span(a,b,chord,chord*factor(distance,size),down);
    let piece=trim(path,0f64,fraction);
    if length(piece)==0 {return Sample{point:path.at_or(0,a),borrow:length(path)==2};}
    return Sample{point:piece.at_or(length(piece)-1,a),borrow:false};
}
record Path {points:List<r.Point>,segment:u32,borrow:Bool,}
record Break {active:Bool,segment:u32,fraction:f64,radius:f64,}
fn pieces(chunk:List<r.Point>,size:f64,slot:u32,cut:Break)->List<Path> {
    if !cut.active||slot!=cut.segment {
        return [Path{points:chunk,segment:slot,borrow:length(chunk)==2}];
    }
    let gap=math.min(0.45f64,math.max(cut.radius*4f64,0.15f64)/size);
    let runs=[trim(chunk,0f64,cut.fraction-gap),trim(chunk,cut.fraction+gap,1f64)];
    return runs.filter(fn(ps)=>length(ps)>1).map(fn(ps)=>Path{points:ps,segment:slot,borrow:false});
}
pub fn paths(points:List<r.Point>,spans:List<f64>,distance:f64,size:f64,down:r.Point,cut:Break)->List<Path> {
    let scale=factor(distance,size);
    var i:u32=0;
    var out:Buffer<Path>=Buffer.empty();
    for chord in spans {
        if chord>eps() {
            let path=span(points.at_or(i,r.zero()),points.at_or(i+1,r.zero()),chord,chord*scale,down);
            for piece in pieces(path,chord*scale,i,cut) {out=out.push(piece);}
        }
        i=i+1;
    }
    return out.freeze();
}
