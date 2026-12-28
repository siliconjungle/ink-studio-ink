module StudioPhysicsCloth;

import "physics_solver.ink" as solver;
import "physics_xpbd.ink" as xp;
import "rig.ink" as r;
import "geometry_math.ink" as g;

// ks-xpbd.js clothGrid. Edge numbers belong to the original construction
// order. Structural, diagonal and bend links are interleaved at each node.
record Spec {
    nu:u32, nv:u32, at:r.Point, u:r.Point, v:r.Point,
    stretch:f64, shear:f64, bend:f64, tear:f64, air:f64, density:f64, mass:f64,
}
record Seam {a:u32,b:u32,compliance:f64,ratio:f64,kind:String,}
record Triangle {a:u32,b:u32,c:u32,diagonal:u32,}
record Grid {
    points:List<r.Point>, links:List<Seam>, faces:List<Triangle>,
    horizontal:List<u32>, vertical:List<u32>,
}
record Sheet {shared:Bool,spec:Spec, grid:Grid, net:solver.Net, cell:f64, mass:f64, base:u32, edge:u32,}
pub fn defaults()->Spec {
    return Spec{nu:22,nv:14,at:r.point(0f64,2f64,0f64),u:r.point(2f64,0f64,0f64),v:r.point(0f64,-1.3f64,0f64),
        stretch:0.000001f64,shear:0.00001f64,bend:0.002f64,tear:0f64,air:1.2f64,density:0.25f64,mass:0f64};
}
fn seam(a:u32,b:u32,k:f64,ratio:f64,kind:String)->Seam {
    return Seam{a:a,b:b,compliance:k,ratio:ratio,kind:kind};
}
fn links(q:xp.Node,o:Spec,ratio:f64)->List<Seam> {
    var out:Buffer<Seam>=Buffer.empty();
    if q.right {out=out.push(seam(q.a,q.b,o.stretch,ratio,"stretch"));}
    if q.down {out=out.push(seam(q.a,q.c,o.stretch,ratio,"stretch"));}
    if q.right && q.down {
        out=out.push(seam(q.a,q.d,o.shear,ratio*1.3f64,"shear"));
        out=out.push(seam(q.b,q.c,o.shear,ratio*1.3f64,"shear"));
    }
    if q.bend_x {out=out.push(seam(q.a,q.a+2,o.bend,ratio*1.1f64,"bend"));}
    if q.bend_y {out=out.push(seam(q.a,q.a+2*o.nu,o.bend,ratio*1.1f64,"bend"));}
    return out.freeze();
}
fn index(n:u32)->List<u32> {
    let rows:Buffer<u32>=buffer_fill(n,0);
    return rows.freeze().map_indexed(fn(i)=>fn(x)=>i);
}
fn node(o:Spec,i:u32)->xp.Node {
    return xp.cloth_node(rem_or(i,o.nu,0),quot_or(i,o.nu,0),o.nu,o.nv,o.at,o.u,o.v);
}
pub fn leftEdge(o:Spec)->List<u32> {return index(o.nv).map(fn(j)=>j*o.nu);}
pub fn topEdge(o:Spec)->List<u32> {return index(o.nu);}
pub fn ratios(o:Spec,tear:fn(f64,f64)->f64)->List<f64> {
    return index(o.nu*o.nv).map(fn(i)=>tear(node(o,i).x,node(o,i).y));
}
// KIT.xpbd.clothGrid
pub fn clothGrid(o:Spec,tears:List<f64>)->Grid {
    var points:Buffer<r.Point>=Buffer.empty();
    var seams:Buffer<Seam>=Buffer.empty();
    var faces:Buffer<Triangle>=Buffer.empty();
    var horizontal:Buffer<u32>=Buffer.empty();
    var vertical:Buffer<u32>=Buffer.empty();
    var k:u32=0;
    for i in index(o.nu*o.nv) {
        let q=node(o,i);
        let row=links(q,o,tears.at_or(i,o.tear));
        points=points.push(q.p);
        horizontal=horizontal.push(if q.right {k} else {4294967295});
        vertical=vertical.push(if q.down {if q.right {k+1} else {k}} else {4294967295});
        if q.right && q.down {
            faces=faces.push(Triangle{a:q.a,b:q.b,c:q.c,diagonal:k+3});
            faces=faces.push(Triangle{a:q.b,b:q.d,c:q.c,diagonal:k+3});
        }
        for l in row {seams=seams.push(l);}
        k=k+length(row);
    }
    return Grid{points:points.freeze(),links:seams.freeze(),faces:faces.freeze(),
        horizontal:horizontal.freeze(),vertical:vertical.freeze()};
}
fn attach(rest:List<r.Point>,anchors:List<u32>)->List<solver.Target> {
    var mask:Buffer<Bool>=buffer_fill(length(rest),false);
    for i in anchors {if i<length(rest) {mask=mask.set(i,true);}}
    let held=mask.freeze();
    let ids=index(length(rest)).filter(fn(i)=>held.at_or(i,false));
    return ids.map(fn(i)=>solver.pin(i,rest.at_or(i,r.zero())));
}
fn bind(grid:Grid,anchors:List<u32>,mass:f64,cell:f64,air:f64)->solver.Net {
    let nodes=grid.points.map(fn(p)=>solver.point(p,1f64/mass,cell*0.35f64));
    let edges=grid.links.map(fn(l)=>solver.join(nodes,l.a,l.b,l.compliance,l.ratio));
    // The original panel keeps both triangles exposed to air after a
    // break. The diagonal ID is chart metadata, not a solver guard.
    let faces=grid.faces.map(fn(f)=>solver.face(f.a,f.b,f.c,air));
    return solver.Net{points:nodes,links:edges,faces:faces,pins:attach(grid.points,anchors),ties:[]};
}
// Pass leftEdge(o) for a flag, topEdge(o) for a collar, or [] when free.
// KIT.cloth
pub fn cloth(o:Spec,anchors:List<u32>,tears:List<f64>)->Sheet {
    let u=g.len(o.u);
    let v=g.len(o.v);
    let cell=r.max(u/f64_from_u32(o.nu-1),v/f64_from_u32(o.nv-1));
    let mass=if o.mass==0f64 {o.density*u*v/f64_from_u32(o.nu*o.nv)} else {o.mass};
    let grid=clothGrid(o,tears);
    return Sheet{shared:false,spec:o,grid:grid,net:bind(grid,anchors,mass,cell,o.air),cell:cell,mass:mass,base:0,edge:0};
}
pub fn shared(prefix:solver.Net,s:Sheet)->Sheet {
    return Sheet{..s,shared:true,net:solver.append(prefix,s.net),base:s.base+length(prefix.points),edge:s.edge+length(prefix.links)};
}
pub fn proxy(s:Sheet,anchors:List<u32>)->Sheet {
    return cloth(Spec{..s.spec,tear:0f64},anchors,[]);
}
pub fn restPose(s:Sheet)->List<r.Point> {return s.grid.points.map(fn(p)=>xp.stored(p));}

