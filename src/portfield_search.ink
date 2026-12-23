module StudioPortfieldSearch;
import "rig.ink" as r;
import "geometry_profile.ink" as g;
import "portfield_attributes.ink" as a;
import "js_math.ink" as m;

// Store each median at the midpoint of its half-open subtree range.
// Partitioning preserves initial index order, including coincident points.
record Bucket {start:u32,ids:List<u32>,}
record Build {tree:Buffer<u32>,groups:List<Bucket>,}
fn component(p:r.Point,axis:u32)->f64 {
    return if axis==0 {p.x} else {if axis==1 {p.y} else {p.z}};
}
fn coord(points:List<r.Point>,i:u32,k:u32)->f64 {
    return component(points.at_or(i,r.point(0f64,0f64,0f64)),k);
}
fn key(x:f64)->u64 {
    let b=f64_bits(if x==0f64 {0f64} else {x});
    return if b>=9223372036854775808 {b^18446744073709551615} else {b^9223372036854775808};
}
record Children {left:List<u32>,right:List<u32>,median:u32,}
fn split(ids:List<u32>,points:List<r.Point>,axis:u32,h:u32)->Children {
    var median:u32=0;
    let keys=ids.map(fn(i)=>key(coord(points,i,axis)));
    let pivot=keys.sort().at_or(h,key(0f64));
    var less:u32=0;
    for x in keys {if x<pivot {less=less+1;}}
    var left:Buffer<u32>=Buffer.empty();
    var right:Buffer<u32>=Buffer.empty();
    var rank:u32=less;
    for id in ids {
        let x=key(coord(points,id,axis));
        if x<pivot || (x==pivot && rank<h) {left=left.push(id);}
        else {
            if x==pivot && rank==h {median=id;}
            else {right=right.push(id);}
        }
        if x==pivot {rank=rank+1;}
    }
    return Children{left:left.freeze(),right:right.freeze(),median:median};
}
fn level(b:Build,points:List<r.Point>,axis:u32)->Build {
    var tree:Buffer<u32>=b.tree;
    var groups:Buffer<Bucket>=Buffer.empty();
    for group in b.groups {
        let ids=group.ids;
        let h=quot_or(length(ids),2,0);
        let mid=group.start+h;
        let children=split(ids,points,axis,h);
        tree=tree.set(mid,children.median);
        if h>0 {groups=groups.push(Bucket{start:group.start,ids:children.left});}
        if length(ids)>h+1 {groups=groups.push(Bucket{start:mid+1,ids:children.right});}
    }
    return Build{tree:tree,groups:groups.freeze()};
}
pub fn build(points:List<r.Point>)->List<u32> {
    let ids=g.indices(length(points));
    var tree:Buffer<u32>=Buffer.empty();
    for i in ids {tree=tree.push(i);}
    let b=Build{tree:tree,groups:[Bucket{start:0,ids:ids}]};
    return repeat_until(32,b,fn(s)=>length(s.groups)==0,fn(i)=>fn(s)=>level(s,points,rem_or(i,3,0))).tree.freeze();
}
record Branch {lo:u32,hi:u32,axis:u32,bound:f64,}
record Cursor {pending:List<Branch>,id:u32,distance:f64,candidate:u32,cost:f64,ask:Bool,}
fn branch(lo:u32,hi:u32,axis:u32,bound:f64)->Branch {
    return Branch{lo:lo,hi:hi,axis:axis,bound:bound};
}
pub fn start(size:u32)->Cursor {
    return Cursor{pending:[branch(0,size,0,0f64)],id:size,distance:f64_from_bits(9218868437227405312),candidate:0,cost:0f64,ask:false};
}
fn accept(s:Cursor)->Cursor {return Cursor{..s,id:s.candidate,distance:s.cost,ask:false};}
fn visit(s:Cursor,points:List<r.Point>,tree:List<u32>,p:r.Point,filter:Bool)->Cursor {
    let last=length(s.pending)-1;
    let row=s.pending.at_or(last,branch(0,0,0,0f64));
    var stack:Buffer<Branch>=Buffer.empty();
    for i in g.indices(last) {stack=stack.push(s.pending.at_or(i,row));}
    if row.bound>s.distance || row.hi==row.lo {return Cursor{..s,pending:stack.freeze()};}
    let mid=quot_or(row.lo+row.hi,2,0);
    let id=tree.at_or(mid,0);
    let at=points.at_or(id,p);
    let delta=component(p,row.axis)-component(at,row.axis);
    let axis=rem_or(row.axis+1,3,0);
    let lo=branch(row.lo,mid,axis,m.max(0f64,delta));
    let hi=branch(mid+1,row.hi,axis,m.max(0f64,-delta));
    if delta<=0f64 {stack=stack.push(hi);stack=stack.push(lo);}
    else {stack=stack.push(lo);stack=stack.push(hi);}
    let d=a.distance(at,p);
    let take=d<s.distance || (d==s.distance && s.id<length(points) && id<s.id);
    let next=Cursor{..s,pending:stack.freeze(),candidate:id,cost:d,ask:take};
    return if take && !filter {accept(next)} else {next};
}
// Resume only when a caller-supplied predicate must be evaluated.
pub fn query(points:List<r.Point>,tree:List<u32>,p:r.Point,state:Cursor,filter:Bool,accepted:Bool)->Cursor {
    let init=if accepted {accept(state)} else {Cursor{..state,ask:false}};
    return repeat_until(length(tree)*2+1,init,fn(s)=>s.ask || length(s.pending)==0,
        fn(i)=>fn(s)=>visit(s,points,tree,p,filter));
}
