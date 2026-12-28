module StudioPhysicsRuntime;
import "rig.ink" as r;
import "portsocial_runtime.ink" as records;
import "portagents_observations.ink" as measures;
import "portworld_core.ink" as core;
import "physics_mechanics.ink" as m;
import "physics_joints.ink" as gear;
import "physics_world.ink" as w;
import "physics_groups.ink" as group;
import "physics_contacts.ink" as contact;
import "physics_boxpaint.ink" as boxpaint;
import "physics_stamps.ink" as coat;

// pu2-world-run.js. Registrations select a native typed factory. A scene
// can bind several revisions of either factory under distinct kind names.
record Factory {kind:String,revision:u32,operator:String,}
record Registry {rows:List<Factory>,}
pub fn factory(kind:String,revision:u32,operator:String)->Factory {
    return Factory{kind:kind,revision:revision,operator:operator};
}
pub fn emptyRegistry()->Registry {return Registry{rows:[]};}
pub fn registration(book:Registry,kind:String,revision:u32)->Factory {
    var selected:Factory=factory("",0,"");
    for row in book.rows {
        if selected.kind=="" && row.kind==kind && (revision==0 || revision==row.revision) {selected=row;}
    }
    return selected;
}
// KIT.world.runtime.register
pub fn register(book:Registry,row:Factory)->Result<Registry,String> {
    if !core.identifier(row.kind) || row.revision==0 || registration(book,row.kind,row.revision).kind!="" ||
        (row.operator!="mechanics" && row.operator!="deformables") {return Err("Invalid or duplicate physics registration");}
    return Ok(Registry{rows:book.rows.concat([row])});
}
pub fn builtin()->Registry {
    return Registry{rows:[factory("mechanics",1,"mechanics"),factory("deformables",1,"deformables")]};
}
record Rigid {kind:String,revision:u32,config:m.Config,input:m.Input,}
record Fabric {
    kind:String,revision:u32,config:w.Config,shapes:List<w.Shape>,fields:w.Fields,
    clearance:String,supports:List<String>,
}
record Connection {from:String,to:String,delay:u32,}
record Scene {
    id:String,seed:f64,revision:String,historyEnabled:Bool,dt:f64,rigs:List<Rigid>,fabrics:List<Fabric>,connections:List<Connection>,poses:List<w.Pose>,
    historyLimit:u32,commands:List<Command>,
}
pub fn mechanics(config:m.Config)->Rigid {return Rigid{kind:"mechanics",revision:0,config:config,input:m.idle()};}
pub fn deformables(config:w.Config,shapes:List<w.Shape>)->Fabric {
    return Fabric{kind:"deformables",revision:0,config:config,shapes:shapes,fields:w.fields(),clearance:"",supports:[]};
}
pub fn connect(from:String,to:String)->Connection {return Connection{from:from,to:to,delay:0};}
pub fn scene(dt:f64)->Scene {
    return Scene{id:"world",seed:1f64,revision:"",historyEnabled:true,dt:dt,rigs:[],fabrics:[],connections:[],poses:[],historyLimit:10000,commands:[]};
}
record Link {source:u32,target:u32,traffic:Bool,delay:u32,}
record Plan {scene:Scene,registry:Registry,ports:Ports,rigs:List<m.Rig>,fabrics:List<w.World>,links:List<Link>,}
pub fn port(system:String,key:String)->String {return string_concat(system,string_concat("/",key));}
record Descriptor {path:String,kind:String,initial:f64,}
record Ports {inputs:List<Descriptor>,outputs:List<Descriptor>,}
fn descriptor(system:String,key:String,kind:String,initial:f64)->Descriptor {
    return Descriptor{path:port(system,key),kind:kind,initial:initial};
}
fn jointPorts(id:String,q:gear.Mount,old:Ports)->Ports {
    let initial=if q.position {q.at} else {q.speed};
    let drive=descriptor(id,string_concat("drive.",q.id),"number",initial);
    let speed=descriptor(id,string_concat("speed.",q.id),"number",0f64);
    let stalled=descriptor(id,string_concat("stalled.",q.id),"bool",0f64);
    var inputs:List<Descriptor>=old.inputs.concat([drive]);
    var outputs:List<Descriptor>=old.outputs.concat([speed,stalled]);
    if q.power {
        inputs=inputs.concat([descriptor(id,string_concat("power.",q.id),"number",0f64)]);
        outputs=outputs.concat([descriptor(id,string_concat("power-demand.",q.id),"number",0f64),
            descriptor(id,string_concat("power-draw.",q.id),"number",0f64),
            descriptor(id,string_concat("power-limited.",q.id),"bool",0f64)]);
    }
    if q.externalLoad {
        inputs=inputs.concat([descriptor(id,string_concat("external-load.",q.id),"number",0f64)]);
        outputs=outputs.concat([descriptor(id,string_concat("load.",q.id),"number",0f64)]);
    }
    return Ports{inputs:inputs,outputs:outputs};
}
fn rigPorts(cfg:m.Config,prev:Ports)->Ports {
    let id=cfg.system;
    var events:List<Descriptor>=prev.outputs;
    if cfg.contacts {events=events.concat([descriptor(id,"contacts","event",0f64)]);}
    if cfg.impacts {events=events.concat([descriptor(id,"impacts","event",0f64)]);}
    if cfg.measure {events=events.concat([descriptor(id,"contact-samples","event",0f64)]);}
    if length(cfg.deformables)>0 {events=events.concat([descriptor(id,"deformable-loads","event",0f64)]);}
    let base=Ports{..prev,outputs:events};
    let joined=foldl(cfg.joints,base,fn(q)=>fn(old)=>jointPorts(id,q,old));
    let forces=cfg.forces.map(fn(q)=>descriptor(id,string_concat("force.",q.id),"number",q.input));
    return Ports{..joined,inputs:joined.inputs.concat(forces)};
}
fn scenePorts(src:Scene)->Ports {
    let seed=Ports{inputs:[],outputs:[]};
    let rigs=foldl(src.rigs,seed,fn(q)=>fn(old)=>rigPorts(q.config,old));
    let rows=foldl(src.fabrics,rigs.inputs,fn(q)=>fn(old)=>old.concat([
        descriptor(q.config.system,"loads","event",0f64),descriptor(q.config.system,"traffic","event",0f64)]));
    return Ports{..rigs,inputs:rows};
}
fn exposes(rows:List<Descriptor>,key:String,kind:String)->Bool {
    return foldl(rows,false,fn(q)=>fn(ok)=>ok || (q.path==key && q.kind==kind));
}
fn rigIds(src:Scene)->List<String> {return src.rigs.map(fn(q)=>q.config.system);}
fn fabricIds(src:Scene)->List<String> {return src.fabrics.map(fn(q)=>q.config.system);}
fn lookup(ids:List<String>,key:String)->u32 {
    return repeat_until(length(ids),0,fn(i)=>ids.at_or(i,"")==key,fn(i)=>fn(k)=>k+1);
}
fn sourceOf(ids:List<String>,name:String,field:String)->String {
    return foldl(ids,"",fn(id)=>fn(found)=>if port(id,field)==name {id} else {found});
}
fn reads(src:Scene,id:String)->String {return sourceOf(fabricIds(src),id,"surfaces");}
fn clearanceOf(src:Scene,f:Fabric)->String {return sourceOf(rigIds(src),f.clearance,"clearance");}
fn validSupport(src:Scene,f:Fabric,key:String)->Bool {
    let id=sourceOf(rigIds(src).concat(fabricIds(src)),key,"support");
    return id!="" && id!=f.config.system;
}
fn fabricWorld(book:Registry,src:Scene,f:Fabric)->Result<w.World,String> {
    if registration(book,f.kind,f.revision).operator!="deformables" {return Err("Unregistered deformable operator");}
    if f.clearance!="" && clearanceOf(src,f)=="" {return Err("Invalid mechanics clearance field");}
    if length(f.supports)>16 || !foldl(f.supports,true,fn(k)=>fn(ok)=>ok && validSupport(src,f,k)) {
        return Err("Invalid accompanying support field");
    }
    if !w.validFields(f.fields) {return Err("Invalid deformable environment");}
    let cfg=w.Config{..f.config,clearance:f.clearance!="" || f.config.clearance};
    return w.deformables(cfg,f.shapes);
}
fn rigidWorld(book:Registry,src:Scene,q:Rigid)->Result<m.Rig,String> {
    if registration(book,q.kind,q.revision).operator!="mechanics" {return Err("Unregistered mechanics operator");}
    let fields=q.config.deformables.map(fn(s)=>reads(src,s));
    if !m.validNames(fields) {return Err("Expected unique deformable surface fields");}
    if !m.validInput(q.input) || length(q.input.fields)!=0 {return Err("Invalid mechanical input");}
    return m.create(m.Config{..q.config,deformables:fields});
}
fn bind(src:Scene,ports:Ports,link:Connection)->Result<Link,String> {
    let rigs=rigIds(src);
    let sheets=fabricIds(src);
    let wheels=sourceOf(sheets,link.to,"traffic");
    let traffic=wheels!="";
    let target=if traffic {wheels} else {sourceOf(sheets,link.to,"loads")};
    let source=sourceOf(rigs,link.from,if traffic {"contacts"} else {"deformable-loads"});
    if link.delay>3600 || target=="" || source=="" {return Err("Invalid physics port or connection delay");}
    let i=lookup(rigs,source);
    if !exposes(ports.outputs,link.from,"event") || !exposes(ports.inputs,link.to,"event") {return Err("Unavailable event port");}
    return Ok(Link{source:i,target:lookup(sheets,target),traffic:traffic,delay:link.delay});
}
fn checkedRigs(src:Scene,book:Registry)->Result<List<m.Rig>,String> {
    let empty:List<m.Rig>=[];
    let seed:Result<List<m.Rig>,String>=Ok(empty);
    return foldl(src.rigs,seed,fn(rig)=>fn(old)=>addRig(old,rigidWorld(book,src,rig)));
}
fn addRig(old:Result<List<m.Rig>,String>,next:Result<m.Rig,String>)->Result<List<m.Rig>,String> {
    let rows=old?;
    let row=next?;
    return Ok(rows.concat([row]));
}
fn checkedFabrics(src:Scene,book:Registry)->Result<List<w.World>,String> {
    let empty:List<w.World>=[];
    let seed:Result<List<w.World>,String>=Ok(empty);
    return foldl(src.fabrics,seed,fn(f)=>fn(old)=>addSheet(old,fabricWorld(book,src,f)));
}
fn addSheet(old:Result<List<w.World>,String>,next:Result<w.World,String>)->Result<List<w.World>,String> {
    let rows=old?;
    let row=next?;
    return Ok(rows.concat([row]));
}
fn addLink(old:Result<List<Link>,String>,next:Result<Link,String>)->Result<List<Link>,String> {
    let rows=old?;
    let row=next?;
    if foldl(rows,false,fn(prev)=>fn(hit)=>hit || (prev.target==row.target && prev.traffic==row.traffic)) {
        return Err("More than one connection feeds an input");
    }
    return Ok(rows.concat([row]));
}
fn validBook(book:Registry)->Bool {
    var seen:Registry=emptyRegistry();
    var ok:Bool=true;
    for row in book.rows {
        let next=register(seen,row);
        if next.fold(fn(q)=>false,fn(e)=>true) {ok=false;}
        seen=next.fold(fn(q)=>q,fn(e)=>seen);
    }
    return ok;
}
pub fn compile(book:Registry,src:Scene)->Result<Plan,String> {
    if !validBook(book) {return Err("Invalid physics registry");}
    if !is_finite(src.seed) || trunc(src.seed)!=src.seed || src.seed>9007199254740991f64 ||
        src.seed< -9007199254740991f64 {return Err("World seed must be a safe integer");}
    let names=rigIds(src).concat(fabricIds(src));
    if !core.identifier(src.id) || !is_finite(src.dt) || src.dt<=0f64 || src.dt>1f64 ||
        length(names)>10000 || !m.validNames(names) {return Err("Invalid world id, clock or system names");}
    if src.historyLimit==0 || src.historyLimit>100000 {return Err("Invalid world history limit");}
    let rigs=checkedRigs(src,book)?;
    let fabrics=checkedFabrics(src,book)?;
    let seed:Result<List<Link>,String>=Ok([]);
    let ports=scenePorts(src);
    let links=foldl(src.connections,seed,fn(edge)=>fn(rows)=>addLink(rows,bind(src,ports,edge)))?;
    let plan=Plan{scene:src,registry:book,ports:ports,rigs:rigs,fabrics:fabrics,links:links};
    if !validQueue(plan,src.commands,0) {return Err("Invalid initial world command");}
    return Ok(plan);
}
// KIT.world.runtime.validate
pub fn modelInterface(src:Scene)->Result<Plan,String> {return compile(builtin(),src);}
pub fn validate(src:Scene)->Result<Plan,String> {return modelInterface(src);}
pub fn validateWith(book:Registry,src:Scene)->Result<Scene,String> {
    let checked=compile(book,src)?;
    return Ok(checked.scene);
}

