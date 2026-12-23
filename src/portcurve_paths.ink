module StudioRoutePaths;
import "js_math.ink" as m;

record Edge {a:u32,b:u32,cost:f64,}
record Arc {vertex:u32,index:u32,cost:f64,}
record Entry {vertex:u32,cost:f64,}
record Path {cost:f64,via:u32,index:u32,}
record Search {paths:List<Path>,checks:u32,budget:Bool,}
fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn less(a:Entry,b:Entry)->Bool {return a.cost<b.cost || (a.cost==b.cost && a.vertex<b.vertex);}
fn emptyEntry()->Entry {return Entry{vertex:0,cost:1f64/0f64};}
fn emptyPath()->Path {return Path{cost:1f64/0f64,via:0,index:0};}

// Every successful relaxation inserts one entry. With at most 2160000
// undirected edges, twenty-three heap levels cover even stale entries.
fn enqueue(heap:Buffer<Entry>,size:u32,item:Entry)->Buffer<Entry> {
    var queue:Buffer<Entry>=heap;
    var k:u32=size+1;
    var done:Bool=false;
    for depth in 0..23 {
        if k>1 && !done {
            let i=quot_or(k,2,0);
            let parent=queue.at_or(i,emptyEntry());
            if less(item,parent) {queue=queue.set(k,parent);k=i;} else {done=true;}
        }
    }
    return queue.set(k,item);
}

