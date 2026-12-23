module StudioMeshPatch;
import "geometry_math.ink" as m;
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
fn cast(q:Query,o:r.Point,row:Triangle)->Ray {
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
    if a< -1e-9f64 || b< -1e-9f64 || a+b>1f64+1e-9f64 || t<0f64 || t>q.limit+q.tolerance+q.limit {return reject;}
    return Ray{id:row.id,t:t,enter:alignment<0f64};
}
pub fn rays(q:Query,rows:List<Triangle>)->List<Ray> {
    let o=m.mad(q.seed,q.along,-(q.limit+q.tolerance));
    return rows.map(fn(t)=>cast(q,o,t)).filter(fn(hit)=>hit.t>=0f64);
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
pub fn solve(a:List<Poly>,b:List<Poly>,op:u32,c:Config,overlap:Bool)->Solution {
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