record Command {
    tick:u32,system:String,action:String,key:String,face:String,anchor:w.Anchor,edit:coat.Stamp,
    point:r.Point,angular:r.Point,radius:f64,node:u32,value:f64,
}
pub fn command(tick:u32,system:String,action:String,key:String)->Command {
    return Command{tick:tick,system:system,action:action,key:key,face:"",anchor:w.fixed("",0,r.zero()),
        edit:coat.scalar("",0f64,coat.rectangle(coat.full())),point:r.zero(),angular:r.zero(),radius:0f64,node:0,value:0f64};
}
pub fn impulse(tick:u32,system:String,id:String,linear:r.Point,angular:r.Point)->Command {
    return Command{..command(tick,system,"impulse",id),point:linear,angular:angular};
}
pub fn stamp(tick:u32,system:String,id:String,face:String,edit:coat.Stamp)->Command {
    return Command{..command(tick,system,"surface-stamp",id),face:face,edit:edit};
}
pub fn input(tick:u32,system:String,port:String,value:f64)->Command {
    return Command{..command(tick,system,"input",port),value:value};
}
record Event {
    tick:u32,system:String,kind:String,body:String,joint:String,shape:String,entity:String,
    chart:String,channel:String,face:String,point:r.Point,node:u32,link:u32,reason:String,contact:String,attachment:String,
}
record Signal {loads:List<w.Reaction>,traffic:List<w.Traffic>,}
record Queue {pending:List<Signal>,}
record Frame {
    tick:u32,rigs:List<m.State>,fabrics:List<w.State>,inputs:List<m.Input>,fields:List<w.Fields>,
    delays:List<Queue>,pending:List<Command>,events:List<Event>,history:List<Event>,dropped:u32,
}
// A trace retains typed world revisions, rather than hashes of JS source.
record Watch {id:String,system:String,body:String,path:String,ticks:List<u32>,}
record Observation {tick:u32,time:f64,observation:String,status:String,value:r.Point,}
record Revision {tick:u32,time:f64,world:Scene,}
record Submission {tick:u32,count:u32,}
record Actions {tick:u32,time:f64,commands:List<Command>,}
record Cadence {system:String,calls:u32,seconds:f64,}
record Timing {dt:f64,fromTick:u32,toTick:u32,fromTime:f64,toTime:f64,steps:List<Cadence>,}
record Evidence {
    enabled:Bool,version:u32,id:String,seed:f64,watch:List<Watch>,revisions:List<Revision>,
    submissions:List<Submission>,actions:List<Actions>,observations:List<Observation>,timing:Timing,
}
record Run {
    plan:Plan,origin:Frame,originRevision:String,frame:Frame,added:List<Command>,
    evidence:Evidence,playback:List<Actions>,slots:List<measures.Slot>,
}
record Checkpoint {version:u32,world:Scene,frame:Frame,}
record Recording {version:u32,evidence:Evidence,registry:Registry,origin:Checkpoint,commands:List<Command>,end:Checkpoint,}
fn emptySignal()->Signal {return Signal{loads:[],traffic:[]};}
fn noQueue()->Queue {return Queue{pending:[]};}
fn noFabric()->w.State {return w.State{events:[],shapes:[],queued:[]};}
fn noScene()->w.World {return w.World{config:w.settings(),meshes:[]};}
fn noRig()->m.Rig {
    return m.Rig{config:m.settings([]),plan:gear.Plan{spec:[],owners:[],drives:[]},
        defs:[],atlas:[],advanced:false,continuous:false};
}
fn queue(link:Link)->Queue {
    return Queue{pending:buffer_fill(link.delay,emptySignal()).freeze()};
}
fn rigidAt(plan:Plan,id:String)->u32 {return lookup(rigIds(plan.scene),id);}
fn fabricAt(plan:Plan,id:String)->u32 {return lookup(fabricIds(plan.scene),id);}
fn socketFrame(p:w.Pose,locations:List<w.Pose>)->w.Pose {
    if p.socket=="" {return p;}
    let fallback=w.Pose{entity:p.entity,socket:"",point:r.zero(),rotation:r.identity()};
    let root=foldl(locations,fallback,fn(q)=>fn(prev)=>if q.entity==p.entity && q.socket=="" {q} else {prev});
    return w.Pose{..p,point:r.add(root.point,r.apply(root.rotation,p.point)),rotation:root.rotation};
}
// The initial anchor query sees authored entity poses. During a tick it
// sees the last committed mechanics pose, composed with local sockets.
fn poses(src:Scene,rigs:List<m.State>)->List<w.Pose> {
    let authored=src.poses.filter(fn(p)=>p.socket=="");
    let base=foldl(rigs,authored,fn(row)=>fn(old)=>old.concat(m.poses(row)));
    let sockets=src.poses.filter(fn(p)=>p.socket!="").map(fn(p)=>socketFrame(p,base));
    return base.concat(sockets);
}
fn initial(plan:Plan)->Frame {
    let src=plan.scene;
    let authored=poses(src,[]);
    return Frame{tick:0,rigs:plan.rigs.map(fn(q)=>m.initial(q)),fabrics:plan.fabrics.map(fn(q)=>w.initial(q,authored)),
        inputs:src.rigs.map(fn(q)=>q.input),fields:src.fabrics.map(fn(q)=>q.fields),delays:plan.links.map(fn(q)=>queue(q)),
        pending:packed(src.commands),events:[],history:[],dropped:0};
}
pub fn createWith(book:Registry,src:Scene)->Result<Run,String> {
    let prepared=compile(book,src)?;
    let frame=initial(prepared);
    return Ok(begin(prepared,frame));
}
// KIT.world.runtime.create
pub fn create(src:Scene)->Result<Run,String> {return createWith(builtin(),src);}
pub fn mechanicsState(run:Run,id:String)->m.State {return run.frame.rigs.at_or(rigidAt(run.plan,id),m.empty());}
pub fn fabricState(run:Run,id:String)->w.State {return run.frame.fabrics.at_or(fabricAt(run.plan,id),noFabric());}
pub fn body(run:Run,system:String,id:String)->group.Body {return m.body(mechanicsState(run,system),id);}
pub fn motion(run:Run,system:String,id:String)->w.Body {return w.motion(fabricState(run,system),id);}
fn field(plan:Plan,frame:Frame,id:String)->group.Sheet {
    let i=fabricAt(plan,id);
    let cfg=plan.fabrics.at_or(i,noScene());
    let state=frame.fabrics.at_or(i,noFabric());
    return group.Sheet{system:id,surfaces:w.surfaces(cfg,state)};
}
pub fn surfaces(run:Run,id:String)->List<contact.Fabric> {return field(run.plan,run.frame,id).surfaces;}
pub fn surfaceState(run:Run,system:String,id:String,p:coat.UV)->Result<coat.Sample,String> {
    let world=run.plan.fabrics.at_or(fabricAt(run.plan,system),noScene());
    return w.surfaceState(world,fabricState(run,system),id,p);
}
pub fn surfaceFace(run:Run,system:String,id:String,face:u32,weights:List<f64>)->Result<coat.Sample,String> {
    let world=run.plan.fabrics.at_or(fabricAt(run.plan,system),noScene());
    return w.surfaceFace(world,fabricState(run,system),id,face,weights);
}
pub fn boxSurface(run:Run,system:String,id:String,p:r.Point,side:String)->Result<boxpaint.Reading,String> {
    let state=mechanicsState(run,system);
    return m.surfaceState(state,id,false,side,None,Some(p));
}
record Request {p:r.Point,low:f64,high:f64,exclude:String,}
record Column {rows:List<contact.Hit>,sources:List<String>,}
fn column(run:Run,key:String,req:Request)->Result<Column,String> {
    let rig=sourceOf(rigIds(run.plan.scene),key,"support");
    if rig!="" {
        let model=run.plan.rigs.at_or(rigidAt(run.plan,rig),noRig());
        let rows=m.supportAt(model,mechanicsState(run,rig),req.p,req.low,req.high)?;
        return Ok(Column{rows:rows,sources:[]});
    }
    let id=sourceOf(fabricIds(run.plan.scene),key,"support");
    if id=="" {return Err("Unknown support field");}
    let index=fabricAt(run.plan,id);
    let world=run.plan.fabrics.at_or(index,noScene());
    let spec=run.plan.scene.fabrics.at_or(index,deformables(w.settings(),[]));
    let bed=w.probe(run.frame.fields.at_or(index,w.fields()),req.p);
    let rows=w.support(world,fabricState(run,id),req.p,req.low,req.high,req.exclude,bed,length(spec.supports)==0,[])?;
    return Ok(Column{rows:rows,sources:spec.supports});
}
// pu1-world-query.js guards each active path. Sibling references may
// intentionally share a provider and still contribute independent rows.
record Probe {key:String,active:List<String>,}
record Batch {todo:List<Probe>,rows:List<contact.Hit>,}
fn visit(run:Run,req:Request,old:Result<Batch,String>,item:Probe)->Result<Batch,String> {
    let batch=old?;
    if lookup(item.active,item.key)<length(item.active) {return Err("Cyclic query dependency");}
    let next=column(run,item.key,req)?;
    let path=item.active.concat([item.key]);
    let children=next.sources.map(fn(key)=>Probe{key:key,active:path});
    let rows=foldl(next.rows,batch.rows,fn(row)=>fn(prev)=>contact.insert(prev,row));
    return Ok(Batch{todo:batch.todo.concat(children),rows:rows});
}
fn layer(run:Run,req:Request,old:Result<Batch,String>)->Result<Batch,String> {
    let previous=old?;
    let initial:Result<Batch,String>=Ok(Batch{todo:[],rows:previous.rows});
    return foldl(previous.todo,initial,fn(item)=>fn(q)=>visit(run,req,q,item));
}
pub fn support(run:Run,system:String,p:r.Point,low:f64,high:f64,exclude:String)->Result<List<contact.Hit>,String> {
    let req=Request{p:p,low:low,high:high,exclude:exclude};
    let first=Probe{key:port(system,"support"),active:[]};
    let seed:Result<Batch,String>=Ok(Batch{todo:[first],rows:[]});
    let done=repeat_until(32,seed,fn(q)=>q.fold(fn(v)=>length(v.todo)==0,fn(e)=>true),fn(i)=>fn(q)=>layer(run,req,q))?;
    if length(done.todo)>0 {return Err("Support query depth exceeded");}
    return Ok(done.rows);
}