fn dequeue(heap:Buffer<Entry>,size:u32)->Buffer<Entry> {
    var queue:Buffer<Entry>=heap;
    let item=queue.at_or(size,emptyEntry());
    var k:u32=1;
    var done:Bool=false;
    for depth in 0..23 {
        if k*2<size && !done {
            let left=queue.at_or(k*2,emptyEntry());
            let right=queue.at_or(k*2+1,emptyEntry());
            let useRight=k*2+1<size && less(right,left);
            let child=if useRight {right} else {left};
            if less(child,item) {
                queue=queue.set(k,child);
                k=if useRight {2*k+1} else {2*k};
            } else {done=true;}
        }
    }
    return queue.set(k,item);
}
fn ticks(edges:u32)->List<u32> {return ids(edges*2+1);}
fn initPaths(size:u32,start:u32)->Buffer<Path> {
    let data=buffer_fill(size,emptyPath());
    return data.set(start,Path{cost:0f64,via:start,index:0});
}
fn initQueue(edges:u32,start:u32)->Buffer<Entry> {
    let data=buffer_fill(edges*2+2,emptyEntry());
    return data.set(1,Entry{vertex:start,cost:0f64});
}
fn outgoing(graph:List<List<Arc>>,e:Entry,stop:u32,present:Path)->List<Arc> {
    return if e.vertex!=stop && e.cost==present.cost {graph.at_or(e.vertex,[])} else {[]};
}
fn improved(checks:u32,limit:u32,total:f64,current:Path)->Bool {return checks<=limit && total<current.cost;}
fn update(paths:Buffer<Path>,arc:Arc,e:Entry)->Buffer<Path> {
    return paths.set(arc.vertex,Path{cost:e.cost+arc.cost,via:e.vertex,index:arc.index});
}
fn offer(queue:Buffer<Entry>,size:u32,arc:Arc,e:Entry)->Buffer<Entry> {
    return enqueue(queue,size,Entry{vertex:arc.vertex,cost:e.cost+arc.cost});
}
fn shortest(graph:List<List<Arc>>,edges:u32,start:u32,stop:u32,limit:u32)->Search {
    var queue:Buffer<Entry>=initQueue(edges,start);
    var paths:Buffer<Path>=initPaths(length(graph),start);
    var size:u32=1;
    var checks:u32=0;
    for unused in ticks(edges) {
        if size>0 && checks<=limit {
            let e=queue.at_or(1,emptyEntry());
            queue=dequeue(queue,size);
            size=if e.vertex==stop {0} else {size-1};
            let arcs=outgoing(graph,e,stop,paths.at_or(e.vertex,emptyPath()));
            for arc in arcs {
                checks=checks+1;
                if improved(checks,limit,e.cost+arc.cost,paths.at_or(arc.vertex,emptyPath())) {
                    paths=update(paths,arc,e);
                    queue=offer(queue,size,arc,e);
                    size=size+1;
                }
            }
        }
    }
    return Search{paths:paths.freeze(),checks:if checks>limit {limit} else {checks},budget:checks>limit};
}
fn blank()->Edge {return Edge{a:0,b:0,cost:0f64};}
fn earlier(a:Edge,b:Edge)->Bool {
    return a.cost<b.cost || (a.cost==b.cost && (a.a<b.a || (a.a==b.a && a.b<=b.b)));
}
fn merge(rows:List<Edge>,order:List<u32>,width:u32)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var start:u32=0;
    var left:u32=0;
    var right:u32=width;
    var index:u32=0;
    for unused in order {
        let a=order.at_or(left,0);
        let b=order.at_or(right,0);
        if left<start+width && (right>=length(order) || right>=start+2*width || earlier(rows.at_or(a,blank()),rows.at_or(b,blank()))) {
            result=result.push(a);
            left=left+1;
        } else {
            result=result.push(b);
            right=right+1;
        }
        index=index+1;
        if index==start+2*width {start=index;left=start;right=start+width;}
    }
    return result.freeze();
}
fn sorted(rows:List<Edge>)->List<u32> {
    var order:List<u32>=ids(length(rows));
    var width:u32=1;
    for level in 0..18 {
        if width<length(rows) {order=merge(rows,order,width);width=width*2;}
    }
    return order;
}
record Branch {parent:u32,weight:u32,}
fn branch(i:u32)->Branch {return Branch{parent:i,weight:1};}
fn tree(size:u32,edges:List<Edge>)->List<u32> {
    var forest:Buffer<Branch>=Buffer.empty();
    for i in ids(size) {forest=forest.push(branch(i));}
    var picked:Buffer<u32>=Buffer.empty();
    for i in sorted(edges) {
        let edge=edges.at_or(i,blank());
        var a:u32=edge.a;
        var b:u32=edge.b;
        // Weight balancing bounds depth by floor(log2(vertex count)).
        for step in 0..15 {
            a=forest.at_or(a,branch(a)).parent;
            b=forest.at_or(b,branch(b)).parent;
        }
        if a!=b {
            let x=forest.at_or(a,branch(a)).weight;
            let y=forest.at_or(b,branch(b)).weight;
            let parent=if x<y {b} else {a};
            let child=if x<y {a} else {b};
            forest=forest.set(parent,Branch{parent:parent,weight:x+y});
            forest=forest.set(child,Branch{parent:parent,weight:0});
            picked=picked.push(i);
        }
    }
    return picked.freeze();
}
pub fn distance(a:List<f64>,b:List<f64>)->f64 {
    return m.hypot_all([a.at_or(0,0f64)-b.at_or(0,0f64),a.at_or(1,0f64)-b.at_or(1,0f64),a.at_or(2,0f64)-b.at_or(2,0f64)]);
}

