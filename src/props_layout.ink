module Studio.PropsLayout;
import "props_library.ink" as p;
import "props_ground.ink" as g;
import "noise.ink" as noise;
import "js_math.ink" as m;
import "js_number.ink" as js;

// kpy-props layout. A sample callback projects one Target onto the scene.
// Path and wall trials are independent of the ground. A ring stops drawing
// as soon as the requested number of clear sites around that center exists.
record Settings {field:g.Field,seed:f64,size:Option<p.Range>,gap:Option<f64>,}
pub fn defaults()->Settings {return Settings{field:g.field(),seed:0f64,size:None,gap:None};}
fn rng(o:Settings,seed:f64)->noise.Stream {
    return p.stream(if js.truthy(o.seed) {o.seed} else {seed});
}
fn size(o:Settings,s:noise.Stream,i:u32)->f64 {
    return o.size.fold(fn(bounds)=>p.mix(bounds,p.random(s,i)),fn(u)=>1f64);
}
fn advance(o:Settings,s:noise.Stream,n:u32)->noise.Stream {
    return noise.advance(s,if o.size==None {n} else {n+1});
}
fn gap(o:Settings,d:f64)->f64 {return o.gap.fold(fn(n)=>n,fn(u)=>d);}
fn tooClose(a:p.Site,b:p.Site,d:f64)->Bool {
    let x=a.p.x-b.p.x;
    let z=a.p.z-b.p.z;
    return m.abs(x)<d && m.abs(z)<d && m.hypot(x,z)<d;
}
fn spaced(out:List<p.Site>,q:p.Site,d:f64)->Bool {
    return foldl(out,true,fn(old)=>fn(ok)=>ok && !tooClose(old,q,d));
}
fn accept(out:List<p.Site>,hit:Option<p.Site>,d:f64)->List<p.Site> {
    return hit.fold(fn(q)=>if spaced(out,q,d) {out.concat([q])} else {out},fn(u)=>out);
}
fn collect(attempts:List<g.Target>,d:f64,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let empty:List<p.Site>=[];
    return foldl(attempts,empty,fn(q)=>fn(out)=>accept(out,sample(q),d));
}

record Segment {a:p.XZ,b:p.XZ,}
record Axis {a:p.XZ,len:f64,tx:f64,tz:f64,}
record Run {stream:noise.Stream,targets:Buffer<g.Target>,}
record Walk {run:Run,d:f64,}
fn start(o:Settings,seed:f64)->Run {return Run{stream:rng(o,seed),targets:Buffer.empty()};}
fn axis(a:p.XZ,b:p.XZ)->Axis {
    let dx=b.x-a.x;
    let dz=b.z-a.z;
    let len=m.hypot(dx,dz);
    let div=if len<1e-6f64 {1f64} else {len};
    return Axis{a:a,len:len,tx:dx/div,tz:dz/div};
}
// Every increment is in [0.7,1.3) times spacing. Stop on the actual
// distance so no random numbers are spent beyond the segment.
fn steps(edge:Axis,every:f64)->u32 {
    return u32_from_f64(ceil(edge.len/(every*0.7f64))+1f64).fold(fn(n)=>n,fn(u)=>0);
}
fn startAt(run:Run,every:f64,fraction:f64)->Walk {
    let d=p.random(run.stream,0)*every*fraction;
    return Walk{run:Run{..run,stream:noise.advance(run.stream,1)},d:d};
}
fn step(run:Run,d:f64,every:f64)->Walk {
    let next=d+every*(0.7f64+p.random(run.stream,0)*0.6f64);
    return Walk{run:Run{..run,stream:noise.advance(run.stream,1)},d:next};
}
fn emit(run:Run,o:Settings,i:u32,q:g.Target)->Run {
    return Run{stream:advance(o,run.stream,i),targets:run.targets.push(q)};
}