fn validEdit(edit:coat.Stamp,defs:List<coat.Channel>)->Bool {
    return edit.window==coat.full() && coat.validStamp(coat.named(defs,edit.channel),edit);
}
fn validClothAction(world:w.World,cmd:Command)->Bool {
    var ok:Bool=false;
    for item in world.meshes {
        if item.spec.id==cmd.key {
            let n=length(item.net.points);
            if cmd.action=="attach" {ok=w.validAttachments([cmd.anchor],n);}
            if cmd.action=="detach" {ok=core.identifier(cmd.anchor.name);}
            if cmd.action=="load" {ok=cmd.node<n && w.xyz(cmd.point);}
            if cmd.action=="cut" {ok=w.xyz(cmd.point) && w.finite(cmd.radius,0.001f64,10000f64);}
            if cmd.action=="surface-stamp" {ok=item.spec.kind=="cloth" && validEdit(cmd.edit,item.chart.defs);}
        }
    }
    return ok;
}
fn matchesPort(key:String,prefix:String,id:String)->Bool {return key==string_concat(prefix,id);}
fn validRigAction(rig:m.Rig,cmd:Command)->Bool {
    if !core.identifier(cmd.key) {return false;}
    if cmd.action=="detach" {return gear.finds(rig.plan.spec,cmd.key,false)<length(rig.plan.spec);}
    if cmd.action=="impulse" {return group.finite(cmd.point) && group.finite(cmd.angular);}
    let b=group.find(rig.config.bodies,cmd.key);
    if !b.simple {return false;}
    if cmd.action=="reshape" {
        return group.finite(cmd.point) && contact.min3(cmd.point.x,cmd.point.y,cmd.point.z)>=0.005f64 &&
            contact.max3(cmd.point.x,cmd.point.y,cmd.point.z)<=1e4f64;
    }
    return cmd.action=="surface-stamp" && boxpaint.isFace(cmd.face) && validEdit(cmd.edit,rig.defs);
}
fn accepted(plan:Plan,cmd:Command,tick:u32)->Bool {
    if cmd.tick<=tick || cmd.tick>10000000 {return false;}
    if cmd.system=="world" && cmd.action=="patch-revision" {return true;}
    let i=rigidAt(plan,cmd.system);
    if cmd.action=="input" {
        return i<length(plan.rigs) && is_finite(cmd.value) && exposes(plan.ports.inputs,port(cmd.system,cmd.key),"number");
    }
    if i<length(plan.rigs) {return validRigAction(plan.rigs.at_or(i,noRig()),cmd);}
    let j=fabricAt(plan,cmd.system);
    return j<length(plan.fabrics) && validClothAction(plan.fabrics.at_or(j,noScene()),cmd);
}
fn validQueue(plan:Plan,commands:List<Command>,tick:u32)->Bool {
    return length(commands)<=100000 && foldl(commands,true,fn(cmd)=>fn(ok)=>ok && accepted(plan,cmd,tick));
}
// Validate a whole batch before changing the pending list. Commands at
// equal ticks run in insertion order, including across schedule calls.
pub fn schedule(run:Run,commands:List<Command>)->Result<Run,String> {
    if length(run.frame.pending)+length(commands)>100000 || !validQueue(run.plan,commands,run.frame.tick) {
        return Err("Invalid scheduled physics command or command budget exceeded");
    }
    let frame=Frame{..run.frame,pending:run.frame.pending.concat(commands)};
    let submitted=submit(run.evidence,run.frame.tick,length(commands));
    return Ok(Run{..run,frame:frame,added:run.added.concat(commands),evidence:submitted});
}
fn applyRigid(rig:m.Rig,s:m.State,cmd:Command)->Result<m.State,String> {
    if cmd.action=="impulse" {return m.impulse(s,cmd.key,cmd.point,cmd.angular);}
    if cmd.action=="detach" {return m.detach(rig,s,cmd.key);}
    if cmd.action=="reshape" {return m.reshape(s,cmd.key,cmd.point);}
    let edit=boxpaint.Edit{body:cmd.key,side:cmd.face,stamp:cmd.edit};
    return m.stamp(rig,s,edit);
}
fn applyCloth(world:w.World,s:w.State,cmd:Command,at:List<w.Pose>)->Result<w.State,String> {
    if cmd.action=="attach" {return w.attach(world,s,cmd.key,cmd.anchor,at);}
    if cmd.action=="detach" {return w.detach(world,s,cmd.key,cmd.anchor.name);}
    if cmd.action=="load" {return w.load(s,cmd.key,cmd.node,cmd.point);}
    if cmd.action=="cut" {return w.cut(world,s,cmd.key,cmd.point,cmd.radius);}
    return w.stamp(world,s,cmd.key,cmd.edit);
}
fn updateSignal(rows:List<gear.Signal>,id:String,cmd:Command)->gear.Signal {
    let q=foldl(rows,gear.signal(id),fn(v)=>fn(prev)=>if v.joint==id {v} else {prev});
    if matchesPort(cmd.key,"drive.",id) {return gear.Signal{..q,drive:true,value:cmd.value};}
    if matchesPort(cmd.key,"power.",id) {return gear.Signal{..q,power:cmd.value};}
    if matchesPort(cmd.key,"external-load.",id) {return gear.Signal{..q,load:cmd.value};}
    return q;
}
fn updateForce(rows:List<m.Reading>,id:String,cmd:Command)->m.Reading {
    let q=foldl(rows,m.reading(id),fn(v)=>fn(prev)=>if v.id==id {v} else {prev});
    return if matchesPort(cmd.key,"force.",id) {m.Reading{..q,override:true,input:cmd.value}} else {q};
}
fn controls(plan:Plan,frame:Frame,i:u32,cmd:Command)->Frame {
    let cfg=plan.rigs.at_or(i,noRig()).config;
    let old=frame.inputs.at_or(i,m.idle());
    let signals=cfg.joints.map(fn(q)=>updateSignal(old.drives,q.id,cmd));
    let forces=cfg.forces.map(fn(q)=>updateForce(old.forces,q.id,cmd));
    let next=m.Input{..old,drives:signals,forces:forces};
    return Frame{..frame,inputs:buffer(frame.inputs).set(i,next).freeze()};
}
fn action(plan:Plan,before:Result<Frame,String>,cmd:Command)->Result<Frame,String> {
    let frame=before?;
    if cmd.tick!=frame.tick+1 || (cmd.system=="world" && cmd.action=="patch-revision") {return Ok(frame);}
    let i=rigidAt(plan,cmd.system);
    if cmd.action=="input" {return Ok(controls(plan,frame,i,cmd));}
    if i<length(plan.rigs) {
        let q=applyRigid(plan.rigs.at_or(i,noRig()),frame.rigs.at_or(i,m.empty()),cmd)?;
        let events=q.queued.map(fn(e)=>rigEvent(frame.tick+1,cmd.system,e));
        let fresh=m.State{..q,queued:[]};
        return Ok(Frame{..frame,rigs:buffer(frame.rigs).set(i,fresh).freeze(),events:frame.events.concat(events)});
    }
    let j=fabricAt(plan,cmd.system);
    let at=poses(plan.scene,frame.rigs);
    let next=applyCloth(plan.fabrics.at_or(j,noScene()),frame.fabrics.at_or(j,noFabric()),cmd,at)?;
    let events=next.queued.map(fn(e)=>clothEvent(frame.tick+1,cmd.system,e));
    let fresh=w.State{..next,queued:[]};
    return Ok(Frame{..frame,fabrics:buffer(frame.fabrics).set(j,fresh).freeze(),events:frame.events.concat(events)});
}

