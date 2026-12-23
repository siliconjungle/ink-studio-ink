module StudioGeometrySkin;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_paths.ink" as p;
import "geometry_planes.ink" as order;

// Keys retain first-insertion order. Equal strengths therefore use the
// author's ordering even when one bone occurs at several source vertices.
record Influence {key:u32,weight:f64,}
record Source {bones:List<Influence>,gain:f64,}
fn none()->Influence {return Influence{key:0,weight:0f64};}
fn strongest(rows:List<Influence>)->List<Influence> {
    let ids=order.order(rows.map(fn(v)=> -v.weight)).take(4);
    let best=ids.map(fn(i)=>rows.at_or(i,none()));
    let sum=foldl(best,0f64,fn(v)=>fn(total)=>total+v.weight);
    return best.map(fn(v)=>Influence{key:v.key,weight:v.weight/sum});
}
pub fn mix(sources:List<Source>)->List<Influence> {
    var weights:Map<u32,f64>=Map.empty();
    var ids:Buffer<u32>=Buffer.empty();
    for source in sources {
        for bone in source.bones {
            if source.gain>0f64 && bone.weight>0f64 {
                let previous=weights.get_or(bone.key,-1f64);
                if previous<0f64 {ids=ids.push(bone.key);}
                let initial=if previous<0f64 {0f64} else {previous};
                weights=weights.set(bone.key,initial+source.gain*bone.weight);
            }
        }
    }
    var rows:Buffer<Influence>=Buffer.empty();
    for key in ids.freeze() {rows=rows.push(Influence{key:key,weight:weights.get_or(key,0f64)});}
    return strongest(rows.freeze());
}

record Zone {a:u32,b:u32,center:r.Point,radius:f64,}
record Mesh {points:List<r.Point>,faces:List<List<u32>>,tags:List<u32>,zones:List<Zone>,}
fn matches(zone:Zone,a:u32,b:u32,center:r.Point)->Bool {
    if !((a==zone.a&&b==zone.b)||(a==zone.b&&b==zone.a)) {return false;}
    return p.distance(center,zone.center)<=zone.radius*1.4f64;
}
fn allowed(mesh:Mesh,x:u32,y:u32,a:u32,b:u32)->Bool {
    if a==b {return true;}
    let mid=m.lerp(mesh.points.at_or(x,r.zero()),mesh.points.at_or(y,r.zero()),0.5f64);
    return length(mesh.zones.filter(fn(z)=>matches(z,a,b,mid)))>0;
}

record Links {seen:Map<u64,Bool>,edges:Buffer<p.Cost>,}
fn connect(mesh:Mesh,x:u32,y:u32,links:Links)->Links {
    let k=if x<y {p.key(x,y)} else {p.key(y,x)};
    if links.seen.get_or(k,false) {return links;}
    let a=mesh.tags.at_or(x,0);
    let b=mesh.tags.at_or(y,0);
    if !allowed(mesh,x,y,a,b) {return links;}
    let edge=p.Cost{a:x,b:y,cost:if a==b {0f64} else {1f64}};
    return Links{edges:links.edges.push(edge),seen:links.seen.set(k,true)};
}
fn graph(mesh:Mesh)->p.Graph {
    var links:Links=Links{seen:Map.empty(),edges:Buffer.empty()};
    for face in mesh.faces {
        var i:u32=0;
        for a in face {
            i=i+1;
            let b=face.at_or(rem_or(i,length(face),0),0);
            links=connect(mesh,a,b,links);
        }
    }
    return p.adjacency(length(mesh.points),links.edges.freeze());
}
record Scan {arc:u32,ids:Buffer<u32>,border:Bool,}
record Neighbors {ids:List<u32>,border:Bool,}
fn advance(arc:p.Arc,s:Scan)->Scan {
    return Scan{arc:arc.next,ids:s.ids.push(arc.cell),border:s.border||arc.cost>0f64};
}
fn neighbors(g:p.Graph,head:u32)->Neighbors {
    let first=Scan{arc:head,ids:Buffer.empty(),border:false};
    let last=repeat_until(length(g.arcs),first,fn(s)=>s.arc==0,
        fn(i)=>fn(s)=>advance(g.arcs.at_or(s.arc-1,p.emptyArc()),s));
    return Neighbors{ids:last.ids.freeze(),border:last.border};
}

record Flood {queue:Buffer<u32>,size:u32,read:u32,rings:Buffer<u32>,}
fn enqueue(s:Flood,i:u32,depth:u32)->Flood {
    return Flood{..s,queue:s.queue.push(i),size:s.size+1,rings:s.rings.set(i,depth)};
}
fn visit(graph:List<Neighbors>,passes:u32,s:Flood)->Flood {
    let id=s.queue.at_or(s.read,0);
    let depth=s.rings.at_or(id,passes);
    var next:Flood=Flood{..s,read:s.read+1};
    if depth<passes {
        let row=graph.at_or(id,Neighbors{ids:[],border:false});
        for i in row.ids {
            if next.rings.at_or(i,0)>passes {next=enqueue(next,i,depth+1);}
        }
    }
    return next;
}
fn rings(graph:List<Neighbors>,passes:u32)->List<u32> {
    var seed:Flood=Flood{queue:Buffer.empty(),size:0,read:0,rings:buffer_fill(length(graph),passes+1)};
    var i:u32=0;
    for row in graph {
        if row.border {seed=enqueue(seed,i,0);}
        i=i+1;
    }
    let end=repeat_until(length(graph),seed,fn(s)=>s.read>=s.size,fn(j)=>fn(s)=>visit(graph,passes,s));
    return end.rings.freeze();
}

record Rule {ids:List<u32>,gain:f64,}
fn rule(row:Neighbors,depth:u32,passes:u32)->Rule {
    if depth>passes||length(row.ids)==0 {return Rule{ids:[],gain:0f64};}
    let gain=0.78f64*(1f64-f64_from_u32(depth)/f64_from_u32(passes+1));
    return Rule{ids:row.ids,gain:gain};
}
fn update(weights:List<List<Influence>>,i:u32,rule:Rule)->List<Influence> {
    let row=weights.at_or(i,[]);
    if rule.gain==0f64 {return row;}
    let peer=rule.gain/f64_from_u32(length(rule.ids));
    let sources=rule.ids.map(fn(j)=>Source{bones:weights.at_or(j,[]),gain:peer});
    return mix([Source{bones:row,gain:1f64-rule.gain}].concat(sources));
}
record Skin {weights:List<List<Influence>>,changed:List<Bool>,}
pub fn blend(mesh:Mesh,weights:List<List<Influence>>,passes:u32)->Skin {
    let g=graph(mesh);
    let peers=g.heads.map(fn(head)=>neighbors(g,head));
    let depth=rings(peers,passes);
    let rules=peers.map_indexed(fn(i)=>fn(row)=>rule(row,depth.at_or(i,passes+1),passes));
    let rows=repeat_until(passes,weights,fn(old)=>false,
        fn(j)=>fn(old)=>rules.map_indexed(fn(i)=>fn(item)=>update(old,i,item)));
    return Skin{weights:rows,changed:rules.map(fn(item)=>item.gain>0f64)};
}