record Along {settings:Settings,side:String,off:f64,spread:f64,every:f64,skip:f64,face:String,}
pub fn pathOptions()->Along {
    return Along{settings:defaults(),side:"both",off:0.3f64,spread:0.12f64,every:0.3f64,skip:0.3f64,face:"path"};
}
fn side(run:Run,edge:Axis,o:Along,d:f64,sign:f64)->Run {
    let s=run.stream;
    if p.random(s,0)<o.skip {return Run{..run,stream:noise.advance(s,1)};}
    let radius=o.off+p.random(s,1)*o.spread;
    let x=edge.a.x+edge.tx*d-edge.tz*sign*radius;
    let z=edge.a.z+edge.tz*d+edge.tx*sign*radius;
    let toward=m.atan2(edge.tx*sign,edge.tz*sign);
    let turn=if o.face=="along" {m.atan2(edge.tz,edge.tx)} else {if o.face=="away" {toward+3.141592653589793f64} else {toward}};
    let yaw=turn+(p.random(s,2)-0.5f64)*0.6f64;
    return emit(run,o.settings,3,g.target(o.settings.field,p.xz(x,z),yaw,size(o.settings,s,3),false,0f64));
}
fn stepPath(w:Walk,edge:Axis,o:Along)->Walk {
    let left=if o.side=="right" {w.run} else {side(w.run,edge,o,w.d,1f64)};
    let both=if o.side=="left" {left} else {side(left,edge,o,w.d,-1f64)};
    return step(both,w.d,o.every);
}
fn line(run:Run,edge:Axis,o:Along)->Run {
    if edge.len<1e-6f64 {return run;}
    let w=repeat_until(steps(edge,o.every),startAt(run,o.every,1f64),fn(t)=>t.d>=edge.len,
        fn(i)=>fn(t)=>stepPath(t,edge,o));
    return w.run;
}
fn pathTargets(path:List<p.XZ>,o:Along)->List<g.Target> {
    if o.every<=0f64 {return [];}
    var run:Run=start(o.settings,9f64);
    var i:u32=1;
    for a in path {
        if i<length(path) {run=line(run,axis(a,path.at_or(i,a)),o);}
        i=i+1;
    }
    return run.targets.freeze();
}
pub fn along(path:List<p.XZ>,options:Along,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let o=if js.truthy(options.every) {options} else {Along{..options,every:0.3f64}};
    return collect(pathTargets(path,o),o.every*0.45f64,sample);
}

record Box {center:p.XZ,half:p.XZ,}
record Wall {
    settings:Settings,box:Option<Box>,walls:List<Segment>,yaw:f64,sides:Option<List<u32>>,
    reach:f64,every:f64,skip:f64,corners:u32,
}
pub fn wallOptions()->Wall {
    return Wall{settings:defaults(),box:None,walls:[],yaw:0f64,sides:None,
        reach:0.18f64,every:0.28f64,skip:0.35f64,corners:2};
}
pub fn box(x:f64,z:f64,hx:f64,hz:f64)->Box {return Box{center:p.xz(x,z),half:p.xz(hx,hz)};}
fn corner(b:Box,c:f64,s:f64,i:u32)->p.XZ {
    let x=if i<2 {b.half.x} else {-b.half.x};
    let z=if i==0 || i==3 {-b.half.z} else {b.half.z};
    return p.xz(b.center.x+x*c-z*s,b.center.z+x*s+z*c);
}
fn walls(b:Box,o:Wall)->List<Segment> {
    let yaw=if js.truthy(o.yaw) {o.yaw} else {0f64};
    let c=m.cos(yaw);
    let s=m.sin(yaw);
    var out:Buffer<Segment>=Buffer.empty();
    for i in 0..4 {
        if o.sides.fold(fn(ids)=>foldl(ids,false,fn(k)=>fn(hit)=>hit || k==i),fn(u)=>true) {
            out=out.push(Segment{a:corner(b,c,s,i),b:corner(b,c,s,rem_or(i+1,4,0))});
        }
    }
    return out.freeze();
}
fn wallTrial(run:Run,edge:Axis,o:Wall,d:f64,radius:f64)->Run {
    let s=run.stream;
    let x=edge.a.x+edge.tx*d+edge.tz*radius;
    let z=edge.a.z+edge.tz*d+(-edge.tx)*radius;
    let yaw=m.atan2(edge.tz,-edge.tx)+(p.random(s,2)-0.5f64)*0.7f64;
    return emit(run,o.settings,3,g.target(o.settings.field,p.xz(x,z),yaw,size(o.settings,s,3),false,0.05f64));
}
fn stepWall(w:Walk,edge:Axis,o:Wall)->Walk {
    let s=w.run.stream;
    let run=if p.random(s,0)>=o.skip {wallTrial(w.run,edge,o,w.d,o.reach*(0.35f64+0.65f64*p.random(s,1)))}
        else {Run{..w.run,stream:noise.advance(s,1)}};
    return step(run,w.d,o.every);
}
fn cornerTrial(run:Run,edge:Axis,o:Wall,end:Bool)->Run {
    let d=p.random(run.stream,0)*o.every*0.8f64;
    let radius=o.reach*(0.3f64+0.7f64*p.random(run.stream,1));
    return wallTrial(run,edge,o,if end {edge.len-d} else {d},radius);
}
fn wallEdge(run:Run,edge:Axis,o:Wall)->Run {
    if edge.len<1e-6f64 {return run;}
    let w=repeat_until(steps(edge,o.every),startAt(run,o.every,0.5f64),fn(t)=>t.d>=edge.len,
        fn(i)=>fn(t)=>stepWall(t,edge,o));
    return repeat_until(o.corners,w.run,fn(t)=>false,fn(i)=>fn(t)=>cornerTrial(cornerTrial(t,edge,o,false),edge,o,true));
}
fn wallTargets(o:Wall)->List<g.Target> {
    if o.every<=0f64 {return [];}
    let segments=o.box.fold(fn(b)=>walls(b,o),fn(u)=>o.walls);
    let run=foldl(segments,start(o.settings,13f64),fn(seg)=>fn(t)=>wallEdge(t,axis(seg.a,seg.b),o));
    return run.targets.freeze();
}
pub fn wallBase(options:Wall,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let o=if js.truthy(options.every) {options} else {Wall{..options,every:0.28f64}};
    return collect(wallTargets(o),o.every*0.4f64,sample);
}