fn message(tick:u32,system:String,kind:String)->Event {
    return Event{tick:tick,system:system,kind:kind,body:"",shape:"",entity:"",joint:"",chart:"",channel:"",face:"",
        point:r.zero(),node:0,link:0,reason:"",contact:"",attachment:""};
}
fn rigEvent(tick:u32,id:String,e:m.Event)->Event {
    return Event{..message(tick,id,e.kind),body:e.body,joint:e.joint,face:e.face,chart:e.chart,channel:e.channel};
}
fn clothEvent(tick:u32,id:String,e:w.Event)->Event {
    return Event{..message(tick,id,e.kind),shape:e.shape,entity:e.entity,point:e.point,chart:e.chart,channel:e.channel,
        node:e.node,link:e.link,reason:e.reason,contact:e.contact,attachment:e.attachment};
}
fn eventsFor(plan:Plan,frame:Frame,id:String)->List<Event> {
    let i=rigidAt(plan,id);
    if i<length(frame.rigs) {
        return frame.rigs.at_or(i,m.empty()).events.map(fn(e)=>rigEvent(frame.tick,id,e));
    }
    let j=fabricAt(plan,id);
    return frame.fabrics.at_or(j,noFabric()).events.map(fn(e)=>clothEvent(frame.tick,id,e));
}
fn emitted(plan:Plan,frame:Frame)->List<Event> {
    let order=core.agent_order([rigIds(plan.scene),fabricIds(plan.scene)]);
    let start:List<Event>=[];
    return foldl(order,start,fn(item)=>fn(old)=>old.concat(eventsFor(plan,frame,item.id)));
}
fn source(frame:Frame,link:Link)->Signal {
    let s=frame.rigs.at_or(link.source,m.empty());
    if link.traffic {return Signal{loads:[],traffic:m.traffic(s)};}
    return Signal{loads:s.loads,traffic:[]};
}
fn signal(frame:Frame,link:Link,i:u32)->Signal {
    if link.delay==0 {return source(frame,link);}
    return frame.delays.at_or(i,noQueue()).pending.at_or(0,emptySignal());
}
fn delayed(frame:Frame,link:Link,i:u32)->Queue {
    if link.delay==0 {return noQueue();}
    let pending=frame.delays.at_or(i,noQueue()).pending.drop(1);
    return Queue{pending:pending.concat([source(frame,link)])};
}
fn arriving(plan:Plan,frame:Frame,index:u32,at:List<w.Pose>)->w.Input {
    var result:w.Input=w.Input{..w.idle(),poses:at};
    var i:u32=0;
    for link in plan.links {
        if link.target==index {
            let batch=signal(frame,link,i);
            result=w.Input{..result,loads:result.loads.concat(batch.loads),traffic:result.traffic.concat(batch.traffic)};
        }
        i=i+1;
    }
    return result;
}
fn fields(plan:Plan,frame:Frame,index:u32)->w.Fields {
    let region=frame.fields.at_or(index,w.fields());
    let config=plan.scene.fabrics.at_or(index,deformables(w.settings(),[]));
    if config.clearance=="" {return region;}
    let i=rigidAt(plan,clearanceOf(plan.scene,config));
    let extra=m.obstacles(frame.rigs.at_or(i,m.empty()));
    return w.Fields{..region,obstacles:region.obstacles.concat(extra)};
}
// Read all fields from the same pre-integration frame. A held output and a
// one-slot delay both expose the previous tick on the default world clock.
fn controlInput(plan:Plan,frame:Frame,i:u32)->m.Input {
    let rig=plan.rigs.at_or(i,noRig());
    let surfaces=rig.config.deformables.map(fn(id)=>field(plan,frame,id));
    return m.Input{..frame.inputs.at_or(i,m.idle()),fields:surfaces};
}
fn steppedRig(before:Result<List<m.State>,String>,next:Result<m.State,String>)->Result<List<m.State>,String> {
    let rows=before?;
    let row=next?;
    return Ok(rows.concat([row]));
}
fn nextFabric(plan:Plan,frame:Frame,i:u32,at:List<w.Pose>,before:Result<List<w.State>,String>)->Result<List<w.State>,String> {
    let rows=before?;
    let world=plan.fabrics.at_or(i,noScene());
    let old=frame.fabrics.at_or(i,noFabric());
    let input=arriving(plan,frame,i,at);
    let dt=plan.scene.dt;
    let row=w.stepWith(world,old,input,dt,f64_from_u32(frame.tick+1)*dt,fields(plan,frame,i))?;
    return Ok(rows.concat([row]));
}
fn integrate(plan:Plan,frame:Frame)->Result<Frame,String> {
    let candidates=plan.rigs.map_indexed(fn(i)=>fn(rig)=>
        m.step(rig,frame.rigs.at_or(i,m.empty()),controlInput(plan,frame,i),plan.scene.dt));
    let rigSeed:Result<List<m.State>,String>=Ok([]);
    let rigs=foldl(candidates,rigSeed,fn(next)=>fn(rows)=>steppedRig(rows,next))?;
    let at=poses(plan.scene,frame.rigs);
    let clothSeed:Result<List<w.State>,String>=Ok([]);
    let fabrics=repeat_until(length(plan.fabrics),clothSeed,fn(s)=>false,fn(i)=>fn(old)=>nextFabric(plan,frame,i,at,old))?;
    let next=Frame{..frame,rigs:rigs,fabrics:fabrics,tick:frame.tick+1,pending:frame.pending.filter(fn(cmd)=>cmd.tick>frame.tick+1)};
    let events=frame.events.concat(emitted(plan,next));
    let all=if plan.scene.historyEnabled {frame.history.concat(events)} else {frame.history};
    let excess=if length(all)>plan.scene.historyLimit {length(all)-plan.scene.historyLimit} else {0};
    let delays=plan.links.map_indexed(fn(i)=>fn(link)=>delayed(next,link,i));
    return Ok(Frame{..next,events:events,history:all.drop(excess),dropped:frame.dropped+excess,delays:delays});
}
fn commands(run:Run)->Result<Frame,String> {
    let seed:Result<Frame,String>=Ok(Frame{..run.frame,events:[]});
    return foldl(run.frame.pending,seed,fn(cmd)=>fn(old)=>action(run.plan,old,cmd));
}
pub fn step(run:Run)->Result<Run,String> {
    if run.frame.tick>=10000000 {return Err("Tick budget exceeded");}
    let frame=commands(run)?;
    let next=integrate(run.plan,frame)?;
    let active=run.frame.pending.filter(fn(c)=>c.tick==next.tick);
    let scene=patched(run.plan.scene,active);
    let current=Run{..run,plan:Plan{..run.plan,scene:scene},frame:next};
    return deliver(publish(current,active));
}
record Playhead {run:Run,error:String,}
fn commit(old:Playhead,next:Result<Run,String>)->Playhead {
    return next.fold(fn(run)=>Playhead{run:run,error:""},fn(e)=>Playhead{..old,error:e});
}
pub fn advance(run:Run,to:u32)->Result<Run,String> {
    if to<run.frame.tick || to>10000000 {return Err("Invalid target tick");}
    let cursor=Playhead{run:run,error:""};
    let result=repeat_until(to-run.frame.tick,cursor,fn(q)=>q.error!="",fn(i)=>fn(q)=>commit(q,step(q.run)));
    if result.error!="" {return Err(result.error);}
    return Ok(result.run);
}
fn validDelay(plan:Plan,link:Link,q:Queue)->Bool {
    if length(q.pending)!=link.delay {return false;}
    let scene=plan.fabrics.at_or(link.target,noScene());
    var valid:Bool=true;
    for value in q.pending {
        if (link.traffic && length(value.loads)>0) || (!link.traffic && length(value.traffic)>0) {valid=false;}
        if !w.validInput(scene,w.Input{poses:[],loads:value.loads,traffic:value.traffic}) {valid=false;}
    }
    return valid;
}
fn validFrame(plan:Plan,frame:Frame)->Bool {
    if length(frame.rigs)!=length(plan.rigs) || length(frame.fabrics)!=length(plan.fabrics) ||
        length(frame.inputs)!=length(plan.rigs) || length(frame.fields)!=length(plan.fabrics) ||
        length(frame.delays)!=length(plan.links) {return false;}
    if frame.tick>10000000 || !validQueue(plan,frame.pending,frame.tick) || length(frame.history)>plan.scene.historyLimit {return false;}
    if !foldl(frame.inputs,true,fn(input)=>fn(ok)=>ok && m.validInput(input) && length(input.fields)==0) {return false;}
    if !foldl(frame.fields,true,fn(field)=>fn(ok)=>ok && w.validFields(field)) {return false;}
    if !foldl(frame.history,true,fn(e)=>fn(ok)=>ok && e.tick<=frame.tick) {return false;}
    return repeat_until(length(plan.links),true,fn(ok)=>!ok,
        fn(i)=>fn(ok)=>validDelay(plan,plan.links.at_or(i,Link{source:0,target:0,traffic:false,delay:0}),frame.delays.at_or(i,noQueue())));
}
fn restoreRig(plan:Plan,frame:Frame,i:u32,old:Result<List<m.State>,String>)->Result<List<m.State>,String> {
    let rows=old?;
    let prior=frame.rigs.at_or(i,m.empty());
    if length(prior.queued)>0 {return Err("Uncommitted mechanics actions");}
    let row=m.restore(plan.rigs.at_or(i,noRig()),prior)?;
    return Ok(rows.concat([row]));
}
fn restoreFabric(plan:Plan,frame:Frame,i:u32,old:Result<List<w.State>,String>)->Result<List<w.State>,String> {
    let rows=old?;
    let prior=frame.fabrics.at_or(i,noFabric());
    if length(prior.queued)>0 {return Err("Uncommitted fabric actions");}
    let row=w.restore(plan.fabrics.at_or(i,noScene()),prior.shapes)?;
    return Ok(rows.concat([w.State{..row,events:prior.events}]));
}
pub fn restoreWith(book:Registry,scene:Scene,saved:Checkpoint)->Result<Run,String> {
    if saved.version!=1 || saved.world!=scene {return Err("Incompatible world checkpoint");}
    let plan=compile(book,scene)?;
    let before=saved.frame;
    if !validFrame(plan,before) {return Err("Invalid world checkpoint");}
    let rigSeed:Result<List<m.State>,String>=Ok([]);
    let clothSeed:Result<List<w.State>,String>=Ok([]);
    let rigid=repeat_until(length(plan.rigs),rigSeed,fn(q)=>false,fn(i)=>fn(old)=>restoreRig(plan,before,i,old))?;
    let cloth=repeat_until(length(plan.fabrics),clothSeed,fn(q)=>false,fn(i)=>fn(old)=>restoreFabric(plan,before,i,old))?;
    let frame=Frame{..before,rigs:rigid,fabrics:cloth};
    return Ok(begin(plan,frame));
}
pub fn restore(scene:Scene,saved:Checkpoint)->Result<Run,String> {return restoreWith(builtin(),scene,saved);}