fn degreesToOffsets(size:u32,edges:List<Edge>)->List<u32> {
    let degree=degrees(size,edges).freeze();
    var offsets:Buffer<u32>=Buffer.empty();
    var total:u32=0;
    for row in degree {
        offsets=offsets.push(total);
        total=total+row.value;
    }
    offsets=offsets.push(total);
    return offsets.freeze();
}
fn emptyArc()->Arc {return Arc{vertex:0,index:0,cost:0f64};}
fn bucket(arcs:List<Arc>,offsets:List<u32>,i:u32)->List<Arc> {
    let start=offsets.at_or(i,0);
    let end=offsets.at_or(i+1,0);
    return ids(end-start).map(fn(j)=>arcs.at_or(start+j,emptyArc()));
}
// Pack each vertex's neighbors in authored order, including parallel edges.
fn adjacency(size:u32,edges:List<Edge>)->List<List<Arc>> {
    let offsets=degreesToOffsets(size,edges);
    var cursor:Buffer<u32>=Buffer.empty();
    for i in offsets {cursor=cursor.push(i);}
    var arcs:Buffer<Arc>=buffer_fill(2*length(edges),emptyArc());
    var index:u32=0;
    for edge in edges {
        let a=cursor.at_or(edge.a,0);
        let b=cursor.at_or(edge.b,0);
        arcs=arcs.set(a,Arc{vertex:edge.b,index:index,cost:edge.cost});
        arcs=arcs.set(b,Arc{vertex:edge.a,index:index,cost:edge.cost});
        cursor=cursor.set(edge.a,a+1);
        cursor=cursor.set(edge.b,b+1);
        index=index+1;
    }
    let data=arcs.freeze();
    return ids(size).map(fn(i)=>bucket(data,offsets,i));
}
record Loop {chosen:u32,checks:u32,budget:Bool,}
fn bestLoop(graph:List<List<Arc>>,edges:u32,candidates:List<Edge>,taken:List<Bool>,stretch:f64,limit:u32)->Loop {
    var checks:u32=0;
    var budget:Bool=false;
    var benefit:f64=stretch;
    var chosen:u32=length(candidates);
    for i in ids(length(candidates)) {
        if !taken.at_or(i,true) && !budget {
            let e=candidates.at_or(i,blank());
            let run=shortest(graph,edges,e.a,e.b,limit-checks);
            checks=checks+run.checks;
            budget=run.budget;
            let ratio=run.paths.at_or(e.b,emptyPath()).cost/e.cost;
            if ratio>benefit {benefit=ratio;chosen=i;}
        }
    }
    return Loop{chosen:chosen,checks:checks,budget:budget};
}
record Metric {closure:List<Edge>,parents:List<List<Path>>,checks:u32,budget:Bool,}
fn metric(graph:List<List<Arc>>,edges:u32,terminals:List<u32>,limit:u32)->Metric {
    var closure:Buffer<Edge>=Buffer.empty();
    var parents:Buffer<List<Path>>=Buffer.empty();
    var checks:u32=0;
    var budget:Bool=false;
    let slots=ids(length(terminals));
    for i in slots {
        if !budget {
            let run=shortest(graph,edges,terminals.at_or(i,0),length(graph),limit-checks);
            checks=checks+run.checks;
            budget=run.budget;
            parents=parents.push(run.paths);
            for j in slots {
                let d=run.paths.at_or(terminals.at_or(j,0),emptyPath()).cost;
                if j>i && is_finite(d) {closure=closure.push(Edge{a:i,b:j,cost:d});}
            }
        }
    }
    return Metric{closure:closure.freeze(),parents:parents.freeze(),checks:checks,budget:budget};
}
fn trace(size:u32,edges:u32,terminals:List<u32>,connection:List<u32>,data:Metric)->List<u32> {
    var taken:Buffer<Bool>=buffer_fill(edges,false);
    var picked:Buffer<u32>=Buffer.empty();
    let steps=ids(size);
    for index in connection {
        let pair=data.closure.at_or(index,blank());
        let parents=data.parents.at_or(pair.a,[]);
        let source=terminals.at_or(pair.a,0);
        var target:u32=terminals.at_or(pair.b,0);
        for step in steps {
            if target!=source {
                let path=parents.at_or(target,emptyPath());
                if !taken.at_or(path.index,true) {
                    picked=picked.push(path.index);
                    taken=taken.set(path.index,true);
                }
                target=path.via;
            }
        }
    }
    return picked.freeze();
}
record Degree {value:u32,incident:u32,}
fn none()->Degree {return Degree{value:0,incident:0};}
fn change(degrees:Buffer<Degree>,vertex:u32,index:u32,remove:Bool)->Buffer<Degree> {
    let d=degrees.at_or(vertex,none());
    let value=if remove {d.value-1} else {d.value+1};
    return degrees.set(vertex,Degree{value:value,incident:d.incident ^ index});
}
fn degrees(size:u32,edges:List<Edge>)->Buffer<Degree> {
    var data:Buffer<Degree>=buffer_fill(size,none());
    var index:u32=0;
    for e in edges {
        data=change(data,e.a,index,false);
        data=change(data,e.b,index,false);
        index=index+1;
    }
    return data;
}
fn fixed(size:u32,terminals:List<u32>)->List<Bool> {
    var pins:Buffer<Bool>=buffer_fill(size,false);
    for i in terminals {pins=pins.set(i,true);}
    return pins.freeze();
}
record Answer {status:u32,checks:u32,nodes:List<u32>,indices:List<u32>,cost:f64,}
fn prune(size:u32,terminals:List<u32>,edges:List<Edge>)->List<Degree> {
    let pins=fixed(size,terminals);
    var degree:Buffer<Degree>=degrees(size,edges);
    var queue:Buffer<u32>=buffer_fill(size,0);
    var pending:u32=0;
    for i in ids(size) {
        if degree.at_or(i,none()).value==1 && !pins.at_or(i,false) {
            queue=queue.set(pending,i);
            pending=pending+1;
        }
    }
    for slot in ids(size) {
        if slot<pending {
            let i=queue.at_or(slot,0);
            let index=degree.at_or(i,none()).incident;
            let edge=edges.at_or(index,blank());
            let next=if edge.a==i {edge.b} else {edge.a};
            degree=degree.set(i,none());
            degree=change(degree,next,index,true);
            if degree.at_or(next,none()).value==1 && !pins.at_or(next,false) {
                queue=queue.set(pending,next);
                pending=pending+1;
            }
        }
    }
    return degree.freeze();
}
fn solution(size:u32,edges:List<Edge>,terminals:List<u32>,indices:List<u32>,checks:u32)->Answer {
    let selected=indices.map(fn(i)=>edges.at_or(i,blank()));
    let degree=prune(size,terminals,selected);
    var nodes:Buffer<u32>=Buffer.empty();
    var live:Buffer<u32>=Buffer.empty();
    var total:f64=0f64;
    for i in ids(size) {if degree.at_or(i,none()).value>0 {nodes=nodes.push(i);}}
    for i in indices {
        let edge=edges.at_or(i,blank());
        if degree.at_or(edge.a,none()).value>0 && degree.at_or(edge.b,none()).value>0 {
            live=live.push(i);
            total=total+edge.cost;
        }
    }
    return Answer{status:0,checks:checks,nodes:nodes.freeze(),indices:live.freeze(),cost:total};
}
record Network {status:u32,indices:List<u32>,checks:u32,loops:u32,}
fn include(order:List<u32>,index:u32)->List<u32> {
    var output:Buffer<u32>=Buffer.empty();
    for i in order {output=output.push(i);}
    output=output.push(index);
    return output.freeze();
}
fn mark(order:List<u32>,size:u32)->List<Bool> {
    var mask:Buffer<Bool>=buffer_fill(size,false);
    for i in order {mask=mask.set(i,true);}
    return mask.freeze();
}
fn stretchLoop(size:u32,candidates:List<Edge>,order:List<u32>,stretch:f64,limit:u32)->Loop {
    let edges=order.map(fn(i)=>candidates.at_or(i,blank()));
    let graph=adjacency(size,edges);
    return bestLoop(graph,length(edges),candidates,mark(order,length(candidates)),stretch,limit);
}
pub fn network(size:u32,candidates:List<Edge>,loops:u32,stretch:f64,limit:u32)->Network {
    let base=tree(size,candidates);
    if length(base)+1!=size {return Network{status:2,indices:[],checks:0,loops:0};}
    var order:List<u32>=base;
    var done:Bool=false;
    var budget:Bool=false;
    var checks:u32=0;
    for unused in ids(loops) {
        if !done {
            let run=stretchLoop(size,candidates,order,stretch,limit-checks);
            checks=checks+run.checks;
            budget=run.budget;
            done=budget || run.chosen==length(candidates);
            if !done {order=include(order,run.chosen);}
        }
    }
    return Network{status:if budget {1} else {0},indices:order,checks:checks,loops:length(order)-length(base)};
}
pub fn steiner(size:u32,edges:List<Edge>,terminals:List<u32>,limit:u32)->Answer {
    let graph=adjacency(size,edges);
    let data=metric(graph,length(edges),terminals,limit);
    if data.budget {return Answer{status:1,checks:data.checks,nodes:[],indices:[],cost:0f64};}
    let connection=tree(length(terminals),data.closure);
    if length(connection)+1!=length(terminals) {return Answer{status:2,checks:data.checks,nodes:[],indices:[],cost:0f64};}
    let traced=trace(size,length(edges),terminals,connection,data);
    let order=tree(size,traced.map(fn(i)=>edges.at_or(i,blank())));
    return solution(size,edges,terminals,order.map(fn(i)=>traced.at_or(i,0)),data.checks);
}