record Around {settings:Settings,centers:List<p.XZ>,n:u32,radius:f64,reach:f64,arc:p.Range,}
pub fn ringOptions(centers:List<p.XZ>)->Around {
    return Around{settings:defaults(),centers:centers,n:6,radius:0.2f64,reach:0.15f64,arc:p.span(0f64,6.283185307179586f64)};
}
record Ring {stream:noise.Stream,sites:List<p.Site>,count:u32,}
fn radial(o:Around,c:p.XZ,i:u32,s:noise.Stream)->g.Target {
    let a=o.arc.lo+((f64_from_u32(i)+p.random(s,0)*0.8f64)/(f64_from_u32(o.n)*2f64))*(o.arc.hi-o.arc.lo)*2f64;
    let d=o.radius+o.reach*p.random(s,1)*p.random(s,2);
    let x=m.cos(a);
    let z=m.sin(a);
    let yaw=m.atan2(x,z)+(p.random(s,3)-0.5f64)*0.6f64;
    return g.target(o.settings.field,p.xz(c.x+x*d,c.z+z*d),yaw,size(o.settings,s,4),false,0.04f64);
}
fn ringHit(o:Around,c:p.XZ,state:Ring,q:p.Site)->Ring {
    if !spaced(state.sites,q,gap(o.settings,0.07f64)*q.s) {return state;}
    return Ring{..state,sites:state.sites.concat([p.Site{..q,center:Some(c)}]),count:state.count+1};
}
fn addRing(o:Around,c:p.XZ,state:Ring,hit:Option<p.Site>)->Ring {
    let next=Ring{..state,stream:advance(o.settings,state.stream,4)};
    return hit.fold(fn(q)=>ringHit(o,c,next,q),fn(u)=>next);
}
fn recount(run:Ring,c:p.XZ)->Ring {
    return Ring{..run,count:length(run.sites.filter(fn(q)=>q.center==Some(c)))};
}
pub fn around(options:Around,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    let o=Around{..options,n:if options.n==0 {6} else {options.n},radius:if js.truthy(options.radius) {options.radius} else {0.2f64}};
    var run:Ring=Ring{stream:rng(o.settings,17f64),sites:[],count:0};
    for c in o.centers {
        run=repeat_until(o.n*2,recount(run,c),fn(t)=>t.count>=o.n,fn(i)=>fn(t)=>
            addRing(o,c,t,sample(radial(o,c,i,t.stream))));
    }
    return run.sites;
}
