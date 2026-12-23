module StudioPortfieldMasks;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "portfield_boundary.ink" as b;
import "portfield_cells.ink" as c;
fn vec(p:g.UV)->List<f64> {return [p.x,p.y];}
fn diff(a:g.UV,p:g.UV)->g.UV {return g.uv(a.x-p.x,a.y-p.y);}
fn size(p:g.UV)->f64 {return m.hypot(p.x,p.y);}
fn dot(a:g.UV,p:g.UV)->f64 {return a.x*p.x+a.y*p.y;}
fn straight(a:g.UV,mid:g.UV,p:g.UV)->Bool {
    let d=diff(p,a);
    let v=diff(mid,a);
    return m.abs(d.x*v.y-d.y*v.x)<=1e-8f64*size(d) && dot(v,diff(p,mid))>=0f64;
}
fn simplify(raw:List<List<f64>>)->List<g.UV> {
    var points:Buffer<g.UV>=Buffer.empty();
    var n:u32=0;
    for item in raw {
        let p=c.point(item);
        let last=points.at_or(n-1,p);
        if n==0 || size(diff(p,last))>1e-8f64 {
            if n>1 && straight(points.at_or(n-2,p),last,p) {
                points=points.set(n-1,p);
            } else {
                points=points.push(p);
                n=n+1;
            }
        }
    }
    return points.freeze();
}
fn arc(center:g.UV,start:f64,radius:f64,facets:u32,count:u32)->List<g.UV> {
    return g.indices(count).map(fn(j)=>polar(center,radius,start+f64_from_u32(j)*3.141592653589793f64/f64_from_u32(facets)));
}
fn polar(center:g.UV,r:f64,theta:f64)->g.UV {return g.uv(center.x+r*m.cos(theta),center.y+r*m.sin(theta));}
fn capsule(a:g.UV,v:g.UV,radius:f64,facets:u32)->List<g.UV> {
    let theta=m.atan2(v.y-a.y,v.x-a.x);
    return arc(v,theta-1.5707963267948966f64,radius,facets,facets+1).concat(arc(a,theta+1.5707963267948966f64,radius,facets,facets+1));
}
pub fn paths(raw:List<List<f64>>,radius:f64,facets:u32)->List<List<List<f64>>> {
    let p=simplify(raw);
    if length(p)==1 {return [arc(b.at(p,0),0f64,radius,facets,2*facets).map(fn(v)=>vec(v))];}
    return g.indices(length(p)-1).map(fn(i)=>capsule(b.at(p,i),b.at(p,i+1),radius,facets).map(fn(v)=>vec(v)));
}
pub fn extent(raw:List<List<f64>>)->c.Box {return c.bounds(raw.map(fn(p)=>c.point(p)));}
pub fn limit(lo:List<f64>,hi:List<f64>,x:f64,y:f64)->f64 {
    let a=c.point(lo);
    let z=c.point(hi);
    return m.max(m.max(a.x-x,a.y-y),m.max(x-z.x,y-z.y));
}
record Profile {box:c.Box,edges:List<g.Edge>,error:u32,}
pub fn profile(raw:List<List<f64>>)->Profile {
    let points=raw.map(fn(p)=>c.point(p));
    let edges=g.ring(points).filter(fn(e)=>e.squared!=0f64);
    let finite=foldl(edges,true,fn(e)=>fn(ok)=>ok && is_finite(e.squared));
    let error:u32=if !finite {1} else {if length(edges)<3 {2} else {0}};
    return Profile{box:c.bounds(points),edges:edges,error:error};
}
pub fn distance(rows:List<Profile>,x:f64,y:f64,parity:Bool)->f64 {
    var inside:Bool=false;
    var best:f64=f64_from_bits(9218868437227405312);
    for row in rows {
        let box=row.box;
        let bound=m.max(m.max(box.x-x,x-box.u),m.max(box.y-y,y-box.v));
        if parity || !(bound>0f64 && bound>=best) {
            let d=g.distance(row.edges,x,y,false);
            best=m.min(best,if parity {m.abs(d)} else {d});
            if d<0f64 {inside= !inside;}
        }
    }
    return if parity && inside {-best} else {best};
}
pub fn pad(raw:List<f64>,cell:f64)->List<f64> {return raw.map(fn(v)=>v+cell);}
pub fn bounded(d:f64,v:f64)->f64 {return m.max(d,v);}
record Chain {links:Buffer<u32>,lo:u32,}
fn farthest(ring:List<g.UV>,lo:u32,hi:u32,tol:f64)->u32 {
    let a=b.at(ring,lo);
    let d=diff(b.at(ring,hi),a);
    let span=dot(d,d);
    var gap:f64=tol*tol;
    var index:u32=hi;
    for j in g.indices(hi-lo-1) {
        let p=diff(b.at(ring,lo+j+1),a);
        let t=if span>0f64 {m.max(0f64,m.min(1f64,dot(p,d)/span))} else {0f64};
        let v=g.uv(p.x-t*d.x,p.y-t*d.y);
        let distance=dot(v,v);
        if distance>gap {index=lo+j+1;gap=distance;}
    }
    return index;
}
fn refine(ring:List<g.UV>,q:Chain,tol:f64)->Chain {
    let hi=q.links.at_or(q.lo,0);
    let split=farthest(ring,q.lo,hi,tol);
    if split==hi {return Chain{..q,lo:hi};}
    let links=q.links.set(q.lo,split);
    return Chain{..q,links:links.set(split,hi)};
}
pub fn reduceRing(raw:List<List<f64>>,cell:f64)->List<List<f64>> {
    let n=length(raw)-1;
    let pivot=quot_or(n,2,0);
    let points=raw.map(fn(p)=>c.point(p));
    let blank:Buffer<u32>=buffer_fill(n,0);
    let first=blank.set(0,pivot);
    let initial=Chain{links:first.set(pivot,n),lo:0};
    let done=repeat_until(n*2,initial,fn(q)=>q.lo==n,fn(i)=>fn(q)=>refine(points,q,cell*0.035f64));
    let ids=done.links.freeze();
    let kept=g.indices(n).filter(fn(i)=>ids.at_or(i,0)!=0);
    let all=if length(kept)>=3 {kept} else {g.indices(n)};
    return all.map(fn(i)=>vec(b.at(points,i)));
}
fn valid(e:g.Edge,sign:f64,points:List<g.UV>)->Bool {
    let d=m.hypot(e.dx,e.dy);
    return d>1e-8f64 && foldl(points,true,fn(p)=>fn(ok)=>ok && sign*b.cross(e.a,e.b,p)>= -1e-8f64*d*0.5f64);
}
pub fn convex(raw:List<List<f64>>)->Bool {
    if length(raw)>128 {return false;}
    let points=raw.map(fn(p)=>c.point(p));
    let edges=g.ring(points);
    let area=foldl(edges,0f64,fn(e)=>fn(total)=>total+e.a.x*e.b.y-e.a.y*e.b.x);
    let sign=if area>0f64 {1f64} else {-1f64};
    return area!=0f64 && foldl(edges,true,fn(e)=>fn(ok)=>ok && valid(e,sign,points));
}
