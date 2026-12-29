module Studio.GeometryRoutesPrismGraph;
import "geometry_routes_prisms.ink" as prism;
import "geometry_routes_frontier.ink" as f;
import "geometry_routes_sight.ink" as s;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "rig.ink" as v;

record Ref {point:v.Point,index:u32,}
record Portal {from:u32,to:u32,index:u32,length:f64,path:List<v.Point>,}
record Network {points:Buffer<v.Point>,buckets:Map<u64,List<Ref>>,arcs:List<Portal>,}
record Search {net:Network,front:f.Queue,}
fn missing()->u32 {return 3000;}
fn key(q:v.Point)->u64 {return prism.key(plan.vec(q))*1099511628211^prism.bits(q.y);}
fn existing(entries:List<Ref>,q:v.Point)->u32 {
    return foldl(entries,missing(),fn(item)=>fn(id)=>if item.point==q {item.index} else {id});
}
fn insert(q:v.Point,g:Network)->Network {
    let id=key(q);
    let next=Ref{point:q,index:g.points.len()};
    let entries=g.buckets.get_or(id,[]).concat([next]);
    return Network{..g,points:g.points.push(q),buckets:g.buckets.set(id,entries)};
}
fn pins(a:v.Point,b:v.Point)->Network {
    let net=Network{points:Buffer.empty(),buckets:Map.empty(),arcs:[]};
    return insert(b,insert(a,net));
}
fn link(g:Network,a:u32,b:u32,t:prism.Tunnel)->Network {
    if a==missing() || b==missing() {return g;}
    let arc=Portal{from:a,to:b,index:t.index,length:t.length,path:t.path};
    let reverse=p.indices(length(t.path)).map(fn(i)=>prism.point(t.path,length(t.path)-1-i));
    let back=Portal{..arc,from:b,to:a,path:reverse};
    let arcs=if t.direction=="reverse" {g.arcs} else {g.arcs.concat([arc])};
    return Network{..g,arcs:if t.direction=="forward" {arcs} else {arcs.concat([back])}};
}
fn start(net:Network,end:v.Point)->Search {
    var guesses:Buffer<f64>=Buffer.empty();
    for i in p.indices(net.points.len()) {
        guesses=guesses.push(m.dist(net.points.at_or(i,v.zero()),end));
    }
    return Search{net:net,front:f.initial(guesses.freeze())};
}
// Linked passages compete after ordinary edges at each expansion. A later
// cheaper ordinary path clears any portal recorded by an earlier expansion.
fn relaxLinks(arcs:List<Portal>,maxLength:f64,front:f.Queue)->f.Queue {
    var next:f.Queue=front;
    var i:u32=1;
    for arc in arcs {
        if arc.from==next.current {
            let mark=next.marks.at_or(arc.to,f.blank());
            let cost=next.cost+arc.length;
            if !mark.visited && cost<mark.cost && cost+mark.guess<=maxLength+1e-9f64 {
                next=f.relax(next,arc.to,cost,i);
            }
        }
        i=i+1;
    }
    return next;
}
fn append(path:f.Path,arc:Portal)->f.Path {
    let from=path.points.len()-1;
    let out=foldl(arc.path.drop(1),path.points,fn(pt)=>fn(rows)=>rows.push(pt));
    return f.crossing(f.Path{..path,points:out},arc.index,from);
}
fn reconstruct(net:Network,front:f.Queue,work:s.Work)->s.Found {
    let marks=f.chain(front);
    let empty=Portal{from:0,to:0,index:0,length:0f64,path:[]};
    var path:f.Path=f.begin(net.points.at_or(0,v.zero()));
    for i in p.indices(length(marks)) {
        let index=length(marks)-1-i;
        let linkId=marks.at_or(index,f.blank()).tunnel;
        let target=if index==0 {1} else {marks.at_or(index-1,f.blank()).parent};
        if linkId==0 {path=f.Path{..path,points:path.points.push(net.points.at_or(target,v.zero()))};}
        else {path=append(path,net.arcs.at_or(linkId-1,empty));}
    }
    return f.pathResult(path,work);
}
