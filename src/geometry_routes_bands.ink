module Studio.GeometryRoutesBands;
import "js_math.ink" as js;
import "geometry_profile.ink" as p;

// p9c-route-height-bands. Reachability runs backwards, then a forward
// pass selects the nearest preferred height still able to reach the end.
record Band {at:f64,min:f64,max:f64,preferred:Option<f64>,keep:Bool,}
record Fit {indices:List<u32>,elevations:List<f64>,}
record Range {low:f64,high:f64,}
pub fn band(at:f64,low:f64,high:f64)->Band {
    return Band{at:at,min:low,max:high,preferred:None,keep:false};
}
fn eps()->f64 {return 1e-9f64;}
fn valid(points:List<Band>)->Bool {
    var prior:f64= -js.infinity();
    var ok:Bool=true;
    for s in points {
        ok=ok && s.at>prior && is_finite(s.at) && is_finite(s.min) && is_finite(s.max) &&
            s.preferred.fold(fn(y)=>is_finite(y),fn(e)=>true);
        prior=s.at;
    }
    return ok;
}
record Limits {rows:Buffer<Range>,ok:Bool,}
fn reachable(points:List<Band>,grade:f64)->Limits {
    let last=length(points)-1;
    let end=points.at_or(last,band(0f64,0f64,0f64));
    var next:f64=end.at;
    var low:f64=end.min;
    var high:f64=end.max;
    var ranges:Buffer<Range>=Buffer.empty();
    var ok:Bool=true;
    for i in p.indices(length(points)) {
        let row=points.at_or(last-i,end);
        let run=grade*(next-row.at);
        low=js.max(row.min,low-run);
        high=js.min(row.max,high+run);
        ok=ok && row.min<=row.max && low<=high+eps();
        ranges=ranges.push(Range{low:low,high:high});
        next=row.at;
    }
    return Limits{rows:ranges,ok:ok};
}
fn heights(points:List<Band>,limits:Buffer<Range>,grade:f64)->Buffer<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var height:f64=0f64;
    var prior:f64=0f64;
    for row in points {
        let i=result.len();
        let span=limits.at_or(length(points)-1-i,Range{low:0f64,high:0f64});
        let run=grade*(row.at-prior);
        let low=if i==0 {span.low} else {js.max(span.low,height-run)};
        let high=if i==0 {span.high} else {js.min(span.high,height+run)};
        height=js.min(high,js.max(low,row.preferred.fold(fn(v)=>v,fn(e)=>row.min)));
        prior=row.at;
        result=result.push(height);
    }
    return result;
}
// Intersect the grade interval of every skipped observation. A kept
// knot ends the search, even when a farther line would also fit.
fn next(points:List<Band>,values:List<f64>,start:u32,grade:f64)->u32 {
    let origin=points.at_or(start,band(0f64,0f64,0f64)).at;
    let base=values.at_or(start,0f64);
    var end:u32=start+1;
    var low:f64= -grade;
    var high:f64=grade;
    var i:u32=start+1;
    var advance:Bool=true;
    while advance && i<length(points) limit 4096 {
        let s=points.at_or(i,band(0f64,0f64,0f64));
        let run=s.at-origin;
        let slope=(values.at_or(i,0f64)-base)/run;
        if slope>=low-eps() && slope<=high+eps() {end=i;}
        low=js.max(low,(s.min-base)/run);
        high=js.min(high,(s.max-base)/run);
        advance= !s.keep && low<=high+eps();
        i=i+1;
    }
    return end;
}
fn simplify(points:List<Band>,values:List<f64>,grade:f64,budget:u32)->Option<Fit> {
    var ids:Buffer<u32>=Buffer.empty();
    var selected:Buffer<f64>=Buffer.empty();
    var index:u32=0;
    ids=ids.push(index);
    selected=selected.push(values.at_or(0,0f64));
    while index+1<length(points) && ids.len()<budget limit 4096 {
        index=next(points,values,index,grade);
        ids=ids.push(index);
        selected=selected.push(values.at_or(index,0f64));
    }
    if index+1<length(points) {return None;}
    return Some(Fit{indices:ids.freeze(),elevations:selected.freeze()});
}
pub fn fitHeightBands(points:List<Band>,maxGrade:f64,maxPoints:u32)->Result<Option<Fit>,String> {
    if length(points)<2 || length(points)>4096 || !is_finite(maxGrade) || maxGrade<0f64 || maxPoints<2 || maxPoints>4096 {
        return Err("Route height bands need bounded stations, grade and point budget");
    }
    if !valid(points) {return Err("Route height bands need increasing finite stations and valid targets");}
    let limits=reachable(points,maxGrade);
    if !limits.ok {return Ok(None);}
    return Ok(simplify(points,heights(points,limits.rows,maxGrade).freeze(),maxGrade,maxPoints));
}
