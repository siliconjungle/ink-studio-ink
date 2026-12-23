module StudioGeometryPaths;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "portfield_graph.ink" as h;

// The face stamp is local to this batch, so packed and nested inputs share
// validation without rebuilding a set for each triangle.
pub fn validFaces(vertices:u32,faces:List<List<u32>>)->Bool {
    var stamps:Map<u32,u32>=Map.empty();
    var stamp:u32=0;
    var valid:Bool=true;
    for face in faces {
        stamp=stamp+1;
        if length(face)<3||length(face)>64 {valid=false;}
        for i in face {
            if i>=vertices||stamps.get_or(i,0)==stamp {valid=false;}
            stamps=stamps.set(i,stamp);
        }
    }
    return valid;
}

record Edge {a:u32,b:u32,faces:List<u32>,}
record Edges {rows:List<Edge>,over:Bool,}
record Index {slots:Map<u64,u32>,rows:Buffer<Edge>,size:u32,over:Bool,}
fn emptyEdge()->Edge {return Edge{a:0,b:0,faces:[]};}
fn key(a:u32,b:u32)->u64 {return word_widen_u32_to_u64(a)*4294967296+word_widen_u32_to_u64(b);}
fn insert(table:Index,x:u32,y:u32,id:u32,limit:f64,capture:Bool)->Index {
    let a=if x<y {x} else {y};
    let b=if x<y {y} else {x};
    let k=key(a,b);
    let slot=table.slots.get_or(k,0);
    if slot==0 {
        if f64_from_u32(table.size)>=limit {return Index{..table,over:true};}
        let e=Edge{a:a,b:b,faces:if capture {[id]} else {[]}};
        return Index{slots:table.slots.set(k,table.size+1),rows:table.rows.push(e),size:table.size+1,over:false};
    }
    if !capture {return table;}
    let e=table.rows.at_or(slot-1,emptyEdge());
    return Index{..table,rows:table.rows.set(slot-1,Edge{..e,faces:e.faces.concat([id])})};
}
fn boundary(table:Index,face:List<u32>,id:u32,limit:f64,capture:Bool)->Index {
    return repeat_until(length(face),table,fn(t)=>t.over,
        fn(i)=>fn(t)=>insert(t,face.at_or(i,0),face.at_or(rem_or(i+1,length(face),0),0),id,limit,capture));
}
fn collect(faces:List<List<u32>>,limit:f64,capture:Bool)->Edges {
    let start=Index{slots:Map.empty(),rows:Buffer.empty(),size:0,over:false};
    let table=repeat_until(length(faces),start,fn(t)=>t.over,
        fn(i)=>fn(t)=>boundary(t,faces.at_or(i,[]),i,limit,capture));
    return Edges{rows:table.rows.freeze(),over:table.over};
}
pub fn edges(faces:List<List<u32>>,limit:f64)->Edges {return collect(faces,limit,true);}

record Cost {a:u32,b:u32,cost:f64,}
record Arc {cell:u32,cost:f64,next:u32,}
record Graph {heads:List<u32>,arcs:List<Arc>,}
fn emptyCost()->Cost {return Cost{a:0,b:0,cost:0f64};}
fn emptyArc()->Arc {return Arc{cell:0,cost:0f64,next:0};}
fn infinity()->f64 {return f64_from_bits(9218868437227405312);}
pub fn distance(a:r.Point,b:r.Point)->f64 {
    let delta=r.sub(a,b);
    if m.largest(delta)==infinity() {return infinity();}
    return m.len(delta);
}
fn weighted(points:List<r.Point>,e:Edge)->Cost {
    let d=distance(points.at_or(e.a,r.zero()),points.at_or(e.b,r.zero()));
    return Cost{a:e.a,b:e.b,cost:d};
}
// Prepend in reverse insertion order. Linked adjacency avoids repeatedly
// copying all neighbours of a pole on a high-valence mesh.
fn adjacency(n:u32,costs:List<Cost>)->Graph {
    var heads:Buffer<u32>=buffer_fill(n,0);
    var arcs:Buffer<Arc>=Buffer.empty();
    var i:u32=length(costs);
    var size:u32=0;
    for unused in costs {
        i=i-1;
        let e=costs.at_or(i,emptyCost());
        if is_finite(e.cost) {
            arcs=arcs.push(Arc{cell:e.b,cost:e.cost,next:heads.at_or(e.a,0)});
            arcs=arcs.push(Arc{cell:e.a,cost:e.cost,next:heads.at_or(e.b,0)});
            heads=heads.set(e.a,size+1);
            heads=heads.set(e.b,size+2);
            size=size+2;
        }
    }
    return Graph{heads:heads.freeze(),arcs:arcs.freeze()};
}

