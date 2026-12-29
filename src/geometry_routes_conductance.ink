module Studio.GeometryRoutesConductance;
import "portcurve_transport.ink" as kernel;
import "geometry_profile.ink" as p;
import "js_math.ink" as js;

record Edge {a:u32,b:u32,resistance:f64,}
record Graph {size:u32,edges:List<Edge>,tolerance:f64,maxIterations:u32,maxWork:u32,}
record Controls {capacity:List<f64>,integrity:List<f64>,boundary:List<Option<f64>>,}
record Prior {pressure:List<f64>,driven:List<Bool>,}
record Range {low:f64,high:f64,}
record Matrix {active:List<kernel.Conductance>,diagonal:List<f64>,values:List<f64>,groups:List<u32>,}
record System {bounds:List<Range>,driven:List<Bool>,free:List<u32>,initial:List<f64>,}
fn issue(message:String)->String {return string_concat("Adaptive transport: ",message);}
fn budget()->String {return issue("step exceeds its work budget");}
fn empty()->Prior {return Prior{pressure:[],driven:[]};}
fn vector(values:List<f64>)->Buffer<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for x in values {out=out.push(x);}
    return out;
}

// Union by size limits parent depth to twelve for 4,096 nodes. Ignore
// broken edges when deciding which pins can drive a connected component.
record Groups {parent:Buffer<u32>,weight:Buffer<u32>,}
record Climb {parent:Buffer<u32>,at:u32,}
fn ascend(state:Climb)->Climb {
    let i=state.at;
    let parent=state.parent.at_or(i,i);
    let next=state.parent.at_or(parent,parent);
    return Climb{parent:state.parent.set(i,next),at:next};
}
fn root(parent:Buffer<u32>,i:u32)->Climb {
    let initial=Climb{parent:parent,at:i};
    return repeat_until(12,initial,fn(s)=>s.parent.at_or(s.at,s.at)==s.at,fn(n)=>fn(s)=>ascend(s));
}
fn join(g:Groups,a:u32,b:u32)->Groups {
    let left=root(g.parent,a);
    let right=root(left.parent,b);
    let x=left.at;
    let y=right.at;
    if x==y {return Groups{parent:right.parent,weight:g.weight};}
    let nx=g.weight.at_or(x,0);
    let ny=g.weight.at_or(y,0);
    let large=if nx<ny {y} else {x};
    let small=if nx<ny {x} else {y};
    return Groups{parent:right.parent.set(small,large),weight:g.weight.set(large,nx+ny)};
}
fn groups(n:u32)->Groups {
    var parent:Buffer<u32>=Buffer.empty();
    for i in p.indices(n) {parent=parent.push(i);}
    return Groups{parent:parent,weight:buffer_fill(n,1)};
}
fn components(g:Groups)->List<u32> {
    var parent:Buffer<u32>=g.parent;
    var ids:Buffer<u32>=Buffer.empty();
    for i in p.indices(parent.len()) {
        let group=root(parent,i);
        ids=ids.push(group.at);
        parent=group.parent;
    }
    return ids.freeze();
}
fn matrix(g:Graph,c:Controls)->Matrix {
    let capacity=vector(c.capacity);
    let integrity=vector(c.integrity);
    var sets:Groups=groups(g.size);
    var diagonal:Buffer<f64>=buffer_fill(g.size,0f64);
    var active:Buffer<kernel.Conductance>=Buffer.empty();
    var conductance:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for edge in g.edges {
        let value=capacity.at_or(i,0f64)*integrity.at_or(i,0f64)/(1f64+edge.resistance);
        conductance=conductance.push(value);
        if value>0f64 {
            let a=diagonal.at_or(edge.a,0f64)+value;
            let b=diagonal.at_or(edge.b,0f64)+value;
            diagonal=diagonal.set(edge.a,a).set(edge.b,b);
            active=active.push(kernel.Conductance{a:edge.a,b:edge.b,value:value});
            sets=join(sets,edge.a,edge.b);
        }
        i=i+1;
    }
    return Matrix{active:active.freeze(),diagonal:diagonal.freeze(),values:conductance.freeze(),groups:components(sets)};
}
fn outside()->Range {return Range{low:js.infinity(),high: -js.infinity()};}
fn ranges(ids:List<u32>,boundary:List<Option<f64>>)->Buffer<Range> {
    var rows:Buffer<Range>=buffer_fill(length(ids),outside());
    var i:u32=0;
    for pin in boundary {
        if pin!=None {
            let id=ids.at_or(i,0);
            let value=pin.fold(fn(x)=>x,fn(u)=>0f64);
            let limit0=rows.at_or(id,outside());
            rows=rows.set(id,Range{low:js.min(limit0.low,value),high:js.max(limit0.high,value)});
        }
        i=i+1;
    }
    return rows;
}
fn clamp(x:f64,range:Range)->f64 {return js.min(range.high,js.max(range.low,x));}
fn guess(i:u32,bounds:Range,prior:Prior)->f64 {
    if prior.driven.at_or(i,false) {return clamp(prior.pressure.at_or(i,0f64),bounds);}
    return (bounds.low+bounds.high)/2f64;
}
fn system(ids:List<u32>,boundary:List<Option<f64>>,prior:Prior)->System {
    let domain=ranges(ids,boundary);
    var driven:Buffer<Bool>=Buffer.empty();
    var bounds:Buffer<Range>=Buffer.empty();
    var free:Buffer<u32>=Buffer.empty();
    var initial:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for id in ids {
        let range=domain.at_or(id,outside());
        let live=range.low<=range.high;
        let pin=boundary.at_or(i,None);
        let active=live && pin==None && range.low!=range.high;
        bounds=bounds.push(range);
        driven=driven.push(live);
        if active {free=free.push(i);}
        let value=if active {guess(i,range,prior)} else {pin.fold(fn(x)=>x,fn(u)=>if live {range.low} else {0f64})};
        initial=initial.push(value);
        i=i+1;
    }
    return System{bounds:bounds.freeze(),driven:driven.freeze(),free:free.freeze(),initial:initial.freeze()};
}
