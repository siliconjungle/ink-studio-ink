module StudioMeshPatch;
import "geometry_patch.ink" as seeds;
import "js_number.ink" as number;
import "geometry_math.ink" as m;
import "geometry_planes.ink" as ordering;
import "geometry_mesh.ink" as mesh;
import "geometry_profile.ink" as profile;
import "geometry_spatial.ink" as spatial;
import "js_math.ink" as numeric;
import "rig.ink" as r;

fn at(ps:List<r.Point>,i:u32)->r.Point {return ps.at_or(i,r.zero());}
fn dist(a:r.Point,b:r.Point)->f64 {return m.len(r.sub(a,b));}
pub fn interpolate(a:r.Point,b:r.Point,t:f64)->r.Point {return m.lerp(a,b,t);}
pub fn guide(ps:List<r.Point>,n:u32,knots:Bool)->List<r.Point> {
    var distances:Buffer<f64>=buffer_fill(1,0f64);
    var total:f64=0f64;
    var valid:Bool=true;
    for i in profile.indices(length(ps)-1) {
        let step=dist(at(ps,i),at(ps,i+1));
        valid=valid && step>1e-8f64;
        total=total+step;
        distances=distances.push(total);
    }
    if !valid {return [];}
    if knots {return ps;}
    let ds=distances.freeze();
    var result:Buffer<r.Point>=Buffer.empty();
    for i in profile.indices(n) {
        let target=f64_from_u32(i)/f64_from_u32(n-1)*total;
        var j:u32=1;
        for k in profile.indices(length(ps)-1) {
            if k>0 && ds.at_or(k,0f64)<target {j=k+1;}
        }
        let low=ds.at_or(j-1,0f64);
        let t=r.sat((target-low)/(ds.at_or(j,0f64)-low));
        result=result.push(m.lerp(at(ps,j-1),at(ps,j),t));
    }
    return result.freeze();
}
record Place {p:r.Point,distance:f64,conflict:Bool,}
pub fn place(a:r.Point,b:r.Point,fixed:Bool,pin:Bool,oldSynthetic:Bool,synthetic:Bool,
             mismatched:Bool,tolerance:f64,guideTolerance:f64)->Place {
    let distance=dist(a,b);
    let conflict=mismatched || distance>(if fixed && pin {tolerance} else {guideTolerance});
    let p=if fixed || (!pin && synthetic) {a} else {if pin || oldSynthetic {b} else {m.lerp(a,b,0.5f64)}};
    return Place{p:p,distance:distance,conflict:conflict};
}
record Node {i:u32,j:u32,p:r.Point,}
fn span(cuts:List<u32>,i:u32)->u32 {
    return foldl(cuts,cuts.at_or(0,0),fn(c)=>fn(a)=>if c<=i {c} else {a});
}
fn stop(cuts:List<u32>,i:u32)->u32 {
    return foldl(cuts,cuts.at_or(length(cuts)-1,0),fn(c)=>fn(a)=>if c>i && c<a {c} else {a});
}
fn ratio(i:u32,a:u32,b:u32)->f64 {return f64_from_u32(i-a)/f64_from_u32(b-a);}
fn coons(ps:List<r.Point>,stride:u32,i:u32,j:u32,xs:List<u32>,ys:List<u32>)->r.Point {
    let a=span(xs,i);
    let b=stop(xs,i);
    let c=span(ys,j)*stride;
    let d=stop(ys,j)*stride;
    let u=ratio(i,a,b);
    let v=ratio(j,span(ys,j),stop(ys,j));
    let blend=r.add(m.lerp(at(ps,c+i),at(ps,d+i),v),m.lerp(at(ps,j*stride+a),at(ps,j*stride+b),u));
    let corners=m.lerp(m.lerp(at(ps,c+a),at(ps,c+b),u),m.lerp(at(ps,d+a),at(ps,d+b),u),v);
    return r.sub(blend,corners);
}
pub fn fillPatch(w:u32,h:u32,xs:List<u32>,ys:List<u32>,nodes:List<Node>)->List<Node> {
    let n=(w+1)*(h+1);
    var filled:Buffer<Bool>=buffer_fill(n,false);
    var points:Buffer<r.Point>=buffer_fill(n,r.zero());
    for node in nodes {
        let index=node.j*(w+1)+node.i;
        filled=filled.set(index,true);
        points=points.set(index,node.p);
    }
    let ps=points.freeze();
    var result:Buffer<Node>=Buffer.empty();
    for j in profile.indices(h+1) {
        for i in profile.indices(w+1) {
            if !filled.at_or(j*(w+1)+i,false) {
                result=result.push(Node{i:i,j:j,p:coons(ps,w+1,i,j,xs,ys)});
            }
        }
    }
    return result.freeze();
}
record GridPoint {p:r.Point,hit:Bool,normal:r.Point,}
record Quad {i:u32,j:u32,ring:List<u32>,score:f64,ratio:f64,folded:Bool,probes:List<r.Point>,}
fn quad(rows:List<GridPoint>,stride:u32,i:u32,j:u32)->Quad {
    let start=j*stride+i;
    let ring=[start,start+1,start+stride+1,start+stride];
    let nodes=ring.map(fn(k)=>rows.at_or(k,GridPoint{p:r.zero(),hit:false,normal:r.zero()}));
    let ps=nodes.map(fn(n)=>n.p);
    let ab=r.sub(at(ps,1),at(ps,0));
    let ac=r.sub(at(ps,2),at(ps,0));
    let ad=r.sub(at(ps,3),at(ps,0));
    let first=r.cross(ab,ac);
    let second=r.cross(ac,ad);
    let align=r.dot(m.unit(first),m.unit(second));
    let normal=m.unit(r.add(first,second));
    let expected=m.unit(foldl(nodes,r.zero(),fn(n)=>fn(v)=>if n.hit {r.add(v,n.normal)} else {v}));
    let center=foldl(ps,r.zero(),fn(p)=>fn(v)=>m.mad(v,p,0.25f64));
    let ends=[at(ps,1),at(ps,2),at(ps,3),at(ps,0)];
    let lengths=ps.map_indexed(fn(k)=>fn(p)=>dist(p,at(ends,k)));
    let lo=foldl(lengths,lengths.at_or(0,0f64),fn(n)=>fn(a)=>r.min(a,n));
    let hi=foldl(lengths,0f64,fn(n)=>fn(a)=>r.max(a,n));
    let probes=ps.map_indexed(fn(k)=>fn(p)=>m.lerp(p,at(ends,k),0.5f64));
    return Quad{i:i,j:j,ring:ring,score:if m.len(expected)>0.99f64 {r.dot(expected,normal)} else {2f64},
        ratio:hi/r.max(1e-12f64,lo),folded:align<=0.05f64 || lo<=1e-8f64,probes:[center].concat(probes)};
}
record Patch {quads:List<Quad>,flip:Bool,}
pub fn patch(rows:List<GridPoint>,w:u32,h:u32)->Patch {
    var quads:Buffer<Quad>=Buffer.empty();
    var agreement:f64=0f64;
    for j in profile.indices(h) {
        for i in profile.indices(w) {
            let q=quad(rows,w+1,i,j);
            quads=quads.push(q);
            if q.score!=2f64 {agreement=agreement+q.score;}
        }
    }
    return Patch{quads:quads.freeze(),flip:agreement<0f64};
}
record Corner {index:u32,u:f64,v:f64,}
record Oriented {corners:List<Corner>,score:f64,reversed:Bool,}
pub fn orient(i:u32,j:u32,w:u32,h:u32,score:f64,flip:Bool)->Oriented {
    let xs=[i,i+1,i+1,i];
    let ys=[j,j,j+1,j+1];
    let dot=if !flip || score==2f64 {score} else {-score};
    var corners:Buffer<Corner>=Buffer.empty();
    for k in profile.indices(4) {
        let slot=if flip {3-k} else {k};
        let x=xs.at_or(slot,0);
        let y=ys.at_or(slot,0);
        corners=corners.push(Corner{index:y*(w+1)+x,u:ratio(x,0,w),v:ratio(y,0,h)});
    }
    return Oriented{corners:corners.freeze(),score:dot,reversed:dot<0.05f64};
}

