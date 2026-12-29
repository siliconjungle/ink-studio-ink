module Studio.PropsArea;
import "props_library.ink" as p;
import "props_layout.ink" as l;
import "props_ground.ink" as g;
import "noise.ink" as noise;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Disc {center:p.XZ,radius:f64,}
record Box {x:p.Range,z:p.Range,}
record Clumps {n:u32,radius:f64,k:u32,}
record Area {settings:l.Settings,n:u32,disc:Disc,box:Option<Box>,clumps:Option<Clumps>,}
pub fn disc(x:f64,z:f64,radius:f64)->Disc {return Disc{center:p.xz(x,z),radius:radius};}
pub fn box(x0:f64,x1:f64,z0:f64,z1:f64)->Box {return Box{x:p.span(x0,x1),z:p.span(z0,z1)};}
pub fn defaults()->Area {
    return Area{settings:l.defaults(),n:0,disc:disc(0f64,0f64,6f64),box:None,clumps:None};
}
fn clumps(o:Area)->Clumps {
    let c=o.clumps.fold(fn(v)=>v,fn(u)=>Clumps{n:0,radius:0f64,k:0});
    return Clumps{n:if c.n==0 {5} else {c.n},radius:if js.truthy(c.radius) {c.radius} else {0.3f64},
        k:if c.k==0 {4} else {c.k}};
}
fn tau()->f64 {return 6.283185307179586f64;}
fn radial(c:p.XZ,a:f64,d:f64)->p.XZ {return p.xz(c.x+m.cos(a)*d,c.z+m.sin(a)*d);}
fn position(o:Area,s:noise.Stream)->p.XZ {
    let a=p.random(s,0);
    let b=p.random(s,1);
    return o.box.fold(fn(rect)=>p.xz(p.mix(rect.x,a),p.mix(rect.z,b)),
        fn(u)=>radial(o.disc.center,b*tau(),sqrt(a)*o.disc.radius));
}

// ko-grow.scatter consumes five draws per attempt, even on a rejection.
// Spacing uses the size of the earlier plant. In a clump it uses the
// size of the new plant instead, after tapering with radial distance.
record Scatter {o:Area,stream:noise.Stream,gap:f64,n:u32,}
fn scatter(o:Area)->Scatter {
    let c=clumps(o);
    let count=if o.n==0 {60} else {o.n};
    let d=l.gap(o.settings,if o.clumps==None {0.25f64} else {c.radius*2f64});
    return Scatter{o:o,stream:l.rng(o.settings,7f64),gap:d,n:if o.clumps==None {count} else {c.n}};
}
fn fresh(out:List<p.Site>,q:p.Site,gap:f64)->List<p.Site> {
    let ok=foldl(out,true,fn(old)=>fn(keep)=>keep && !l.tooClose(old,q,gap*(0.5f64+0.5f64*(old.s+1f64)*0.5f64)));
    return if ok {out.concat([q])} else {out};
}
record Attempt {pos:p.XZ,keep:f64,target:g.Target,}
fn attempt(a:Scatter,i:u32)->Attempt {
    let s=noise.advance(a.stream,i*5);
    let pos=position(a.o,s);
    let q=g.target(a.o.settings.field,pos,p.random(s,4)*tau(),l.size(a.o.settings,s,3),true,0f64);
    return Attempt{pos:pos,keep:p.random(s,2),target:q};
}
fn select(a:Scatter,out:List<p.Site>,hit:Option<p.Site>)->List<p.Site> {
    return hit.fold(fn(q)=>fresh(out,q,a.gap),fn(u)=>out);
}
fn trial(a:Scatter,i:u32,out:List<p.Site>,chance:fn(p.XZ)->f64,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let q=attempt(a,i);
    return if q.keep>chance(q.pos) {out} else {select(a,out,sample(q.target))};
}
fn scatterSites(a:Scatter,chance:fn(p.XZ)->f64,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let initial:List<p.Site>=[];
    return repeat_until(a.n*12,initial,fn(out)=>length(out)>=a.n,fn(i)=>fn(out)=>trial(a,i,out,chance,sample));
}

record Patch {mid:p.Middle,stream:noise.Stream,settings:l.Settings,clumps:Clumps,limit:u32,}
record Batch {sites:List<p.Site>,count:u32,}
fn patch(o:Area,c:Clumps,q:p.Site,index:u32)->Patch {
    let mid=p.Middle{p:q.p,n:q.n,s:q.s,yaw:q.yaw,sun:q.sun.fold(fn(t)=>t,fn(u)=>1f64)};
    // Each preceding middle spends all 3*k attempts even after filling
    // its quota. Only the global output limit ends the loop early.
    let stride:u32=if o.settings.size==None {3} else {4};
    let stream=noise.advance(l.rng(o.settings,5f64),index*c.k*3*stride);
    return Patch{mid:mid,stream:stream,settings:o.settings,clumps:c,limit:if o.n==0 {1000000000} else {o.n}};
}
fn neighbor(a:Patch,i:u32)->g.Target {
    let stream=noise.advance(a.stream,i*(if a.settings.size==None {3} else {4}));
    let d=sqrt(p.random(stream,1))*a.clumps.radius;
    let origin=p.xz(a.mid.p.x,a.mid.p.z);
    let pos=radial(origin,p.random(stream,0)*tau(),d);
    let size=l.size(a.settings,stream,3)*(1f64-0.4f64*(d/a.clumps.radius));
    return g.target(a.settings.field,pos,p.random(stream,2)*tau(),size,false,0f64);
}
fn append(a:Patch,b:Batch,q:p.Site)->Batch {
    if b.count>=a.clumps.k || !l.spaced(b.sites,q,l.gap(a.settings,0.08f64)*q.s) {return b;}
    return Batch{sites:b.sites.concat([p.Site{..q,mid:Some(a.mid)}]),count:b.count+1};
}
fn keep(a:Patch,b:Batch,hit:Option<p.Site>)->Batch {
    return hit.fold(fn(q)=>append(a,b,q),fn(u)=>b);
}
fn fill(a:Patch,sites:List<p.Site>,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let initial=Batch{sites:sites,count:0};
    let batch=repeat_until(a.clumps.k*3,initial,fn(b)=>length(b.sites)>=a.limit,
        fn(i)=>fn(b)=>keep(a,b,sample(neighbor(a,i))));
    return batch.sites;
}
fn patches(o:Area,mids:List<p.Site>)->List<Patch> {
    if o.clumps==None {return [];}
    let c=clumps(o);
    return mids.map_indexed(fn(i)=>fn(q)=>patch(o,c,q,i));
}
fn start(o:Area,mids:List<p.Site>)->List<p.Site> {
    return if o.clumps==None {mids} else {[]};
}
pub fn area(o:Area,chance:fn(p.XZ)->f64,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let mids=scatterSites(scatter(o),chance,sample);
    return foldl(patches(o,mids),start(o,mids),fn(a)=>fn(out)=>fill(a,out,sample));
}
