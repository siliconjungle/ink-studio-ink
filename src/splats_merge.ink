module StudioGaussianMerge;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_number.ink" as n;

record Cov {a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,}
record Node {p:r.Point,axis:r.Point,color:r.Point,cov:Cov,opacity:f64,weight:f64,locked:Bool,}
record Limits {distance:f64,color:f64,normal:f64,error:f64,radius:f64,}
fn outer(v:r.Point)->Cov {
    return Cov{a:v.x*v.x,b:v.x*v.y,c:v.x*v.z,d:v.y*v.y,e:v.y*v.z,f:v.z*v.z};
}
fn tangent(v:r.Point,radius:f64)->Cov {
    let f=radius*radius;
    let k=f*0.9775f64;
    return Cov{a:f-k*v.x*v.x,b:-k*v.x*v.y,c:-k*v.x*v.z,d:f-k*v.y*v.y,e:-k*v.y*v.z,f:f-k*v.z*v.z};
}
fn peak(q:Cov)->f64 {return r.max(q.a,r.max(q.d,q.f));}
fn area(q:Cov,v:r.Point)->f64 {
    let x=v.x*v.x*(q.d*q.f-q.e*q.e);
    let y=v.y*v.y*(q.a*q.f-q.c*q.c);
    let z=v.z*v.z*(q.a*q.d-q.b*q.b);
    let xy=v.x*v.y*(q.c*q.e-q.b*q.f);
    let xz=v.x*v.z*(q.b*q.e-q.c*q.d);
    let yz=v.y*v.z*(q.b*q.c-q.a*q.e);
    return r.max(sqrt(r.max(0f64,x+y+z+2f64*(xy+xz+yz))),2.220446049250313e-16f64*peak(q));
}
pub fn unit(v:r.Point)->r.Point {return m.norm(v,r.point(0f64,1f64,0f64));}
pub fn init(p:r.Point,normal:r.Point,color:r.Point,cov:Cov,radius:f64,opacity:f64,protect:Bool,views:List<r.Point>,silhouette:f64)->Node {
    let axis=unit(normal);
    let q=if radius>0f64 {tangent(axis,radius)} else {cov};
    var locked:Bool=protect;
    for view in views {if m.abs(m.dot(view,axis))<=silhouette {locked=true;}}
    return Node{p:p,axis:axis,color:color,cov:q,opacity:opacity,weight:area(q,axis)*opacity,locked:locked};
}
fn square(x:f64)->f64 {return x*x;}
pub fn score(a:Node,b:Node,s:Limits)->f64 {
    let d=m.dist(a.p,b.p);
    let color=m.dist(a.color,b.color);
    let align=m.dot(a.axis,b.axis);
    if d>s.distance||color>s.color||align<s.normal {return -1f64;}
    let value=square(d/s.distance)+0.45f64*square(color/s.color)+0.65f64*r.max(0f64,1f64-align)/(1f64-s.normal);
    return if value<=s.error {value} else {-1f64};
}
fn adjust(a:Cov,d:Cov,u:f64)->Cov {
    return Cov{a:u*(a.a+d.a),b:u*(a.b+d.b),c:u*(a.c+d.c),d:u*(a.d+d.d),e:u*(a.e+d.e),f:u*(a.f+d.f)};
}
fn combine(a:Cov,b:Cov)->Cov {return Cov{a:a.a+b.a,b:a.b+b.b,c:a.c+b.c,d:a.d+b.d,e:a.e+b.e,f:a.f+b.f};}
pub fn merge(a:Node,b:Node,maxRadius:f64)->Node {
    let weight=a.weight+b.weight;
    let u=a.weight/weight;
    let v=b.weight/weight;
    let p=m.lerp(a.p,b.p,v);
    let normal=unit(m.add(m.mul(a.axis,u),m.mul(b.axis,v)));
    let qa=adjust(a.cov,outer(m.sub(a.p,p)),u);
    let qb=adjust(b.cov,outer(m.sub(b.p,p)),v);
    let cov=combine(qa,qb);
    return Node{p:p,axis:normal,color:m.lerp(a.color,b.color,v),cov:cov,opacity:r.min(1f64,weight/area(cov,normal)),weight:weight,locked:sqrt(peak(cov))>maxRadius};
}
pub fn cell(p:r.Point,side:f64)->r.Point {return r.point(floor(p.x/side),floor(p.y/side),floor(p.z/side));}
pub fn neighbors(p:r.Point,side:f64)->List<r.Point> {
    let q=cell(p,side);
    var cells:Buffer<r.Point>=Buffer.empty();
    for z in 0..3 {
        for y in 0..3 {
            for x in 0..3 {
                let off=r.point(f64_from_u32(x)-1f64,f64_from_u32(y)-1f64,f64_from_u32(z)-1f64);
                cells=cells.push(m.add(q,off));
            }
        }
    }
    return cells.freeze();
}
record Box {lo:r.Point,hi:r.Point,axis:u32,}
pub fn bounds(points:List<r.Point>)->Box {
    var lo:r.Point=points.at_or(0,r.zero());
    var hi:r.Point=lo;
    for p in points {
        lo=r.point(r.min(lo.x,p.x),r.min(lo.y,p.y),r.min(lo.z,p.z));
        hi=r.point(r.max(hi.x,p.x),r.max(hi.y,p.y),r.max(hi.z,p.z));
    }
    let span=m.sub(hi,lo);
    let axis:u32=if span.z>r.max(span.x,span.y) {2} else {if span.y>span.x {1} else {0}};
    return Box{lo:lo,hi:hi,axis:axis};
}
fn gap(x:f64,a:f64,b:f64)->f64 {return r.max(0f64,r.max(a-x,x-b));}
pub fn lower(p:r.Point,b:Box)->f64 {
    return square(gap(p.x,b.lo.x,b.hi.x))+square(gap(p.y,b.lo.y,b.hi.y))+square(gap(p.z,b.lo.z,b.hi.z));
}
pub fn nearby(p:r.Point,q:r.Point,limit:f64)->Bool {return m.dist(p,q)<=limit;}
pub fn distance(p:r.Point,q:r.Point)->f64 {let d=m.sub(q,p);return m.dot(d,d);}
pub fn goal(count:f64,ratio:f64)->f64 {return floor(count*ratio);}
pub fn seamThreshold(side:f64)->f64 {return side*side*(1f64+8.881784197001252e-16f64);}
record Native {color:r.Point,code:f64,steps:u32,opacity:f64,valid:Bool,protect:Bool,}
pub fn native(rgb:f64,style:f64,normal:r.Point,alpha:f64)->Native {
    let code=n.round(rgb);
    let packed=n.uint32(code);
    let high=f64_from_u32(wrapping_shr(packed,16));
    let blue=if high>=32768f64 {high-65536f64} else {high};
    let color=r.point(f64_from_u32(packed&255)/255f64,f64_from_u32(wrapping_shr(packed,8)&255)/255f64,blue/255f64);
    let valid=m.len(normal)>1e-10f64;
    let flags=n.uint32(style);
    return Native{color:color,code:code,steps:wrapping_shr(flags,3)&127,opacity:m.clamp(alpha,1e-8f64,1f64),
        valid:valid,protect:!valid||alpha<1f64||(flags&2048)!=0};
}
pub fn density(alpha:f64,opacity:f64)->f64 {return r.max(alpha,opacity*3f64);}

