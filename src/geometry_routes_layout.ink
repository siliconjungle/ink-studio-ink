module Studio.GeometryRoutesLayout;
import "geometry_routes.ink" as g;
import "portauthor_document.ink" as b;
import "std:binary64_decimal" as digits;
import "rig.ink" as v;

// p21-routes. The segment index belongs to the unclipped route. Keys
// therefore remain stable when an earlier section leaves the interval.
record Options {
    pitch:f64,gap:f64,distribution:String,from:f64,to:f64,preserveCorners:Bool,key:String,budget:u32,
}
record Interval {
    key:String,segment:u32,index:u32,start:f64,end:f64,size:f64,length:f64,first:v.Point,last:v.Point,frame:g.Frame,
}
pub fn defaults(pitch:f64)->Options {
    return Options{pitch:pitch,gap:0f64,distribution:"ceil",from:0f64,to:1f64,preserveCorners:true,key:"route",budget:4096};
}
fn decimal(i:u32)->String {return digits.finite(f64_from_u32(i)).fold(fn(s)=>s,fn(err)=>"");}
fn key(name:String,section:u32,index:u32)->String {
    return foldl(["[",name,",",decimal(section),",",decimal(index),"]"],"",fn(s)=>fn(text)=>string_concat(text,s));
}
fn ordered(breaks:List<f64>)->Bool {
    var before:f64=0f64;
    var ok:Bool=length(breaks)<4096;
    for t in breaks {
        ok=ok && t>before && t<1f64;
        before=t;
    }
    return ok;
}
fn valid(total:f64,o:Options)->Bool {
    return is_finite(total) && total>0f64 && is_finite(o.pitch) && o.pitch>0f64 && is_finite(o.gap) && o.gap>=0f64 &&
        o.from>=0f64 && o.to<=1f64 && o.from<o.to && o.key!="" && o.budget>=1 && o.budget<=4096 &&
        (o.distribution=="round" || o.distribution=="floor" || o.distribution=="ceil");
}
record Slot {key:String,segment:u32,piece:g.Piece,}
fn append(slots:Buffer<Slot>,name:String,segment:u32,pieces:List<g.Piece>)->Buffer<Slot> {
    var out:Buffer<Slot>=slots;
    for piece in pieces {
        out=out.push(Slot{key:key(name,segment,piece.index),segment:segment,piece:piece});
    }
    return out;
}
fn span(total:f64,o:Options,left:f64,right:f64,used:u32)->g.Span {
    return g.layout(total,o.pitch,o.gap,o.distribution,o.from,o.to,left,right,o.budget-used);
}
fn schedule(total:f64,breaks:List<f64>,o:Options)->Result<List<Slot>,String> {
    if !valid(total,o) {return Err("Route layout needs a valid route, pitch, distribution and interval budget");}
    let stops=if o.preserveCorners {breaks} else {[]};
    if !ordered(stops) {return Err("Route breaks must be ordered internal arc coordinates");}
    let name=string_concat("\"",string_concat(b.quoted(o.key),"\""));
    var out:Buffer<Slot>=Buffer.empty();
    var left:f64=0f64;
    var segment:u32=0;
    var issue:String="";
    for right in stops.concat([1f64]) {
        if issue=="" {
            let row=span(total,o,left,right,out.len());
            if row.error==1 {issue="Route layout exceeds its interval budget";}
            if row.error==2 {issue="Route gap must leave a positive piece length";}
            out=append(out,name,segment,row.pieces);
        }
        left=right;
        segment=segment+1;
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}
fn place(slot:Slot,frames:List<g.Frame>)->Interval {
    let piece=slot.piece;
    let blank=g.pose(g.empty(),0f64,0f64,0,0f64);
    return Interval{key:slot.key,segment:slot.segment,index:piece.index,start:piece.start,end:piece.end,
        size:piece.size,length:piece.span,first:frames.at_or(0,blank).point,last:frames.at_or(1,blank).point,frame:frames.at_or(2,blank)};
}
// The sampler may be nonlinear, including an arc-length catenary.
pub fn sampled(total:f64,breaks:List<f64>,sample:fn(f64)->g.Frame,o:Options)->Result<List<Interval>,String> {
    let slots=schedule(total,breaks,o)?;
    var out:Buffer<Interval>=Buffer.empty();
    var validPoints:Bool=true;
    for slot in slots {
        let piece=slot.piece;
        let frames=[piece.first,piece.last,piece.middle].map(fn(t)=>sample(t));
        validPoints=validPoints && foldl(frames,true,fn(frame)=>fn(ok)=>ok && g.finite(frame.point));
        out=out.push(place(slot,frames));
    }
    if !validPoints {return Err("Route sampling needs a finite point");}
    return Ok(out.freeze());
}
pub fn layout(route:g.Route,o:Options)->Result<List<Interval>,String> {
    if route.error!=0 || length(route.sections)==0 {return Err("Invalid route");}
    return sampled(route.length,route.breaks,fn(t)=>g.sample(route,t),o);
}
