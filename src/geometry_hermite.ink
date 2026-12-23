module StudioGeometryHermite;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_recipes.ink" as recipes;
import "js_math.ink" as math;

fn eps()->f64 {return 1e-12f64;}
fn axes()->List<u32> {return [0,1,2];}
fn component(p:r.Point,i:u32)->f64 {
    if i==0 {return p.x;}
    if i==1 {return p.y;}
    return p.z;
}
fn replace(p:r.Point,i:u32,v:f64)->r.Point {
    if i==0 {return r.point(v,p.y,p.z);}
    if i==1 {return r.point(p.x,v,p.z);}
    if i==2 {return r.point(p.x,p.y,v);}
    return p;
}
record Edge {from:u32,to:u32,axis:u32,}
pub fn edges()->List<Edge> {
    let stride:List<u32>=[1,2,4];
    var out:Buffer<Edge>=Buffer.empty();
    var i:u32=0;
    for p in recipes.hermiteCorners() {
        for j in axes() {
            if p.at_or(j,0f64)==0f64 {
                out=out.push(Edge{from:i,to:i+stride.at_or(j,0),axis:j});
            }
        }
        i=i+1;
    }
    return out.freeze();
}

record Hit {p:r.Point,n:r.Point,}
record Fit {point:r.Point,normal:r.Point,error:f64,}
record Row {a:r.Point,b:f64,}
record System {x:Row,y:Row,z:Row,}
record Candidate {offset:r.Point,valid:Bool,}
fn row(q:System,i:u32)->Row {
    if i==0 {return q.x;}
    if i==1 {return q.y;}
    return q.z;
}
fn assign(q:System,i:u32,v:Row)->System {
    if i==0 {return System{..q,x:v};}
    if i==1 {return System{..q,y:v};}
    return System{..q,z:v};
}
fn accumulate(t:Row,n:r.Point,k:f64,d:f64)->Row {
    return Row{a:m.mad(t.a,n,k),b:t.b+k*d};
}
fn equations(hits:List<Hit>,center:r.Point,damping:f64)->System {
    var x:Row=Row{a:r.point(damping,0f64,0f64),b:0f64};
    var y:Row=Row{a:r.point(0f64,damping,0f64),b:0f64};
    var z:Row=Row{a:r.point(0f64,0f64,damping),b:0f64};
    for hit in hits {
        let n=hit.n;
        let d=r.dot(n,r.sub(hit.p,center));
        x=accumulate(x,n,n.x,d);
        y=accumulate(y,n,n.y,d);
        z=accumulate(z,n,n.z,d);
    }
    return System{x:x,y:y,z:z};
}
fn residual(hits:List<Hit>,p:r.Point)->f64 {
    var total:f64=0f64;
    for hit in hits {
        let d=r.dot(hit.n,r.sub(p,hit.p));
        total=total+d*d;
    }
    return total;
}
fn reduceRow(t:Row,state:r.Point,p:r.Point)->Row {
    var b:f64=t.b;
    for i in axes() {
        if component(state,i)!=0f64 {b=b-component(t.a,i)*component(p,i);}
    }
    return Row{a:t.a,b:b};
}

// Rows and columns retain their XYZ indices. Skip fixed coordinates in
// pivot selection, elimination and substitution, preserving source order.
fn pivot(q:System,free:List<u32>,i:u32)->u32 {
    var best:u32=i;
    for j in free {
        if j>i&&math.abs(component(row(q,j).a,i))>math.abs(component(row(q,best).a,i)) {best=j;}
    }
    return best;
}
fn eliminate(input:System,free:List<u32>,i:u32,k:u32)->System {
    let top=row(input,k);
    var q:System=assign(assign(input,k,row(input,i)),i,top);
    for j in free {
        if j>i {
            let lower=row(q,j);
            let scale=component(lower.a,i)/component(top.a,i);
            let next=Row{a:r.sub(lower.a,r.scale(top.a,scale)),b:lower.b-scale*top.b};
            q=assign(q,j,next);
        }
    }
    return q;
}
fn substitute(q:System,free:List<u32>,initial:r.Point,state:r.Point,lo:r.Point,hi:r.Point)->Candidate {
    var v:r.Point=initial;
    var valid:Bool=true;
    let descending:List<u32>=[2,1,0];
    for i in descending {
        if valid&&component(state,i)==0f64 {
            let t=row(q,i);
            var sum:f64=t.b;
            for j in free {
                if j>i {sum=sum-component(t.a,j)*component(v,j);}
            }
            let value=sum/component(t.a,i);
            v=replace(v,i,value);
            valid=value>=component(lo,i)&&value<=component(hi,i);
        }
    }
    return Candidate{offset:v,valid:valid};
}
fn solve(input:System,state:r.Point,lo:r.Point,hi:r.Point)->Candidate {
    var initial:r.Point=r.zero();
    for i in axes() {
        let s=component(state,i);
        if s!=0f64 {initial=replace(initial,i,component(if s<0f64 {lo} else {hi},i));}
    }
    let free=axes().filter(fn(i)=>component(state,i)==0f64);
    var q:System=System{
        x:reduceRow(input.x,state,initial),y:reduceRow(input.y,state,initial),z:reduceRow(input.z,state,initial)};
    var valid:Bool=true;
    for i in free {
        if valid {
            let k=pivot(q,free,i);
            if math.abs(component(row(q,k).a,i))<eps() {valid=false;} else {q=eliminate(q,free,i,k);}
        }
    }
    if !valid {return Candidate{offset:r.zero(),valid:false};}
    return substitute(q,free,initial,state,lo,hi);
}
fn digit(i:u32)->f64 {return f64_from_u32(rem_or(i,3,0))-1f64;}
fn constrained(hits:List<Hit>,center:r.Point,lo:r.Point,hi:r.Point,damping:f64)->r.Point {
    let q=equations(hits,center,damping);
    let interior=solve(q,r.zero(),lo,hi);
    if interior.valid {return interior.offset;}
    var best:r.Point=r.zero();
    var score:f64=math.infinity();
    // Base-three digits enumerate the same faces, edges and corners as
    // nested XYZ loops. Keep the first minimizer when scores tie.
    for i in 0..26 {
        let k=if i<13 {i} else {i+1};
        let state=r.point(digit(quot_or(k,9,0)),digit(quot_or(k,3,0)),digit(k));
        let proposal=solve(q,state,lo,hi);
        if proposal.valid {
            let d=proposal.offset;
            let value=residual(hits,r.add(center,d))+damping*r.dot(d,d);
            if value<score {score=value;best=d;}
        }
    }
    return best;
}
pub fn fit(hits:List<Hit>,lo:r.Point,hi:r.Point,nets:Bool)->Fit {
    let size=f64_from_u32(length(hits));
    var center:r.Point=r.zero();
    var average:r.Point=r.zero();
    for hit in hits {
        center=r.add(center,m.divide(hit.p,size));
        average=r.add(average,hit.n);
    }
    let fallback=hits.at_or(0,Hit{p:r.zero(),n:r.zero()}).n;
    let normal=if m.len(average)>eps() {m.unit(average)} else {fallback};
    let d=if nets {r.zero()} else {constrained(hits,center,r.sub(lo,center),r.sub(hi,center),1e-6f64*size)};
    let p=r.add(center,d);
    return Fit{point:if nets {center} else {p},normal:normal,error:sqrt(residual(hits,p)/size)};
}