// Rows of a depth-first spatial tree. Jump to end when a box is pruned.
record Entry {box:Box,end:u32,first:u32,until:u32,}
record Sample {p:r.Point,id:u32,}
record Neighbor {distance:f64,id:u32,index:u32,}
record Best {items:Buffer<Neighbor>,count:u32,cutoff:f64,}
fn missing()->Neighbor {return Neighbor{distance:f64_from_bits(9218868437227405312),id:0,index:0};}
fn precedes(a:Neighbor,b:Neighbor)->Bool {
    return a.distance<b.distance||(a.distance==b.distance&&a.id<b.id);
}
fn insert(best:Best,hit:Neighbor,limit:u32)->Best {
    if hit.distance>best.cutoff {return best;}
    var out:Buffer<Neighbor>=best.items;
    var value:Neighbor=hit;
    var index:u32=0;
    for k in buffer_fill(best.count,0).freeze() {
        let old=out.at_or(index,missing());
        if precedes(value,old) {out=out.set(index,value);value=old;}
        index=index+1;
    }
    var count:u32=best.count;
    if count<limit {out=out.push(value);count=count+1;}
    let cutoff=if count==limit {out.at_or(limit-1,missing()).distance} else {best.cutoff};
    return Best{items:out,count:count,cutoff:cutoff};
}
fn offer(rows:List<Sample>,row:Sample,i:u32,limit:u32,best:Best)->Best {
    let peer=rows.at_or(i,row);
    if peer.id==row.id {return best;}
    let d=distance(row.p,peer.p);
    if d>best.cutoff {return best;}
    return insert(best,Neighbor{distance:d,id:peer.id,index:i},limit);
}
record Search {cursor:u32,best:Best,}
fn visit(tree:List<Entry>,rows:List<Sample>,row:Sample,limit:u32,s:Search)->Search {
    let dummy=Box{lo:row.p,hi:row.p,axis:0};
    let e=tree.at_or(s.cursor,Entry{box:dummy,end:0,first:0,until:0});
    if lower(row.p,e.box)>s.best.cutoff {return Search{cursor:e.end,best:s.best};}
    let best=repeat_until(e.until-e.first,s.best,fn(a)=>false,fn(k)=>fn(a)=>offer(rows,row,e.first+k,limit,a));
    return Search{cursor:s.cursor+1,best:best};
}
fn closest(tree:List<Entry>,rows:List<Sample>,row:Sample,limit:u32,max:f64)->List<Neighbor> {
    let start=Search{cursor:0,best:Best{items:Buffer.empty(),count:0,cutoff:max}};
    let result=repeat_until(length(tree),start,fn(s)=>s.cursor>=length(tree),fn(i)=>fn(s)=>visit(tree,rows,row,limit,s));
    return result.best.items.freeze();
}
record Pair {a:u32,b:u32,}
record Batch {pairs:List<Pair>,limited:Bool,}
record Queue {pairs:Buffer<Pair>,count:u32,limited:Bool,cutoff:Buffer<f64>,ties:Buffer<u32>,}
fn enqueue(queue:Queue,peers:List<Neighbor>,id:u32,last:Neighbor,budget:u32)->Queue {
    let cutoff=queue.cutoff;
    let ties=queue.ties;
    var pairs:Buffer<Pair>=queue.pairs;
    var count:u32=queue.count;
    var limited:Bool=false;
    for hit in peers {
        let threshold=cutoff.at_or(hit.index,-1f64);
        let visited=hit.distance<threshold||(hit.distance==threshold&&id<=ties.at_or(hit.index,0));
        if !visited {
            if count>=budget {limited=true;} else {
                let pair=if id<hit.id {Pair{a:id,b:hit.id}} else {Pair{a:hit.id,b:id}};
                pairs=pairs.push(pair);
                count=count+1;
            }
        }
    }
    return Queue{pairs:pairs,count:count,limited:limited,cutoff:cutoff.push(last.distance),ties:ties.push(last.id)};
}
pub fn candidates(tree:List<Entry>,rows:List<Sample>,limit:u32,radius:f64,budget:u32)->Batch {
    var queue:Queue=Queue{pairs:Buffer.empty(),count:0,limited:false,cutoff:Buffer.empty(),ties:Buffer.empty()};
    for row in rows {
        if !queue.limited {
            let peers=closest(tree,rows,row,limit,radius*radius);
            let last=peers.at_or(limit-1,missing());
            queue=enqueue(queue,peers,row.id,last,budget);
        }
    }
    let pairs=queue.pairs;
    let limited=queue.limited;
    return Batch{pairs:pairs.freeze(),limited:limited};
}
