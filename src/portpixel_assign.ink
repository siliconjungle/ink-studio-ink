module StudioRegionAssignment;
import "js_math.ink" as m;
// Rectangular Hungarian matching. One dummy column per track permits misses.
record Basis { rows:Buffer<f64>,cols:Buffer<f64>,owner:Buffer<u32>, }
record Path { basis:Basis,previous:Buffer<u32>,minimum:Buffer<f64>,visited:Buffer<Bool>,col:u32,done:Bool, }
fn zeros(count:u32)->Buffer<u32> { return buffer_fill(count,0); }
fn advance(p:Path,costs:List<List<f64>>,miss:f64,ticks:List<u32>)->Path {
    let basis=p.basis;
    let row=basis.owner.at_or(p.col,0);
    let line=costs.at_or(row-1,[]);
    let visited=p.visited.set(p.col,true);
    var minimum:Buffer<f64>=p.minimum;
    var previous:Buffer<u32>=p.previous;
    var delta:f64=m.infinity();
    var next:u32=0;
    var j:u32=1;
    for tick in ticks {
        if !visited.at_or(j,false) {
            let cost=line.at_or(j-1,miss);
            let reduced=cost-basis.rows.at_or(row,0f64)-basis.cols.at_or(j,0f64);
            if reduced<minimum.at_or(j,m.infinity()) {
                minimum=minimum.set(j,reduced);
                previous=previous.set(j,p.col);
            }
            let best=minimum.at_or(j,m.infinity());
            if best<delta { delta=best; next=j; }
        }
        j=j+1;
    }
    return shift(basis,ticks,visited,minimum,previous,delta,next);
}
fn shift(basis:Basis,ticks:List<u32>,visited:Buffer<Bool>,prior:Buffer<f64>,previous:Buffer<u32>,delta:f64,next:u32)->Path {
    var minimum:Buffer<f64>=prior;
    var rows:Buffer<f64>=basis.rows;
    var cols:Buffer<f64>=basis.cols;
    var i:u32=0;
    for tick in ticks.concat([0]) {
        if visited.at_or(i,false) {
            let r=basis.owner.at_or(i,0);
            let a=rows.at_or(r,0f64)+delta;
            let b=cols.at_or(i,0f64)-delta;
            rows=rows.set(r,a);
            cols=cols.set(i,b);
        } else {
            let a=minimum.at_or(i,0f64)-delta;
            minimum=minimum.set(i,a);
        }
        i=i+1;
    }
    let done=basis.owner.at_or(next,0)==0;
    return Path{basis:Basis{rows:rows,cols:cols,owner:basis.owner},previous:previous,minimum:minimum,
        visited:visited,col:next,done:done};
}
record Augment { owner:Buffer<u32>,col:u32, }
fn augment(a:Augment,prev:List<u32>)->Augment {
    let col=prev.at_or(a.col,0);
    let owner=a.owner.at_or(col,0);
    return Augment{owner:a.owner.set(a.col,owner),col:col};
}
fn match_row(b:Basis,row:u32,costs:List<List<f64>>,miss:f64,ticks:List<u32>)->Basis {
    let count=length(ticks)+1;
    let start=Path{basis:Basis{..b,owner:b.owner.set(0,row)},previous:zeros(count),minimum:buffer_fill(count,m.infinity()),
        visited:buffer_fill(count,false),col:0,done:false};
    let end=repeat_until(count,start,fn(p)=>p.done,fn(i)=>fn(p)=>advance(p,costs,miss,ticks));
    let prev=end.previous.freeze();
    let initial=Augment{owner:end.basis.owner,col:end.col};
    let out=repeat_until(count,initial,fn(a)=>a.col==0,fn(i)=>fn(a)=>augment(a,prev));
    return Basis{rows:end.basis.rows,cols:end.basis.cols,owner:out.owner};
}
pub fn solve(costs:List<List<f64>>,detections:u32)->List<u32> {
    if detections==0 || length(costs)==0 { return zeros(detections).freeze(); }
    let count=length(costs);
    let cols=count+detections;
    let start=Basis{rows:buffer_fill(count+1,0f64),cols:buffer_fill(cols+1,0f64),owner:zeros(cols+1)};
    let ticks=zeros(cols).freeze();
    let result=repeat_until(count,start,fn(b)=>false,fn(i)=>fn(b)=>match_row(b,i+1,costs,f64_from_u32(count+1),ticks));
    let owner=result.owner.freeze();
    return zeros(detections).freeze().map_indexed(fn(i)=>fn(t)=>owner.at_or(i+1,0));
}