// Metadata changes do not replace the compiled systems. They do change the
// world carried by the checkpoint at the same boundary as the command.
pub fn revise(tick:u32,value:String)->Command {return command(tick,"world","patch-revision",value);}
fn patched(src:Scene,active:List<Command>)->Scene {
    return foldl(active,src,fn(c)=>fn(s)=>if c.action=="patch-revision" {Scene{..s,revision:c.key}} else {s});
}
fn blankTrace(src:Scene,tick:u32)->Evidence {
    let time=f64_from_u32(tick)*src.dt;
    let timing=Timing{dt:src.dt,fromTick:tick,toTick:tick,fromTime:time,toTime:time,steps:[]};
    return Evidence{enabled:false,version:1,id:src.id,seed:src.seed,watch:[],revisions:[],submissions:[],
        actions:[],observations:[],timing:timing};
}
fn begin(plan:Plan,frame:Frame)->Run {
    return Run{plan:plan,origin:frame,originRevision:plan.scene.revision,frame:frame,added:[],
        evidence:blankTrace(plan.scene,frame.tick),playback:[],slots:[]};
}
pub fn watch(id:String,system:String,key:String,path:String,ticks:List<u32>)->Watch {
    return Watch{id:id,system:system,body:key,path:path,ticks:ticks};
}
fn observe(run:Run,item:Watch)->Observation {
    let tick=run.frame.tick;
    let b=body(run,item.system,item.body);
    let present=b.id!="" && (item.path=="position" || item.path=="velocity" || item.path=="angular");
    var reading:r.Point=r.zero();
    if present {reading=if item.path=="position" {b.position} else {if item.path=="velocity" {b.velocity} else {b.angular}};}
    return Observation{observation:item.id,tick:tick,time:f64_from_u32(tick)*run.plan.scene.dt,
        status:if present {"ok"} else {"missing"},value:reading};
}
fn samples(run:Run)->List<Observation> {
    let absent=measures.Slot{tick:10000001,index:0};
    let fallback=watch("","","","",[]);
    var rows:Buffer<Observation>=Buffer.empty();
    var i:u32=length(run.evidence.observations);
    while run.slots.at_or(i,absent).tick==run.frame.tick limit 128 {
        let item=run.evidence.watch.at_or(run.slots.at_or(i,absent).index,fallback);
        rows=rows.push(observe(run,item));
        i=i+1;
    }
    return rows.freeze();
}
fn startTrace(run:Run,items:List<Watch>)->Run {
    let src=run.plan.scene;
    let trace=blankTrace(src,run.frame.tick);
    let revision=Revision{tick:run.frame.tick,time:trace.timing.fromTime,world:src};
    let active=Evidence{..trace,enabled:true,watch:items,revisions:[revision]};
    let ticks=items.map(fn(item)=>measures.distinct(item.ticks.map(fn(t)=>f64_from_u32(t)),10000000f64));
    let upcoming=measures.slots(ticks).filter(fn(slot)=>slot.tick>=run.frame.tick);
    let initial=Run{..run,evidence:active,slots:upcoming};
    return Run{..initial,evidence:Evidence{..active,observations:samples(initial)}};
}
// Capture from this committed state, including commands already pending.
pub fn capture(run:Run,items:List<Watch>)->Result<Run,String> {
    if length(items)>128 || !m.validNames(items.map(fn(item)=>item.id)) {return Err("Invalid observation names");}
    var count:u32=0;
    var ok:Bool=true;
    for item in items {
        if length(item.ticks)==0 || length(item.ticks)>100000 || rigidAt(run.plan,item.system)>=length(run.plan.rigs) ||
            !foldl(item.ticks,true,fn(t)=>fn(valid)=>valid && t<=10000000) {ok=false;}
        count=count+length(measures.distinct(item.ticks.map(fn(t)=>f64_from_u32(t)),10000000f64));
    }
    if !ok || count>100000 {return Err("Invalid physics observation plan");}
    let fresh=begin(run.plan,run.frame);
    return Ok(startTrace(Run{..fresh,playback:run.playback},items));
}
pub fn createRecorded(book:Registry,src:Scene,items:List<Watch>)->Result<Run,String> {
    let run=createWith(book,src)?;
    return capture(run,items);
}
fn submit(trace:Evidence,tick:u32,n:u32)->Evidence {
    if !trace.enabled || n==0 {return trace;}
    let size=length(trace.submissions);
    let old=trace.submissions.at_or(if size==0 {0} else {size-1},Submission{tick:10000001,count:0});
    if old.tick==tick {
        let row=Submission{tick:tick,count:old.count+n};
        return Evidence{..trace,submissions:buffer(trace.submissions).set(size-1,row).freeze()};
    }
    return Evidence{..trace,submissions:trace.submissions.concat([Submission{tick:tick,count:n}])};
}
fn nextTiming(src:Scene,before:Timing,tick:u32)->Timing {
    let ids=rigIds(src).concat(fabricIds(src));
    let steps=ids.map_indexed(fn(i)=>fn(name)=>cadence(before.steps.at_or(i,Cadence{system:name,calls:0,seconds:0f64}),src.dt));
    return Timing{..before,toTick:tick,toTime:f64_from_u32(tick)*src.dt,steps:steps};
}
fn cadence(row:Cadence,dt:f64)->Cadence {
    return Cadence{..row,calls:row.calls+1,seconds:row.seconds+dt};
}
fn publish(run:Run,active:List<Command>)->Run {
    let trace=run.evidence;
    if !trace.enabled {return run;}
    let tick=run.frame.tick;
    let src=run.plan.scene;
    let timing=nextTiming(src,trace.timing,tick);
    let rev=Revision{tick:tick,time:timing.toTime,world:src};
    let last=trace.revisions.at_or(length(trace.revisions)-1,rev);
    let changed=if last.world.revision==src.revision {trace.revisions} else {trace.revisions.concat([rev])};
    let row=Actions{tick:tick,time:timing.toTime,commands:active};
    let applied=if length(active)==0 {trace.actions} else {trace.actions.concat([row])};
    return Run{..run,evidence:Evidence{..trace,revisions:changed,timing:timing,actions:applied,
        observations:trace.observations.concat(samples(run))}};
}
fn emptyBatch()->Actions {return Actions{tick:10000001,time:0f64,commands:[]};}
fn deliver(run:Run)->Result<Run,String> {
    let batch=run.playback.at_or(0,emptyBatch());
    if batch.tick!=run.frame.tick {return Ok(run);}
    return schedule(Run{..run,playback:run.playback.drop(1)},batch.commands);
}
// Pack by target tick without reordering equal-tick edits or changing the
// original submission order in the recording.
fn packed(rows:List<Command>)->List<Command> {
    if length(rows)<2 {return rows;}
    let keys=rows.map_indexed(fn(i)=>fn(c)=>wrapping_shl(word_widen_u32_to_u64(c.tick),32)|word_widen_u32_to_u64(i));
    let fallback=command(0,"","","");
    return keys.sort().map(fn(k)=>rows.at_or(word_narrow_u64_to_u32(k&4294967295),fallback));
}
pub fn checkpoint(run:Run)->Checkpoint {
    let frame=Frame{..run.frame,pending:packed(run.frame.pending)};
    return Checkpoint{version:1,world:run.plan.scene,frame:frame};
}
fn branch(plan:Plan,frame:Frame,trace:Evidence)->Run {
    let run=begin(plan,frame);
    return if trace.enabled {startTrace(run,trace.watch)} else {run};
}
pub fn fork(run:Run)->Run {
    let next=branch(run.plan,checkpoint(run).frame,run.evidence);
    return Run{..next,playback:run.playback};
}
pub fn reset(run:Run)->Run {
    let src=Scene{..run.plan.scene,revision:run.originRevision};
    return branch(Plan{..run.plan,scene:src},run.origin,run.evidence);
}
pub fn recording(run:Run)->Recording {
    let world=Scene{..run.plan.scene,revision:run.originRevision};
    let initial=Checkpoint{version:1,world:world,frame:Frame{..run.origin,pending:packed(run.origin.pending)}};
    return Recording{version:1,evidence:run.evidence,registry:run.plan.registry,origin:initial,commands:run.added,end:checkpoint(run)};
}
record Counts {scheduled:u32,applied:u32,pending:u32,}
pub fn commandCounts(run:Run)->Counts {
    let all=run.origin.pending.concat(run.added);
    return Counts{scheduled:length(all),applied:length(all.filter(fn(c)=>c.tick<=run.frame.tick)),pending:length(run.frame.pending)};
}

