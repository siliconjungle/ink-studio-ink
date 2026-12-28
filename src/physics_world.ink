module StudioPhysicsWorld;

import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_math.ink" as m;
import "noise.ink" as noise;
import "physics_contacts.ink" as contact;
import "physics_solver.ink" as solver;
import "physics_xpbd.ink" as xp;
import "physics_cloth.ink" as cloth;
import "portworld_core.ink" as core;
import "physics_stamps.ink" as coat;
import "physics_colliders.ink" as hull;

// Random-access draws keep the procedural stream independent of chunk order.
pub fn draw(seed:u32,index:u32)->f64 {return noise.fraction(noise.random_word(seed,index));}

pub fn habitat(value:f64,lo:f64,hi:f64,fade:f64)->f64 {
    let gap=r.max(0f64,r.max(lo-value,value-hi));
    if gap==0f64 {return 1f64;}
    if fade==0f64 {return 0f64;}
    return r.max(0f64,1f64-gap/fade);
}
pub fn placement(a:r.Point,b:r.Point,t:r.Point)->r.Point {
    return r.point(a.x+t.x*(b.x-a.x),a.y+t.y*(b.y-a.y),a.z+t.z*(b.z-a.z));
}
pub fn jitter(p:r.Point,radius:f64,random:r.Point)->r.Point {
    return r.point(p.x+(2f64*random.x-1f64)*radius,p.y+(2f64*random.y-1f64)*radius,p.z+(2f64*random.z-1f64)*radius);
}
pub fn paint(amount:f64,brush:f64,strength:f64)->f64 {
    return amount*(1f64-strength)+brush*strength;
}
pub fn weighted(values:List<f64>,weights:List<f64>)->f64 {
    let terms=weights.map_indexed(fn(i)=>fn(w)=>w*values.at_or(i,0f64));
    return foldl(terms,0f64,fn(v)=>fn(total)=>total+v);
}
record Population { exclusion:f64, density:f64, }
pub fn population(global:f64,local:f64,reserved:Bool,biome:f64,density:f64,suitable:f64)->Population {
    let exclusion=1f64-(1f64-global)*(1f64-local);
    let value=biome*density*suitable*(1f64-exclusion);
    return Population{exclusion:exclusion,density:if reserved {0f64} else {value}};
}
pub fn score(random:f64,density:f64)->f64 {
    return -m.log(r.max(1e-12f64,1f64-random))/density;
}

// XZ cells own their lower face. Vertical bounds include both ends.
record Range { a:f64,b:f64, }
fn clip(old:Range,p:f64,d:f64,lo:f64,hi:f64,closed:Bool)->Range {
    if d==0f64 {
        if p<lo || p>hi || (p==hi && !closed) {return Range{a:1f64,b:0f64};}
        return old;
    }
    let a=(lo-p)/d;
    let b=(hi-p)/d;
    return Range{a:r.max(old.a,r.min(a,b)),b:r.min(old.b,r.max(a,b))};
}
record Segment { valid:Bool,a:r.Point,b:r.Point, }
pub fn segment(a:r.Point,b:r.Point,lo:r.Point,hi:r.Point)->Segment {
    let d=r.sub(b,a);
    let x=clip(Range{a:0f64,b:1f64},a.x,d.x,lo.x,hi.x,false);
    let y=clip(x,a.y,d.y,lo.y,hi.y,true);
    let z=clip(y,a.z,d.z,lo.z,hi.z,false);
    return Segment{valid:z.b>z.a,a:g.mad(a,d,z.a),b:g.mad(a,d,z.b)};
}
record Axis { i:f64,t:f64, }
fn axis(x:f64,origin:f64,cells:f64,cell:f64)->Axis {
    let q=if x==origin*cell {0f64} else {
        if x==(origin+cells)*cell {cells} else {g.clamp(x/cell-origin,0f64,cells)}
    };
    let i=r.min(cells-1f64,floor(q));
    return Axis{i:i,t:q-i};
}
record GridSample { base:r.Point,fraction:r.Point, }
pub fn grid_sample(p:r.Point,origin:r.Point,cells:r.Point,cell:f64)->GridSample {
    let x=axis(p.x,origin.x,cells.x,cell);
    let y=axis(p.y,origin.y,cells.y,cell);
    let z=axis(p.z,origin.z,cells.z,cell);
    return GridSample{base:r.point(x.i,y.i,z.i),fraction:r.point(x.t,y.t,z.t)};
}
pub fn interpolate(f:r.Point,values:List<f64>)->f64 {
    let a=1f64-f.x;
    let b=1f64-f.y;
    let c=1f64-f.z;
    return weighted(values,[a*b*c,f.x*b*c,a*f.y*c,f.x*f.y*c,a*b*f.z,f.x*b*f.z,a*f.y*f.z,f.x*f.y*f.z]);
}

record Lamp { point:r.Point, color:r.Point, radius:f64, strength:f64, wrap:f64, }
fn gain(light:Lamp,p:r.Point,n:r.Point)->f64 {
    let d=r.sub(light.point,p);
    let distance=g.len(d);
    if distance>=light.radius {return 0f64;}
    let facing=if distance==0f64 {1f64} else {r.max(0f64,r.dot(n,d)/distance)};
    let radial=1f64-distance/light.radius;
    return light.strength*(radial*radial)*(light.wrap+(1f64-light.wrap)*facing);
}
fn light_at(light:Lamp,p:r.Point,n:r.Point,rgb:r.Point)->r.Point {
    let power=gain(light,p,n);
    return r.point(light.color.x*(95f64+rgb.x*0.6f64)*power,
        light.color.y*(95f64+rgb.y*0.6f64)*power,light.color.z*(95f64+rgb.z*0.6f64)*power);
}
pub fn surface_lighting(rgb:r.Point,p:r.Point,n:r.Point,ambient:f64,lamps:List<Lamp>)->r.Point {
    let lit=foldl(lamps,r.scale(rgb,ambient),fn(light)=>fn(value)=>r.add(value,light_at(light,p,n,rgb)));
    return r.point(r.min(255f64,lit.x),r.min(255f64,lit.y),r.min(255f64,lit.z));
}

pub fn terrain(y:f64,height:f64,slope:f64)->f64 {return (y-height)*slope;}
pub fn support_kind(height:f64,root:f64,epsilon:f64)->Bool {return g.abs(height-root)<epsilon;}
pub fn surface_normal(px:f64,nx:f64,py:f64,ny:f64,pz:f64,nz:f64)->r.Point {
    return r.point(px-nx,py-ny,pz-nz);
}
pub fn scatter(p:r.Point,normal:r.Point,a:f64,b:f64,amount:f64)->r.Point {
    let axis=if g.abs(normal.y)>0.9f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    let tangent=g.unit(r.cross(normal,axis));
    let bitangent=r.cross(normal,tangent);
    return g.mad(g.mad(p,tangent,(a*2f64-1f64)*amount),bitangent,(b*2f64-1f64)*amount);
}
pub fn gradient(up:f64,down:f64,epsilon:f64)->f64 {return (up-down)/(2f64*epsilon);}
pub fn project(p:r.Point,normal:r.Point,distance:f64,slope:f64,amount:f64)->Segment {
    let delta=distance/slope;
    return Segment{valid:g.abs(delta)<=amount,a:g.mad(p,normal,-delta),b:p};
}
pub fn swatch(n:r.Point,sun:r.Point,size:u32)->u32 {
    return g.unsigned(floor(r.max(0f64,r.dot(n,sun))*f64_from_u32(size-1)+0.5f64));
}