record Triangle {id:u32,a:r.Point,b:r.Point,c:r.Point,u:r.Point,v:r.Point,normal:r.Point,}
pub fn triangle(id:u32,a:r.Point,b:r.Point,c:r.Point)->Triangle {
    let u=r.sub(b,a);
    let v=r.sub(c,a);
    return Triangle{id:id,a:a,b:b,c:c,u:u,v:v,normal:m.unit(r.cross(u,v))};
}
record Query {seed:r.Point,along:r.Point,directed:Bool,facing:r.Point,minFacing:f64,limit:f64,tolerance:f64,}
pub fn search(q:Query)->spatial.Box {
    if !q.directed {return spatial.expand(spatial.boxOf([q.seed]),q.limit);}
    let origin=m.mad(q.seed,q.along,-(q.limit+q.tolerance));
    let end=m.mad(origin,q.along,q.limit+q.tolerance+q.limit);
    return spatial.expand(spatial.boxOf([origin,end]),q.tolerance);
}
record Hit {id:u32,p:r.Point,weights:r.Point,distance:f64,}
fn miss()->Hit {return Hit{id:0,p:r.zero(),weights:r.zero(),distance: -1f64};}
fn nearest(q:Query,t:Triangle,prior:Hit)->Hit {
    if r.dot(t.normal,q.facing)<q.minFacing {return prior;}
    let hit=mesh.closest(q.seed,t.a,t.b,t.c,t.u,t.v);
    let d=dist(q.seed,hit.at);
    if d>q.limit || (prior.distance>=0f64 && (d>prior.distance || (d==prior.distance && t.id>=prior.id))) {return prior;}
    return Hit{id:t.id,p:hit.at,weights:hit.weights,distance:d};
}
record Ray {id:u32,t:f64,enter:Bool,}
fn cast(q:Query,o:r.Point,row:Triangle,limit:f64)->Ray {
    let reject=Ray{id:row.id,t: -1f64,enter:false};
    let alignment=r.dot(q.along,row.normal);
    if m.abs(alignment)<1e-10f64 || r.dot(q.facing,row.normal)<q.minFacing {return reject;}
    let cross=r.cross(q.along,row.v);
    let det=r.dot(row.u,cross);
    let delta=r.sub(o,row.a);
    let a=r.dot(delta,cross)/det;
    let vec=r.cross(delta,row.u);
    let b=r.dot(q.along,vec)/det;
    let t=r.dot(row.v,vec)/det;
    if a< -1e-9f64 || b< -1e-9f64 || a+b>1f64+1e-9f64 || t<0f64 || t>limit {return reject;}
    return Ray{id:row.id,t:t,enter:alignment<0f64};
}
pub fn rays(q:Query,rows:List<Triangle>)->List<Ray> {
    let o=m.mad(q.seed,q.along,-(q.limit+q.tolerance));
    return sortRays(rows.map(fn(t)=>cast(q,o,t,q.limit+q.tolerance+q.limit)).filter(fn(hit)=>hit.t>=0f64));
}
fn event(first:Ray,mixed:Bool,q:Query)->Bool {
    return !mixed && m.abs(first.t-(q.limit+q.tolerance))<=q.limit+q.tolerance*0.1f64;
}
pub fn project(q:Query,rows:List<Triangle>,hits:List<Ray>)->Hit {
    if !q.directed {return foldl(rows,miss(),fn(t)=>fn(h)=>nearest(q,t,h));}
    if length(hits)==0 {return miss();}
    var first:Ray=hits.at_or(0,Ray{id:0,t: -1f64,enter:false});
    var mixed:Bool=false;
    var found:Bool=false;
    for hit in hits {
        if !found {
            if hit.t-first.t<=q.tolerance {
                if hit.enter!=first.enter {mixed=true;}
            } else {
                if event(first,mixed,q) {found=true;} else {first=hit; mixed=false;}
            }
        }
    }
    if !event(first,mixed,q) {return miss();}
    let envelope=q.limit+q.tolerance;
    let p=m.mad(m.mad(q.seed,q.along,-envelope),q.along,first.t);
    var best:Hit=miss();
    for row in rows {
        if first.id==row.id {
            let weights=mesh.closest(p,row.a,row.b,row.c,row.u,row.v).weights;
            best=Hit{id:first.id,p:p,weights:weights,distance:m.abs(first.t-envelope)};
        }
    }
    return best;
}
pub fn onSeam(p:r.Point,vs:List<r.Point>,edges:List<List<r.Point>>,triangles:List<Triangle>,tol:f64)->Bool {
    let cap=tol*8f64;
    var ignore:Bool=false;
    for t in triangles {
        if dist(p,mesh.closest(p,t.a,t.b,t.c,t.u,t.v).at)>cap {ignore=true;}
    }
    for v in vs {if dist(p,v)<=cap {ignore=true;}}
    for edge in edges {
        let a=at(edge,0);
        let d=r.sub(at(edge,1),a);
        let t=r.sat(r.dot(r.sub(p,a),d)/r.dot(d,d));
        if dist(p,m.mad(a,d,t))<=cap {ignore=true;}
    }
    return ignore;
}

// Signed samples cross the host boundary. Finite differences, candidate
// steps and the bracket schedule are evaluated in the same local frame.
pub fn unitVector(v:r.Point)->r.Point {return m.unit(v);}
pub fn vectorLength(v:r.Point)->f64 {return m.len(v);}
pub fn accept(n:r.Point,facing:r.Point,minFacing:f64)->Bool {
    return m.len(n)>0.99f64 && r.dot(n,facing)>=minFacing;
}
pub fn along(p:r.Point,axis:r.Point,t:f64)->r.Point {return m.mad(p,axis,t);}
pub fn sampleOffsets(p:r.Point,h:f64)->List<r.Point> {
    let x=r.point(h,0f64,0f64);
    let y=r.point(0f64,h,0f64);
    let z=r.point(0f64,0f64,h);
    return [r.add(p,x),r.sub(p,x),r.add(p,y),r.sub(p,y),r.add(p,z),r.sub(p,z)];
}
pub fn gradient(ds:List<f64>,factor:f64)->r.Point {
    return r.point((ds.at_or(0,0f64)-ds.at_or(1,0f64))/factor,
        (ds.at_or(2,0f64)-ds.at_or(3,0f64))/factor,(ds.at_or(4,0f64)-ds.at_or(5,0f64))/factor);
}
pub fn candidates(seed:r.Point,p:r.Point,g:r.Point,d:f64,limit:f64)->List<r.Point> {
    let size=r.dot(g,g);
    if size<1e-14f64 {return [];}
    var amount:f64= -d/size;
    var ps:Buffer<r.Point>=Buffer.empty();
    for i in 0..12 {
        let q=m.mad(p,g,amount);
        if dist(seed,q)<=limit {ps=ps.push(q);}
        amount=amount*0.5f64;
    }
    return ps.freeze();
}
pub fn distance(a:r.Point,b:r.Point)->f64 {return dist(a,b);}
pub fn sampleHeights(limit:f64,tol:f64)->List<f64> {
    let lo= -limit-tol;
    let step=tol+limit/48f64;
    let count=r.max(1f64,ceil((limit-lo)/step));
    return profile.indices(m.unsigned(count)+1).map(fn(i)=>lo+(limit-lo)*f64_from_u32(i)/count);
}
pub fn crossingSign(d:f64,tol:f64)->f64 {
    return if d>tol*0.05f64 {1f64} else {if d< -tol*0.05f64 {-1f64} else {0f64}};
}
pub fn midpoint(a:f64,b:f64)->f64 {return (a+b)/2f64;}
pub fn refinements(limit:f64,tol:f64)->f64 {
    let factor=(tol+limit/48f64)/tol;
    var bound:f64=512f64;
    var count:f64=12f64;
    for i in 0..48 {
        if bound<factor {bound=bound*2f64; count=count+1f64;}
    }
    return count;
}

