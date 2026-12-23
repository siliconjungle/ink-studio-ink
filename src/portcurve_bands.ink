module StudioRouteBands;
import "js_math.ink" as m;

fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
fn sample(a:List<f64>,b:List<f64>,c:List<f64>,t:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>mix(mix(x,b.at_or(i,0f64),t),mix(b.at_or(i,0f64),c.at_or(i,0f64),t),t));
}
pub fn corner(a:List<f64>,b:List<f64>,c:List<f64>,n:u32)->List<List<f64>> {
    return buffer_fill(n+1,0).freeze().map_indexed(fn(i)=>fn(v)=>sample(a,b,c,f64_from_u32(i)/f64_from_u32(n)));
}

record Station {at:f64,min:f64,max:f64,preferred:f64,keep:Bool,}
record Fit {indices:List<u32>,elevations:List<f64>,valid:Bool,}
record Span {i:u32,end:u32,low:f64,high:f64,done:Bool,}

fn station(input:List<Station>,i:u32)->Station {
    return input.at_or(i,Station{at:0f64,min:0f64,max:0f64,preferred:0f64,keep:false});
}

fn extendSpan(input:List<Station>,heights:List<f64>,start:u32,s:Span)->Span {
    let row=station(input,s.i);
    let run=row.at-station(input,start).at;
    let base=heights.at_or(start,0f64);
    let grade=(heights.at_or(s.i,0f64)-base)/run;
    let end=if grade>=s.low-0.000000001f64 && grade<=s.high+0.000000001f64 {s.i} else {s.end};
    let low=m.max(s.low,(row.min-base)/run);
    let high=m.min(s.high,(row.max-base)/run);
    return Span{i:s.i+1,end:end,low:low,high:high,done:row.keep || low>high+0.000000001f64};
}

fn simplify(input:List<Station>,heights:List<f64>,grade:f64,budget:u32,ok:Bool)->Fit {
    let last=length(input)-1;
    var start:u32=0;
    var indices:Buffer<u32>=Buffer.empty();
    indices=indices.push(0);
    var count:u32=1;
    for row in input {
        if ok && start<last && count<budget {
            count=count+1;
            let initial=Span{i:start+1,end:start+1,low:0f64-grade,high:grade,done:false};
            let span=repeat_until(last-start,initial,fn(s)=>s.done,fn(i)=>fn(s)=>extendSpan(input,heights,start,s));
            start=span.end;
            indices=indices.push(start);
        }
    }
    let points=indices.freeze();
    return Fit{indices:points,elevations:points.map(fn(i)=>heights.at_or(i,0f64)),valid:ok && start==last};
}

pub fn fit(input:List<Station>,grade:f64,budget:u32)->Fit {
    var lo:Buffer<f64>=Buffer.empty();
    var hi:Buffer<f64>=Buffer.empty();
    var ok:Bool=true;
    var k:u32=length(input);
    let last=k-1;
    for row in input {
        k=k-1;
        let a=station(input,k);
        let run=grade*(station(input,k+1).at-a.at);
        let low=if k==last {a.min} else {m.max(a.min,lo.at_or(last-k-1,0f64)-run)};
        let high=if k==last {a.max} else {m.min(a.max,hi.at_or(last-k-1,0f64)+run)};
        lo=lo.push(low);
        hi=hi.push(high);
        ok=ok && a.min<=a.max && low<=high+0.000000001f64;
    }
    var values:Buffer<f64>=Buffer.empty();
    for a in input {
        let run=if k==0 {0f64} else {grade*(a.at-station(input,k-1).at)};
        let previous=if k==0 {0f64} else {values.at_or(k-1,0f64)};
        let low=lo.at_or(last-k,0f64);
        let high=hi.at_or(last-k,0f64);
        let lower=if k==0 {low} else {m.max(low,previous-run)};
        let upper=if k==0 {high} else {m.min(high,previous+run)};
        values=values.push(m.min(upper,m.max(lower,a.preferred)));
        k=k+1;
    }
    return simplify(input,values.freeze(),grade,budget,ok);
}
