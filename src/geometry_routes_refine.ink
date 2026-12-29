module Studio.GeometryRoutesRefine;
import "geometry_routes_search.ink" as graph;
import "geometry_profile.ink" as poly;
import "rig.ink" as v;
import "js_math.ink" as js;

// Price the raw chain first. A shortcut must pay for both of its joins,
// so a cheap chord through an expensive corridor cannot replace it.
record Fit {
    raw:List<v.Point>,angles:List<Option<f64>>,costs:List<f64>,turns:List<f64>,
    points:List<v.Point>,i:u32,j:u32,incoming:Option<f64>,cost:f64,status:String,
}
fn get(points:List<v.Point>,i:u32)->v.Point {return points.at_or(i,v.zero());}
fn row(f:Fit,i:u32)->Option<f64> {return f.angles.at_or(i,None);}
fn total(f:Fit,points:List<v.Point>)->Fit {
    let phase=if length(points)>4097 {"points"} else {"total"};
    return Fit{..f,points:points,i:0,j:1,incoming:None,cost:0f64,status:phase};
}
fn start(raw:List<v.Point>,o:graph.Options)->Fit {
    let first=Fit{raw:raw,angles:[],costs:[0f64],turns:[0f64],points:raw.take(1),i:0,j:1,incoming:None,cost:0f64,status:"prefix"};
    if o.lookAhead<2 || length(raw)<=2 {return total(first,raw);}
    let angles=poly.indices(length(raw)-1).map(fn(i)=>graph.heading(get(raw,i),get(raw,i+1)));
    return Fit{..first,angles:angles};
}
fn edge(f:Fit)->graph.Link {
    let points=if f.status=="total" {f.points} else {f.raw};
    return graph.link(get(points,f.i),get(points,f.j),0);
}
fn min(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn prefix(f:Fit,o:graph.Options,cost:f64)->Fit {
    let previous=if f.i>0 {row(f,f.i-1)} else {None};
    let corner=graph.turn(previous,row(f,f.i),o.turnCost);
    let last=f.j+1==length(f.raw);
    return Fit{..f,costs:f.costs.concat([f.costs.at_or(f.i,0f64)+cost]),
        turns:f.turns.concat([f.turns.at_or(f.i,0f64)+corner]),status:if last {"shortcut"} else {"prefix"},
        i:if last {0} else {f.j},j:if last {min(length(f.raw)-1,o.lookAhead)} else {f.j+1}};
}
fn old(f:Fit,outgoing:Option<f64>,weight:f64)->f64 {
    let base=f.costs.at_or(f.j,0f64)-f.costs.at_or(f.i,0f64)+f.turns.at_or(f.j,0f64)-f.turns.at_or(f.i+1,0f64);
    return base+graph.turn(f.incoming,row(f,f.i),weight)+graph.turn(row(f,f.j-1),outgoing,weight);
}
fn selectStop(f:Fit,o:graph.Options,index:u32)->Fit {
    let points=f.points.concat([get(f.raw,index)]);
    let last=length(f.raw)-1;
    if index==last {return total(f,points);}
    if index+1==last {return total(f,points.concat([get(f.raw,last)]));}
    let angle=graph.heading(get(f.raw,f.i),get(f.raw,index));
    return Fit{..f,points:points,i:index,j:min(last,index+o.lookAhead),incoming:angle};
}
fn shortcut(f:Fit,o:graph.Options,cost:f64)->Fit {
    let angle=graph.heading(get(f.raw,f.i),get(f.raw,f.j));
    let outgoing=row(f,f.j);
    let proposed=cost+graph.turn(f.incoming,angle,o.turnCost)+graph.turn(angle,outgoing,o.turnCost);
    if proposed<=old(f,outgoing,o.turnCost)+1e-8f64 {return selectStop(f,o,f.j);}
    if f.j<=f.i+2 {return selectStop(f,o,f.i+1);}
    return Fit{..f,j:f.j-1};
}
fn consume(f:Fit,o:graph.Options,cost:f64)->Fit {
    if f.status=="prefix" {return prefix(f,o,cost);}
    if f.status=="shortcut" {return shortcut(f,o,cost);}
    let angle=graph.heading(get(f.points,f.i),get(f.points,f.j));
    let sum=f.cost+(cost+graph.turn(f.incoming,angle,o.turnCost));
    let done=if is_finite(sum) {"ok"} else {"unreachable"};
    return Fit{..f,i:f.j,j:f.j+1,incoming:angle,cost:sum,status:if f.j+1==length(f.points) {done} else {"total"}};
}