// Binary space partitioning on attributed polygons. Source IDs refer to
// triangle records owned by the adapter. Each split carries barycentrics.
record Sample {p:r.Point,w:r.Point,}
record Poly {id:u32,n:r.Point,d:f64,flipped:Bool,points:List<Sample>,}
fn blank()->Poly {return Poly{id:0,n:r.zero(),d:0f64,flipped:false,points:[]};}
fn invertPoly(p:Poly)->Poly {
    let n=length(p.points);
    let z=Sample{p:r.zero(),w:r.zero()};
    return Poly{..p,n:r.scale(p.n,-1f64),d: -p.d,flipped:!p.flipped,
        points:profile.indices(n).map(fn(i)=>p.points.at_or(n-1-i,z))};
}
fn side(d:f64,tol:f64)->u32 {return if d>tol {1} else {if d< -tol {2} else {0}};}
fn fragment(p:Poly,ds:List<f64>,sides:List<u32>,excluded:u32)->Poly {
    let n=length(ds);
    let zero=Sample{p:r.zero(),w:r.zero()};
    var out:Buffer<Sample>=Buffer.empty();
    for i in profile.indices(n) {
        let j=if i+1==n {0} else {i+1};
        let a=p.points.at_or(i,zero);
        let b=p.points.at_or(j,zero);
        let sa=sides.at_or(i,0);
        let sb=sides.at_or(j,0);
        if sa!=excluded {out=out.push(a);}
        if sa*sb==2 {
            let u=ds.at_or(i,0f64);
            let t=u/(u-ds.at_or(j,0f64));
            out=out.push(Sample{p:m.lerp(a.p,b.p,t),w:m.lerp(a.w,b.w,t)});
        }
    }
    return Poly{..p,points:out.freeze()};
}
record Parts {front:List<Poly>,back:List<Poly>,flat:List<Poly>,}
fn split(plane:Poly,rows:List<Poly>,tol:f64,clip:Bool)->Parts {
    var front:Buffer<Poly>=Buffer.empty();
    var back:Buffer<Poly>=Buffer.empty();
    var flat:Buffer<Poly>=Buffer.empty();
    for p in rows {
        let ds=p.points.map(fn(v)=>r.dot(plane.n,v.p)-plane.d);
        let sides=ds.map(fn(d)=>side(d,tol));
        let pos=foldl(sides,false,fn(s)=>fn(ok)=>ok || s==1);
        let neg=foldl(sides,false,fn(s)=>fn(ok)=>ok || s==2);
        if pos && neg {
            front=front.push(fragment(p,ds,sides,2));
            back=back.push(fragment(p,ds,sides,1));
        } else {
            if !pos && !neg && !clip {flat=flat.push(p);}
            else {
                if pos || (!neg && r.dot(plane.n,p.n)>0f64) {front=front.push(p);}
                else {back=back.push(p);}
            }
        }
    }
    return Parts{front:front.freeze(),back:back.freeze(),flat:flat.freeze()};
}
record Branch {plane:Poly,polys:List<Poly>,front:u32,back:u32,}
record Tree {nodes:List<Branch>,size:u32,}
fn tree()->Tree {return Tree{nodes:[],size:0};}
fn emptyBranch()->Branch {return Branch{plane:blank(),polys:[],front:0,back:0};}
fn node(t:Tree,i:u32)->Branch {
    return t.nodes.at_or(i-1,emptyBranch());
}
fn invert(t:Tree)->Tree {
    var nodes:Buffer<Branch>=Buffer.empty();
    for i in profile.indices(t.size) {
        let b=node(t,i+1);
        var reversed:Buffer<Poly>=Buffer.empty();
        for poly in b.polys {reversed=reversed.push(invertPoly(poly));}
        let flipped=Branch{plane:invertPoly(b.plane),polys:reversed.freeze(),front:b.back,back:b.front};
        nodes=nodes.push(flipped);
    }
    return Tree{nodes:nodes.freeze(),size:t.size};
}
record Job {index:u32,depth:u32,rows:List<Poly>,}
record Walk {nodes:Buffer<Branch>,size:u32,stack:Buffer<Job>,top:u32,out:Buffer<Poly>,work:u32,error:u32,}
record Config {tol:f64,cap:u32,}
fn job(index:u32,depth:u32,rows:List<Poly>)->Job {return Job{index:index,depth:depth,rows:rows};}
fn branch(s:Walk,i:u32,depth:u32,rows:List<Poly>)->Walk {
    if length(rows)==0 {return s;}
    return Walk{..s,top:s.top+1,stack:s.stack.set(s.top,job(i,depth,rows))};
}
fn emitRows(s:Walk,rows:List<Poly>)->Walk {
    var out:Buffer<Poly>=s.out;
    for p in rows {out=out.push(p);}
    return Walk{..s,out:out};
}
fn attach(s:Walk,j:Job,b:Branch,parts:Parts)->Walk {
    let size=if s.size==0 {1} else {s.size};
    let f=if length(parts.front)>0 && b.front==0 {size+1} else {b.front};
    let n=if f>size {f} else {size};
    let k=if length(parts.back)>0 && b.back==0 {n+1} else {b.back};
    let entry=Branch{plane:b.plane,polys:b.polys.concat(parts.flat),front:f,back:k};
    var nodes:Buffer<Branch>=s.nodes;
    if s.size==0 {nodes=nodes.push(emptyBranch());}
    if f>size {nodes=nodes.push(emptyBranch());}
    if k>n {nodes=nodes.push(emptyBranch());}
    let next=Walk{..s,nodes:nodes.set(j.index-1,entry),size:if k>n {k} else {n}};
    let pending=branch(next,k,j.depth+1,parts.back);
    return branch(pending,f,j.depth+1,parts.front);
}
fn walkStep(s:Walk,c:Config,clip:Bool,t:Tree)->Walk {
    let j=s.stack.at_or(s.top-1,job(0,0,[]));
    let b=if j.index==0 {emptyBranch()} else {if clip {node(t,j.index)} else {s.nodes.at_or(j.index-1,emptyBranch())}};
    let rest=Walk{..s,top:s.top-1};
    if j.index==0 {return emitRows(rest,j.rows);}
    if j.depth>160 {return Walk{..rest,error:2};}
    let work=foldl(j.rows,s.work,fn(p)=>fn(w)=>w+length(p.points));
    if work>c.cap {return Walk{..rest,error:1};}
    let plane=if length(b.plane.points)==0 {j.rows.at_or(0,blank())} else {b.plane};
    let parts=split(plane,j.rows,c.tol,clip);
    let next=Walk{..rest,work:work};
    if !clip {return attach(next,j,Branch{..b,plane:plane},parts);}
    let pending=if b.back==0 {next} else {branch(next,b.back,j.depth+1,parts.back)};
    return branch(pending,b.front,j.depth+1,parts.front);
}
fn walk(t:Tree,rows:List<Poly>,w:u32,c:Config,clip:Bool)->Walk {
    let initial=Walk{nodes:buffer(if clip {[]} else {t.nodes}),size:t.size,stack:buffer_fill(164,job(0,0,[])),top:0,out:Buffer.empty(),work:w,error:0};
    let seed=branch(initial,if clip && t.size==0 {0} else {1},0,rows);
    return repeat_until(c.cap+2,seed,fn(s)=>s.top==0 || s.error!=0,fn(i)=>fn(s)=>walkStep(s,c,clip,t));
}
record Solid {a:Tree,b:Tree,work:u32,error:u32,}
fn trim(s:Solid,left:Bool,c:Config)->Solid {
    if s.error!=0 {return s;}
    let target=if left {s.a} else {s.b};
    let cutter=if left {s.b} else {s.a};
    var work:u32=s.work;
    var error:u32=0;
    var nodes:Buffer<Branch>=buffer(target.nodes);
    for i in profile.indices(target.size) {
        if error==0 {
            let b=node(target,i+1);
            let result=walk(cutter,b.polys,work,c,true);
            nodes=nodes.set(i,Branch{..b,polys:result.out.freeze()});
            error=result.error;
            work=result.work;
        }
    }
    let updated=Tree{..target,nodes:nodes.freeze()};
    return Solid{a:if left {updated} else {s.a},b:if left {s.b} else {updated},work:work,error:error};
}
fn gather(t:Tree)->List<Poly> {
    var stack:Buffer<u32>=buffer_fill(164,1);
    var top:u32=1;
    var out:Buffer<Poly>=Buffer.empty();
    for i in profile.indices(t.size) {
        top=top-1;
        let b=node(t,stack.at_or(top,0));
        for p in b.polys {out=out.push(p);}
        if b.back!=0 {stack=stack.set(top,b.back); top=top+1;}
        if b.front!=0 {stack=stack.set(top,b.front); top=top+1;}
    }
    return out.freeze();
}
fn cut(s:Solid,op:u32,c:Config)->Solid {
    if op==2 {
        let first=trim(Solid{..s,a:invert(s.a)},false,c);
        return trim(trim(Solid{..first,b:invert(first.b)},true,c),false,c);
    }
    let start=if op==1 {Solid{..s,a:invert(s.a)}} else {s};
    let first=trim(trim(start,true,c),false,c);
    let second=trim(Solid{..first,b:invert(first.b)},false,c);
    return Solid{..second,b:invert(second.b)};
}
record Solution {rows:List<Poly>,work:u32,error:u32,}
fn solveBsp(a:List<Poly>,b:List<Poly>,op:u32,c:Config,overlap:Bool)->Solution {
    if !overlap {return Solution{rows:if op==0 {a.concat(b)} else {if op==1 {a} else {[]}},work:0,error:0};}
    let lhs=walk(tree(),a,0,c,false);
    if lhs.error!=0 {return Solution{rows:[],work:lhs.work,error:lhs.error};}
    let rhs=walk(tree(),b,lhs.work,c,false);
    if rhs.error!=0 {return Solution{rows:[],work:rhs.work,error:rhs.error};}
    let state=cut(Solid{a:Tree{nodes:lhs.nodes.freeze(),size:lhs.size},b:Tree{nodes:rhs.nodes.freeze(),size:rhs.size},error:0,work:rhs.work},op,c);
    if state.error!=0 {return Solution{rows:[],work:state.work,error:state.error};}
    let done=walk(state.a,gather(state.b),state.work,c,false);
    if done.error!=0 {return Solution{rows:[],work:done.work,error:done.error};}
    let final=Tree{nodes:done.nodes.freeze(),size:done.size};
    return Solution{rows:gather(if op==0 {final} else {invert(final)}),work:done.work,error:0};
}

pub fn signedVolume(ps:List<Triangle>,origin:r.Point)->f64 {
    return foldl(ps,0f64,fn(t)=>fn(v)=>v+r.dot(r.sub(t.a,origin),r.cross(r.sub(t.b,origin),r.sub(t.c,origin)))/6f64);
}
pub fn poly(t:Triangle,slot:u32)->Poly {
    return Poly{id:slot,n:t.normal,d:r.dot(t.a,t.normal),flipped:false,points:[
        Sample{p:t.a,w:r.point(1f64,0f64,0f64)},Sample{p:t.b,w:r.point(0f64,1f64,0f64)},
        Sample{p:t.c,w:r.point(0f64,0f64,1f64)}]};
}
pub fn weldCells(p:r.Point,eps:f64)->List<r.Point> {
    let a=r.point(floor(p.x/eps),floor(p.y/eps),floor(p.z/eps));
    let offsets=[-1f64,0f64,1f64];
    var cells:Buffer<r.Point>=Buffer.empty();
    for z in offsets {for y in offsets {for x in offsets {cells=cells.push(r.add(a,r.point(x,y,z)));}}}
    return cells.freeze();
}
record WeldPoint {p:r.Point,id:u32,}
pub fn weldPoint(p:r.Point,epsilon:f64,candidates:List<WeldPoint>,cap:u32)->u32 {
    return foldl(candidates,cap,fn(row)=>fn(best)=>if row.id<best && dist(row.p,p)<=epsilon {row.id} else {best});
}
pub fn cleanPolygon(ring:List<WeldPoint>,axis:r.Point,eps:f64)->List<u32> {
    let n=length(ring);
    let z=WeldPoint{p:r.zero(),id:0};
    let ids=profile.indices(n).filter(fn(i)=>ring.at_or(i,z).id!=ring.at_or(if i==0 {n-1} else {i-1},z).id);
    if length(ids)<3 {return [];}
    let origin=ring.at_or(ids.at_or(0,0),z).p;
    let points=ids.map(fn(i)=>r.sub(ring.at_or(i,z).p,origin));
    var area:f64=0f64;
    var unique:Bool=true;
    var seen:Map<u32,Bool>=Map.empty();
    var i:u32=0;
    for id in ids {
        let key=ring.at_or(id,z).id;
        if seen.get_or(key,false) {unique=false;}
        seen=seen.set(key,true);
        let j=if i+1==length(ids) {0} else {i+1};
        area=area+r.dot(axis,r.cross(at(points,i),at(points,j)));
        i=i+1;
    }
    return if unique && area>eps*eps {ids} else {[]};
}
fn edgeParameter(p:r.Point,a:r.Point,d:r.Point,len:f64)->f64 {
    return r.dot(r.sub(p,a),d)/(len*len);
}
pub fn stitch(p:r.Point,a:r.Point,b:r.Point,eps:f64)->f64 {
    let d=r.sub(b,a);
    let len=m.len(d);
    let t=edgeParameter(p,a,d,len);
    return if t>eps/len && t<1f64-eps/len && dist(p,m.mad(a,d,t))<=eps {t} else {-1f64};
}
pub fn corresponds(ends:List<r.Point>,a:r.Point,b:r.Point,eps:f64)->Bool {
    let d=r.sub(b,a);
    let len=m.len(d);
    if len<=eps {return false;}
    var ok:Bool=true;
    for p in ends {
        let t=edgeParameter(p,a,d,len);
        ok=ok && t>= -eps/len && t<=1f64+eps/len && dist(p,m.mad(a,d,t))<=eps;
    }
    return ok;
}