// pu43-world-deformables.js. The immutable mesh carries the rest lengths
// and the guard topology. A checkpoint only needs each shape's live row.
record Config {
    system:String,ground:f64,gravity:r.Point,damping:f64,friction:f64,
    substeps:u32,trafficDuration:f64,wind:Bool,clearance:Bool,
    surfaceChannels:List<coat.Channel>,
}
pub fn settings()->Config {
    return Config{system:"fabric",ground:0f64,gravity:r.point(0f64,-9.81f64,0f64),damping:0.9f64,
        friction:0.2f64,substeps:8,trafficDuration:0.15f64,wind:false,clearance:false,surfaceChannels:[]};
}
record Anchor {name:String,node:u32,entity:String,socket:String,point:r.Point,}
record Pose {entity:String,socket:String,point:r.Point,rotation:r.Matrix,}
pub fn fixed(name:String,node:u32,point:r.Point)->Anchor {
    return Anchor{name:name,node:node,entity:"",socket:"",point:point};
}
pub fn socket(name:String,node:u32,entity:String,key:String,offset:r.Point)->Anchor {
    return Anchor{name:name,node:node,entity:entity,socket:key,point:offset};
}
record Collector {enabled:Bool,capacity:f64,rain:f64,drain:f64,density:f64,}
pub fn collector(capacity:f64)->Collector {
    return Collector{enabled:true,capacity:capacity,rain:0f64,drain:0f64,density:1000f64};
}
record Shape {
    id:String,entity:String,material:String,kind:String,style:String,support:Bool,radius:f64,mass:f64,
    grid:cloth.Spec,points:List<r.Point>,attachments:List<Anchor>,water:Collector,look:List<u32>,
    chart:String,stamps:List<coat.Stamp>,
}
pub fn sheet(id:String,grid:cloth.Spec)->Shape {
    return Shape{id:id,entity:id,material:"cloth",kind:"cloth",style:"",support:true,radius:0.04f64,
        mass:1f64,grid:grid,points:[],attachments:[],water:Collector{..collector(0f64),enabled:false},look:[],chart:"",stamps:[]};
}
pub fn fabricGrid(at:r.Point,u:r.Point,v:r.Point)->cloth.Spec {
    return cloth.Spec{..cloth.defaults(),nu:13,nv:9,air:1f64,at:at,u:u,v:v};
}
pub fn rope(id:String,points:List<r.Point>)->Shape {
    let spec=cloth.Spec{..cloth.defaults(),stretch:0f64,bend:0f64,air:1f64};
    return Shape{..sheet(id,spec),kind:"rope",material:"rope",points:points};
}
record Mesh {spec:Shape,net:solver.Net,stretch:List<u32>,chart:coat.Chart,uvs:List<coat.UV>,}
record World {config:Config,meshes:List<Mesh>,}
record Impulse {node:u32,impulse:r.Point,}
record Load {impulse:r.Point,traffic:u32,}
record Touch {source:String,point:r.Point,}
record Balance {captured:f64,drained:f64,spilled:f64,}
record Runoff {face:u32,kind:String,volume:f64,point:r.Point,}
record Body {
    id:String,motion:solver.Motion,attachments:List<Anchor>,pending:List<Impulse>,contacts:List<Touch>,
    water:List<f64>,balance:Balance,runoff:List<Runoff>,load:Load,stamps:List<coat.Stamp>,
}
record Event {
    kind:String,shape:String,entity:String,attachment:String,contact:String,reason:String,
    node:u32,link:u32,ratio:f64,point:r.Point,chart:String,channel:String,
}
record State {shapes:List<Body>,events:List<Event>,queued:List<Event>,}
fn finite(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x) && x>=lo && x<=hi;}
fn xyz(p:r.Point)->Bool {
    return finite(p.x,-10000000f64,10000000f64) && finite(p.y,-10000000f64,10000000f64) && finite(p.z,-10000000f64,10000000f64);
}
fn validSettings(c:Config)->Bool {
    return core.identifier(c.system) && finite(c.ground,-10000000f64,10000000f64) && xyz(c.gravity) &&
        finite(c.damping,0f64,100f64) && finite(c.friction,0f64,1f64) &&
        c.substeps>=1 && c.substeps<=64 && finite(c.trafficDuration,0f64,10f64);
}
fn validAttachments(rows:List<Anchor>,n:u32)->Bool {
    if length(rows)>n {return false;}
    var valid:Bool=true;
    var names:List<String>=[];
    var nodes:List<u32>=[];
    for a in rows {
        if !core.identifier(a.name) || a.node>=n || !xyz(a.point) {valid=false;}
        if a.entity!="" && !core.identifier(a.entity) {valid=false;}
        if a.socket!="" && (a.entity=="" || !core.identifier(a.socket)) {valid=false;}
        for name in names {if name==a.name {valid=false;}}
        for node in nodes {if node==a.node {valid=false;}}
        names=names.concat([a.name]);
        nodes=nodes.concat([a.node]);
    }
    return valid;
}
fn validWater(s:Shape)->Bool {
    let w=s.water;
    return !w.enabled || (s.kind=="cloth" && s.style!="net" && finite(w.capacity,0.001f64,10000f64) &&
        finite(w.rain,0f64,1000000f64) && finite(w.drain,0f64,100f64) && finite(w.density,0.001f64,1000000f64));
}
fn validRope(p:List<r.Point>)->Bool {
    if length(p)<2 || length(p)>96 {return false;}
    var valid:Bool=true;
    var i:u32=0;
    var prev:r.Point=r.zero();
    for v in p {
        if !xyz(v) || (i!=0 && g.dist(v,prev)<0.001f64) {valid=false;}
        i=i+1;
        prev=v;
    }
    return valid;
}
fn validGrid(o:cloth.Spec)->Bool {
    return xyz(o.at) && xyz(o.u) && xyz(o.v) && g.len(r.cross(o.u,o.v))>=0.001f64 &&
        o.nu>=2 && o.nv>=2 && o.nu<=25 && o.nv<=25;
}
fn validShape(s:Shape)->Bool {
    let o=s.grid;
    if !core.identifier(s.id) || !core.identifier(s.entity) || !core.identifier(s.material) {return false;}
    if length(s.look)>32 || length(s.look.filter(fn(i)=>i>255))>0 {return false;}
    if !finite(s.mass,0.001f64,1000000f64) || !finite(s.radius,0.001f64,10f64) || !validWater(s) {return false;}
    if !finite(o.stretch,0f64,1000000f64) || !finite(o.shear,0f64,1000000f64) || !finite(o.bend,0f64,1000000f64) {return false;}
    if !finite(o.air,0f64,100f64) || (o.tear!=0f64 && !finite(o.tear,1.0001f64,100f64)) {return false;}
    if s.kind=="rope" {return s.style=="" && validRope(s.points) && validAttachments(s.attachments,length(s.points));}
    return s.kind=="cloth" && (s.style=="" || s.style=="sheet" || s.style=="net") &&
        validGrid(o) && validAttachments(s.attachments,o.nu*o.nv);
}
fn protectedEdges(l:cloth.Seam,grid:cloth.Grid,nu:u32)->List<u32> {
    let a=l.a;
    let h=grid.horizontal;
    let v=grid.vertical;
    if l.kind=="bend" {
        return if l.b-a==2 {[h.at_or(a,0),h.at_or(a+1,0)]} else {[v.at_or(a,0),v.at_or(a+nu,0)]};
    }
    if l.kind=="shear" {
        let i=if l.b-a==nu+1 {a} else {a-1};
        return [h.at_or(i,0),v.at_or(i,0),h.at_or(i+nu,0),v.at_or(i+1,0)];
    }
    return [];
}
fn protectedFace(f:cloth.Triangle,links:List<solver.Link>,air:f64)->solver.Face {
    let diagonal=links.at_or(f.diagonal,solver.link(0,0,0f64,0f64,0f64));
    return solver.Face{..solver.face(f.a,f.b,f.c,air),guards:diagonal.guards.concat([f.diagonal])};
}
fn restChart(s:Shape,system:String,defs:List<coat.Channel>)->coat.Chart {
    if s.kind=="rope" {return coat.blank();}
    let id=if s.chart=="" {string_concat(string_concat(system,"/"),string_concat(s.id,"/sheet"))} else {s.chart};
    let size=coat.uv(g.len(s.grid.u),g.len(s.grid.v));
    return coat.chart(id,size,defs,s.stamps);
}
fn validChart(s:Shape,chart:coat.Chart)->Bool {
    if s.kind=="rope" {return s.chart=="" && length(chart.stamps)==0 && length(s.stamps)==0;}
    return coat.ready(chart);
}
fn topology(s:Shape,chart:coat.Chart)->Mesh {
    let o=s.grid;
    let line=s.kind=="rope";
    let grid=if line {cloth.Grid{points:s.points,links:[],faces:[],horizontal:[],vertical:[]}} else {cloth.clothGrid(o,[])};
    let mass=s.mass/f64_from_u32(length(grid.points));
    let nodes=grid.points.map(fn(p)=>solver.point(p,1f64/mass,s.radius));
    var links:Buffer<solver.Link>=Buffer.empty();
    var stretch:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    if line {
        for l in xp.ropeLinks(length(nodes),o.stretch,o.tear,o.bend,true) {
            let edge=solver.join(nodes,l.a,l.b,l.compliance,l.ratio);
            links=links.push(solver.Link{..edge,guards:l.guards});
            if l.kind=="stretch" {stretch=stretch.push(i);}
            i=i+1;
        }
    } else {
        for l in grid.links {
            let edge=solver.join(nodes,l.a,l.b,l.compliance,l.ratio);
            links=links.push(solver.Link{..edge,guards:protectedEdges(l,grid,o.nu)});
            if l.kind=="stretch" {stretch=stretch.push(i);}
            i=i+1;
        }
    }
    let edges=links.freeze();
    let faces=grid.faces.map(fn(f)=>protectedFace(f,edges,o.air));
    let uvs:List<coat.UV>=if line {[]} else {grid.points.map_indexed(fn(k)=>fn(p)=>coat.gridPoint(o.nu,o.nv,k))};
    return Mesh{spec:s,net:solver.Net{..solver.empty(),points:nodes,links:edges,faces:faces},
        stretch:stretch.freeze(),chart:chart,uvs:uvs};
}
// The typed runtime for the registered "deformables" system.
// pu43-world-deformables.js
pub fn deformables(config:Config,shapes:List<Shape>)->Result<World,String> {
    if !validSettings(config) || length(shapes)==0 || length(shapes)>24 {return Err("Invalid deformable world settings");}
    let defs=coat.channels(config.surfaceChannels)?;
    var valid:Bool=true;
    var count:u32=0;
    var names:List<String>=[];
    for s in shapes {
        if !validShape(s) || !validChart(s,restChart(s,config.system,defs)) {valid=false;}
        for id in names {if id==s.id {valid=false;}}
        names=names.concat([s.id]);
        count=count+(if s.kind=="rope" {length(s.points)} else {s.grid.nu*s.grid.nv});
    }
    if !valid {return Err("Invalid deformable shape or attachment");}
    if count>2048 {return Err("Deformable point budget exceeded");}
    return Ok(World{config:config,meshes:shapes.map(fn(s)=>topology(s,restChart(s,config.system,defs)))});
}