fn timed(tick:u32,time:f64,log:Recording)->Bool {
    return records.timed(f64_from_u32(tick),time,f64_from_u32(log.origin.frame.tick),f64_from_u32(log.end.frame.tick));
}
fn validEvidence(log:Recording)->Bool {
    let e=log.evidence;
    return e.version==1 && foldl(e.actions,true,fn(a)=>fn(ok)=>ok && timed(a.tick,a.time,log)) &&
        foldl(e.observations,true,fn(a)=>fn(ok)=>ok && timed(a.tick,a.time,log)) &&
        foldl(e.revisions,true,fn(a)=>fn(ok)=>ok && timed(a.tick,a.time,log));
}
fn submissions(log:Recording)->Result<List<Actions>,String> {
    let start=log.origin.frame.tick;
    if log.version!=1 || log.origin.version!=1 || log.end.version!=1 || start>log.end.frame.tick ||
        log.end.frame.tick>10000000 {return Err("Invalid world recording");}
    if !log.evidence.enabled {return Ok([Actions{tick:start,time:f64_from_u32(start)*log.origin.world.dt,commands:log.commands}]);}
    if !validEvidence(log) {return Err("Invalid timed run evidence");}
    var rows:Buffer<Actions>=Buffer.empty();
    var offset:u32=0;
    var minTick:u32=start;
    var ok:Bool=true;
    for s in log.evidence.submissions {
        if s.tick<minTick || s.tick>log.end.frame.tick || s.count==0 || s.count>length(log.commands)-offset {ok=false;}
        if ok {
            let batch=log.commands.drop(offset).take(s.count);
            if !foldl(batch,true,fn(c)=>fn(valid)=>valid && c.tick>s.tick && c.tick<=10000000) {ok=false;}
            rows=rows.push(Actions{tick:s.tick,time:f64_from_u32(s.tick)*log.origin.world.dt,commands:batch});
            offset=offset+s.count;
            minTick=s.tick+1;
        }
    }
    if !ok || offset!=length(log.commands) {return Err("Invalid recorded action submission");}
    return Ok(rows.freeze());
}
fn openAt(log:Recording,start:Checkpoint,skip:Bool,record:Bool)->Result<Run,String> {
    let batches=submissions(log)?;
    let a=start.world;
    let b=log.origin.world;
    if !records.startAllowed(f64_from_u32(start.frame.tick),f64_from_u32(log.origin.frame.tick),
        f64_from_u32(log.end.frame.tick),a.id==b.id,a.seed==b.seed,a.dt==b.dt) {return Err("Checkpoint lies outside the recording");}
    let base=restoreWith(log.registry,a,start)?;
    let resumed:Result<Run,String>=if record && log.evidence.enabled {capture(base,log.evidence.watch)} else {Ok(base)};
    let run=resumed?;
    let left=batches.filter(fn(row)=>row.tick>start.frame.tick || (!skip && row.tick==start.frame.tick));
    return deliver(Run{..run,playback:left});
}
// KIT.world.runtime.openRecording
pub fn openRecording(log:Recording)->Result<Run,String> {return openAt(log,log.origin,false,false);}
pub fn openRecordingFrom(log:Recording,saved:Checkpoint)->Result<Run,String> {return openAt(log,saved,true,false);}
fn played(log:Recording)->Result<Run,String> {
    let run=openAt(log,log.origin,false,true)?;
    return advance(run,log.end.frame.tick);
}