// Supporting planes, chart coordinates and clipping for authored bevels.
record UV {x:f64,y:f64,}
fn unit(p:r.Point)->r.Point {
    let len=m.len(p);
    return if len>0f64 {r.scale(p,1f64/len)} else {r.zero()};
}
pub fn planar(ps:List<r.Point>,normal:r.Point,eps:f64)->Bool {
    let origin=at(ps,0);
    return foldl(ps,true,fn(p)=>fn(ok)=>ok && m.abs(r.dot(normal,r.sub(p,origin)))<=eps*4f64);
}
pub fn parallel(a:r.Point,b:r.Point,axis:r.Point)->Bool {
    let d=r.sub(b,a);
    return m.abs(r.dot(d,axis))>=0.99999f64*m.len(d);
}
fn section(ia:r.Point,ib:r.Point,width:f64,count:u32,custom:List<UV>)->List<r.Point> {
    let a=r.scale(ia,width);
    let b=r.scale(ib,width);
    if count==1 {return [a,b];}
    if length(custom)>0 {return custom.map(fn(p)=>r.add(r.scale(a,p.x),r.scale(b,p.y)));}
    let cosine=r.dot(ia,ib);
    let center=r.scale(r.add(a,b),1f64/(1f64+cosine));
    let angle=numeric.acos(m.clamp(-cosine,-1f64,1f64));
    let sine=numeric.sin(angle);
    let ra=r.sub(a,center);
    let rb=r.sub(b,center);
    var arc:Buffer<r.Point>=buffer([a]);
    for i in profile.indices(count-1) {
        let t=f64_from_u32(i+1)/f64_from_u32(count);
        let l=r.scale(ra,numeric.sin(angle*(1f64-t))/sine);
        let h=r.scale(rb,numeric.sin(angle*t)/sine);
        arc=arc.push(r.add(center,r.add(l,h)));
    }
    return arc.push(b).freeze();
}
record Plane {normal:r.Point,origin:r.Point,start:r.Point,direction:r.Point,size:f64,run:f64,first:Bool,}
record Hinge {origin:r.Point,axis:r.Point,len:f64,total:f64,planes:List<Plane>,error:u32,}
pub fn hinge(origin:r.Point,end:r.Point,na:r.Point,nb:r.Point,width:f64,count:u32,custom:List<UV>,eps:f64)->Hinge {
    let axis=unit(r.sub(end,origin));
    let ia=r.cross(na,axis);
    let ib=r.cross(axis,nb);
    let edge=Hinge{origin:origin,axis:axis,len:dist(origin,end),total:0f64,planes:[],error:1};
    if r.dot(na,ib)>= -1e-6f64 || r.dot(nb,ia)>= -1e-6f64 {return edge;}
    let ps=section(ia,ib,width,count,custom);
    var planes:Buffer<Plane>=Buffer.empty();
    var run:f64=0f64;
    var error:u32=0;
    for i in profile.indices(count) {
        let a=at(ps,i);
        let step=r.sub(at(ps,i+1),a);
        let direction=unit(step);
        let raw=unit(r.cross(direction,axis));
        let normal=if r.dot(raw,a)>0f64 {r.scale(raw,-1f64)} else {raw};
        if foldl(ps,false,fn(p)=>fn(hit)=>hit || r.dot(normal,r.sub(p,a))>eps) {error=2;}
        planes=planes.push(Plane{normal:normal,origin:r.add(origin,a),start:a,direction:direction,
            size:m.len(step),run:run,first:i*2<count});
        run=run+m.len(step);
    }
    return Hinge{..edge,total:run,planes:planes.freeze(),error:error};
}
pub fn bevelUV(edge:Hinge,plane:Plane,p:r.Point)->UV {
    let local=r.sub(p,edge.origin);
    let t=r.sat(r.dot(r.sub(local,plane.start),plane.direction)/plane.size);
    return UV{x:r.sat(r.dot(local,edge.axis)/edge.len),y:r.sat((plane.run+plane.size*t)/edge.total)};
}
record Join {origin:r.Point,normal:r.Point,radius:f64,found:Bool,}
pub fn joinPlane(p:r.Point,normals:List<r.Point>,widths:List<f64>,ps:List<r.Point>)->Join {
    let normal=unit(foldl(normals,r.zero(),fn(n)=>fn(v)=>r.add(v,n)));
    let radius=3f64*foldl(widths,0f64,fn(w)=>fn(v)=>r.max(v,w));
    let trim=foldl(widths,widths.at_or(0,0f64),fn(w)=>fn(v)=>r.min(v,w))*0.22f64;
    let nearby=ps.filter(fn(q)=>dist(q,p)<=radius);
    let depth=foldl(nearby,radius*2f64,fn(q)=>fn(v)=>r.min(v,r.dot(normal,r.sub(p,q))));
    return Join{origin:m.mad(p,normal,-(depth+trim)),normal:normal,radius:radius,found:length(nearby)>0};
}
pub fn joinUV(chart:Join,p:r.Point)->UV {
    let right=m.perp(chart.normal);
    let d=r.sub(p,chart.origin);
    return UV{x:r.sat(0.5f64+0.5f64*r.dot(d,right)/chart.radius),
        y:r.sat(0.5f64+0.5f64*r.dot(d,r.cross(chart.normal,right))/chart.radius)};
}
pub fn signedOffsets(origin:r.Point,n:r.Point,ps:List<r.Point>,eps:f64)->List<f64> {
    let ds=ps.map(fn(p)=>r.dot(n,r.sub(p,origin)));
    return ds.map(fn(d)=>if m.abs(d)<=eps {0f64} else {d});
}
record Cut {i:u32,j:u32,t:f64,}
record Clipped {cuts:List<Cut>,split:Bool,}
fn next(i:u32,n:u32)->u32 {return if i+1==n {0} else {i+1};}
pub fn clipRing(ds:List<f64>)->Clipped {
    var cuts:Buffer<Cut>=Buffer.empty();
    var crossings:u32=0;
    for i in profile.indices(length(ds)) {
        let j=next(i,length(ds));
        let a=ds.at_or(i,0f64);
        let b=ds.at_or(j,0f64);
        if a<=0f64 {cuts=cuts.push(Cut{i:i,j:i,t:0f64});}
        if a*b<0f64 {cuts=cuts.push(Cut{i:i,j:j,t:a/(a-b)});}
        if (a>0f64)!=(b>0f64) {crossings=crossings+1;}
    }
    return Clipped{cuts:cuts.freeze(),split:crossings>2};
}
pub fn loopOrder(links:List<List<u32>>,n:u32)->List<u32> {
    if n!=length(links) || n<3 {return [];}
    var outgoing:Buffer<u32>=buffer_fill(n,n);
    for edge in links {outgoing=outgoing.set(edge.at_or(0,0),edge.at_or(1,0));}
    var current:u32=0;
    var order:Buffer<u32>=Buffer.empty();
    for i in profile.indices(n) {
        order=order.push(current);
        let following=outgoing.at_or(current,n);
        if current<n {outgoing=outgoing.set(current,n);}
        current=following;
    }
    return if current==0 {order.freeze()} else {[]};
}
record Ancestry {id:u32,weight:f64,}
pub fn blendAncestry(a:List<Ancestry>,b:List<Ancestry>,t:f64,n:u32)->List<Ancestry> {
    var sums:Buffer<f64>=buffer_fill(n,0f64);
    for item in a {sums=sums.set(item.id,(1f64-t)*item.weight);}
    for item in b {
        let old=sums.at_or(item.id,0f64);
        sums=sums.set(item.id,old+t*item.weight);
    }
    return sums.freeze().map_indexed(fn(i)=>fn(w)=>Ancestry{id:i,weight:w}).filter(fn(row)=>row.weight>0f64);
}

