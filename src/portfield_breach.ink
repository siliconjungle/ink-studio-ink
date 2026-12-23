module StudioPortfieldBreach;
import "portfield_hydro.ink" as u;
import "portfield_drain.ink" as d;
import "geometry_profile.ink" as g;
import "js_number.ink" as n;
import "js_math.ink" as m;
record Pit {id:u32,count:u32,}
record Group {seen:Buffer<Bool>,queue:Buffer<u32>,pit:u32,size:u32,}
record Scan {seen:Buffer<Bool>,pits:Buffer<Pit>,}
fn add(q:Group,i:u32)->Group {
    if q.seen.at_or(i,true) {return q;}
    return Group{..q,seen:q.seen.set(i,true),queue:q.queue.push(i),size:q.size+1};
}
fn visit(c:u.Grid,h:List<f64>,q:Group,k:u32)->Group {
    let i=q.queue.at_or(k,0);
    let a=u.at(h,i);
    let b=u.at(h,q.pit);
    let pit=if a<b || (a==b && i<q.pit) {i} else {q.pit};
    return foldl(g.indices(8),Group{..q,pit:pit},fn(j)=>fn(v)=>add(v,d.neighbor(c,i,j)));
}
fn group(c:u.Grid,h:List<f64>,q:Scan,i:u32)->Scan {
    if q.seen.at_or(i,true) {return q;}
    let start=Group{seen:q.seen.set(i,true),queue:buffer_fill(1,i),size:1,pit:i};
    let out=foldRegion(c,h,start);
    return Scan{seen:out.seen,pits:q.pits.push(Pit{id:out.pit,count:out.size})};
}
record Cursor {k:u32,group:Group,}
fn foldRegion(c:u.Grid,h:List<f64>,start:Group)->Group {
    let out=repeat_until(length(h),Cursor{k:0,group:start},fn(v)=>v.k>=v.group.size,
        fn(i)=>fn(q)=>Cursor{k:i+1,group:visit(c,h,q.group,i)});
    return out.group;
}
record Depressions {pits:List<Pit>,dry:List<Bool>,}
pub fn regions(c:u.Grid,h:List<f64>,filled:List<f64>,lake:List<Bool>)->Depressions {
    let dry=h.map_indexed(fn(i)=>fn(v)=>lake.at_or(i,false) || u.at(filled,i)-v<=1e-8f64);
    var seen:Buffer<Bool>=Buffer.empty();
    for value in dry {seen=seen.push(value);}
    let start=Scan{seen:seen,pits:Buffer.empty()};
    let out=foldl(g.indices(length(h)),start,fn(i)=>fn(q)=>group(c,h,q,i));
    return Depressions{pits:out.pits.freeze(),dry:dry};
}
record Settings {grade:f64,maxDepth:f64,maxLength:f64,maxVisits:u32,}
record Cell {id:u32,natural:f64,original:f64,lake:Bool,dry:Bool,}
record Edit {id:u32,y:f64,point:List<f64>,}
record Cut {edits:Buffer<Edit>,at:u32,y:f64,visits:u32,distance:f64,reason:String,done:Bool,}
record Channel {edits:List<Edit>,from:List<f64>,visits:u32,reason:String,volume:f64,}
fn edit(c:u.Grid,i:u32,y:f64)->Edit {
    let p=u.point(c,i);
    return Edit{id:i,y:y,point:[u.at(p,0),y,u.at(p,1)]};
}
fn cell(rows:List<Cell>,i:u32)->Cell {return rows.at_or(i,Cell{id:0,natural:0f64,original:0f64,lake:false,dry:false});}
fn advance(c:u.Grid,e:Settings,q:Cut,i:u32,v:Cell)->Cut {
    let run=u.span(c,q.at,v.id);
    let bottom=q.y-e.grade*run;
    let distance=q.distance+run;
    let next=Cut{..q,visits:q.visits+1,distance:distance,done:true,at:v.id};
    if next.visits>e.maxVisits {return Cut{..next,reason:"budget"};}
    if distance>e.maxLength || i>=4096 {return Cut{..next,reason:"length"};}
    if v.lake {return Cut{..next,y:bottom,reason:"ask"};}
    let y=m.min(v.natural,bottom);
    if v.original-y>e.maxDepth+1e-8f64 {return Cut{..next,reason:"depth"};}
    return Cut{..next,y:y,done:v.dry && v.natural<=bottom,edits:next.edits.push(edit(c,v.id,y))};
}
record Draft {edits:List<Edit>,from:List<f64>,visits:u32,reason:String,last:u32,bottom:f64,}
pub fn plan(c:u.Grid,e:Settings,rows:List<Cell>,visits:u32,count:u32)->Draft {
    let pit=cell(rows,0);
    let init=Cut{edits:buffer_fill(1,edit(c,pit.id,pit.natural)),at:pit.id,y:pit.natural,visits:visits+count,distance:0f64,reason:"",done:false};
    let out=repeat_until(length(rows)-1,init,fn(q)=>q.done,fn(i)=>fn(q)=>advance(c,e,q,i,cell(rows,i+1)));
    return Draft{edits:out.edits.freeze(),visits:out.visits,from:edit(c,pit.id,pit.original).point,
        reason:if out.visits>e.maxVisits {"budget"} else {out.reason},last:out.at,bottom:out.y};
}
pub fn resolve(c:u.Grid,q:Draft,rows:List<Cell>,level:f64)->Channel {
    let lake=q.reason=="ask";
    let reason=if lake {if level>q.bottom+1e-8f64 {"lake"} else {""}} else {q.reason};
    let edits=if lake {q.edits.concat([edit(c,q.last,level)])} else {q.edits};
    if reason!="" || length(edits)<2 {
        return Channel{edits:[],from:q.from,visits:q.visits,reason:if reason=="" {"outlet"} else {reason},volume:0f64};
    }
    let volume=foldl(g.indices(length(q.edits)),0f64,fn(i)=>fn(sum)=>sum+m.max(0f64,cell(rows,i).natural-q.edits.at_or(i,edit(c,0,0f64)).y)*c.cell*c.cell);
    return Channel{edits:edits,from:q.from,visits:q.visits,reason:"",volume:volume};
}
record Path {ids:Buffer<u32>,next:f64,stop:Bool,}
fn hop(q:Path,receiver:List<f64>,lakes:List<Bool>)->Path {
    let i=n.uint32(q.next);
    return Path{ids:q.ids.push(i),next:receiver.at_or(i,-1f64),stop:lakes.at_or(i,true)};
}
record Graph {receiver:List<f64>,lakes:List<Bool>,}
pub fn path(graph:Graph,pit:u32)->List<u32> {
    let receiver=graph.receiver;
    let lakes=graph.lakes;
    let start=Path{ids:buffer_fill(1,pit),next:receiver.at_or(pit,-1f64),stop:false};
    let result=repeat_until(4097,start,fn(q)=>q.stop || q.next<0f64,fn(i)=>fn(q)=>hop(q,receiver,lakes));
    return result.ids.freeze();
}