record Crossing {top:Bool,bottom:Bool,left:Bool,right:Bool,}
fn crossing(s:Sheet,i:u32,broken:List<Bool>)->Crossing {
    let h=s.grid.horizontal;
    let v=s.grid.vertical;
    return Crossing{top:broken.at_or(s.edge+h.at_or(i,0),false),
        bottom:broken.at_or(s.edge+h.at_or(i+s.spec.nu,0),false),
        left:broken.at_or(s.edge+v.at_or(i,0),false),right:broken.at_or(s.edge+v.at_or(i+1,0),false)};
}
record Surface {p:r.Point,normal:r.Point,tangent:r.Point,bitangent:r.Point,intact:Bool,}
fn lower(x:f64,count:u32)->u32 {
    return u32_from_f64(r.min(f64_from_u32(count-2),floor(x))).fold(fn(i)=>i,fn(e)=>0);
}
fn patch(s:Sheet,m:solver.Motion,i:u32,u:f64,v:f64)->Surface {
    let k=s.base+i;
    let x=m.positions;
    let a=x.at_or(k,r.zero());
    let b=x.at_or(k+1,r.zero());
    let c=x.at_or(k+s.spec.nu,r.zero());
    let d=x.at_or(k+s.spec.nu+1,r.zero());
    let top=g.lerp(a,b,u);
    let bottom=g.lerp(c,d,u);
    let du=g.lerp(r.sub(b,a),r.sub(d,c),v);
    let dv=r.sub(bottom,top);
    let n=g.norm(r.cross(du,dv),xp.norm(r.cross(s.spec.u,s.spec.v)));
    let q=crossing(s,i,m.broken);
    return Surface{p:g.lerp(top,bottom,v),normal:n,tangent:du,bitangent:dv,intact:!q.top && !q.bottom && !q.left && !q.right};
}
pub fn sample(s:Sheet,m:solver.Motion,u:f64,v:f64)->Surface {
    let x=u*f64_from_u32(s.spec.nu-1);
    let y=v*f64_from_u32(s.spec.nv-1);
    let i=lower(x,s.spec.nu);
    let j=lower(y,s.spec.nv);
    return patch(s,m,j*s.spec.nu+i,x-f64_from_u32(i),y-f64_from_u32(j));
}