record Chart {uv:List<UV>,ps:List<r.Point>,}
record Affine {a:UV,b:UV,u:r.Point,v:r.Point,det:f64,}
fn uv(ps:List<UV>,i:u32)->UV {return ps.at_or(i,UV{x:0f64,y:0f64});}
fn delta(a:UV,b:UV)->UV {return UV{x:a.x-b.x,y:a.y-b.y};}
fn det(a:UV,b:UV)->f64 {return a.x*b.y-a.y*b.x;}
fn basis(chart:Chart,tol:f64)->Affine {
    let o=at(chart.ps,0);
    let p=uv(chart.uv,0);
    var result:Affine=Affine{a:p,b:p,u:o,v:o,det:0f64};
    for i in profile.indices(length(chart.uv)) {
        if i>0 && result.det==0f64 {
            let a=delta(uv(chart.uv,i),p);
            let u=r.sub(at(chart.ps,i),o);
            for j in profile.indices(length(chart.uv)) {
                if j>i && result.det==0f64 {
                    let b=delta(uv(chart.uv,j),p);
                    let v=r.sub(at(chart.ps,j),o);
                    let d=det(a,b);
                    if m.abs(d)>1e-8f64*1e-8f64 && m.len(r.cross(u,v))>tol*tol {
                        result=Affine{a:a,b:b,u:u,v:v,det:d};
                    }
                }
            }
        }
    }
    return result;
}
fn mapped(c:Chart,f:Affine,p:UV)->r.Point {
    let d=delta(p,uv(c.uv,0));
    return m.mad(m.mad(at(c.ps,0),f.u,det(d,f.b)/f.det),f.v,det(f.a,d)/f.det);
}
fn affine(c:Chart,f:Affine,tol:f64)->Bool {
    if f.det==0f64 {return false;}
    return foldl(profile.indices(length(c.uv)),true,fn(i)=>fn(ok)=>
        ok && dist(mapped(c,f,uv(c.uv,i)),at(c.ps,i))<=tol*4f64);
}
fn inside(ps:List<UV>,p:UV)->Bool {
    var odd:Bool=false;
    var edge:Bool=false;
    for i in profile.indices(length(ps)) {
        let a=uv(ps,i);
        let b=uv(ps,next(i,length(ps)));
        if m.abs(det(delta(b,a),delta(p,a)))<=1e-8f64 &&
            p.x>=r.min(a.x,b.x)-1e-8f64 && p.x<=r.max(a.x,b.x)+1e-8f64 &&
            p.y>=r.min(a.y,b.y)-1e-8f64 && p.y<=r.max(a.y,b.y)+1e-8f64 {edge=true;}
        if (a.y>p.y)!=(b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x {odd=!odd;}
    }
    return edge || odd;
}
record Interval {lo:f64,hi:f64,}
fn interval(a:f64,b:f64,lo:f64,hi:f64)->Interval {
    let d=b-a;
    if m.abs(d)<1e-8f64 {
        return Interval{lo:if a<lo+1e-8f64 || a>hi-1e-8f64 {2f64} else {0f64},hi:1f64};
    }
    let p=(lo+1e-8f64-a)/d;
    let q=(hi-1e-8f64-a)/d;
    return Interval{lo:r.max(0f64,r.min(p,q)),hi:r.min(1f64,r.max(p,q))};
}
fn fits(ps:List<UV>,tests:List<UV>,lo:UV,hi:UV)->Bool {
    var ok:Bool=foldl(tests,true,fn(p)=>fn(yes)=>yes && inside(ps,p));
    for i in profile.indices(length(ps)) {
        let a=uv(ps,i);
        let b=uv(ps,next(i,length(ps)));
        let x=interval(a.x,b.x,lo.x,hi.x);
        let y=interval(a.y,b.y,lo.y,hi.y);
        if r.max(x.lo,y.lo)<=r.min(x.hi,y.hi) {ok=false;}
    }
    return ok;
}
pub fn paintCheck(a:Chart,b:Chart,lo:UV,hi:UV,same:Bool,tol:f64)->u32 {
    let before=basis(a,tol);
    let after=basis(b,tol);
    if !affine(a,before,tol) || !affine(b,after,tol) {return 1;}
    let tests=[lo,UV{x:hi.x,y:lo.y},hi,UV{x:lo.x,y:hi.y}];
    if !fits(a.uv,tests,lo,hi) {return 2;}
    if !fits(b.uv,tests,lo,hi) {return 3;}
    if !same || foldl(tests,false,fn(p)=>fn(hit)=>hit || dist(mapped(a,before,p),mapped(b,after,p))>tol*4f64) {return 4;}
    return 0;
}

record Pivot {center:r.Point,bounds:spatial.Box,}
pub fn pivotCenter(ps:List<r.Point>,bounds:Bool)->Pivot {
    let box=spatial.boxOf(ps);
    let mid=if bounds {m.lerp(box.min,box.max,0.5f64)} else {
        r.scale(foldl(ps,r.zero(),fn(p)=>fn(v)=>r.add(v,p)),1f64/f64_from_u32(length(ps)))};
    return Pivot{center:mid,bounds:box};
}
pub fn pivotPoint(matrix:r.Matrix,offset:r.Point,local:r.Point)->r.Point {
    return r.add(r.apply(matrix,local),offset);
}
pub fn pivotChanged(a:r.Point,b:r.Point)->Bool {return a.x!=b.x || a.y!=b.y || a.z!=b.z;}

// Pivots and component edits share the scene hierarchy's affine convention.
// Use compensated quaternion length so the resulting revision is repeatable.
fn factors(v:r.Point,s:r.Point)->r.Point {return r.point(v.x*s.x,v.y*s.y,v.z*s.z);}
pub fn frameMatrix(q:List<f64>,scale:r.Point)->r.Matrix {
    let size=numeric.hypot_all(q);
    let x=q.at_or(0,0f64)/size;
    let y=q.at_or(1,0f64)/size;
    let z=q.at_or(2,0f64)/size;
    let w=q.at_or(3,1f64)/size;
    return r.axes(
        factors(r.point(1f64-2f64*(y*y+z*z),2f64*(x*y-z*w),2f64*(x*z+y*w)),scale),
        factors(r.point(2f64*(x*y+z*w),1f64-2f64*(x*x+z*z),2f64*(y*z-x*w)),scale),
        factors(r.point(2f64*(x*z-y*w),2f64*(y*z+x*w),1f64-2f64*(x*x+y*y)),scale));
}
pub fn frameValid(a:r.Matrix)->Bool {
    let size=r.max(m.largest(a.x),r.max(m.largest(a.y),m.largest(a.z)));
    if size==0f64 {return false;}
    return m.abs(m.det(r.axes(m.divide(a.x,size),m.divide(a.y,size),m.divide(a.z,size))))>1e-12f64;
}
pub fn determinant(a:r.Matrix)->f64 {return m.det(a);}
pub fn inverseFrame(a:r.Matrix,p:r.Point)->r.Transform {
    let inv=m.inv(a);
    return r.Transform{axes:inv,offset:r.scale(r.apply(inv,p),-1f64)};
}
record PivotChange {local:r.Point,world:r.Point,changed:Bool,}
pub fn resolvePivot(frame:r.Transform,inv:r.Transform,p:r.Point,world:Bool,previous:r.Point,had:Bool)->PivotChange {
    let local=if world {r.place(inv,p)} else {p};
    return PivotChange{local:local,world:r.place(frame,local),changed:!had || pivotChanged(previous,local)};
}
pub fn edgeAnchor(a:r.Point,b:r.Point,t:f64,reverse:Bool)->r.Point {
    return if reverse {m.lerp(b,a,t)} else {m.lerp(a,b,t)};
}

// Connected falloff uses a multi-source shortest path in world distance.
// Slots are assigned in authored ID order, also the heap's secondary key.
record Connection {a:u32,b:u32,selected:Bool,boundary:Bool,}
record Graph {edges:List<Connection>,adjacent:List<List<u32>>,selected:List<Bool>,world:List<r.Point>,}
fn other(e:Connection,i:u32)->u32 {return if e.a==i {e.b} else {e.a};}
fn edge(g:Graph,i:u32)->Connection {
    return g.edges.at_or(i,Connection{a:0,b:0,selected:false,boundary:false});
}
fn pinned(g:Graph,id:u32,vertices:Bool,edges:Bool)->Bool {
    var degree:u32=0;
    var fixed:Bool=false;
    for i in g.adjacent.at_or(id,[]) {
        let e=edge(g,i);
        if e.selected {degree=degree+1;}
        if e.boundary || (vertices && g.selected.at_or(id,false) && !g.selected.at_or(other(e,id),false)) {fixed=true;}
    }
    return fixed || (edges && degree>0 && degree!=2);
}
record Path {id:u32,d:f64,}
record Heap {items:Buffer<Path>,size:u32,}
fn before(a:Path,b:Path)->Bool {return a.d<b.d || (a.d==b.d && a.id<b.id);}
fn pushHeap(h:Heap,item:Path)->Heap {
    var items:Buffer<Path>=h.items.push(item);
    var pos:u32=h.size;
    var active:Bool=true;
    for i in 0..32 {
        if active && pos>0 {
            let parent=wrapping_shr(pos-1,1);
            let old=items.at_or(parent,item);
            if before(item,old) {items=items.set(pos,old); pos=parent;} else {active=false;}
        }
    }
    return Heap{items:items.set(pos,item),size:h.size+1};
}
fn popHeap(h:Heap)->Heap {
    let n=h.size-1;
    let last=h.items.at_or(n,Path{id:0,d:0f64});
    var items:Buffer<Path>=h.items;
    var pos:u32=0;
    var active:Bool=true;
    for i in 0..32 {
        let left=pos*2+1;
        if active && left<n {
            let a=items.at_or(left,last);
            let b=items.at_or(left+1,last);
            let right=left+1<n && before(b,a);
            let child=if right {b} else {a};
            if before(child,last) {
                items=items.set(pos,child);
                pos=if right {left+1} else {left};
            } else {active=false;}
        }
    }
    return Heap{items:items.set(pos,last),size:n};
}
record Paths {heap:Heap,ds:Buffer<f64>,}
fn relax(g:Graph,fixed:List<Bool>,s:Paths,radius:f64)->Paths {
    let path=s.heap.items.at_or(0,Path{id:0,d:0f64});
    var heap:Heap=popHeap(s.heap);
    var ds:Buffer<f64>=s.ds;
    if path.d==ds.at_or(path.id,radius) {
        let p=at(g.world,path.id);
        for i in g.adjacent.at_or(path.id,[]) {
            let id=other(edge(g,i),path.id);
            let candidate=path.d+dist(p,at(g.world,id));
            if !fixed.at_or(id,true) && candidate<ds.at_or(id,radius) {
                ds=ds.set(id,candidate);
                heap=pushHeap(heap,Path{id:id,d:candidate});
            }
        }
    }
    return Paths{heap:heap,ds:ds};
}
fn falloff(g:Graph,fixed:List<Bool>,radius:f64)->List<f64> {
    let n=length(g.world);
    var ds:Buffer<f64>=buffer_fill(n,radius);
    var heap:Heap=Heap{items:Buffer.empty(),size:0};
    for i in profile.indices(n) {
        if g.selected.at_or(i,false) && !fixed.at_or(i,true) {
            ds=ds.set(i,0f64);
            heap=pushHeap(heap,Path{id:i,d:0f64});
        }
    }
    let result=repeat_until(n+2*length(g.edges),Paths{heap:heap,ds:ds},
        fn(s)=>s.heap.size==0,fn(i)=>fn(s)=>relax(g,fixed,s,radius));
    return result.ds.freeze();
}
fn decay(t:f64,curve:u32)->f64 {
    if curve==0 {return t;}
    return if curve==1 {t*t*(3f64-2f64*t)} else {t*t};
}
record Influence {fixed:List<Bool>,weights:List<f64>,measured:List<u32>,}
pub fn influence(g:Graph,held:List<Bool>,vertices:Bool,edges:Bool,radius:f64,curve:u32)->Influence {
    let ids=profile.indices(length(g.world));
    let fixed=ids.map(fn(i)=>held.at_or(i,false) || pinned(g,i,vertices,edges));
    let measured=ids.filter(fn(i)=>g.selected.at_or(i,false) && !fixed.at_or(i,false));
    let weights=if radius==0f64 {
        ids.map(fn(i)=>if g.selected.at_or(i,false) && !fixed.at_or(i,false) {1f64} else {0f64})
    } else {falloff(g,fixed,radius).map(fn(d)=>decay(1f64-d/radius,curve))};
    return Influence{fixed:fixed,weights:weights,measured:measured};
}

record SurfaceAxes {axes:r.Matrix,error:u32,}
pub fn surfaceAxes(world:List<r.Point>,faces:List<List<u32>>,normal:r.Point,tangent:r.Point,supplied:Bool)->SurfaceAxes {
    var sum:r.Point=normal;
    for face in faces {
        let origin=at(world,face.at_or(0,0));
        for i in profile.indices(length(face)-2) {
            let a=r.sub(at(world,face.at_or(i+1,0)),origin);
            let b=r.sub(at(world,face.at_or(i+2,0)),origin);
            sum=r.add(sum,r.cross(a,b));
        }
    }
    if m.len(sum)==0f64 {return SurfaceAxes{axes:r.identity(),error:1};}
    let n=if supplied {normal} else {unit(sum)};
    let fallback=if m.abs(n.x)<0.9f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    let guide=if m.len(tangent)>0f64 {tangent} else {fallback};
    let plane=m.mad(guide,n,-r.dot(guide,n));
    let x=unit(plane);
    return SurfaceAxes{axes:r.axes(x,r.cross(n,x),n),error:if m.len(plane)<1e-8f64 {2} else {0}};
}
pub fn placeAll(frame:r.Transform,ps:List<r.Point>)->List<r.Point> {return ps.map(fn(p)=>r.place(frame,p));}
pub fn worldAxes(frame:r.Transform,basis:r.Matrix,local:Bool)->r.Matrix {
    return if local {r.transpose(frame.axes)} else {basis};
}
record Extent {near:f64,center:f64,far:f64,}
pub fn extent(ps:List<r.Point>,origin:r.Point,normal:r.Point)->Extent {
    let ds=ps.map(fn(p)=>r.dot(r.sub(p,origin),normal));
    let lo=foldl(ds,ds.at_or(0,0f64),fn(d)=>fn(v)=>r.min(d,v));
    let hi=foldl(ds,ds.at_or(0,0f64),fn(d)=>fn(v)=>r.max(d,v));
    return Extent{near:hi,center:lo*0.5f64+hi*0.5f64,far:lo};
}
pub fn pointError(ps:List<r.Point>,target:r.Point)->f64 {
    return foldl(ps,0f64,fn(p)=>fn(v)=>r.max(v,dist(p,target)));
}
record Move {kind:u32,vector:r.Point,amount:f64,origin:r.Point,reverse:Bool,}
record Basis {frame:r.Transform,inv:r.Transform,axes:r.Matrix,pivot:r.Point,local:Bool,}
fn reflect(p:r.Point,n:r.Point)->r.Point {return r.scale(n,-2f64*r.dot(p,n));}
fn change(v:r.Point,op:Move,w:f64)->r.Point {
    if op.kind==0 {return r.scale(op.vector,w);}
    if op.kind==1 {return r.sub(r.apply(m.rot(op.vector,op.amount*(3.141592653589793f64/180f64)*w),v),v);}
    if op.kind==2 {return r.scale(factors(v,r.sub(op.vector,r.point(1f64,1f64,1f64))),w);}
    return reflect(v,op.vector);
}
fn relative(b:Basis,p:r.Point)->r.Point {
    let d=r.sub(p,b.pivot);
    return if b.local {d} else {r.apply(b.axes,r.apply(b.frame.axes,d))};
}
fn moved(b:Basis,op:Move,p:r.Point,w:f64)->r.Point {
    if op.kind==6 {return if w==1f64 {op.vector} else {m.lerp(p,op.vector,w)};}
    if op.kind==4 || op.kind==5 {
        let amount=if op.kind==4 {op.amount} else {-r.dot(r.sub(r.place(b.frame,p),op.origin),op.vector)};
        return m.mad(p,r.apply(b.inv.axes,op.vector),amount*w);
    }
    let delta=change(relative(b,p),op,w);
    return r.add(p,if b.local {delta} else {r.apply(b.inv.axes,r.apply(r.transpose(b.axes),delta))});
}
pub fn anchors(b:Basis,op:Move,ps:List<r.Point>)->List<r.Point> {
    return ps.map(fn(p)=>r.place(b.frame,moved(b,op,p,1f64)));
}
pub fn mirrorNormal(b:Basis,op:Move,p:r.Point)->r.Point {
    let n=if b.local {p} else {r.apply(r.multiply(b.axes,r.transpose(b.inv.axes)),p)};
    let q=r.add(n,reflect(n,op.vector));
    let oriented=if op.reverse {q} else {r.scale(q,-1f64)};
    return if b.local {oriented} else {r.apply(r.multiply(r.transpose(b.frame.axes),r.transpose(b.axes)),oriented)};
}
fn onPlane(b:Basis,n:r.Point,p:r.Point)->Bool {
    let d=relative(b,p);
    return m.abs(r.dot(d,n))<=32f64*2.220446049250313e-16f64*m.len(d);
}
fn collapsed(ps:List<r.Point>)->Bool {
    let spans=ps.map(fn(p)=>r.sub(p,at(ps,0)));
    let longest=foldl(spans,r.zero(),fn(p)=>fn(v)=>if m.len(v)>=m.len(p) {v} else {p});
    let size=m.len(longest);
    return size==0f64 || foldl(spans,true,fn(v)=>fn(ok)=>ok && m.len(r.cross(longest,v))<=size*size*1e-10f64);
}
record ChangeSet {after:List<r.Point>,changed:List<u32>,flags:List<u32>,}
fn flag(ring:List<u32>,moved:List<Bool>,active:List<Bool>,covered:List<Bool>,ps:List<r.Point>,kind:u32)->u32 {
    let any=foldl(ring,false,fn(i)=>fn(ok)=>ok || moved.at_or(i,false));
    if kind==3 {
        if !foldl(ring,false,fn(i)=>fn(ok)=>ok || active.at_or(i,false)) {return 0;}
        if foldl(ring,true,fn(i)=>fn(ok)=>ok && covered.at_or(i,false)) {return 1;}
        return if any {2} else {0};
    }
    if any && kind>=5 && collapsed(ring.map(fn(i)=>at(ps,i))) {return 3;}
    return 0;
}
pub fn transform(b:Basis,op:Move,ps:List<r.Point>,weights:List<f64>,selection:List<Bool>,
    faces:List<List<u32>>,snap:r.Point,snapped:Bool)->ChangeSet {
    let shift=r.apply(b.inv.axes,snap);
    let active=weights.map(fn(w)=>w>0f64);
    let covered=ps.map_indexed(fn(i)=>fn(p)=>active.at_or(i,false) ||
        (op.kind==3 && selection.at_or(i,false) && onPlane(b,op.vector,p)));
    let ends=ps.map_indexed(fn(i)=>fn(p)=>if active.at_or(i,false) {moved(b,op,p,weights.at_or(i,0f64))} else {p});
    let after=if snapped {ends.map_indexed(fn(i)=>fn(p)=>m.mad(p,shift,weights.at_or(i,0f64)))} else {ends};
    let movedMask=ps.map_indexed(fn(i)=>fn(p)=>pivotChanged(p,at(after,i)));
    let changed=profile.indices(length(ps)).filter(fn(i)=>movedMask.at_or(i,false));
    let flags=faces.map(fn(ring)=>flag(ring,movedMask,active,covered,after,op.kind));
    return ChangeSet{after:after,changed:changed,flags:flags};
}

pub fn snapPlane(p:r.Point,o:r.Point,n:r.Point)->r.Point {return m.mad(p,n,-r.dot(r.sub(p,o),n));}
record SnapEdge {p:r.Point,t:f64,}
pub fn snapEdge(p:r.Point,a:r.Point,b:r.Point,at:f64)->SnapEdge {
    if at>=0f64 {return SnapEdge{p:m.lerp(a,b,at),t:at};}
    let d=r.sub(b,a);
    let dd=r.dot(d,d);
    let t=r.sat(r.dot(r.sub(p,a),d)/(if dd==0f64 {1f64} else {dd}));
    return SnapEdge{p:m.mad(a,d,t),t:t};
}
record Endpoints {ok:Bool,p:r.Point,reverse:Bool,residual:f64,distance:f64,}
fn tryEnds(src:List<r.Point>,p:r.Point,a:r.Point,b:r.Point,reverse:Bool)->Endpoints {
    let center=r.scale(r.add(a,b),0.5f64);
    let delta=r.sub(center,p);
    let u=at(src,0);
    let v=at(src,1);
    let residual=r.max(dist(r.add(u,delta),a),dist(r.add(v,delta),b));
    let size=r.max(r.max(m.largest(a),m.largest(b)),r.max(m.largest(u),m.largest(v)));
    return Endpoints{ok:residual<=1e-8f64+16f64*2.220446049250313e-16f64*size,
        p:center,reverse:reverse,residual:residual,distance:m.len(delta)};
}
pub fn snapEndpoints(src:List<r.Point>,p:r.Point,a:r.Point,b:r.Point,allow:Bool)->Endpoints {
    let first=tryEnds(src,p,a,b,false);
    let second=tryEnds(src,p,b,a,true);
    return if allow && second.ok && (!first.ok || second.distance<first.distance) {second} else {first};
}
pub fn snapFace(p:r.Point,triangles:List<List<r.Point>>)->Hit {
    var best:Hit=miss();
    var i:u32=0;
    for ps in triangles {
        let a=at(ps,0);
        let b=at(ps,1);
        let c=at(ps,2);
        let hit=mesh.closest(p,a,b,c,r.sub(b,a),r.sub(c,a));
        let d=dist(p,hit.at);
        if best.distance<0f64 || d<best.distance {best=Hit{id:i,p:hit.at,weights:hit.weights,distance:d};}
        i=i+1;
    }
    return best;
}
pub fn snapDelta(a:r.Point,b:r.Point)->r.Point {return r.sub(b,a);}
pub fn unitAxis(v:r.Point)->r.Point {return unit(v);}
pub fn viewAxis(v:r.Point)->r.Point {return m.divide(v,m.len(v));}

pub fn cameraAxes(right:r.Point,up:r.Point)->r.Matrix {
    let x=unit(right);
    let y=unit(m.mad(up,x,-r.dot(up,x)));
    return r.axes(x,y,r.cross(x,y));
}

// Stable ownership within coincident cuts and ray event ties.
pub fn solve(a:List<Poly>,b:List<Poly>,op:u32,c:Config,overlap:Bool)->Solution {
    let result=solveBsp(a,b,op,c,overlap);
    let order=ordering.order(result.rows.map(fn(p)=>f64_from_u32(p.id)));
    return Solution{..result,rows:order.map(fn(i)=>result.rows.at_or(i,blank()))};
}
fn noRay()->Ray {return Ray{id:0,t: -1f64,enter:false};}
fn sortRays(rows:List<Ray>)->List<Ray> {
    let ids=ordering.order(rows.map(fn(h)=>f64_from_u32(h.id)));
    let order=ordering.order(ids.map(fn(i)=>rows.at_or(i,noRay()).t));
    return order.map(fn(i)=>rows.at_or(ids.at_or(i,0),noRay()));
}
record FieldGrid {cells:f64,allowed:Bool,}
pub fn fieldGrid(box:spatial.Box,cell:f64,cap:f64)->FieldGrid {
    let extent=r.sub(box.max,box.min);
    let span=m.largest(extent);
    let cells=r.max(2f64,ceil(span/cell));
    let pitch=span/cells;
    let samples=foldl([extent.x,extent.y,extent.z],1f64,fn(axis)=>fn(n)=>n*(ceil(axis/pitch)+7f64));
    return FieldGrid{cells:cells,allowed:cells<=128f64 && samples<=cap};
}
pub fn booleanValue(op:u32,a:f64,b:f64)->f64 {
    return if op==0 {numeric.min(a,b)} else {numeric.max(a,if op==1 {-b} else {b})};
}
pub fn toolWins(op:u32,a:f64,b:f64)->Bool {
    return if op==0 {b<a} else {(if op==1 {-b} else {b})>a};
}
record FieldFace {p:List<r.Point>,center:r.Point,}
fn rasterPoint(p:r.Point)->r.Point {return r.point(f64_from_f32(f32_from_f64(p.x)),f64_from_f32(f32_from_f64(p.y)),f64_from_f32(f32_from_f64(p.z)));}
pub fn fieldFaces(points:List<r.Point>,triangles:List<List<u32>>,eps:f64)->List<FieldFace> {
    let ps=points.map(fn(p)=>rasterPoint(p));
    var result:Buffer<FieldFace>=Buffer.empty();
    for ids in triangles {
        let ring=ids.map(fn(i)=>at(ps,i));
        let a=at(ring,0);
        if m.len(r.cross(r.sub(at(ring,1),a),r.sub(at(ring,2),a)))>eps*eps {
            let center=foldl(ring,r.zero(),fn(p)=>fn(v)=>m.mad(v,p,1f64/3f64));
            result=result.push(FieldFace{p:ring,center:center});
        }
    }
    return result.freeze();
}
pub fn fieldWeights(t:Triangle,ps:List<r.Point>)->List<r.Point> {
    return ps.map(fn(p)=>mesh.closest(p,t.a,t.b,t.c,t.u,t.v).weights);
}
record Probe {origin:r.Point,direction:r.Point,distance:f64,}
fn permute(p:r.Point,k:u32)->r.Point {
    if k==0 {return p;}
    return if k==1 {r.point(p.z,p.x,p.y)} else {r.point(p.y,p.z,p.x)};
}
pub fn fieldProbes(box:spatial.Box,cell:f64)->List<Probe> {
    let span=r.sub(box.max,box.min);
    var probes:Buffer<Probe>=Buffer.empty();
    for k in profile.indices(3) {
        let dir=permute(r.point(1f64,0f64,0f64),k);
        let extent=permute(span,if k==0 {0} else {3-k});
        for y in profile.indices(6) {
            for x in profile.indices(6) {
                let d=r.point(-cell*3f64,extent.y*(f64_from_u32(x)+0.45f64)/6f64,extent.z*(f64_from_u32(y)+0.55f64)/6f64);
                probes=probes.push(Probe{origin:r.add(box.min,permute(d,k)),direction:dir,distance:extent.x+cell*6f64});
            }
        }
    }
    return probes.freeze();
}
pub fn traceBounds(q:Probe,tol:f64)->spatial.Box {
    return spatial.expand(spatial.boxOf([q.origin,m.mad(q.origin,q.direction,q.distance)]),tol);
}
pub fn traceEvents(p:Probe,ts:List<Triangle>,tol:f64)->List<Ray> {
    let q=Query{seed:p.origin,along:p.direction,directed:true,facing:r.zero(),minFacing:0f64,limit:p.distance,tolerance:tol};
    let hits=sortRays(ts.map(fn(t)=>cast(q,p.origin,t,p.distance)).filter(fn(hit)=>hit.t>=0f64));
    var first:Ray=noRay();
    var mixed:Bool=false;
    var out:Buffer<Ray>=Buffer.empty();
    for hit in hits {
        if first.t<0f64 || hit.t-first.t>tol {
            if first.t>=0f64 && !mixed {out=out.push(first);}
            first=hit;
            mixed=false;
        } else {if hit.enter!=first.enter {mixed=true;}}
    }
    if first.t>=0f64 && !mixed {out=out.push(first);}
    return out.freeze();
}
record Event {id:u32,tool:Bool,t:f64,enter:Bool,}
fn noEvent()->Event {return Event{id:0,tool:false,t: -1f64,enter:false};}
fn events(rows:List<Ray>,tool:Bool)->List<Event> {
    return rows.map(fn(h)=>Event{id:h.id,tool:tool,t:h.t,enter:h.enter});
}
fn measure(op:u32,a:Bool,b:Bool)->Bool {
    return if op==0 {a || b} else {if op==1 {a && !b} else {a && b}};
}
fn exactEvents(op:u32,a:List<Ray>,b:List<Ray>,tol:f64)->List<Event> {
    let all=events(a,false).concat(events(b,true));
    let order=ordering.order(all.map(fn(h)=>h.t));
    var first:Event=noEvent();
    var owner:Event=noEvent();
    var left:Bool=false;
    var right:Bool=false;
    var inside:Bool=false;
    var out:Buffer<Event>=Buffer.empty();
    for i in order {
        let hit=all.at_or(i,noEvent());
        if first.t<0f64 || hit.t-first.t>tol {
            let next=measure(op,left,right);
            if next!=inside {out=out.push(Event{..owner,enter:next});}
            inside=next;
            first=hit;
            owner=hit;
        }
        if owner.tool && !hit.tool {owner=hit;}
        if hit.tool {right=hit.enter;} else {left=hit.enter;}
    }
    let last=measure(op,left,right);
    if last!=inside {out=out.push(Event{..owner,enter:last});}
    return out.freeze();
}
record Wall {entry:Event,exit:Event,width:f64,}
fn absent()->Wall {return Wall{entry:noEvent(),exit:noEvent(),width:0f64};}
fn intervals(rows:List<Event>)->List<Wall> {
    var start:Event=noEvent();
    var out:Buffer<Wall>=Buffer.empty();
    for hit in rows {
        if hit.enter {
            if start.t<0f64 {start=hit;}
        } else {
            if start.t>=0f64 && hit.t>start.t {
                out=out.push(Wall{entry:start,exit:hit,width:hit.t-start.t});
            }
            start=noEvent();
        }
    }
    return out.freeze();
}
fn invalidRay(rows:List<Ray>)->Bool {
    if length(rows)==0 {return false;}
    return !rows.at_or(0,noRay()).enter || rows.at_or(length(rows)-1,noRay()).enter;
}
record Difference {prior:Wall,actual:Wall,delta:f64,status:u32,entry:Bool,exit:Bool,}
fn compareWall(prior:Wall,actual:Wall,cell:f64,tolerance:f64)->Difference {
    let delta=actual.width-prior.width;
    let both=prior.entry.t>=0f64 && actual.entry.t>=0f64;
    let status:u32=if !both {if prior.entry.t<0f64 {3} else {2}} else {if m.abs(delta)>tolerance {1} else {0}};
    return Difference{prior:prior,actual:actual,delta:delta,status:status,
        entry:both && m.abs(prior.entry.t-actual.entry.t)<=cell*3f64,exit:both && m.abs(prior.exit.t-actual.exit.t)<=cell*3f64};
}
record ProbeResult {invalid:Bool,rows:List<Difference>,}
pub fn compareProbe(a:List<Ray>,b:List<Ray>,out:List<Ray>,op:u32,tol:f64,cell:f64,thickness:f64,named:Bool)->ProbeResult {
    if named && (invalidRay(a) || invalidRay(b) || invalidRay(out)) {return ProbeResult{invalid:true,rows:[]};}
    let expected=intervals(exactEvents(op,a,b,tol));
    let actual=intervals(events(out,false));
    var used:Buffer<Bool>=buffer_fill(length(actual),false);
    var rows:Buffer<Difference>=Buffer.empty();
    for wall in expected {
        var best:u32=length(actual);
        var score:f64=0f64;
        for i in profile.indices(length(actual)) {
            let other=actual.at_or(i,absent());
            let overlap=r.min(other.exit.t,wall.exit.t)-r.max(other.entry.t,wall.entry.t);
            if !used.at_or(i,true) && overlap>score {best=i; score=overlap;}
        }
        if best<length(actual) {used=used.set(best,true);}
        rows=rows.push(compareWall(wall,actual.at_or(best,absent()),cell,thickness));
    }
    for i in profile.indices(length(actual)) {
        if !used.at_or(i,true) {rows=rows.push(compareWall(absent(),actual.at_or(i,absent()),cell,thickness));}
    }
    return ProbeResult{invalid:false,rows:rows.freeze()};
}

record Feature {a:r.Point,b:r.Point,u:r.Point,v:r.Point,}
record Candidate {edge:Feature,len:f64,valid:Bool,}
pub fn featureProbe(f:Feature,box:spatial.Box)->Probe {
    return Probe{origin:m.lerp(f.a,f.b,0.5f64),direction:m.unit(r.point(0.657f64,0.494f64,0.569f64)),distance:dist(box.max,box.min)*3f64};
}
pub fn feature(f:Feature,op:u32,reference:Bool,tool:Bool,count:u32)->Candidate {
    let inside=(count & 1)==1;
    let eligible=if op==0 {!inside} else {if op==2 || tool {inside} else {!inside}};
    let edge=if tool && op==1 {Feature{..f,u:r.scale(f.u,-1f64),v:r.scale(f.v,-1f64)}} else {f};
    return Candidate{edge:edge,len:dist(f.a,f.b),valid:r.dot(f.u,f.v)<=0.94f64 && (reference || eligible)};
}
record FeatureProbe {index:u32,p:r.Point,t:f64,}
pub fn featureSamples(edges:List<Candidate>)->List<FeatureProbe> {
    let order=ordering.order(edges.map(fn(c)=> -c.len));
    let zero=Feature{a:r.zero(),b:r.zero(),u:r.zero(),v:r.zero()};
    var out:Buffer<FeatureProbe>=Buffer.empty();
    for i in order.take(if length(order)>192 {192} else {length(order)}) {
        let f=edges.at_or(i,Candidate{edge:zero,len:0f64,valid:false}).edge;
        for t in [0.15f64,0.5f64,0.85f64] {out=out.push(FeatureProbe{index:i,p:m.lerp(f.a,f.b,t),t:t});}
    }
    return out.freeze();
}
record Alignment {dot:f64,changed:Bool,}
pub fn featureAlignment(f:Feature,n:r.Point,d:f64,tolerance:f64)->Alignment {
    let dot=r.max(r.dot(n,f.u),r.dot(n,f.v));
    return Alignment{dot:dot,changed:d<0f64 || d>tolerance || dot<0.9f64};
}
record Statistics {maxDistance:f64,maxDelta:f64,changes:u32,lost:u32,extra:u32,edges:u32,materials:u32,owners:u32,}
fn countBits(flags:List<Bool>)->u32 {
    let n:u32=0;
    return foldl(flags,n,fn(b)=>fn(sum)=>if b {sum+1} else {sum});
}
pub fn statistics(ds:List<f64>,flags:List<Bool>,status:List<u32>,delta:List<f64>,materials:List<Bool>,owners:List<Bool>)->Statistics {
    return Statistics{maxDistance:foldl(ds,-1f64,fn(d)=>fn(v)=>r.max(d,v)),
        maxDelta:foldl(delta,-1f64,fn(d)=>fn(v)=>r.max(m.abs(d),v)),edges:countBits(flags),materials:countBits(materials),
        owners:countBits(owners),changes:countBits(status.map(fn(s)=>s==1)),lost:countBits(status.map(fn(s)=>s==2)),
        extra:countBits(status.map(fn(s)=>s==3))};
}

// Repair receipts retain lexical ID order for replacements and the exact
// insertion order for new elements. Zero is the absent payload signature.
record Link {source:u32,target:u32,}
record History {ids:List<u32>,targets:List<u32>,}
fn history(n:u32,steps:List<List<Link>>)->History {
    var ids:Buffer<u32>=Buffer.empty();
    var count:u32=0;
    var targets:Buffer<u32>=buffer_fill(n,n);
    for step in steps {
        if length(step)>0 {
            var current:Map<u32,u32>=Map.empty();
            for link in step {current=current.set(link.source,link.target);}
            for i in profile.indices(count) {
                let id=ids.at_or(i,n);
                let target=targets.at_or(id,n);
                targets=targets.set(id,current.get_or(target,target));
            }
            for link in step {
                if targets.at_or(link.source,n)==n {
                    targets=targets.set(link.source,link.target);
                    ids=ids.push(link.source);
                    count=count+1;
                }
            }
        }
    }
    return History{ids:ids.freeze(),targets:targets.freeze()};
}
record Domain {prior:List<u32>,after:List<u32>,order:List<u32>,weights:List<u32>,afterWeights:List<u32>,steps:List<List<Link>>,}
record Delta {changed:List<u32>,updated:List<u32>,removed:List<u32>,weights:List<u32>,lineage:List<Link>,affected:List<Bool>,}
fn present(keys:List<u32>,i:u32)->Bool {return keys.at_or(i,0)!=0;}
pub fn domainDelta(d:Domain)->Delta {
    let n=length(d.prior);
    let links=history(n,d.steps);
    let mask=d.prior.map_indexed(fn(i)=>fn(key)=>key!=d.after.at_or(i,0));
    let changed=profile.indices(n).filter(fn(i)=>mask.at_or(i,false));
    let replaced=changed.filter(fn(i)=>present(d.prior,i) && present(d.after,i));
    let created=d.order.filter(fn(i)=>!present(d.prior,i));
    let removed=changed.filter(fn(i)=>!present(d.after,i));
    let weights=changed.filter(fn(i)=>d.weights.at_or(i,0)!=d.afterWeights.at_or(i,0));
    var affected:Buffer<Bool>=buffer(mask);
    var lineage:Buffer<Link>=Buffer.empty();
    for id in links.ids {
        let to=links.targets.at_or(id,n);
        affected=affected.set(id,true).set(to,true);
        if id!=to && present(d.prior,id) && present(d.after,to) {
            lineage=lineage.push(Link{source:id,target:to});
        }
    }
    return Delta{changed:changed,updated:replaced.concat(created),removed:removed,weights:weights,
        lineage:lineage.freeze(),affected:affected.freeze()};
}
record Incident {id:u32,faces:List<u32>,}
record Changes {seams:List<u32>,blocked:List<u32>,}
pub fn affectedEdges(edges:List<Incident>,flags:List<Bool>,faces:List<u32>,n:u32,before:List<u32>)->Changes {
    var mask:Buffer<Bool>=buffer_fill(n,false);
    for id in faces {mask=mask.set(id,true);}
    let changed=mask.freeze();
    var seams:Buffer<u32>=Buffer.empty();
    var blocked:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for e in edges {
        if flags.at_or(e.id,false) || foldl(e.faces,false,fn(f)=>fn(b)=>b || changed.at_or(f,false)) {seams=seams.push(i);}
        if length(e.faces)>2 && length(e.faces)>before.at_or(e.id,0) {blocked=blocked.push(i);}
        i=i+1;
    }
    return Changes{seams:seams.freeze(),blocked:blocked.freeze()};
}

record StepBounds {low:f64,high:f64,}
pub fn stepRange(lo:f64,hi:f64,step:f64)->StepBounds {
    return StepBounds{low:ceil(snapInteger(lo/step)),high:floor(snapInteger(hi/step))};
}
record Channel {lo:f64,hi:f64,step:f64,mode:u32,name:List<u32>,}
fn draw(a:Channel,seed:u32)->f64 {
    let value=a.lo+(a.hi-a.lo)*seeds.hash01(seeds.hash(a.name,seed));
    if a.step==0f64 {return r.min(a.hi,r.max(a.lo,value));}
    let bounds=stepRange(a.lo,a.hi,a.step);
    let v=snapInteger(value/a.step);
    let snapped=if a.mode==0 {number.round(v)} else {if a.mode==1 {floor(v)} else {ceil(v)}};
    return r.min(a.hi,r.max(a.lo,r.min(bounds.high,r.max(bounds.low,snapped))*a.step));
}
record RandomGroup {ids:List<u32>,key:List<u32>,}
record Drawn {pivot:r.Point,translation:r.Point,rotation:r.Point,scale:r.Point,}
fn vectorAt(values:List<f64>,i:u32)->r.Point {
    return r.point(values.at_or(i,0f64),values.at_or(i+1,0f64),values.at_or(i+2,0f64));
}
fn groupValues(group:RandomGroup,channels:List<Channel>,seed:u32,ps:List<r.Point>,pivot:r.Point,shared:Bool)->Drawn {
    let key=seeds.hash(group.key,seed);
    let values=channels.map(fn(c)=>draw(c,key));
    let center=if shared {pivot} else {pivotCenter(group.ids.map(fn(i)=>at(ps,i)),false).center};
    return Drawn{pivot:center,translation:vectorAt(values,0),rotation:vectorAt(values,3),scale:vectorAt(values,6)};
}
fn randomPosition(b:Basis,pt:r.Point,v:Drawn,w:f64)->r.Point {
    if w==0f64 {return pt;}
    let angles=r.scale(v.rotation,3.141592653589793f64/180f64);
    var turn:r.Matrix=r.identity();
    if angles.x!=0f64 {turn=r.multiply(m.rot(r.point(1f64,0f64,0f64),angles.x*w),turn);}
    if angles.y!=0f64 {turn=r.multiply(m.rot(r.point(0f64,1f64,0f64),angles.y*w),turn);}
    if angles.z!=0f64 {turn=r.multiply(m.rot(r.point(0f64,0f64,1f64),angles.z*w),turn);}
    let x=relative(Basis{..b,pivot:v.pivot},pt);
    let one=r.point(1f64,1f64,1f64);
    let scale=if w==1f64 {v.scale} else {m.mad(one,r.sub(v.scale,one),w)};
    let move=m.mad(r.sub(r.apply(turn,factors(x,scale)),x),v.translation,w);
    return r.add(pt,if b.local {move} else {r.apply(b.inv.axes,r.apply(r.transpose(b.axes),move))});
}
record RandomEdit {after:List<r.Point>,changed:List<u32>,groups:List<Drawn>,}
pub fn randomized(b:Basis,ps:List<r.Point>,weights:List<f64>,groups:List<RandomGroup>,channels:List<Channel>,
    seed:u32,shared:Bool)->RandomEdit {
    var after:Buffer<r.Point>=buffer(ps);
    var drawn:Buffer<Drawn>=Buffer.empty();
    for group in groups {
        let v=groupValues(group,channels,seed,ps,b.pivot,shared);
        drawn=drawn.push(v);
        for i in group.ids {after=after.set(i,randomPosition(b,at(ps,i),v,weights.at_or(i,0f64)));}
    }
    let ends=after.freeze();
    let ids=profile.indices(length(ps)).filter(fn(i)=>pivotChanged(at(ps,i),at(ends,i)));
    return RandomEdit{after:ends,changed:ids,groups:drawn.freeze()};
}
record Replay {before:r.Point,after:r.Point,selected:Bool,}
pub fn replay(ps:List<r.Point>,ids:List<u32>,positions:List<r.Point>,selection:List<Bool>)->List<Replay> {
    return ids.map_indexed(fn(i)=>fn(j)=>Replay{before:at(ps,j),after:at(positions,i),selected:selection.at_or(j,false)});
}


// Resolve a barycentric anchor in the triangle's authored corner order.
pub fn attachmentWeights(weights:List<f64>,order:List<u32>)->List<f64> {
    let sum=foldl(weights,0f64,fn(w)=>fn(s)=>s+w);
    if m.abs(sum-1f64)>1e-7f64 {return [];}
    return order.map(fn(i)=>weights.at_or(i,0f64));
}
record Attachment {valid:Bool,position:r.Point,axes:r.Matrix,}
pub fn attachment(rest:List<r.Point>,ps:List<r.Point>,weights:List<f64>,direction:r.Point,offset:r.Point)->Attachment {
    let u=r.sub(at(ps,1),at(ps,0));
    let v=r.sub(at(ps,2),at(ps,0));
    let cross=r.cross(u,v);
    let a=r.sub(at(rest,1),at(rest,0));
    let b=r.sub(at(rest,2),at(rest,0));
    let e=r.dot(a,a);
    let f=r.dot(a,b);
    let g=r.dot(b,b);
    let det=e*g-f*f;
    if m.len(cross)<1e-10f64 || !(det>0f64) {return Attachment{valid:false,position:r.zero(),axes:r.identity()};}
    let axis=m.unit(r.cross(a,b));
    let tangent=m.norm(m.mad(direction,axis,-r.dot(axis,direction)),m.perp(axis));
    let s=r.dot(tangent,a);
    let t=r.dot(tangent,b);
    let n=m.unit(cross);
    let x=m.norm(r.add(r.scale(u,(g*s-f*t)/det),r.scale(v,(e*t-f*s)/det)),m.perp(n));
    let axes=r.axes(x,r.cross(n,x),n);
    let origin=foldl(profile.indices(3),r.zero(),fn(i)=>fn(o)=>m.mad(o,at(ps,i),weights.at_or(i,0f64)));
    return Attachment{valid:true,position:r.add(origin,r.apply(r.transpose(axes),offset)),axes:axes};
}

// BEGIN raised mesh expressions
// Generated by scripts/raising/portmesh.mjs
pub fn snapInteger(web_local_0:f64)->f64 {
let web_local_1:f64=number.round(web_local_0);
return choose((numeric.abs(number.subtract(web_local_1,web_local_0))<=numeric.min(f64_from_bits(4562254508917369340),number.multiply(number.multiply(f64_from_bits(4616189618054758400),f64_from_bits(4372995238176751616)),numeric.abs(web_local_0)))),web_local_1,web_local_0);
}
