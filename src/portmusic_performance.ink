module StudioMusicPerformance;
import "portmusic_grid.ink" as grid;
import "portmusic_form.ink" as form;
import "portmusic_recall.ink" as recall;
import "js_math.ink" as m;

fn fixed(x:f64)->f64 {return form.decimal(x,1e10f64);}
pub fn source(start:f64,end:f64,step:f64)->Bool {
    return start>=0f64 && start<=65536f64 && end>=start+0.0001f64 && end<=65536f64 && step>=0.03125f64 && step<=2f64;
}
pub fn section(start:f64,end:f64,stop:f64,blend:f64)->Bool {
    return end>=start+1e-5f64 && end<=stop && blend>=0f64 && blend<=m.min(0.5f64,(end-start)/2f64);
}
pub fn inside(beat:f64,start:f64,stop:f64)->Bool {return beat>=start-1e-8f64 && beat<stop-1e-8f64;}
pub fn ordered(beat:f64,last:f64)->Bool {return beat>last+1e-8f64;}
pub fn order(times:List<f64>)->List<u32> {return recall.order(times);}
record Driver {times:List<f64>,values:List<f64>,amount:f64,}
record Point {time:f64,value:f64,}
fn evaluate(routes:List<Driver>,base:f64,t:f64)->Point {
    let value=foldl(routes,base,fn(d)=>fn(x)=>x+grid.sample(d.times,d.values,t)*d.amount);
    return Point{time:t,value:fixed(value)};
}
pub fn lane(routes:List<Driver>,base:f64,start:f64,stop:f64)->List<Point> {
    var knots:Buffer<f64>=Buffer.empty();
    knots=knots.push(start);
    knots=knots.push(stop);
    for d in routes {for t in d.times {knots=knots.push(t);}}
    let times=knots.freeze();
    var out:Buffer<Point>=Buffer.empty();
    var last:f64=0f64;
    var first:Bool=true;
    for i in order(times) {
        let t=times.at_or(i,0f64);
        if first || last!=t {out=out.push(evaluate(routes,base,t));}
        first=false;
        last=t;
    }
    return out.freeze();
}
pub fn stop(choke:f64,time:f64,gate:f64,release:f64)->f64 {return m.min(choke,time+gate+release);}
fn trim(d:Driver,start:f64,end:f64)->List<Point> {
    var out:Buffer<Point>=Buffer.empty();
    out=out.push(Point{time:0f64,value:grid.sample(d.times,d.values,start)});
    var last:f64=0f64;
    var i:u32=0;
    for t in d.times {
        if t>start+1e-8f64 && t<end {
            last=fixed(t-start);
            out=out.push(Point{time:last,value:d.values.at_or(i,0f64)});
        }
        i=i+1;
    }
    if d.times.at_or(i-1,0f64)>end && end-start>last+1e-8f64 {
        out=out.push(Point{time:fixed(end-start),value:grid.sample(d.times,d.values,end)});
    }
    return out.freeze();
}
record Binding {lanes:List<List<Point>>,size:u32,}
pub fn bind(drivers:List<Driver>,start:f64,end:f64)->Binding {
    let lanes=drivers.map(fn(d)=>trim(d,start,end));
    let zero:u32=0;
    return Binding{lanes:lanes,size:foldl(lanes,zero,fn(points)=>fn(n)=>n+length(points))};
}
record Transition {cross:Bool,fade:f64,}
pub fn transition(i:u32,start:f64,end:f64,amount:f64)->Transition {
    let blend=if i==0 {0f64} else {if amount<0f64 {m.min(0.04f64,(end-start)/2f64)} else {amount}};
    return Transition{cross:blend!=0f64,fade:start+blend};
}
pub fn read(d:Driver,time:f64)->f64 {return fixed(grid.sample(d.times,d.values,time));}
pub fn prior(start:f64,previous:f64)->f64 {
    let t=m.max(previous,start-1e-5f64);
    return if start-t>1e-8f64 {t} else {start};
}
pub fn interior(beats:List<f64>,start:f64,stop:f64)->List<u32> {
    let ids=beats.map_indexed(fn(i)=>fn(t)=>if t>start+1e-8f64 && t<stop-1e-8f64 {i+1} else {0});
    return ids.filter(fn(i)=>i>0).map(fn(i)=>i-1);
}
pub fn rounded(value:f64)->f64 {return fixed(value);}
pub fn region(starts:List<f64>,beat:f64,exit:Bool)->u32 {
    let i=grid.phrase(starts,if exit {beat-2e-8f64} else {beat});
    return if i==0 {0} else {i-1};
}
