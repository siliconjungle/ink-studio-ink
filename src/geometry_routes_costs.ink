module Studio.GeometryRoutesCosts;
import "portfield_graph.ink" as heap;
import "js_math.ink" as js;

// Incremental reverse propagation. A snapshot stores only the best offer
// per cell and permanently fixes entries in value / cell order. Restoring
// its heap discards stale offers without consuming the caller's budget.
record Cost {i:u32,value:f64,}
record Entry {i:u32,value:f64,next:Option<u32>,}
record Label {entry:Entry,fixed:Bool,}
record Field {labels:List<Label>,settled:u32,maxCells:u32,}
record Progress<T> {field:Field,status:String,state:T,}
pub fn cost(i:u32,value:f64)->Cost {return Cost{i:i,value:value};}
fn blank()->Label {return Label{entry:Entry{i:0,value:js.infinity(),next:None},fixed:false};}
record Frontier {labels:Map<u32,Label>,open:heap.Heap,settled:u32,}
fn empty()->Frontier {
    return Frontier{labels:Map.empty(),open:heap.Heap{items:Buffer.empty(),size:0,capacity:0},settled:0};
}
fn insert(q:Frontier,e:Entry)->Frontier {
    if !is_finite(e.value) {return q;}
    let old=q.labels.get_or(e.i,blank());
    if old.fixed || old.entry.value<=e.value {return q;}
    let labels=q.labels.set(e.i,Label{entry:e,fixed:false});
    let open=heap.push(q.open,heap.Edge{cell:e.i,cost:e.value});
    return Frontier{..q,labels:labels,open:open};
}
fn snapshot(q:Frontier,maxCells:u32)->Field {
    let keys=q.labels.keys().sort();
    var labels:Buffer<Label>=Buffer.empty();
    for i in keys {labels=labels.push(q.labels.get_or(i,blank()));}
    return Field{labels:labels.freeze(),settled:q.settled,maxCells:maxCells};
}
pub fn travelCosts(seeds:List<Cost>,maxCells:u32)->Field {
    let start=foldl(seeds,empty(),fn(c)=>fn(q)=>insert(q,Entry{i:c.i,value:c.value,next:None}));
    return snapshot(start,maxCells);
}
record Range {lo:u32,hi:u32,}
fn narrow(labels:List<Label>,i:u32,b:Range)->Range {
    let mid=b.lo+quot_or(b.hi-b.lo,2,0);
    if labels.at_or(mid,blank()).entry.i<i {return Range{..b,lo:mid+1};}
    return Range{..b,hi:mid};
}
pub fn at(field:Field,i:u32)->Option<Entry> {
    let all=Range{lo:0,hi:length(field.labels)};
    let b=repeat_until(32,all,fn(row)=>row.lo==row.hi,fn(k)=>fn(row)=>narrow(field.labels,i,row));
    let label=field.labels.at_or(b.lo,blank());
    return if label.fixed && label.entry.i==i {Some(label.entry)} else {None};
}
fn restore(field:Field)->Frontier {
    var q:Frontier=empty();
    for label in field.labels {
        if label.fixed {q=Frontier{..q,labels:q.labels.set(label.entry.i,label)};}
        else {q=insert(q,label.entry);}
    }
    return Frontier{..q,settled:field.settled};
}
fn grow(q:Frontier,head:Entry,neighbors:List<Cost>)->Frontier {
    let initial=Frontier{open:heap.pop(q.open),labels:q.labels.set(head.i,Label{entry:head,fixed:true}),settled:q.settled+1};
    return foldl(neighbors,initial,fn(c)=>fn(s)=>insert(s,Entry{i:c.i,value:head.value+c.value,next:Some(head.i)}));
}
record Cursor {queue:Frontier,head:Entry,status:String,}
fn discard(q:Frontier)->Frontier {return Frontier{..q,open:heap.pop(q.open)};}
fn inspect(w:Cursor)->Cursor {
    if w.queue.open.size==0 {return Cursor{..w,status:"exhausted"};}
    let head=w.queue.open.items.at_or(0,heap.zero());
    let label=w.queue.labels.get_or(head.cell,blank());
    if !label.fixed && label.entry.value==head.cost {return Cursor{..w,head:label.entry,status:"pending"};}
    let rest=discard(w.queue);
    return Cursor{head:w.head,status:w.status,queue:rest};
}
fn live(q:Frontier)->Cursor {
    let n=q.open.size;
    let w=Cursor{queue:q,head:blank().entry,status:""};
    return repeat_until(n+1,w,fn(row)=>row.status!="",fn(i)=>fn(row)=>inspect(row));
}
record Run<T> {cursor:Cursor,state:T,stop:Bool,}
fn tick<T>(w:Run<T>,neighbors:fn(u32)->List<Cost>,ready:fn(f64,T)->Bool,visit:fn(T,Entry)->T)->Run<T> {
    let e=w.cursor.head;
    if ready(e.value,w.state) {return Run<T>{..w,stop:true};}
    let state=visit(w.state,e);
    let cursor=live(grow(w.cursor.queue,e,neighbors(e.i)));
    return Run<T>{state:state,stop:cursor.status=="exhausted",cursor:cursor};
}
fn finish<T>(w:Run<T>,maxCells:u32,ready:fn(f64,T)->Bool)->Progress<T> {
    let status=if w.cursor.status=="exhausted" {"exhausted"} else {
        if w.stop || ready(w.cursor.head.value,w.state) {"ready"} else {"budget"}
    };
    return Progress<T>{field:snapshot(w.cursor.queue,maxCells),status:status,state:w.state};
}
// A caller can carry a best route, visited cells or other query-local
// information from visit to ready without mutating the cached field.
pub fn advance<T>(field:Field,initial:T,neighbors:fn(u32)->List<Cost>,ready:fn(f64,T)->Bool,visit:fn(T,Entry)->T)->Progress<T> {
    let cursor=live(restore(field));
    let first=Run<T>{state:initial,stop:cursor.status=="exhausted",cursor:cursor};
    let run=repeat_until(field.maxCells-field.settled,first,fn(w)=>w.stop,
        fn(i)=>fn(w)=>tick<T>(w,neighbors,ready,visit));
    return finish<T>(run,field.maxCells,ready);
}