// Each painted sample owns a corner of a cell. Across a tear its other
// weights are restricted to the connected component of that corner.
record Dab {corner:u32,owner:u32,u:f64,v:f64,weights:xp.Weights,colors:List<u32>,}
record Binding {dabs:List<Dab>,sun:r.Point,ambient:f64,gain:f64,radius:f64,thickness:f64,}
record Splat {position:r.Point,normal:r.Point,covariance:r.Matrix,color:u32,}
fn dab(o:Spec,per:u32,id:u32)->Dab {
    let cell=quot_or(id,per*per,0);
    let i=rem_or(cell,o.nu-1,0);
    let j=quot_or(cell,o.nu-1,0);
    let u=(f64_from_u32(rem_or(id,per,0))+0.5f64)/f64_from_u32(per);
    let v=(f64_from_u32(rem_or(quot_or(id,per,0),per,0))+0.5f64)/f64_from_u32(per);
    let owner:u32=if u<0.5f64 {0} else {1};
    let weights=xp.Weights{a:(1f64-u)*(1f64-v),b:u*(1f64-v),c:(1f64-u)*v,d:u*v};
    return Dab{corner:j*o.nu+i,owner:if v<0.5f64 {owner} else {owner+2},weights:weights,
        u:(f64_from_u32(i)+u)/f64_from_u32(o.nu-1),v:(f64_from_u32(j)+v)/f64_from_u32(o.nv-1),colors:[]};
}
fn paint(s:Sheet,per:u32)->Binding {
    let n=(s.spec.nu-1)*(s.spec.nv-1)*per*per;
    let radius=s.cell/f64_from_u32(per)*0.72f64;
    return Binding{dabs:index(n).map(fn(i)=>dab(s.spec,per,i)),sun:xp.norm(r.point(-0.5f64,0.7f64,0.5f64)),
        radius:radius,thickness:r.min(0.015f64,radius*0.3f64),ambient:0.3f64,gain:0.75f64};
}
// Ramps contain packed RGB values. An empty ramp omits the sample,
// matching a transparent area in the caller's pattern.
pub fn binding(s:Sheet,per:u32,pattern:fn(f64,f64)->List<u32>)->Binding {
    let q=paint(s,if per==0 {2} else {per});
    let rows=q.dabs.map(fn(d)=>Dab{..d,colors:pattern(d.u,d.v)});
    return Binding{..q,dabs:rows.filter(fn(d)=>length(d.colors)>0)};
}
fn normal(s:Sheet,x:List<r.Point>,i:u32)->r.Point {
    let k=i+s.base;
    let width=s.spec.nu;
    let col=rem_or(i,width,0);
    let a=if col==0 {k} else {k-1};
    let b=if col+1==width {k} else {k+1};
    let c=if i<width {k} else {k-width};
    let d=if i+width>=length(s.grid.points) {k} else {k+width};
    return xp.stored(xp.grid_normal(x.at_or(a,r.zero()),x.at_or(b,r.zero()),x.at_or(c,r.zero()),x.at_or(d,r.zero())));
}
pub fn normals(s:Sheet,x:List<r.Point>)->List<r.Point> {
    return s.grid.points.map_indexed(fn(i)=>fn(p)=>normal(s,x,i));
}
fn values(x:List<r.Point>,i:u32,width:u32,w:xp.Weights)->r.Point {
    return xp.interpolate(x.at_or(i,r.zero()),x.at_or(i+1,r.zero()),x.at_or(i+width,r.zero()),x.at_or(i+width+1,r.zero()),w);
}
fn covariance(n:r.Point,radius:f64,thickness:f64)->r.Matrix {
    let a=xp.covariance(n,radius,thickness);
    return r.axes(xp.stored(a.x),xp.stored(a.y),xp.stored(a.z));
}
fn pose(s:Sheet,m:solver.Motion,b:Binding,n:List<r.Point>,dab:Dab)->Splat {
    let edge=crossing(s,dab.corner,m.broken);
    let w=xp.tear(dab.weights,dab.owner,edge.top,edge.bottom,edge.left,edge.right);
    let p=values(m.positions,s.base+dab.corner,s.spec.nu,w);
    let normal=values(n,dab.corner,s.spec.nu,w);
    let shade=xp.shade(normal,b.sun,b.ambient,b.gain,length(dab.colors));
    let slot=u32_from_f64(shade.slot).fold(fn(i)=>i,fn(e)=>0);
    return Splat{position:xp.stored(p),normal:shade.normal,
        covariance:covariance(shade.normal,b.radius,b.thickness),color:dab.colors.at_or(slot,0)};
}
pub fn draw(s:Sheet,m:solver.Motion,b:Binding)->List<Splat> {
    let n=normals(s,m.positions);
    return b.dabs.map(fn(d)=>pose(s,m,b,n,d));
}
pub fn drawPose(s:Sheet,x:List<r.Point>,b:Binding)->Result<List<Splat>,String> {
    if !solver.valid(x,length(s.grid.points)) {return Err("A cloth pose needs one finite XYZ position per point");}
    let local=Sheet{..s,base:0,edge:0};
    return Ok(draw(local,solver.Motion{positions:x,velocities:[],broken:[]},b));
}

// The fixed splat layout can be reused on a solved pose only when no
// structural link can tear. Dynamic paint uses draw's live owner weights.
record FixedBinding {nu:u32,nv:u32,paint:Binding,}
pub fn splatBinding(s:Sheet,b:Binding)->Result<FixedBinding,String> {
    if s.spec.tear!=0f64 || foldl(s.grid.links,false,fn(l)=>fn(torn)=>torn || l.ratio!=0f64) {
        return Err("A fixed cloth splat binding needs a panel without tearing");
    }
    return Ok(FixedBinding{nu:s.spec.nu,nv:s.spec.nv,paint:b});
}

// ks-xpbd.linkGrid can register into an already running solver. Rebase
// both seam IDs and point IDs, without reinitializing the host's pose.
record MountedSheet {sheet:Sheet,sim:solver.Simulation,}
pub fn mount(host:solver.Simulation,o:Spec,anchors:List<u32>,tears:List<f64>)->MountedSheet {
    let panel=cloth(o,anchors,tears);
    let sim=solver.extend(host,panel.net);
    let live=Sheet{..panel,shared:true,net:sim.net,base:length(host.net.points),edge:length(host.net.links)};
    return MountedSheet{sheet:live,sim:sim};
}