record Mismatch {kind:String,tick:u32,index:u32,observation:String,}
fn none()->Mismatch {return Mismatch{kind:"",tick:10000001,index:0,observation:""};}
fn earlier(old:Mismatch,kind:String,a:u32,b:u32,index:u32,name:String)->Mismatch {
    let tick=if a<b {a} else {b};
    return if old.tick<=tick {old} else {Mismatch{kind:kind,tick:tick,index:index,observation:name}};
}
fn revisionDiff(a:Evidence,b:Evidence,world:Scene)->Mismatch {
    if records.scene(a.id==b.id,a.seed==b.seed) {return earlier(none(),"scene",b.timing.fromTick,b.timing.fromTick,0,"");}
    let x=a.revisions;
    let y=b.revisions;
    let n=if length(x)<length(y) {length(x)} else {length(y)};
    let fallback=Revision{tick:b.timing.toTick,time:0f64,world:world};
    let i:u32=repeat_until(n,0,fn(i)=>false,fn(k)=>fn(i)=>if k==i && x.at_or(k,fallback)==y.at_or(k,fallback) {i+1} else {i});
    if i==length(x) && i==length(y) {return none();}
    let left=x.at_or(i,fallback).tick;
    let right=y.at_or(i,fallback).tick;
    return earlier(none(),"scene-revision",left,right,i,"");
}
fn actionDiff(old:Mismatch,a:Evidence,b:Evidence)->Mismatch {
    let x=a.actions;
    let y=b.actions;
    let n=if length(x)<length(y) {length(x)} else {length(y)};
    let fallback=Actions{..emptyBatch(),tick:b.timing.toTick};
    let i:u32=repeat_until(n,0,fn(i)=>false,fn(k)=>fn(i)=>if k==i && x.at_or(k,fallback)==y.at_or(k,fallback) {i+1} else {i});
    if i==length(x) && i==length(y) {return old;}
    return earlier(old,"actions",x.at_or(i,fallback).tick,y.at_or(i,fallback).tick,i,"");
}
fn observationDiff(old:Mismatch,a:Evidence,b:Evidence)->Mismatch {
    let x=a.observations;
    let y=b.observations;
    let n=if length(x)<length(y) {length(x)} else {length(y)};
    let fallback=Observation{tick:b.timing.toTick,time:0f64,observation:"",status:"",value:r.zero()};
    let i:u32=repeat_until(n,0,fn(i)=>false,fn(k)=>fn(i)=>if k==i && x.at_or(k,fallback)==y.at_or(k,fallback) {i+1} else {i});
    if i==length(x) && i==length(y) {return old;}
    let left=x.at_or(i,fallback);
    let right=y.at_or(i,fallback);
    return earlier(old,"observation",left.tick,right.tick,i,if i<length(x) {left.observation} else {right.observation});
}
pub fn checkpointsEqual(actual:Checkpoint,expected:Checkpoint)->Bool {
    return actual==expected;
}
fn mismatch(log:Recording,next:Run)->Mismatch {
    let a=log.evidence;
    let b=next.evidence;
    let tick=log.end.frame.tick;
    var found:Mismatch=none();
    if a.enabled {
        found=observationDiff(actionDiff(revisionDiff(a,b,log.origin.world),a,b),a,b);
        if a.timing!=b.timing {found=earlier(found,"timing",tick,tick,0,"");}
    }
    if found.kind=="" && !checkpointsEqual(checkpoint(next),log.end) {found=earlier(found,"checkpoint",tick,tick,0,"");}
    return found;
}
// KIT.world.runtime.replay
pub fn replay(log:Recording)->Result<Run,String> {
    let next=played(log)?;
    let diff=mismatch(log,next);
    if diff.kind!="" {return Err(string_concat("Replay diverged",records.mismatchLabel(diff.kind,diff.observation)));}
    return Ok(next);
}
record Verification {
    status:String,scene:String,seed:f64,fromTick:u32,toTick:u32,
    observations:u32,revisions:u32,actions:u32,mismatch:Mismatch,
}
// Counts come from the expected evidence, even if playback diverges.
// A legacy recording has no execution evidence and reports zero counts.
pub fn verification(log:Recording)->Result<Verification,String> {
    let next=played(log)?;
    let diff=mismatch(log,next);
    let world=log.origin.world;
    let e=log.evidence;
    let start=log.origin.frame.tick;
    let end=log.end.frame.tick;
    let n=if e.enabled {length(e.observations)} else {0};
    let changes=if e.enabled {length(e.revisions)} else {0};
    let count:u32=if e.enabled {foldl(e.actions,0,fn(row)=>fn(total)=>total+length(row.commands))} else {0};
    let report=records.summary(diff.kind!="",f64_from_u32(start),f64_from_u32(end),f64_from_u32(n),f64_from_u32(changes));
    return Ok(Verification{status:report.status,scene:world.id,seed:world.seed,fromTick:start,toTick:end,
        observations:n,revisions:changes,actions:count,mismatch:diff});
}
pub fn verify(log:Recording)->Result<Bool,String> {
    let report=verification(log)?;
    return Ok(report.status=="verified");
}
