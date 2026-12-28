module StudioPhysicsBlades;
import "physics_cloth.ink" as cloth;
import "physics_solver.ink" as solver;
import "physics_xpbd.ink" as xp;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// ku-motion.js. Anchored, buoyant ribbons share XPBD links and the same
// Float32 splats as cloth. Wind acts through point drag, not face pressure.
record Root {position:r.Point,normal:r.Point,scale:f64,}
record Spec {
    seed:f64,segments:u32,per:u32,size:f64,buoyancy:f64,width:f64,mass:f64,drag:f64,
    compliance:f64,bend:f64,stiff:f64,twist:f64,sun:r.Point,ramp:List<u32>,
}
pub fn defaults()->Spec {
    return Spec{seed:47f64,segments:8,per:3,size:1.2f64,buoyancy:1f64,width:0.06f64,mass:0.01f64,
        drag:3f64,compliance:0f64,bend:0.005f64,stiff:0f64,twist:0.5f64,
        sun:r.point(-0.5f64,0.7f64,0.5f64),ramp:[1,2,3]};
}
pub fn root(p:r.Point)->Root {return Root{position:p,normal:r.point(0f64,1f64,0f64),scale:1f64};}
record Blade {first:u32,side:r.Point,phase:f64,twist:f64,}
record Field {spec:Spec,net:solver.Net,blades:List<Blade>,widths:List<f64>,shared:Bool,}
fn random(seed:f64)->f64 {return (seed-1f64)/2147483646f64;}
fn indexes(n:u32)->List<f64> {
    return cloth.index(n+1).map(fn(i)=>f64_from_u32(i)/f64_from_u32(n));
}
fn drawing(o:Spec)->List<f64> {
    let n=o.segments*o.per;
    return cloth.index(n).map(fn(i)=>(f64_from_u32(i)+0.5f64)/f64_from_u32(n));
}
fn profile(base:f64,t:f64)->f64 {
    return base*(0.55f64+0.6f64*g.sin(r.pi()*r.min(1f64,t*1.1f64+0.05f64)));
}
record Seed {size:f64,lean:r.Point,phase:f64,twist:f64,next:f64,}
fn sample(seed:f64)->Seed {
    let a=xp.blade_next(seed);
    let b=xp.blade_next(a);
    let c=xp.blade_next(b);
    let d=xp.blade_next(c);
    let e=xp.blade_next(d);
    return Seed{size:0.7f64+0.6f64*random(a),lean:r.point((random(b)-0.5f64)*0.3f64,0f64,(random(c)-0.5f64)*0.3f64),
        phase:random(d)*6.28f64,twist:0.5f64+random(e),next:e};
}
fn layout(site:Root,o:Spec,seed:Seed)->List<r.Point> {
    var p:r.Point=site.position;
    var d:r.Point=g.norm(site.normal,r.zero());
    var out:Buffer<r.Point>=buffer([p]);
    let h=1f64/f64_from_u32(o.segments);
    let step=o.size*site.scale*seed.size*h;
    for k in cloth.index(o.segments) {
        d=g.norm(g.mad(d,seed.lean,h),r.zero());
        p=g.mad(p,d,step);
        out=out.push(p);
    }
    return out.freeze();
}
fn strip(o:Spec,x:List<r.Point>,widths:List<f64>)->solver.Net {
    let points=x.map_indexed(fn(i)=>fn(p)=>solver.Point{..solver.point(p,choose(i==0,0f64,1f64/o.mass),
        widths.at_or(i,0f64)*0.5f64),drag:choose(i==0,0f64,o.drag)});
    let edges=cloth.index(o.segments).map(fn(i)=>solver.join(points,i,i+1,o.compliance,0f64));
    let bends=cloth.index(o.segments-1).map(fn(i)=>solver.join(points,i,i+2,o.bend,0f64));
    let ties:List<solver.Target>=if o.stiff==0f64 {[]} else {x.drop(1).map_indexed(fn(i)=>fn(p)=>
        solver.tie(i+1,p,o.stiff/(1f64-f64_from_u32(i+1)/f64_from_u32(o.segments)*0.85f64)))};
    return solver.Net{..solver.empty(),points:points,links:edges.concat(bends),ties:ties};
}
fn side(n:r.Point)->r.Point {
    let pole=if g.abs(n.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    return g.norm(r.cross(n,pole),r.zero());
}
record Planting {
    points:Buffer<solver.Point>,links:Buffer<solver.Link>,ties:Buffer<solver.Target>,rows:Buffer<Blade>,seed:f64,
}
fn plant(out:Planting,site:Root,o:Spec,nodes:List<f64>)->Planting {
    let q=sample(out.seed);
    let first=out.points.len();
    let part=strip(o,layout(site,o,q),nodes);
    let row=Blade{first:first,side:side(g.norm(site.normal,r.zero())),phase:q.phase,twist:q.twist*o.twist};
    var points:Buffer<solver.Point>=out.points;
    var links:Buffer<solver.Link>=out.links;
    var ties:Buffer<solver.Target>=out.ties;
    for p in part.points {points=points.push(p);}
    for l in part.links {links=links.push(solver.offsetLink(l,first,0));}
    for t in part.ties {ties=ties.push(solver.Target{..t,index:t.index+first});}
    return Planting{points:points,links:links,ties:ties,rows:out.rows.push(row),seed:q.next};
}
fn planted(o:Spec,roots:List<Root>,nodes:List<f64>,widths:List<f64>)->Field {
    let initial=Planting{points:Buffer.empty(),links:Buffer.empty(),ties:Buffer.empty(),rows:Buffer.empty(),
        seed:xp.blade_seed(xp.nz(o.seed,47f64))};
    let out=foldl(roots,initial,fn(site)=>fn(old)=>plant(old,site,o,nodes));
    let net=solver.Net{..solver.empty(),points:out.points.freeze(),links:out.links.freeze(),ties:out.ties.freeze()};
    return Field{spec:Spec{..o,sun:g.norm(o.sun,r.zero())},net:net,blades:out.rows.freeze(),widths:widths,shared:false};
}
pub fn bladesWith(o:Spec,roots:List<Root>,width:fn(f64)->f64)->Result<Field,String> {
    if o.segments==0 || o.per==0 || !(o.mass>0f64) || length(o.ramp)==0 {return Err("Invalid blade settings");}
    return Ok(planted(o,roots,indexes(o.segments).map(width),drawing(o).map(width)));
}
pub fn blades(o:Spec,roots:List<Root>)->Result<Field,String> {
    let w=o.width;
    return bladesWith(o,roots,fn(t)=>profile(w,t));
}
pub fn shared(prefix:solver.Net,f:Field)->Field {
    let n=length(prefix.points);
    let items=f.blades.map(fn(b)=>Blade{..b,first:n+b.first});
    return Field{..f,shared:true,net:solver.append(prefix,f.net),blades:items};
}
pub fn options(o:Spec)->solver.Options {
    return solver.Options{..solver.defaults(),damp:1.2f64,gravity:r.point(0f64,-9.8f64*(1f64-o.buoyancy),0f64)};
}
record Frame {start:r.Point,delta:r.Point,axes:r.Matrix,extent:f64,light:f64,}
fn frame(a:r.Point,b:r.Point,blade:Blade,t:f64,o:Spec)->Frame {
    let d=r.sub(b,a);
    let size=xp.nz(g.len(d),1e-6f64);
    let dir=r.scale(d,1f64/size);
    let angle=blade.phase+t*blade.twist*6.28f64;
    let turned=g.norm(g.mad(r.scale(blade.side,g.cos(angle)),r.cross(dir,blade.side),g.sin(angle)),r.zero());
    let across=g.norm(g.mad(turned,dir,-r.dot(turned,dir)),r.zero());
    let normal=r.cross(dir,across);
    return Frame{start:a,delta:d,axes:r.axes(dir,across,normal),extent:size/f64_from_u32(o.per)*0.7f64,
        light:g.abs(r.dot(normal,o.sun))};
}
fn covariance(q:Frame,width:f64)->r.Matrix {
    let diag=r.diagonal(q.extent*q.extent,width*width,0.008f64*0.008f64);
    let c=r.multiply(r.transpose(q.axes),r.multiply(diag,q.axes));
    return r.axes(xp.stored(c.x),xp.stored(c.y),xp.stored(c.z));
}
fn dab(f:Field,q:Frame,k:u32,i:u32)->cloth.Splat {
    let u=(f64_from_u32(i)+0.5f64)/f64_from_u32(f.spec.per);
    let t=(f64_from_u32(k)+u)/f64_from_u32(f.spec.segments);
    let light=r.min(0.999f64,0.15f64+0.45f64*q.light+0.35f64*t);
    let index=g.unsigned(floor(light*f64_from_u32(length(f.spec.ramp))));
    let width=f.widths.at_or(k*f.spec.per+i,0f64);
    return cloth.Splat{position:xp.stored(g.mad(q.start,q.delta,u)),normal:q.axes.z,
        covariance:covariance(q,width),color:f.spec.ramp.at_or(index,0)};
}
pub fn draw(f:Field,m:solver.Motion)->List<cloth.Splat> {
    var out:Buffer<cloth.Splat>=Buffer.empty();
    let segments=cloth.index(f.spec.segments);
    let slots=cloth.index(f.spec.per);
    for b in f.blades {
        for k in segments {
            let at=b.first+k;
            let q=frame(m.positions.at_or(at,r.zero()),m.positions.at_or(at+1,r.zero()),b,
                f64_from_u32(k)/f64_from_u32(f.spec.segments),f.spec);
            for i in slots {out=out.push(dab(f,q,k,i));}
        }
    }
    return out.freeze();
}
// Shared fields use the owner simulation's tick. Pass interval to
// solver.stepWind for a spatial current, or update for a steady/gust drive.
pub fn interval(f:Field,seconds:f64)->f64 {return choose(f.shared,0f64,seconds);}
pub fn update(f:Field,s:solver.Simulation,seconds:f64,t:f64,d:solver.Drive)->solver.Simulation {
    return solver.step(s,interval(f,seconds),t,d);
}
