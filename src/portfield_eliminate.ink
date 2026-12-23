module StudioPortfieldEliminate;
import "rig.ink" as r;
import "js_math.ink" as m;
import "geometry_profile.ink" as g;
import "portfield_graph.ink" as h;
import "portfield_surface.ink" as s;
import "geometry_mesh.ink" as mesh;

record Params {count:u32,radius:f64,power:f64,progressive:Bool,maxChecks:u32,three:Bool,}
record Domain {points:List<r.Point>,weights:List<f64>,offsets:List<r.Point>,measure:f64,dimension:f64,options:Params,}
record Extent {measure:f64,dimension:f64,}
fn extend(old:Extent,width:f64)->Extent {
    if width<1e-8f64 {return old;}
    return Extent{measure:old.measure*width,dimension:old.dimension+1f64};
}
fn extent(points:List<r.Point>)->Extent {
    var lo:r.Point=points.at_or(0,r.zero());
    var hi:r.Point=lo;
    for p in points {
        lo=r.point(m.min(lo.x,p.x),m.min(lo.y,p.y),m.min(lo.z,p.z));
        hi=r.point(m.max(hi.x,p.x),m.max(hi.y,p.y),m.max(hi.z,p.z));
    }
    let span=r.sub(hi,lo);
    return foldl([span.x,span.y,span.z],Extent{measure:1f64,dimension:0f64},fn(x)=>fn(q)=>extend(q,x));
}
fn offsets(three:Bool)->List<r.Point> {
    let axis=[-1f64,0f64,1f64];
    let depth=if three {axis} else {[0f64]};
    var out:Buffer<r.Point>=Buffer.empty();
    for x in axis {for y in axis {for z in depth {out=out.push(r.point(x,y,z));}}}
    return out.freeze();
}
fn cell(p:r.Point,radius:f64)->r.Point {return r.point(floor(p.x/radius),floor(p.y/radius),floor(p.z/radius));}
fn same(a:r.Point,b:r.Point)->Bool {return a.x==b.x && a.y==b.y && a.z==b.z;}
record Member {id:u32,cell:r.Point,}
record Neighbors {pressure:Buffer<f64>,links:Buffer<List<h.Edge>>,checks:u32,}
record Grid {cells:Map<u64,List<Member>>,neighbors:Neighbors,}
fn connect(q:Neighbors,x:u32,y:u32,w:f64)->Neighbors {
    let score=q.pressure.at_or(x,0f64)+w;
    let row=q.links.at_or(x,[]).concat([h.Edge{cell:y,cost:w}]);
    return Neighbors{..q,pressure:q.pressure.set(x,score),links:q.links.set(x,row)};
}
fn compare(q:Neighbors,d:Domain,id:u32,other:u32,radius:f64)->Neighbors {
    let k=s.distance(d.points.at_or(id,r.zero()),d.points.at_or(other,r.zero()));
    let next=Neighbors{..q,checks:q.checks+1};
    if k>=radius*radius {return next;}
    let w=s.eliminate(k,radius,d.options.power);
    return connect(connect(next,id,other,w),other,id,w);
}
fn insert(q:Grid,id:u32,d:Domain,radius:f64)->Grid {
    if q.neighbors.checks>d.options.maxChecks {return q;}
    let c=cell(d.points.at_or(id,r.zero()),radius);
    var rows:Neighbors=q.neighbors;
    for shift in d.offsets {
        let place=r.add(c,shift);
        for other in q.cells.get_or(mesh.key(place),[]) {
            if rows.checks<=d.options.maxChecks && same(place,other.cell) {rows=compare(rows,d,id,other.id,radius);}
        }
    }
    let key=mesh.key(c);
    let members=q.cells.get_or(key,[]).concat([Member{id:id,cell:c}]);
    return Grid{cells:q.cells.set(key,members),neighbors:rows};
}
record Queue {heap:h.Heap,pressure:Buffer<f64>,removed:Buffer<Bool>,live:u32,}
fn score(d:Domain,id:u32,pressure:f64)->f64 {return -pressure/d.weights.at_or(id,1f64);}
fn register(q:Queue,id:u32,d:Domain)->Queue {
    let edge=h.Edge{cell:length(d.points)-id,cost:score(d,id,q.pressure.at_or(id,0f64))};
    return Queue{..q,heap:h.push(q.heap,edge)};
}
fn adjust(q:Queue,e:h.Edge,d:Domain)->Queue {
    if q.removed.at_or(e.cell,false) {return q;}
    let value=s.subtract(q.pressure.at_or(e.cell,0f64),e.cost);
    return register(Queue{..q,pressure:q.pressure.set(e.cell,value)},e.cell,d);
}
fn remove(q:Queue,links:List<List<h.Edge>>,d:Domain)->Queue {
    let first=q.heap.items.at_or(0,h.zero());
    let id=length(d.points)-first.cell;
    let next=Queue{..q,heap:h.pop(q.heap)};
    if next.removed.at_or(id,false) || first.cost!=score(d,id,next.pressure.at_or(id,0f64)) {return next;}
    let state=Queue{..next,live:next.live-1,removed:next.removed.set(id,true)};
    return foldl(links.at_or(id,[]),state,fn(edge)=>fn(old)=>adjust(old,edge,d));
}
fn trim(ids:List<u32>,target:u32,d:Domain,neighbors:Neighbors)->List<Bool> {
    let empty=h.Heap{items:Buffer.empty(),size:0,capacity:0};
    let start=Queue{heap:empty,pressure:neighbors.pressure,removed:buffer_fill(length(d.points),false),live:length(ids)};
    let init=foldl(ids,start,fn(id)=>fn(q)=>register(q,id,d));
    let links=neighbors.links.freeze();
    return repeat_until(length(ids)+neighbors.checks,init,fn(q)=>q.live<=target || q.heap.size==0,
        fn(i)=>fn(q)=>remove(q,links,d)).removed.freeze();
}
record Pick {ids:List<u32>,checks:u32,removals:u32,levels:List<u32>,suffix:List<u32>,}
fn next(q:Pick,d:Domain,target:u32,first:Bool)->Pick {
    let size=length(d.points);
    let radius=s.range(d.options.radius,f64_from_u32(d.options.count),f64_from_u32(target),d.measure,d.dimension);
    let rows=Neighbors{pressure:buffer_fill(size,0f64),links:buffer_fill(size,[]),checks:q.checks};
    let initial=Grid{cells:Map.empty(),neighbors:rows};
    let n=foldl(q.ids,initial,fn(id)=>fn(state)=>insert(state,id,d,radius)).neighbors;
    if n.checks>d.options.maxChecks {return Pick{..q,checks:n.checks};}
    let checks=n.checks;
    let deleted=trim(q.ids,target,d,n);
    var kept:Buffer<u32>=Buffer.empty();
    var removed:Buffer<u32>=Buffer.empty();
    for i in q.ids {
        if deleted.at_or(i,false) {removed=removed.push(i);} else {kept=kept.push(i);}
    }
    return Pick{ids:kept.freeze(),checks:checks,removals:q.removals+length(q.ids)-target,
        levels:if first {q.levels} else {[target].concat(q.levels)},suffix:if first {[]} else {removed.freeze().concat(q.suffix)}};
}
record Selection {indices:List<u32>,levels:List<u32>,comparisons:u32,removals:u32,}
pub fn eliminate(points:List<r.Point>,weights:List<f64>,options:Params)->Selection {
    let box=extent(points);
    let d=Domain{points:points,weights:weights,options:options,offsets:offsets(options.three),
        measure:box.measure,dimension:m.max(1f64,box.dimension)};
    let init=Pick{ids:g.indices(length(points)),checks:0,removals:0,levels:[options.count],suffix:[]};
    let start=if length(points)>options.count {next(init,d,options.count,true)} else {init};
    let end=repeat_until(18,start,fn(q)=>!options.progressive || length(q.ids)<=1 || q.checks>options.maxChecks,
        fn(i)=>fn(q)=>next(q,d,quot_or(length(q.ids)+1,2,0),false));
    return Selection{indices:end.ids.concat(end.suffix),levels:end.levels,comparisons:end.checks,removals:end.removals};
}
