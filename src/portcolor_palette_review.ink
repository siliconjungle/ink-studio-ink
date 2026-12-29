module Studio.PaletteReview;
import "portcolor_palette.ink" as k;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;
import "js_math.ink" as m;

record Thresholds {maxDeviation:f64,maxGap:f64,reversalTolerance:f64,}
record Definition {
    stops:List<List<f64>>,positions:Option<List<f64>>,direction:String,
    thresholds:Thresholds,resolved:Option<List<Option<List<f64>>>>,
}
pub fn settings(stops:List<List<f64>>)->Definition {
    return Definition{stops:stops,positions:None,direction:"auto",resolved:None,
        thresholds:Thresholds{maxDeviation:0.035f64,maxGap:0.22f64,reversalTolerance:0.005f64}};
}
record Stop {index:u32,position:f64,color:String,lightness:f64,resolved:Option<String>,resolvedLightness:Option<f64>,}
record Step {indices:List<u32>,delta:f64,expected:f64,deviation:f64,resolvedDelta:Option<f64>,}
record Flag {
    kind:String,indices:List<u32>,color:Option<String>,authoredDuplicate:Option<Bool>,
    delta:Option<f64>,expected:Option<f64>,deviation:Option<f64>,gap:Option<f64>,
    lightness:Option<List<f64>>,midpoint:Option<f64>,
}
record Report {direction:String,thresholds:Thresholds,stops:List<Stop>,steps:List<Step>,flags:List<Flag>,}
fn flag(kind:String,indices:List<u32>)->Flag {
    return Flag{kind:kind,indices:indices,color:None,authoredDuplicate:None,delta:None,expected:None,
        deviation:None,gap:None,lightness:None,midpoint:None};
}
fn light(rgb:List<f64>)->f64 {return c.lab(c.bytes(rgb)).at_or(0,0f64);}
fn stop(i:u32,position:f64,rgb:List<f64>,output:Option<List<f64>>)->Stop {
    return Stop{index:i,position:position,color:c.text(rgb),lightness:light(rgb),
        resolved:output.map(fn(x)=>c.text(x)),resolvedLightness:output.map(fn(x)=>light(x))};
}
fn empty()->Stop {
    return Stop{index:0,position:0f64,color:"",lightness:0f64,resolved:None,resolvedLightness:None};
}
fn at(rows:List<Stop>,i:u32)->Stop {return rows.at_or(i,empty());}
fn signs(rows:List<Stop>,d:Definition,span:f64)->f64 {
    if d.direction=="ascending" {return 1f64;}
    if d.direction=="descending" {return -1f64;}
    let epsilon=d.thresholds.reversalTolerance;
    if m.abs(span)>epsilon {return m.sign(span);}
    let start=at(rows,0).lightness;
    let departure=rows.filter(fn(row)=>m.abs(row.lightness-start)>epsilon);
    return m.sign(departure.at_or(0,at(rows,0)).lightness-start);
}
record Slope {sign:f64,span:f64,first:f64,last:f64,}
fn step(a:Stop,b:Stop,slope:Slope)->Step {
    let delta=b.lightness-a.lightness;
    let expected=k.expected(slope.sign,slope.span,a.position,b.position,slope.first,slope.last);
    let resolved=a.resolvedLightness.fold(fn(x)=>b.resolvedLightness.map(fn(y)=>y-x),fn(n)=>None);
    return Step{indices:[a.index,b.index],delta:delta,expected:expected,
        deviation:m.abs(delta-expected),resolvedDelta:resolved};
}
fn issues(a:Stop,b:Stop,s:Step,t:Thresholds,sign:f64,state:Buffer<Flag>)->Buffer<Flag> {
    var out:Buffer<Flag>=state;
    if k.reversal(s.delta,sign,t.reversalTolerance) {
        out=out.push(Flag{..flag("reversal",s.indices),delta:Some(s.delta)});
    } else {
        if s.deviation>t.maxDeviation {
            out=out.push(Flag{..flag("uneven-step",s.indices),delta:Some(s.delta),expected:Some(s.expected),deviation:Some(s.deviation)});
        }
    }
    if a.color==b.color {out=out.push(Flag{..flag("duplicate-stop",s.indices),color:Some(a.color)});}
    if a.resolved!=None && a.resolved==b.resolved {
        out=out.push(Flag{..flag("resolved-collapse",s.indices),color:a.resolved,authoredDuplicate:Some(a.color==b.color)});
    }
    return out;
}
fn gaps(rows:List<Stop>,limit:f64,state:Buffer<Flag>)->List<Flag> {
    let ids=c.order(rows.map(fn(row)=>row.lightness));
    var out:Buffer<Flag>=state;
    var prior:Stop=at(rows,ids.at_or(0,0));
    for i in ids {
        let row=at(rows,i);
        let gap=row.lightness-prior.lightness;
        if gap>limit {
            out=out.push(Flag{..flag("missing-midtones",[prior.index,i]),gap:Some(gap),
                lightness:Some([prior.lightness,row.lightness]),midpoint:Some((prior.lightness+row.lightness)*0.5f64)});
        }
        prior=row;
    }
    return out.freeze();
}
fn review(rows:List<Stop>,d:Definition)->Report {
    let first=at(rows,0);
    let last=at(rows,length(rows)-1);
    let span=last.lightness-first.lightness;
    let sign=signs(rows,d,span);
    let slope=Slope{sign:sign,span:span,first:first.position,last:last.position};
    let steps=c.series(length(rows)-1).map(fn(i)=>step(at(rows,i),at(rows,i+1),slope));
    let initial:Buffer<Flag>=Buffer.empty();
    let flagged=foldl(steps,initial,fn(s)=>fn(out)=>issues(at(rows,s.indices.at_or(0,0)),
        at(rows,s.indices.at_or(1,0)),s,d.thresholds,sign,out));
    return Report{direction:if sign>0f64 {"ascending"} else {if sign<0f64 {"descending"} else {"flat"}},
        thresholds:d.thresholds,stops:rows,steps:steps,flags:gaps(rows,d.thresholds.maxGap,flagged)};
}
pub fn reviewRamp(d:Definition)->Result<Report,String> {
    let count=length(d.stops);
    let t=d.thresholds;
    if count==0 || count>256 || (d.direction!="auto" && d.direction!="ascending" && d.direction!="descending") ||
        !core.unit(t.maxDeviation) || !core.unit(t.maxGap) || !core.unit(t.reversalTolerance) {
        return Err("Use 1–256 ramp stops, a valid direction, and thresholds in [0, 1]");
    }
    let positions=d.positions.fold(fn(xs)=>xs,fn(n)=>c.series(count).map(fn(i)=>f64_from_u32(i)/m.max(1f64,f64_from_u32(count-1))));
    if !c.increasing(positions,count) {return Err("Ramp positions must increase in [0, 1] with one position per stop");}
    if d.resolved.fold(fn(xs)=>length(xs)!=count,fn(n)=>false) {return Err("Supply one resolved color or null per ramp stop");}
    let output=d.resolved.fold(fn(xs)=>xs,fn(n)=>[]);
    if !c.checked(d.stops) || !foldl(output,true,fn(x)=>fn(ok)=>ok && x.fold(fn(v)=>c.valid(v),fn(n)=>true)) {
        return Err("Ramp review stops need finite RGB colors");
    }
    let rows=d.stops.map_indexed(fn(i)=>fn(rgb)=>stop(i,positions.at_or(i,0f64),rgb,output.at_or(i,None)));
    return Ok(review(rows,d));
}
