module StudioPortfieldDrain;
import "geometry_profile.ink" as g;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "portfield_graph.ink" as h;
import "portfield_hydro.ink" as u;
record Site {x:f64,z:f64,i:f64,j:f64,}
record Domain {w:u32,h:u32,sites:List<Site>,}
fn f(i:u32)->f64 {return f64_from_u32(i);}
fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn site(i:u32,w:u32,a:f64,b:f64,o:List<f64>,cell:f64)->Site {
    let x=a+f(rem_or(i,w,0));
    let z=b+f(quot_or(i,w,0));
    return Site{x:at(o,0)+x*cell,z:at(o,1)+z*cell,i:x,j:z};
}
pub fn domain(lo:List<f64>,hi:List<f64>,o:List<f64>,cell:f64,limit:f64)->Domain {
    let a=ceil((at(lo,0)-at(o,0))/cell-1e-9f64);
    let b=ceil((at(lo,2)-at(o,1))/cell-1e-9f64);
    let w=floor((at(hi,0)-at(o,0))/cell+1e-9f64)-a+1f64;
    let z=floor((at(hi,2)-at(o,1))/cell+1e-9f64)-b+1f64;
    if w<2f64 || z<2f64 || w*z>limit {return Domain{w:0,h:0,sites:[]};}
    return Domain{w:n.uint32(w),h:n.uint32(z),sites:g.indices(n.uint32(w*z)).map(fn(i)=>site(i,n.uint32(w),a,b,o,cell))};
}
fn neighbor(c:u.Grid,i:u32,d:u32)->u32 {
    let dx=[1f64,1f64,0f64,-1f64,-1f64,-1f64,0f64,1f64];
    let dz=[0f64,1f64,1f64,1f64,0f64,-1f64,-1f64,-1f64];
    return u.address(c,f(u.col(c,i))+at(dx,d),f(u.row(c,i))+at(dz,d));
}
record Flood {heap:h.Heap,parent:Buffer<u32>,filled:Buffer<f64>,rank:Buffer<u32>,order:Buffer<u32>,}
record Land {parent:List<u32>,filled:List<f64>,rank:List<u32>,order:List<u32>,}
fn enqueue(q:Flood,j:u32,p:u32,level:f64)->Flood {
    return Flood{..q,heap:h.push(q.heap,h.Edge{cell:j,cost:level}),parent:q.parent.set(j,p),filled:q.filled.set(j,level)};
}
fn seed(q:Flood,c:u.Grid,i:u32,level:f64)->Flood {
    let x=u.col(c,i);
    let z=u.row(c,i);
    if x>0 && z>0 && x+1<c.w && z+1<c.h {return q;}
    return enqueue(q,i,c.w*c.h,level);
}
fn spread(q:Flood,e:h.Edge,j:u32,heights:List<f64>)->Flood {
    if j>=length(heights) || q.parent.at_or(j,0)<=length(heights) {return q;}
    return enqueue(q,j,e.cell,m.max(e.cost,at(heights,j)));
}
fn visit(q:Flood,c:u.Grid,k:u32,heights:List<f64>)->Flood {
    let e=q.heap.items.at_or(0,h.zero());
    let start=Flood{..q,heap:h.pop(q.heap),order:q.order.push(e.cell),rank:q.rank.set(e.cell,k)};
    return foldl(g.indices(8),start,fn(d)=>fn(v)=>spread(v,e,neighbor(c,e.cell,d),heights));
}
fn flood(c:u.Grid,z:List<f64>)->Land {
    let count=length(z);
    let start=Flood{heap:h.Heap{items:Buffer.empty(),capacity:0,size:0},parent:buffer_fill(count,count+1),filled:buffer_fill(count,0f64),rank:buffer_fill(count,0),order:Buffer.empty()};
    let init=foldl(g.indices(count),start,fn(i)=>fn(q)=>seed(q,c,i,at(z,i)));
    let end=foldl(g.indices(count),init,fn(i)=>fn(q)=>visit(q,c,i,z));
    return Land{parent:end.parent.freeze(),filled:end.filled.freeze(),rank:end.rank.freeze(),order:end.order.freeze()};
}
record Link {target:u32,secondary:u32,share:f64,slope:f64,}
fn none(count:u32)->Link {return Link{target:count,secondary:count,share:0f64,slope:0f64};}
fn grade(c:u.Grid,z:List<f64>,i:u32,j:u32)->f64 {return (at(z,i)-at(z,j))/u.span(c,i,j);}
fn descend(c:u.Grid,a:Land,i:u32,j:u32,q:Link)->Link {
    if j>=length(a.order) {return q;}
    let slope=grade(c,a.filled,i,j);
    if slope>q.slope || (slope>0f64 && slope==q.slope && a.rank.at_or(j,0)<a.rank.at_or(q.target,0)) {
        return Link{..q,target:j,slope:slope};
    }
    return q;
}
fn d8(c:u.Grid,a:Land,i:u32)->Link {
    let start=none(length(a.order));
    let q=foldl(g.indices(8),start,fn(d)=>fn(v)=>descend(c,a,i,neighbor(c,i,d),v));
    return if q.slope>0f64 {q} else {Link{..q,target:a.parent.at_or(i,length(a.order))}};
}
fn wedge(c:u.Grid,z:List<f64>,i:u32,d:u32,q:Link)->Link {
    let j=neighbor(c,i,d);
    let k=neighbor(c,i,rem_or(d+1,8,0));
    if j>=length(z) || k>=length(z) || at(z,i)<=at(z,j) || at(z,i)<=at(z,k) {return q;}
    let x=grade(c,z,i,j);
    let y=grade(c,z,i,k)*1.4142135623730951f64-x;
    let angle=m.atan2(y,x);
    let slope=m.hypot(x,y);
    let step=0.7853981633974483f64;
    if angle<=0f64 || angle>=step || slope<=q.slope {return q;}
    return Link{target:j,secondary:k,share:angle/step,slope:slope};
}
fn add(buf:Buffer<f64>,j:u32,amount:f64,count:u32)->Buffer<f64> {
    if j>=count {return buf;}
    let old=buf.at_or(j,0f64);
    return buf.set(j,old+amount);
}
fn accumulate(order:List<u32>,links:List<Link>,rain:List<f64>,cell:f64)->List<f64> {
    let count=length(order);
    var out:Buffer<f64>=Buffer.empty();
    for v in rain {out=out.push(v*cell*cell);}
    for k in g.indices(count) {
        let i=order.at_or(count-1-k,0);
        let a=links.at_or(i,none(count));
        let value=out.at_or(i,0f64);
        out=add(out,a.target,value*(1f64-a.share),count);
        out=add(out,a.secondary,value*a.share,count);
    }
    return out.freeze();
}
record Flow {order:List<u32>,filled:List<f64>,links:List<Link>,area:List<f64>,outlet:List<u32>,other:List<Link>,accumulation:List<f64>,}
pub fn analyze(c:u.Grid,z:List<f64>,rain:List<f64>,distributed:Bool)->Flow {
    let a=flood(c,z);
    let count=length(z);
    let links=g.indices(count).map(fn(i)=>d8(c,a,i));
    var outlet:Buffer<u32>=buffer_fill(count,0);
    for i in a.order {
        let j=links.at_or(i,none(count)).target;
        let target=outlet.at_or(j,i);
        outlet=outlet.set(i,target);
    }
    let area=accumulate(a.order,links,rain,c.cell);
    let other=if distributed {links.map_indexed(fn(i)=>fn(link)=>foldl(g.indices(8),link,fn(d)=>fn(q)=>wedge(c,a.filled,i,d,q)))} else {[]};
    let accumulation=if distributed {accumulate(a.order,other,rain,c.cell)} else {[]};
    return Flow{order:a.order,filled:a.filled,links:links,area:area,outlet:outlet.freeze(),other:other,accumulation:accumulation};
}