fn worldPoint(a:Anchor,poses:List<Pose>)->Option<r.Point> {
    if a.entity=="" {return Some(a.point);}
    var p:Option<r.Point>=None;
    for pose in poses {
        if pose.entity==a.entity && pose.socket==a.socket {
            p=Some(r.add(pose.point,r.apply(pose.rotation,a.point)));
        }
    }
    return p;
}
fn balance()->Balance {return Balance{captured:0f64,drained:0f64,spilled:0f64};}
pub fn blank()->Body {
    return Body{id:"",motion:solver.Motion{positions:[],velocities:[],broken:[]},attachments:[],
        pending:[],water:[],contacts:[],balance:balance(),runoff:[],load:Load{impulse:r.zero(),traffic:0},stamps:[]};
}
fn start(mesh:Mesh,poses:List<Pose>)->Body {
    var x:Buffer<r.Point>=buffer(mesh.net.points.map(fn(p)=>p.rest));
    for a in mesh.spec.attachments {
        let rest=x.at_or(a.node,r.zero());
        let point=worldPoint(a,poses).fold(fn(p)=>p,fn(unit)=>rest);
        x=x.set(a.node,xp.stored(point));
    }
    let v=buffer_fill(length(mesh.net.points),r.zero()).freeze();
    let flags=buffer_fill(length(mesh.net.links),false).freeze();
    let motion=solver.Motion{positions:x.freeze(),velocities:v,broken:flags};
    return Body{..blank(),id:mesh.spec.id,motion:motion,attachments:mesh.spec.attachments,stamps:mesh.chart.stamps,
        water:buffer_fill(length(mesh.net.faces),0f64).freeze()};
}
pub fn initial(world:World,poses:List<Pose>)->State {
    return State{shapes:world.meshes.map(fn(mesh)=>start(mesh,poses)),events:[],queued:[]};
}
pub fn motion(state:State,id:String)->Body {
    var body:Body=blank();
    for row in state.shapes {if row.id==id {body=row;}}
    return body;
}
fn vector(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn volume(x:f64)->Bool {return is_finite(x) && x>=0f64;}
fn validBody(mesh:Mesh,row:Body)->Bool {
    if !validChart(mesh.spec,coat.Chart{..mesh.chart,stamps:row.stamps}) {return false;}
    let n=length(mesh.net.points);
    let q=row.motion;
    if row.id!=mesh.spec.id || length(q.positions)!=n || length(q.velocities)!=n {return false;}
    if length(q.broken)!=length(mesh.net.links) || length(row.water)!=length(mesh.net.faces) {return false;}
    if !validAttachments(row.attachments,n) || length(row.pending)>1024 || !vector(row.load.impulse) || row.load.traffic>10000 {return false;}
    let accounting=row.balance;
    if !volume(accounting.captured) || !volume(accounting.drained) || !volume(accounting.spilled) {return false;}
    var valid:Bool=true;
    for p in q.positions {if !vector(p) {valid=false;}}
    for v in q.velocities {if !vector(v) {valid=false;}}
    for w in row.water {if !volume(w) {valid=false;}}
    for load in row.pending {if load.node>=n || !xyz(load.impulse) {valid=false;}}
    for touch in row.contacts {if !vector(touch.point) {valid=false;}}
    return valid;
}
// Rebind rows by shape ID. Contacts survive a checkpoint so resting
// points do not emit duplicate begin-contact events after restoration.
pub fn restore(world:World,rows:List<Body>)->Result<State,String> {
    if length(rows)!=length(world.meshes) {return Err("Invalid deformable checkpoint");}
    let source=State{shapes:rows,queued:[],events:[]};
    var sorted:Buffer<Body>=Buffer.empty();
    var valid:Bool=true;
    for mesh in world.meshes {
        let row=motion(source,mesh.spec.id);
        if !validBody(mesh,row) {valid=false;}
        sorted=sorted.push(row);
    }
    if !valid {return Err("Invalid deformable checkpoint");}
    return Ok(State{..source,shapes:sorted.freeze()});
}
fn intact(guards:List<u32>,broken:List<Bool>)->Bool {
    var live:Bool=true;
    for i in guards {if broken.at_or(i,false) {live=false;}}
    return live;
}
fn surface(mesh:Mesh,row:Body)->contact.Fabric {
    let q=row.motion;
    let s=mesh.spec;
    let faces=mesh.net.faces.map_indexed(fn(i)=>fn(f)=>contact.Cell{index:i,a:f.a,b:f.b,c:f.c,live:intact(f.guards,q.broken)});
    var strands:Buffer<contact.Cell>=Buffer.empty();
    for i in mesh.stretch {
        if !q.broken.at_or(i,true) {
            let l=mesh.net.links.at_or(i,solver.link(0,0,0f64,0f64,0f64));
            strands=strands.push(contact.Cell{index:i,a:l.a,b:l.b,c:l.b,live:true});
        }
    }
    return contact.Fabric{id:s.id,entity:s.entity,material:s.material,kind:s.kind,radius:s.radius,support:s.support,
        points:q.positions,faces:faces,strands:strands.freeze(),water:row.water,style:s.style,look:s.look,
        chart:coat.Chart{..mesh.chart,stamps:row.stamps},uvs:mesh.uvs};
}
pub fn surfaces(world:World,state:State)->List<contact.Fabric> {
    let rows=state.shapes;
    return world.meshes.map_indexed(fn(i)=>fn(mesh)=>surface(mesh,rows.at_or(i,blank())));
}
record Water {retained:f64,captured:f64,drained:f64,spilled:f64,error:f64,runoff:List<Runoff>,}
pub fn water(row:Body)->Water {
    let kept=foldl(row.water,0f64,fn(x)=>fn(sum)=>sum+x);
    let b=row.balance;
    return Water{retained:kept,captured:b.captured,drained:b.drained,spilled:b.spilled,
        error:b.captured-b.drained-b.spilled-kept,runoff:row.runoff};
}

fn event(mesh:Mesh,kind:String)->Event {
    return Event{kind:kind,shape:mesh.spec.id,entity:mesh.spec.entity,attachment:"",contact:"",
        reason:"",node:0,link:0,ratio:0f64,point:r.zero(),chart:"",channel:""};
}
fn anchorEvent(mesh:Mesh,a:Anchor,at:r.Point,reason:String)->Event {
    let kind=if reason=="" {"deformable-attach"} else {"deformable-detach"};
    return Event{..event(mesh,kind),attachment:a.name,node:a.node,point:at,reason:reason};
}
fn changed(s:State,i:u32,row:Body,actions:List<Event>)->State {
    return State{..s,shapes:buffer(s.shapes).set(i,row).freeze(),queued:s.queued.concat(actions)};
}
fn known(a:Anchor,poses:List<Pose>)->Bool {
    return worldPoint(a,poses).fold(fn(q)=>vector(q),fn(unit)=>false);
}
pub fn attach(world:World,s:State,id:String,a:Anchor,poses:List<Pose>)->Result<State,String> {
    var i:u32=0;
    var result:Result<State,String>=Err("Unknown deformable shape");
    for mesh in world.meshes {
        if mesh.spec.id==id {
            let row=s.shapes.at_or(i,blank());
            let anchors=row.attachments.concat([a]);
            if validAttachments(anchors,length(mesh.net.points)) && known(a,poses) {
                let note=anchorEvent(mesh,a,r.zero(),"");
                result=Ok(changed(s,i,Body{..row,attachments:anchors},[note]));
            } else {result=Err("Attachment target is missing or node or name is already attached");}
        }
        i=i+1;
    }
    return result;
}
pub fn detach(world:World,s:State,id:String,name:String)->Result<State,String> {
    var result:Result<State,String>=Err("Unknown deformable attachment");
    var i:u32=0;
    for mesh in world.meshes {
        if mesh.spec.id==id {
            let row=s.shapes.at_or(i,blank());
            let anchors=row.attachments.filter(fn(a)=>a.name!=name);
            for a in row.attachments {
                if a.name==name {
                    let note=anchorEvent(mesh,a,row.motion.positions.at_or(a.node,r.zero()),"command");
                    result=Ok(changed(s,i,Body{..row,attachments:anchors},[note]));
                }
            }
        }
        i=i+1;
    }
    return result;
}
pub fn load(s:State,id:String,node:u32,impulse:r.Point)->Result<State,String> {
    var i:u32=0;
    var result:Result<State,String>=Err("Invalid deformable impulse or pending load budget exceeded");
    for row in s.shapes {
        if row.id==id && node<length(row.motion.positions) && xyz(impulse) && length(row.pending)<1024 {
            let pending=row.pending.concat([Impulse{node:node,impulse:impulse}]);
            result=Ok(changed(s,i,Body{..row,pending:pending},[]));
        }
        i=i+1;
    }
    return result;
}
// World cuts use distance to a live structural span, including its
// interior. The stage solver's cut tests endpoints of every link.
fn cutSpans(s:State,mesh:Mesh,i:u32,p:r.Point,radius:f64)->State {
    let row=s.shapes.at_or(i,blank());
    let x=row.motion.positions;
    var flags:Buffer<Bool>=buffer(row.motion.broken);
    var events:Buffer<Event>=Buffer.empty();
    for k in mesh.stretch {
        let l=mesh.net.links.at_or(k,solver.link(0,0,0f64,0f64,0f64));
        let a=x.at_or(l.a,r.zero());
        let b=x.at_or(l.b,r.zero());
        if !flags.at_or(k,true) && contact.capsule_distance(p,a,b,radius)<=0f64 {
            flags=flags.set(k,true);
            events=events.push(Event{..event(mesh,"deformable-tear"),link:k,reason:"cut"});
        }
    }
    let q=solver.Motion{..row.motion,broken:flags.freeze()};
    return changed(s,i,Body{..row,motion:q},events.freeze());
}
pub fn cut(world:World,s:State,id:String,point:r.Point,radius:f64)->Result<State,String> {
    if !xyz(point) || !finite(radius,0.001f64,10000f64) {return Err("A cut needs a point and radius");}
    var result:Result<State,String>=Err("Unknown deformable shape");
    var i:u32=0;
    for mesh in world.meshes {
        if mesh.spec.id==id {result=Ok(cutSpans(s,mesh,i,point,radius));}
        i=i+1;
    }
    return result;
}

// A tick reads a single field snapshot. Missing bed and clearance probes
// fall back to the configured ground and to unoccupied space respectively.
record Sample {bed:f64,clearance:f64,source:String,rain:f64,wind:r.Point,}
pub fn openAir()->Sample {
    let missing=f64_from_bits(9218868437227405312);
    return Sample{bed:missing,clearance:missing,source:"",rain:0f64,wind:r.zero()};
}
record Obstacle {id:String,point:r.Point,rotation:r.Matrix,half:r.Point,radius:f64,end:r.Point,parts:hull.Geometry,}
pub fn box(id:String,point:r.Point,half:r.Point,rotation:r.Matrix)->Obstacle {
    return Obstacle{id:id,point:point,rotation:rotation,half:half,radius:0f64,end:point,parts:hull.nothing()};
}
pub fn solid(id:String,parts:hull.Geometry)->Obstacle {
    return Obstacle{..box(id,r.zero(),r.zero(),r.identity()),parts:parts};
}
pub fn capsule(id:String,a:r.Point,b:r.Point,radius:f64)->Obstacle {
    return Obstacle{..box(id,a,r.zero(),r.identity()),radius:radius,end:b};
}
// Grid dimensions count cells. Samples are ordered X, then Y, then Z
// on the corners of those cells. The origin is in cell coordinates.
record Fields {
    base:Sample,obstacles:List<Obstacle>,origin:r.Point,cell:f64,nx:u32,ny:u32,nz:u32,samples:List<Sample>,
}
pub fn fields()->Fields {
    return Fields{base:openAir(),obstacles:[],origin:r.zero(),cell:1f64,nx:0,ny:0,nz:0,samples:[]};
}
fn validFields(f:Fields)->Bool {
    if length(f.samples)==0 {return true;}
    let count=(1f64+f64_from_u32(f.nx))*(1f64+f64_from_u32(f.ny))*(1f64+f64_from_u32(f.nz));
    return f.nx>0 && f.ny>0 && f.nz>0 && is_finite(f.cell) && f.cell>0f64 &&
        vector(f.origin) && f64_from_u32(length(f.samples))==count;
}
fn lattice(f:Fields,p:r.Point)->Sample {
    if length(f.samples)==0 {return f.base;}
    let cells=r.point(f64_from_u32(f.nx),f64_from_u32(f.ny),f64_from_u32(f.nz));
    let q=grid_sample(p,f.origin,cells,f.cell);
    let stride=f.nx+1;
    let page=stride*(f.ny+1);
    let k=g.unsigned(q.base.x)+stride*g.unsigned(q.base.y)+page*g.unsigned(q.base.z);
    let indices:List<u32>=[k,k+1,k+stride,k+stride+1,k+page,k+page+1,k+page+stride,k+page+stride+1];
    let corners=indices.map(fn(i)=>f.samples.at_or(i,f.base));
    let t=q.fraction;
    let bed=interpolate(t,corners.map(fn(s)=>s.bed));
    let d=interpolate(t,corners.map(fn(s)=>s.clearance));
    let rain=interpolate(t,corners.map(fn(s)=>s.rain));
    let wx=interpolate(t,corners.map(fn(s)=>s.wind.x));
    let wy=interpolate(t,corners.map(fn(s)=>s.wind.y));
    let wz=interpolate(t,corners.map(fn(s)=>s.wind.z));
    return Sample{..f.base,bed:if is_finite(bed) {bed} else {f.base.bed},rain:rain,wind:r.point(wx,wy,wz),
        clearance:if is_finite(d) {d} else {f.base.clearance}};
}
fn gap(obstacle:Obstacle,p:r.Point)->f64 {
    if length(obstacle.parts.parts)>0 {return hull.distance(obstacle.parts,p,false);}
    if obstacle.radius>0f64 {return contact.capsule_distance(p,obstacle.point,obstacle.end,obstacle.radius);}
    return contact.box_distance(r.apply(r.transpose(obstacle.rotation),r.sub(p,obstacle.point)),obstacle.half);
}
pub fn probe(f:Fields,p:r.Point)->Sample {
    var hit:Sample=lattice(f,p);
    for obstacle in f.obstacles {
        let d=gap(obstacle,p);
        if !is_finite(hit.clearance) || d<hit.clearance {hit=Sample{..hit,clearance:d,source:obstacle.id};}
    }
    return hit;
}
fn floorAt(config:Config,sample:Sample)->f64 {return if is_finite(sample.bed) {sample.bed} else {config.ground};}
pub fn support(world:World,s:State,p:r.Point,low:f64,high:f64,exclude:String,bed:Sample,
    useGround:Bool,others:List<contact.Hit>)->Result<List<contact.Hit>,String> {
    if !is_finite(low) || !is_finite(high) || low>high {return Err("Invalid deformable support interval");}
    var hits:List<contact.Hit>=contact.columns(surfaces(world,s),p.x,p.z,low,high,exclude);
    if useGround {
        let y=floorAt(world.config,bed);
        if y>=low && y<=high {
            hits=contact.insert(hits,contact.floorHit(p,y));
        }
    } else {
        for h in others {hits=contact.insert(hits,h);}
    }
    return Ok(hits);
}
record Reaction {
    system:String,shape:String,face:Bool,index:u32,weights:r.Point,impulse:r.Point,body:String,point:r.Point,
    nodes:List<u32>,entity:String,
}
record Traffic {support:String,point:r.Point,weight:f64,}
record Input {poses:List<Pose>,loads:List<Reaction>,traffic:List<Traffic>,}
pub fn idle()->Input {return Input{poses:[],loads:[],traffic:[]};}
pub fn reaction(hit:contact.Hit,body:String,impulse:r.Point)->Reaction {
    let w=hit.weights;
    return Reaction{system:"",shape:hit.shape,face:hit.face,index:hit.index,impulse:impulse,body:body,nodes:hit.nodes,entity:body,
        weights:r.point(w.at_or(0,0f64),w.at_or(1,0f64),w.at_or(2,0f64)),point:hit.point};
}
pub fn direct(id:String,node:u32,impulse:r.Point)->Reaction {
    return Reaction{system:"",shape:id,face:false,index:node,weights:r.zero(),nodes:[node],entity:"",
        impulse:impulse,body:"",point:r.zero()};
}
fn validReaction(h:Reaction,mesh:Mesh)->Bool {
    if !xyz(h.impulse) {return false;}
    if !h.face {return h.index<length(mesh.net.points);}
    let w=h.weights;
    return h.index<length(mesh.net.faces) && finite(w.x,0f64,1f64) && finite(w.y,0f64,1f64) &&
        finite(w.z,0f64,1f64) && g.abs(w.x+w.y+w.z-1f64)<0.000001f64;
}
fn validInput(world:World,rows:Input)->Bool {
    var valid:Bool=true;
    for h in rows.loads {
        if h.system=="" || h.system==world.config.system {
            var found:Bool=false;
            for mesh in world.meshes {
                if mesh.spec.id==h.shape {found=validReaction(h,mesh);}
            }
            if !found {valid=false;}
        }
    }
    for item in rows.traffic {
        for mesh in world.meshes {
            if mesh.spec.id==item.support && (!xyz(item.point) || !finite(item.weight,0f64,1000000f64)) {valid=false;}
        }
    }
    return valid;
}

fn touched(rows:List<Touch>,source:String)->Bool {
    var found:Bool=false;
    for row in rows {if row.source==source {found=true;}}
    return found;
}
fn touch(rows:List<Touch>,source:String,point:r.Point)->List<Touch> {
    if touched(rows,source) {return rows;}
    return rows.concat([Touch{source:source,point:point}]);
}
fn addImpulse(rows:Buffer<r.Point>,i:u32,impulse:r.Point,weight:f64)->Buffer<r.Point> {
    let prev=rows.at_or(i,r.zero());
    return rows.set(i,g.mad(prev,impulse,weight));
}
fn nearestSeat(mesh:contact.Fabric,at:r.Point)->contact.Hit {
    let hits=contact.columns([mesh],at.x,at.z,at.y-0.35f64,at.y+0.35f64,"");
    var best:contact.Hit=contact.absent();
    for h in hits {if !best.hit || g.abs(h.point.y-at.y)<g.abs(best.point.y-at.y) {best=h;}}
    return best;
}
record Loads {impulses:List<r.Point>,contacts:List<Touch>,total:Load,}
fn forces(config:Config,s:contact.Fabric,old:Body,input:Input)->Loads {
    var impulses:Buffer<r.Point>=buffer_fill(length(s.points),r.zero());
    var contacts:List<Touch>=[];
    var count:u32=0;
    for h in old.pending {impulses=addImpulse(impulses,h.node,h.impulse,1f64);}
    for h in input.loads {
        if h.shape==s.id && (h.system=="" || h.system==config.system) {
            let face=s.faces.at_or(h.index,contact.Cell{index:0,a:0,b:0,c:0,live:false});
            if !h.face || face.live {
                if h.face {
                    impulses=addImpulse(impulses,face.a,h.impulse,h.weights.x);
                    impulses=addImpulse(impulses,face.b,h.impulse,h.weights.y);
                    impulses=addImpulse(impulses,face.c,h.impulse,h.weights.z);
                } else {impulses=addImpulse(impulses,h.index,h.impulse,1f64);}
                if h.body!="" && xyz(h.point) {contacts=touch(contacts,h.body,h.point);}
            }
        }
    }
    for t in input.traffic {
        if t.support==s.id {
            let h=nearestSeat(s,t.point);
            if h.hit {
                let impulse=r.scale(config.gravity,t.weight*config.trafficDuration);
                var i:u32=0;
                for node in h.nodes {
                    impulses=addImpulse(impulses,node,impulse,h.weights.at_or(i,0f64));
                    i=i+1;
                }
                count=count+1;
            }
        }
    }
    let values=impulses.freeze();
    let total=foldl(values,r.zero(),fn(v)=>fn(sum)=>r.add(sum,v));
    return Loads{impulses:values,contacts:contacts,total:Load{impulse:total,traffic:count}};
}

record Wet {masses:List<f64>,water:List<f64>,balance:Balance,runoff:List<Runoff>,}
record Deposit {incoming:f64,overflow:f64,drained:f64,kept:f64,center:r.Point,kind:String,}
fn deposit(f:contact.Cell,x:List<r.Point>,w:Collector,prev:f64,dt:f64,sample:Fields)->Deposit {
    let a=x.at_or(f.a,r.zero());
    let b=x.at_or(f.b,r.zero());
    let c=x.at_or(f.c,r.zero());
    let center=r.scale(r.add(r.add(a,b),c),1f64/3f64);
    if !f.live {return Deposit{incoming:0f64,overflow:prev,drained:0f64,kept:0f64,center:center,kind:"tear"};}
    let area=g.abs(r.cross(r.sub(b,a),r.sub(c,a)).y)*0.5f64;
    let rain=lattice(sample,center).rain;
    let extra=if is_finite(rain) {r.max(0f64,rain)} else {0f64};
    let incoming=area*(w.rain+extra)*dt;
    let total=prev+incoming;
    let held=r.min(total,area*w.capacity);
    let drain=held*(1f64-r.exp_negative(-w.drain*dt));
    return Deposit{incoming:incoming,overflow:total-held,drained:drain,kept:held-drain,center:center,kind:"overflow"};
}
fn wetMass(rows:Buffer<f64>,node:u32,extra:f64)->Buffer<f64> {
    let before=rows.at_or(node,0f64);
    return rows.set(node,before+extra);
}
fn runoffRows(rows:Buffer<Runoff>,i:u32,q:Deposit)->Buffer<Runoff> {
    var out:Buffer<Runoff>=rows;
    if q.overflow>0f64 {
        out=out.push(Runoff{face:i,kind:q.kind,volume:q.overflow,point:q.center});
    }
    if q.drained>0f64 {
        out=out.push(Runoff{face:i,kind:"drain",volume:q.drained,point:q.center});
    }
    return out;
}
fn account(b:Balance,q:Deposit)->Balance {
    return Balance{captured:b.captured+q.incoming,drained:b.drained+q.drained,spilled:b.spilled+q.overflow};
}
fn collect(s:Shape,old:Body,view:contact.Fabric,dt:f64,sample:Fields)->Wet {
    let n=length(view.points);
    var masses:Buffer<f64>=buffer_fill(n,s.mass/f64_from_u32(n));
    var held:Buffer<f64>=buffer(old.water);
    var now:Balance=old.balance;
    var runoff:Buffer<Runoff>=Buffer.empty();
    if s.water.enabled {
        for f in view.faces {
            let q=deposit(f,view.points,s.water,old.water.at_or(f.index,0f64),dt,sample);
            now=account(now,q);
            runoff=runoffRows(runoff,f.index,q);
            held=held.set(f.index,q.kept);
            let extra=q.kept*s.water.density/3f64;
            masses=wetMass(masses,f.a,extra);
            masses=wetMass(masses,f.b,extra);
            masses=wetMass(masses,f.c,extra);
        }
    }
    return Wet{masses:masses.freeze(),water:held.freeze(),balance:now,runoff:runoff.freeze()};
}
// Tension can sever a face during a substep, after rain has been added.
// In that case discharge at the new face centroid on this very tick.
fn spill(wet:Wet,mesh:Mesh,q:solver.Motion)->Wet {
    if !mesh.spec.water.enabled {return wet;}
    var discharge:Buffer<Runoff>=buffer(wet.runoff);
    var held:Buffer<f64>=buffer(wet.water);
    var spilled:f64=wet.balance.spilled;
    var i:u32=0;
    let x=q.positions;
    for f in mesh.net.faces {
        let amount=wet.water.at_or(i,0f64);
        if amount>0f64 && !intact(f.guards,q.broken) {
            let center=xp.mean(x.at_or(f.a,r.zero()),x.at_or(f.b,r.zero()),x.at_or(f.c,r.zero()));
            discharge=discharge.push(Runoff{face:i,kind:"tear",point:center,volume:amount});
            spilled=spilled+amount;
            held=held.set(i,0f64);
        }
        i=i+1;
    }
    return Wet{..wet,water:held.freeze(),runoff:discharge.freeze(),balance:Balance{..wet.balance,spilled:spilled}};
}

// pu43's per-node projector runs after the constraints on every substep.
// An endpoint outside a thin obstacle may have crossed both of its sides.
record Barrier {point:r.Point,depth:f64,source:String,}
fn clearance(value:Sample)->f64 {
    return if is_finite(value.clearance) {value.clearance} else {f64_from_bits(9218868437227405312)};
}
fn crossing(p:r.Point,previous:r.Point,radius:f64,field:Fields)->Barrier {
    let final=probe(field,p);
    let depth=radius-clearance(final);
    var hit:Barrier=Barrier{point:p,depth:depth,source:final.source};
    let change=r.sub(p,previous);
    let distance=g.len(change);
    var travelled:f64=0f64;
    if depth<=0f64 {
        for step in 0..18 {
            if travelled<distance {
                let along=g.mad(previous,change,travelled/distance);
                let probe=probe(field,along);
                let gap=clearance(probe)-radius;
                if gap<=0f64 {
                    if travelled!=0f64 {hit=Barrier{point:along,depth:-gap,source:probe.source};}
                    travelled=distance;
                } else {travelled=travelled+r.max(0.00001f64,gap*0.8f64);}
            }
        }
    }
    return hit;
}
fn shift(p:r.Point,d:r.Point,field:Fields)->f64 {
    let q=clearance(probe(field,r.add(p,d)))-clearance(probe(field,r.sub(p,d)));
    return if is_finite(q) {q} else {0f64};
}
fn wallNormal(p:r.Point,previous:r.Point,field:Fields)->r.Point {
    let e=0.005f64;
    let dx=shift(p,r.point(e,0f64,0f64),field);
    let dy=shift(p,r.point(0f64,e,0f64),field);
    let dz=shift(p,r.point(0f64,0f64,e),field);
    return g.norm(r.point(dx,dy,dz),g.norm(r.sub(previous,p),r.point(0f64,1f64,0f64)));
}
record Projection {point:r.Point,contacts:List<Touch>,}
fn projectNode(c:Config,p:r.Point,previous:r.Point,radius:f64,contacts:List<Touch>,field:Fields)->Projection {
    let ground=floorAt(c,lattice(field,p));
    var at:r.Point=p;
    var seen:List<Touch>=contacts;
    if p.y<ground+radius {
        at=r.point(p.x+(previous.x-p.x)*c.friction,ground+radius,p.z+(previous.z-p.z)*c.friction);
        seen=touch(seen,"ground",r.point(at.x,ground,at.z));
    }
    if !c.clearance {return Projection{point:at,contacts:seen};}
    let hit=crossing(at,previous,radius,field);
    if hit.depth<0f64 {return Projection{point:at,contacts:seen};}
    let normal=wallNormal(hit.point,previous,field);
    let lateral=contact.tangent(r.sub(hit.point,previous),normal);
    let source=if hit.source=="" {"clearance"} else {hit.source};
    let next=touch(seen,source,g.mad(hit.point,normal,-radius));
    let final=g.mad(g.mad(hit.point,normal,hit.depth),lateral,-c.friction);
    return Projection{point:final,contacts:next};
}
record Turn {sim:solver.Simulation,contacts:List<Touch>,}
fn projectBatch(c:Config,s:solver.Simulation,contacts:List<Touch>,h:f64,field:Fields)->Turn {
    var x:Buffer<r.Point>=buffer(s.motion.positions);
    var seen:List<Touch>=contacts;
    var i:u32=0;
    for node in s.net.points {
        if node.weight!=0f64 {
            let p=s.motion.positions.at_or(i,node.rest);
            let q=projectNode(c,p,s.previous.at_or(i,p),node.radius,seen,field);
            x=x.set(i,q.point);
            seen=q.contacts;
        }
        i=i+1;
    }
    return Turn{sim:solver.finish(s,x.freeze(),h),contacts:seen};
}
record Binding {attached:List<Anchor>,pins:List<solver.Target>,events:List<Event>,}
fn bind(mesh:Mesh,old:Body,poses:List<Pose>)->Binding {
    var anchors:Buffer<Anchor>=Buffer.empty();
    var pins:Buffer<solver.Target>=Buffer.empty();
    var events:Buffer<Event>=Buffer.empty();
    for a in old.attachments {
        let point=worldPoint(a,poses);
        let previous=old.motion.positions.at_or(a.node,r.zero());
        if point.fold(fn(p)=>true,fn(unit)=>false) {
            anchors=anchors.push(a);
            pins=pins.push(solver.pin(a.node,point.fold(fn(p)=>p,fn(unit)=>previous)));
        } else {events=events.push(anchorEvent(mesh,a,previous,"target-lost"));}
    }
    return Binding{attached:anchors.freeze(),pins:pins.freeze(),events:events.freeze()};
}
fn liveNet(mesh:Mesh,binding:Binding,masses:List<f64>)->solver.Net {
    let nodes=mesh.net.points.map_indexed(fn(i)=>fn(node)=>solver.Point{..node,weight:1f64/masses.at_or(i,1f64)});
    return solver.Net{..mesh.net,points:nodes,pins:binding.pins};
}
fn options(c:Config,dt:f64)->solver.Options {
    let required:f64=0f64-floor((0f64-dt)*120f64);
    let count=g.unsigned(r.min(128f64,r.max(f64_from_u32(c.substeps),required)));
    return solver.Options{..solver.defaults(),gravity:c.gravity,damp:c.damping,friction:c.friction,
        substeps:count,fixed:true,substepPins:true};
}
record Interval {time:f64,dt:f64,}
record Plan {config:Config,clock:Interval,h:xp.Step,from:List<r.Point>,accelerations:List<r.Point>,}
fn substep(previous:Turn,plan:Plan,i:u32,field:Fields)->Turn {
    let t=plan.clock.time-plan.clock.dt+f64_from_u32(i+1)*plan.h.h;
    let mix=r.sat(1f64+(t-plan.clock.time)/plan.clock.dt);
    let from=plan.from;
    let pins=previous.sim.net.pins.map(fn(a)=>g.lerp(from.at_or(a.index,a.at),a.at,mix));
    let drive=solver.Drive{..solver.idle(),pins:pins,forces:plan.accelerations};
    let s=solver.driven(previous.sim,drive,plan.h.h);
    let wind=solver.sample(s,t,plan.config.wind,fn(at,time)=>lattice(field,at).wind);
    let predicted=solver.predict(s,plan.h,drive,wind);
    return projectBatch(plan.config,predicted,previous.contacts,plan.h.h,field);
}
fn advance(c:Config,clock:Interval,net:solver.Net,old:Body,loads:Loads,masses:List<f64>,field:Fields)->Turn {
    let opts=options(c,clock.dt);
    let fresh=solver.sim(net,opts);
    let sim=solver.restoreMotion(fresh,old.motion).fold(fn(q)=>q,fn(reason)=>fresh);
    let forces=loads.impulses.map_indexed(fn(i)=>fn(a)=>r.scale(a,1f64/(masses.at_or(i,1f64)*clock.dt)));
    let h=xp.timestep(clock.dt,opts.substeps,true,opts.damp);
    let plan=Plan{config:c,clock:clock,h:h,from:old.motion.positions,accelerations:forces};
    let first=Turn{sim:sim,contacts:loads.contacts};
    return repeat_until(opts.substeps,first,fn(q)=>false,fn(i)=>fn(q)=>substep(q,plan,i,field));
}

fn notices(mesh:Mesh,old:Body,moved:Turn)->List<Event> {
    var result:Buffer<Event>=Buffer.empty();
    for tear in moved.sim.tears {
        result=result.push(Event{..event(mesh,"deformable-tear"),link:tear.index,ratio:tear.ratio});
    }
    for h in moved.contacts {
        if !touched(old.contacts,h.source) {
            result=result.push(Event{..event(mesh,"deformable-contact"),contact:h.source,point:h.point});
        }
    }
    return result.freeze();
}
record ResultRow {body:Body,events:List<Event>,}
fn turn(c:Config,clock:Interval,mesh:Mesh,old:Body,input:Input,field:Fields)->ResultRow {
    let view=surface(mesh,old);
    let loads=forces(c,view,old,input);
    let wet=collect(mesh.spec,old,view,clock.dt,field);
    let binding=bind(mesh,old,input.poses);
    let net=liveNet(mesh,binding,wet.masses);
    let moved=advance(c,clock,net,old,loads,wet.masses,field);
    let motion=moved.sim.motion;
    let drained=spill(wet,mesh,motion);
    let row=Body{..old,motion:motion,pending:[],contacts:moved.contacts,attachments:binding.attached,
        balance:drained.balance,water:drained.water,runoff:drained.runoff,load:loads.total};
    return ResultRow{body:row,events:binding.events.concat(notices(mesh,old,moved))};
}
// Each load is resolved against the pre-step surfaces.
pub fn stepWith(world:World,s:State,input:Input,dt:f64,time:f64,field:Fields)->Result<State,String> {
    if !is_finite(dt) || dt<=0f64 || !is_finite(time) {return Err("Invalid deformable time step");}
    if !validFields(field) {return Err("Invalid deformable field grid");}
    if !validInput(world,input) {return Err("Invalid deformable load event");}
    if length(world.meshes)!=length(s.shapes) {return Err("Invalid deformable checkpoint");}
    let clock=Interval{time:time,dt:dt};
    var rows:Buffer<Body>=Buffer.empty();
    var events:List<Event>=s.queued;
    var ok:Bool=true;
    var i:u32=0;
    for mesh in world.meshes {
        let old=s.shapes.at_or(i,blank());
        if !validBody(mesh,old) {ok=false;} else {
            let next=turn(world.config,clock,mesh,old,input,field);
            if !volume(next.body.balance.captured) {ok=false;}
            rows=rows.push(next.body);
            events=events.concat(next.events);
        }
        i=i+1;
    }
    if !ok {return Err("Invalid deformable state or rain overflow");}
    return Ok(State{shapes:rows.freeze(),events:events,queued:[]});
}
pub fn step(world:World,s:State,input:Input,dt:f64,time:f64)->Result<State,String> {
    return stepWith(world,s,input,dt,time,fields());
}

// pu4-world-mechanics.js. Multiple contacts on the same face coalesce
// before dispatch so momentum and the contact centroid are preserved.
fn addReaction(rows:List<Reaction>,next:Reaction)->List<Reaction> {
    var out:Buffer<Reaction>=Buffer.empty();
    var merged:Bool=false;
    for prev in rows {
        if prev.body==next.body && prev.shape==next.shape && prev.index==next.index && prev.system==next.system {
            let total=r.add(prev.impulse,next.impulse);
            let ratio=g.len(next.impulse)/g.len(total);
            let p=g.lerp(prev.point,next.point,ratio);
            let weights=g.lerp(prev.weights,next.weights,ratio);
            out=out.push(Reaction{..next,point:p,impulse:total,weights:weights});
            merged=true;
        } else {out=out.push(prev);}
    }
    if !merged {out=out.push(next);}
    return out.freeze();
}
pub fn reactions(world:World,path:contact.Passage)->List<Reaction> {
    var out:List<Reaction>=[];
    for impact in path.impacts {
        let item=reaction(impact.seat,path.body.id,impact.impulse);
        out=addReaction(out,Reaction{..item,system:world.config.system});
    }
    return out;
}

// A removed panel no longer supplies a barycentric correspondence. Its
// original chart remains available for direct UV reads and subsequent edits.
fn clothAt(world:World,id:String)->Result<Mesh,String> {
    var found:Result<Mesh,String>=Err("Unknown cloth shape");
    for mesh in world.meshes {
        if mesh.spec.id==id && mesh.spec.kind=="cloth" {found=Ok(mesh);}
    }
    return found;
}
pub fn surfaceState(world:World,state:State,id:String,p:coat.UV)->Result<coat.Sample,String> {
    let item=clothAt(world,id)?;
    let row=motion(state,id);
    return coat.sample(coat.Chart{..item.chart,stamps:row.stamps},p);
}
pub fn surfaceFace(world:World,state:State,id:String,index:u32,weights:List<f64>)->Result<coat.Sample,String> {
    let item=clothAt(world,id)?;
    let row=motion(state,id);
    let f=item.net.faces.at_or(index,solver.face(0,0,0,0f64));
    if index>=length(item.net.faces) || !intact(f.guards,row.motion.broken) {return Err("Removed or unknown cloth face");}
    let nodes=[f.a,f.b,f.c];
    let corners=nodes.map(fn(i)=>item.uvs.at_or(i,coat.uv(-1f64,-1f64)));
    let p=coat.correspondence(corners,weights)?;
    return coat.sample(coat.Chart{..item.chart,stamps:row.stamps},p);
}
pub fn stamp(world:World,s:State,id:String,edit:coat.Stamp)->Result<State,String> {
    let item=clothAt(world,id)?;
    if edit.window!=coat.full() {return Err("Cloth stamps need a local UV brush");}
    let row=motion(s,id);
    let chart=coat.append(coat.Chart{..item.chart,stamps:row.stamps},edit)?;
    let note=Event{..event(item,"surface-stamped"),chart:chart.id,channel:edit.channel};
    let i:u32=repeat_until(length(s.shapes),0,fn(k)=>s.shapes.at_or(k,blank()).id==id,fn(k)=>fn(j)=>j+1);
    if i>=length(s.shapes) {return Err("Missing deformable state");}
    return Ok(changed(s,i,Body{..row,stamps:chart.stamps},[note]));
}
