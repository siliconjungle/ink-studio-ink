module StudioAuthorGroups;
import "portauthor_space.ink" as g;
import "portauthor_records.ink" as records;
import "js_math.ink" as math;

record Entity {parent:u32,anchor:u32,owner:u32,}
record Group {members:List<u32>,roots:List<u32>,closure:List<u32>,cycle:Bool,orphan:Bool,}
fn empty(n:u32)->Entity {return Entity{parent:n,anchor:n,owner:n};}

pub fn unique(count:u32,ids:List<u32>)->List<u32> {
    var seen:Buffer<Bool>=buffer_fill(count,false);
    var result:Buffer<u32>=Buffer.empty();
    for id in ids {
        if !seen.at_or(id,true) {
            seen=seen.set(id,true);
            result=result.push(id);
        }
    }
    return result.freeze();
}
fn flags(count:u32,ids:List<u32>)->List<Bool> {
    var seen:Buffer<Bool>=buffer_fill(count,false);
    for id in ids {seen=seen.set(id,true);}
    return seen.freeze();
}

// A selected anchor takes precedence over a parent. Generated ownership
// affects copy closure but never the root transform.
fn ancestor(rows:List<Entity>,chosen:List<Bool>,id:u32)->u32 {
    let n=length(rows);
    let row=rows.at_or(id,empty(n));
    let next=if row.anchor<n {row.anchor} else {row.parent};
    return if chosen.at_or(next,false) {n+1} else {next};
}
fn rootStatus(rows:List<Entity>,chosen:List<Bool>,id:u32)->u32 {
    let n=length(rows);
    return repeat_until(n,id,fn(v)=>v>=n,fn(i)=>fn(v)=>ancestor(rows,chosen,v));
}
record Graph {head:List<u32>,links:List<u32>,children:List<u32>,}
record Edges {heads:Buffer<u32>,links:Buffer<u32>,children:Buffer<u32>,count:u32,}
fn prepend(state:Edges,parent:u32,child:u32,n:u32)->Edges {
    if parent>=n {return state;}
    let next=state.heads.at_or(parent,n*3);
    return Edges{heads:state.heads.set(parent,state.count),links:state.links.push(next),
        children:state.children.push(child),count:state.count+1};
}
fn dependents(rows:List<Entity>)->Graph {
    let n=length(rows);
    var state:Edges=Edges{heads:buffer_fill(n,n*3),links:Buffer.empty(),children:Buffer.empty(),count:0};
    var i:u32=n;
    for unused in rows {
        i=i-1;
        let row=rows.at_or(i,empty(n));
        let parent=prepend(state,row.parent,i,n);
        let host=prepend(parent,row.anchor,i,n);
        state=prepend(host,row.owner,i,n);
    }
    return Graph{head:state.heads.freeze(),links:state.links.freeze(),children:state.children.freeze()};
}
record Queue {ids:Buffer<u32>,seen:Buffer<Bool>,start:u32,end:u32,edge:u32,}
fn advance(rows:List<Entity>,graph:Graph,q:Queue)->Queue {
    let n=length(rows);
    if q.edge>=length(graph.links) {
        let id=q.ids.at_or(q.start,n);
        return Queue{ids:q.ids,seen:q.seen,start:q.start+1,end:q.end,edge:graph.head.at_or(id,n*3)};
    }
    let id=graph.children.at_or(q.edge,n);
    let next=graph.links.at_or(q.edge,n*3);
    let owner=rows.at_or(id,empty(n)).owner;
    if q.seen.at_or(id,false) || (owner<n && !q.seen.at_or(owner,false)) {
        return Queue{ids:q.ids,seen:q.seen,start:q.start,end:q.end,edge:next};
    }
    return Queue{ids:q.ids.push(id),seen:q.seen.set(id,true),start:q.start,end:q.end+1,edge:next};
}
fn expand(rows:List<Entity>,members:List<u32>)->List<u32> {
    let n=length(rows);
    let graph=dependents(rows);
    var ids:Buffer<u32>=Buffer.empty();
    var seen:Buffer<Bool>=buffer_fill(n,false);
    for id in members {ids=ids.push(id);seen=seen.set(id,true);}
    let initial=Queue{ids:ids,seen:seen,start:0,end:length(members),edge:n*3};
    let result=repeat_until(n+length(graph.links),initial,
        fn(q)=>q.start==q.end && q.edge>=length(graph.links),
        fn(i)=>fn(q)=>advance(rows,graph,q));
    return result.ids.freeze();
}
pub fn select(rows:List<Entity>,ids:List<u32>)->Group {
    let n=length(rows);
    let members=unique(n,ids);
    let chosen=flags(n,members);
    var roots:Buffer<u32>=Buffer.empty();
    var cycle:Bool=false;
    for id in members {
        let status=rootStatus(rows,chosen,id);
        if status<n {cycle=true;}
        if status==n {roots=roots.push(id);}
    }
    let closure=expand(rows,members);
    let included=flags(n,closure);
    var orphan:Bool=false;
    for id in closure {
        let owner=rows.at_or(id,empty(n)).owner;
        if owner<n && !included.at_or(owner,false) {orphan=true;}
    }
    return Group{members:members,roots:roots.freeze(),closure:closure,cycle:cycle,orphan:orphan};
}