// Node references use one-based indices. Zero means no predecessor or source.
record Node {distance:f64,parent:u32,source:u32,}
record Work {nodes:Buffer<Node>,heap:h.Heap,arc:u32,}
record Paths {nodes:List<Node>,over:Bool,}
fn missing()->Node {return Node{distance:infinity(),parent:0,source:0};}
fn relax(arc:Arc,w:Work,x:h.Edge,source:u32,limit:f64)->Work {
    let candidate=x.cost+arc.cost;
    if candidate>limit||candidate>=w.nodes.at_or(arc.cell,missing()).distance {return Work{..w,arc:arc.next};}
    let node=Node{distance:candidate,parent:x.cell+1,source:source};
    return Work{nodes:w.nodes.set(arc.cell,node),heap:h.push(w.heap,h.Edge{cell:arc.cell,cost:candidate}),arc:arc.next};
}
fn visit(w:Work,g:Graph,limit:f64)->Work {
    let x=w.heap.items.at_or(0,h.zero());
    let node=w.nodes.at_or(x.cell,missing());
    let next=Work{..w,heap:h.pop(w.heap),arc:g.heads.at_or(x.cell,0)};
    if x.cost!=node.distance {return next;}
    return repeat_until(length(g.arcs),next,fn(s)=>s.arc==0,
        fn(i)=>fn(s)=>relax(g.arcs.at_or(s.arc-1,emptyArc()),s,x,node.source,limit));
}
fn start(n:u32,sources:List<u32>)->Work {
    var nodes:Buffer<Node>=buffer_fill(n,missing());
    var heap:h.Heap=h.Heap{items:Buffer.empty(),size:0,capacity:0};
    for i in sources {
        if nodes.at_or(i,missing()).source==0 {
            nodes=nodes.set(i,Node{distance:0f64,parent:0,source:i+1});
            heap=h.push(heap,h.Edge{cell:i,cost:0f64});
        }
    }
    return Work{nodes:nodes,heap:heap,arc:0};
}
pub fn solve(n:u32,costs:List<Cost>,sources:List<u32>,limit:f64)->Paths {
    let g=adjacency(n,costs);
    // Each successful relaxation enqueues at most one entry per arc.
    let end=repeat_until(length(g.arcs)+n,start(n,sources),fn(w)=>w.heap.size==0,
        fn(i)=>fn(w)=>visit(w,g,limit));
    return Paths{nodes:end.nodes.freeze(),over:false};
}
pub fn paths(points:List<r.Point>,faces:List<List<u32>>,sources:List<u32>,limit:f64,budget:f64)->Paths {
    let es=collect(faces,budget,false);
    if es.over {return Paths{nodes:[],over:true};}
    return solve(length(points),es.rows.map(fn(e)=>weighted(points,e)),sources,limit);
}

record Channels {reachable:List<f64>,distance:List<f64>,}
pub fn channels(distances:List<f64>)->Channels {
    return Channels{reachable:distances.map(fn(d)=>if is_finite(d){1f64}else{0f64}),
        distance:distances.map(fn(d)=>if is_finite(d){d}else{0f64})};
}
pub fn interpolate(reachable:f64,d:f64)->f64 {return if reachable>=1f64-1e-8f64 {d} else {infinity()};}
