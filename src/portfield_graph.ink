module StudioPortfieldGraph;

// Stable shortest paths on explicit adjacency lists. The heap stores stale
// entries until popped. Skip them before charging the edge traversal budget.
record Edge {cell:u32,cost:f64,}
record Heap {items:Buffer<Edge>,size:u32,capacity:u32,}
record Cursor {items:Buffer<Edge>,i:u32,stop:Bool,}
fn zero()->Edge {return Edge{cell:0,cost:0f64};}
fn prior(a:Edge,b:Edge)->Bool {return a.cost<b.cost || (a.cost==b.cost && a.cell<b.cell);}
fn up(old:Cursor,x:Edge)->Cursor {
    let parent=quot_or(old.i-1,2,0);
    let p=old.items.at_or(parent,zero());
    if !prior(x,p) {return Cursor{..old,stop:true};}
    return Cursor{items:old.items.set(old.i,p),i:parent,stop:false};
}
fn push(h:Heap,x:Edge)->Heap {
    let grow=h.size==h.capacity;
    let start=Cursor{items:if grow {h.items.push(x)} else {h.items},i:h.size,stop:false};
    let end=repeat_until(32,start,fn(c)=>c.i==0 || c.stop,fn(i)=>fn(c)=>up(c,x));
    return Heap{items:end.items.set(end.i,x),size:h.size+1,capacity:if grow {h.capacity+1} else {h.capacity}};
}
fn down(old:Cursor,x:Edge,size:u32)->Cursor {
    let a=old.i*2+1;
    if a>=size {return Cursor{..old,stop:true};}
    let l=old.items.at_or(a,zero());
    let r=old.items.at_or(a+1,zero());
    let right=a+1<size && prior(r,l);
    let child=if right {r} else {l};
    if !prior(child,x) {return Cursor{..old,stop:true};}
    return Cursor{items:old.items.set(old.i,child),i:if right {a+1} else {a},stop:false};
}
fn pop(h:Heap)->Heap {
    let size=h.size-1;
    let last=h.items.at_or(size,zero());
    let start=Cursor{items:h.items,i:0,stop:false};
    let end=repeat_until(32,start,fn(c)=>c.stop,fn(i)=>fn(c)=>down(c,last,size));
    return Heap{items:end.items.set(end.i,last),size:size,capacity:h.capacity};
}
record Visit {stamp:u32,d:f64,blocked:Bool,}
record Work {heap:Heap,visits:Buffer<Visit>,count:u32,}
fn blank()->Visit {return Visit{stamp:0,d:0f64,blocked:false};}
fn relax(w:Work,edge:Edge,d:f64,version:u32,radius:f64,limit:u32)->Work {
    if w.count>limit {return w;}
    let next=d+edge.cost;
    let old=w.visits.at_or(edge.cell,blank());
    if next>=radius || (old.stamp==version && old.d<=next) {return Work{..w,count:w.count+1};}
    let v=Visit{..old,stamp:version,d:next};
    return Work{visits:w.visits.set(edge.cell,v),heap:push(w.heap,Edge{cell:edge.cell,cost:next}),count:w.count+1};
}
fn visit(w:Work,graph:List<List<Edge>>,version:u32,radius:f64,limit:u32)->Work {
    let x=w.heap.items.at_or(0,zero());
    let old=w.visits.at_or(x.cell,blank());
    let current=Work{..w,heap:pop(w.heap)};
    if old.d!=x.cost {return current;}
    let start=Work{..current,visits:current.visits.set(x.cell,Visit{..old,blocked:true})};
    return foldl(graph.at_or(x.cell,[]),start,fn(edge)=>fn(q)=>relax(q,edge,x.cost,version,radius,limit));
}
fn search(w:Work,graph:List<List<Edge>>,version:u32,radius:f64,limit:u32,origin:u32)->Work {
    let visits=w.visits.set(origin,Visit{stamp:version,d:0f64,blocked:true});
    if radius==0f64 {return Work{..w,visits:visits};}
    let start=Work{heap:push(w.heap,Edge{cell:origin,cost:0f64}),visits:visits,count:w.count};
    return repeat_until(limit+2,start,fn(q)=>q.heap.size==0 || q.count>limit,fn(i)=>fn(q)=>visit(q,graph,version,radius,limit));
}
record Selection {indices:List<u32>,traversals:u32,}
pub fn geodesic(graph:List<List<Edge>>,order:List<u32>,radius:f64,limit:u32)->Selection {
    let heap=Heap{items:Buffer.empty(),size:0,capacity:0};
    var state:Work=Work{heap:heap,visits:buffer_fill(length(graph),blank()),count:0};
    var version:u32=0;
    var out:Buffer<u32>=Buffer.empty();
    for origin in order {
        if state.count<=limit && !state.visits.at_or(origin,blank()).blocked {
            version=version+1;
            out=out.push(origin);
            state=search(state,graph,version,radius,limit,origin);
        }
    }
    return Selection{indices:out.freeze(),traversals:state.count};
}