record Pose {R:List<f64>,t:List<f64>,}
pub fn invertible(matrix:List<f64>)->Bool {return g.det(matrix)!=0f64;}
pub fn center(points:List<List<f64>>)->List<f64> {
    var total:List<f64>=[0f64,0f64,0f64];
    for p in points {total=g.add(total,p);}
    return g.scale(total,1f64/f64_from_u32(length(points)));
}
pub fn delta(translation:List<f64>,yaw:f64,pivot:List<f64>)->Pose {
    // An empty pose represents an invalid transform in the typed API.
    if !is_finite(yaw) || length(translation)!=3 || length(pivot)!=3 ||
        length(translation.concat(pivot).filter(fn(n)=>!is_finite(n)))!=0 {return Pose{R:[],t:[]};}
    let basis=g.rot([0f64,1f64,0f64],yaw);
    return Pose{R:basis,t:g.add(translation,g.sub(pivot,g.app(basis,pivot)))};
}
pub fn point(frame:Pose,value:List<f64>)->List<f64> {return g.add(g.app(frame.R,value),frame.t);}
pub fn direction(matrix:List<f64>,value:List<f64>)->List<f64> {return g.app(matrix,value);}
pub fn combine(motion:Pose,pose:Pose)->Pose {
    return Pose{R:g.mul(motion.R,pose.R),t:point(motion,pose.t)};
}
pub fn yaw(raw:f64,change:f64)->f64 {return raw+change;}
pub fn euler(matrix:List<f64>,scale:List<f64>)->List<f64> {
    let r=matrix.map_indexed(fn(i)=>fn(value)=>value/scale.at_or(rem_or(i,3,0),1f64));
    let run=math.hypot_all([r.at_or(0,0f64),r.at_or(3,0f64)]);
    let pitch=math.atan2(-r.at_or(6,0f64),run);
    if run>1e-8f64 {return [math.atan2(r.at_or(7,0f64),r.at_or(8,0f64)),pitch,math.atan2(r.at_or(3,0f64),r.at_or(0,0f64))];}
    return [math.atan2(-r.at_or(5,0f64),r.at_or(4,0f64)),pitch,0f64];
}
pub fn bookmarkKey(name:String,size:u32)->Bool {return size>0 && size<=80 && records.safe(name);}
pub fn bookmarkName(size:u32,trim:u32,count:u32)->Bool {return size<=120 && trim>0 && count>0;}
record Bookmark {members:List<u32>,active:List<u32>,}
pub fn bookmark(keys:List<u32>,present:List<Bool>)->Bookmark {
    let members=unique(length(present),keys);
    return Bookmark{members:members,active:members.filter(fn(i)=>present.at_or(i,false))};
}
record Update {slots:List<u32>,found:Bool,full:Bool,}
pub fn replace(keys:List<String>,id:String)->Update {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    var found:Bool=false;
    for key in keys {
        if key==id {found=true;} else {out=out.push(i);}
        i=i+1;
    }
    return Update{slots:out.freeze(),found:found,full:length(keys)>=128 && !found};
}