// A crossing is suspended only while the host evaluates an authored field.
record Crossing {
    a:r.Point,direction:r.Point,lo:f64,hi:f64,t:f64,first:f64,last:f64,wanted:Bool,p:r.Point,again:Bool,
}
pub fn start(a:r.Point,b:r.Point,da:f64,db:f64)->Crossing {
    let t=da/(da-db);
    let direction=r.sub(b,a);
    return Crossing{a:a,direction:direction,lo:0f64,hi:1f64,t:t,first:da,last:db,wanted:da<0f64,
        p:m.mad(a,direction,t),again:t>0f64&&t<1f64};
}
pub fn refine(s:Crossing,value:f64)->Crossing {
    if math.abs(value)<=eps() {return Crossing{..s,again:false};}
    let left=(value<0f64)==s.wanted;
    let lo=if left {s.t} else {s.lo};
    let hi=if left {s.hi} else {s.t};
    let a=if left {value} else {s.first};
    let b=if left {s.last} else {value};
    let t=lo+(hi-lo)*a/(a-b);
    return Crossing{..s,lo:lo,hi:hi,t:t,first:a,last:b,p:m.mad(s.a,s.direction,t),again:t>lo&&t<hi};
}
record Probe {low:r.Point,high:r.Point,width:f64,}
fn probe(p:r.Point,lo:r.Point,hi:r.Point,h:f64,i:u32)->Probe {
    let a=math.max(component(lo,i),component(p,i)-h);
    let b=math.min(component(hi,i),component(p,i)+h);
    return Probe{low:replace(p,i,a),high:replace(p,i,b),width:b-a};
}
pub fn probes(p:r.Point,lo:r.Point,hi:r.Point,h:f64)->List<Probe> {
    return axes().map(fn(i)=>probe(p,lo,hi,h,i));
}
pub fn normal(n:r.Point,axis:u32,wanted:Bool)->r.Point {
    if m.len(n)>eps() {return m.unit(n);}
    return replace(r.zero(),axis,if wanted {1f64} else {-1f64});
}
record Pair {low:f64,high:f64,width:f64,}
pub fn gradient(pairs:List<Pair>,axis:u32,wanted:Bool)->r.Point {
    var n:r.Point=r.zero();
    var i:u32=0;
    for pair in pairs {
        n=replace(n,i,(pair.high-pair.low)/pair.width);
        i=i+1;
    }
    return normal(n,axis,wanted);
}

fn get(points:List<r.Point>,i:u32)->r.Point {return points.at_or(i,r.zero());}
fn winding(points:List<r.Point>,normals:List<r.Point>,i:u32,j:u32,k:u32)->f64 {
    let a=get(points,i);
    let n=r.cross(r.sub(get(points,j),a),r.sub(get(points,k),a));
    let sum=r.add(get(normals,i),r.add(get(normals,j),get(normals,k)));
    return r.dot(n,sum);
}
fn preferAC(ps:List<r.Point>,ns:List<r.Point>)->Bool {
    if length(ns)>0 {
        let a=math.min(winding(ps,ns,0,1,2),winding(ps,ns,0,2,3));
        let b=math.min(winding(ps,ns,0,1,3),winding(ps,ns,1,2,3));
        if math.min(a,b)<-1e-12f64&&math.abs(a-b)>eps() {return a>b;}
    }
    return m.dist(get(ps,0),get(ps,2))<=m.dist(get(ps,1),get(ps,3));
}
pub fn triangles(points:List<r.Point>,normals:List<r.Point>)->List<List<u32>> {
    if length(points)==3 {return [[0,1,2]];}
    if preferAC(points,normals) {return [[0,1,2],[0,2,3]];}
    return [[0,1,3],[1,2,3]];
}
