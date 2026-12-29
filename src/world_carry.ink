module Studio.WorldCarry;
import "splats_provenance.ink" as names;
import "rig.ink" as r;
import "portworld_scene.ink" as scene;
import "geometry_math.ink" as math;
import "std:json" as json;

// pu9-world-carry.js. Store immutable items in insertion order. A collider
// is the local convex cores and radii supplied by world.colliders.local.
record Part {vertices:List<r.Point>,radius:f64,}
record Held {carrier:String,socket:String,grip:r.Transform,}
record Loose {pose:r.Transform,velocity:r.Point,angular:r.Point,}
record Item {id:String,place:String,collider:List<Part>,data:json.Json,held:Option<Held>,loose:Option<Loose>,}
record Body {id:String,collider:List<Part>,pose:r.Transform,}
record Socket {name:String,pose:r.Transform,}
record Actor {
    id:String,position:r.Point,rotation:Option<r.Matrix>,up:r.Point,forward:r.Point,
    velocity:r.Point,sockets:List<Socket>,
}
record State {items:List<Item>,revision:f64,}
pub fn translation(p:r.Point)->r.Transform {return r.Transform{offset:p,axes:r.identity()};}
pub fn actor(id:String,position:r.Point,sockets:List<Socket>)->Actor {
    return Actor{id:id,position:position,rotation:None,up:r.identity().y,forward:r.point(0f64,0f64,-1f64),
        velocity:r.zero(),sockets:sockets};
}
pub fn loose(id:String,place:String,collider:List<Part>,pose:r.Transform)->Item {
    let body=Loose{pose:pose,velocity:r.zero(),angular:r.zero()};
    return Item{id:id,place:place,collider:collider,data:json.null(),held:None,loose:Some(body)};
}
pub fn held(item:Item,carrier:String,socket:String,grip:r.Transform)->Item {
    return Item{..item,loose:None,held:Some(Held{carrier:carrier,socket:socket,grip:grip})};
}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn size(v:f64)->Bool {return v>=0.005f64 && v<=10000f64;}
pub fn box(half:r.Point,at:r.Point,turn:f64)->Result<Part,String> {
    if !size(half.x)||!size(half.y)||!size(half.z)||!finite(at)||math.largest(at)>10000f64||!is_finite(turn) {
        return Err("Invalid box collider");
    }
    let x=half.x;
    let y=half.y;
    let z=half.z;
    let vertices=[r.point(-x,-y,-z),r.point(x,-y,-z),r.point(x,y,-z),r.point(-x,y,-z),
        r.point(-x,-y,z),r.point(x,-y,z),r.point(x,y,z),r.point(-x,y,z)];
    let rot=scene.yaw(turn);
    return Ok(Part{vertices:vertices.map(fn(p)=>scene.physical(at,rot,p)),radius:0f64});
}
fn validPart(p:Part)->Bool {
    return length(p.vertices)>0 && (p.radius==0f64 || size(p.radius)) &&
        foldl(p.vertices,true,fn(v)=>fn(ok)=>ok && finite(v));
}
fn poseError(p:r.Transform)->String {
    if !finite(p.offset)||!finite(p.axes.x)||!finite(p.axes.y)||!finite(p.axes.z) {
        return "A carry pose needs XYZ and an optional rigid rotation matrix";
    }
    if !scene.rigid(p.axes) {return "A carry rotation needs an orthonormal, right-handed basis";}
    return "";
}
fn checked(p:r.Transform)->Result<r.Transform,String> {
    let error=poseError(p);
    return if error=="" {Ok(p)} else {Err(error)};
}
pub fn carrierPose(a:Actor)->Result<r.Transform,String> {
    if a.rotation==None && (!finite(a.up)||!finite(a.forward)||scene.length_of(a.up)<=1e-7f64||scene.length_of(a.forward)<=1e-7f64) {
        return Err("Invalid carrier orientation");
    }
    let rotation=a.rotation.fold(fn(v)=>v,fn(unit)=>scene.basis(a.up,a.forward));
    return checked(r.Transform{axes:rotation,offset:a.position});
}
fn invalid(row:Item)->String {
    if !scene.identifier(row.id)||!scene.safe_key(row.place)||length(row.collider)==0||length(row.collider)>12 ||
        !foldl(row.collider,true,fn(p)=>fn(ok)=>ok && validPart(p)) {
        return "Carry items need a stable ID, place and collider";
    }
    if (row.held==None)==(row.loose==None) {return "Expected a loose or held carry item";}
    return row.held.fold(fn(h)=>if scene.identifier(h.carrier)&&h.carrier!=row.id&&scene.identifier(h.socket) {
        poseError(h.grip)
    } else {"Invalid held carry item"},fn(unit)=>row.loose.fold(fn(v)=>
        if finite(v.velocity)&&finite(v.angular) {poseError(v.pose)}
        else {"Loose items need finite linear and angular velocities"},fn(none)=>"Invalid carry item"));
}
pub fn create(items:List<Item>)->Result<State,String> {
    if length(items)>4096 {return Err("Carry state needs a bounded item list");}
    return decode(items,indices(items));
}
fn indices(items:List<Item>)->List<u32> {
    // Intern stable names with exact comparison inside hash buckets.
    let keys=items.map(fn(i)=>i.id);
    let actors=items.map(fn(i)=>attachment(i).carrier);
    let slots=items.map(fn(i)=>string_concat(attachment(i).carrier,string_concat("/",attachment(i).socket)));
    return names.dictionary(keys.concat(actors).concat(slots)).ids;
}
fn decode(items:List<Item>,index:List<u32>)->Result<State,String> {
    let n=length(items);
    var seen:Map<u32,Bool>=Map.empty();
    var places:Map<u32,String>=Map.empty();
    var counts:Map<u32,u32>=Map.empty();
    var error:String="";
    var i:u32=0;
    for row in items {
        let id=index.at_or(i,0);
        if error=="" {error=invalid(row);}
        if error=="" && seen.get_or(id,false) {error=string_concat("Duplicate carry item ",row.id);}
        seen=seen.set(id,true);
        if error=="" && row.held!=None {
            let carrier=index.at_or(n+i,0);
            let slot=index.at_or(n+n+i,0);
            let count=counts.get_or(carrier,0)+1;
            if !scene.claim(count,seen.get_or(slot,false),places.get_or(carrier,row.place)==row.place) {
                error="Invalid carry socket claims";
            }
            seen=seen.set(slot,true);
            places=places.set(carrier,row.place);
            counts=counts.set(carrier,count);
        }
        i=i+1;
    }
    if error!="" {return Err(error);}
    var conflict:Bool=false;
    for id in index.take(n) {conflict=conflict || counts.get_or(id,0)>0;}
    if conflict {return Err("A carrier and a carry item need distinct identities");}
    return Ok(State{items:items,revision:0f64});
}
fn attachment(row:Item)->Held {
    return row.held.fold(fn(h)=>h,fn(unit)=>Held{carrier:"",socket:"",grip:translation(r.zero())});
}
fn socketName(row:Item)->String {return attachment(row).socket;}
fn missing()->Item {return loose("","",[],translation(r.zero()));}
pub fn item(s:State,key:String)->Option<Item> {
    var found:Option<Item>=None;
    for row in s.items {if row.id==key {found=Some(row);}}
    return found;
}
pub fn itemsAt(s:State,place:String)->List<Item> {return s.items.filter(fn(row)=>row.place==place);}
fn crew(s:State,id:String)->List<Item> {
    return s.items.filter(fn(row)=>row.held.fold(fn(h)=>h.carrier==id,fn(unit)=>false));
}
fn group(s:State,place:String,id:String)->List<Item> {
    return crew(s,id).filter(fn(row)=>row.place==place);
}
fn resolve(a:Actor,name:String)->Option<r.Transform> {
    var found:Option<r.Transform>=None;
    for socket in a.sockets {if socket.name==name {found=Some(socket.pose);}}
    return found;
}
fn rigid(row:Item,pose:r.Transform)->Body {return Body{id:row.id,collider:row.collider,pose:pose};}
fn posed(row:Item,a:Actor,socket:Option<r.Transform>)->Result<Body,String> {
    let h=attachment(row);
    if socket==None {
        return Err(string_concat("Missing carry socket ",string_concat(h.socket,string_concat(" on ",a.id))));
    }
    let root=carrierPose(a)?;
    let local=checked(socket.fold(fn(v)=>v,fn(unit)=>translation(r.zero())))?;
    return Ok(rigid(row,scene.combine(scene.combine(root,local),h.grip)));
}
// The compiler specializes functions with callbacks at each call site.
// Keep posing and error handling outside the socket loop. repeat_until
// checks the previous result before asking for another socket.
record Resolved {bodies:Buffer<Body>,error:String,}
fn emptyBatch()->Resolved {return Resolved{bodies:Buffer.empty(),error:""};}
fn appendBody(batch:Resolved,row:Item,a:Actor,socket:Option<r.Transform>)->Resolved {
    let result=posed(row,a,socket);
    return result.fold(fn(body)=>Resolved{..batch,bodies:batch.bodies.push(body)},fn(e)=>Resolved{..batch,error:e});
}
fn bodies(out:Resolved)->Result<List<Body>,String> {
    return if out.error=="" {Ok(out.bodies.freeze())} else {Err(out.error)};
}
record Roster {rows:List<Item>,actor:Actor,}
fn roster(rows:List<Item>,a:Actor)->Roster {return Roster{rows:rows,actor:a};}
fn itemAt(group:Roster,i:u32)->Item {return group.rows.at_or(i,missing());}
fn socketAt(group:Roster,i:u32)->String {return socketName(itemAt(group,i));}
fn resolveAll(group:Roster,socket:fn(Actor,String)->Option<r.Transform>)->Resolved {
    return repeat_until(length(group.rows),emptyBatch(),fn(batch)=>batch.error!="",fn(i)=>fn(batch)=>
        appendBody(batch,itemAt(group,i),group.actor,socket(group.actor,socketAt(group,i))));
}
pub fn posesWith(s:State,place:String,a:Actor,resolver:fn(String)->Option<r.Transform>)->Result<List<Body>,String> {
    return bodies(resolveAll(roster(group(s,place,a.id),a),fn(actor,name)=>resolver(name)));
}
pub fn poses(s:State,place:String,a:Actor)->Result<List<Body>,String> {
    return posesWith(s,place,a,fn(name)=>resolve(a,name));
}

// The world collider owns contact and rotational sweep queries. Request
// them in scene order and stop at the first obstruction.
record Solid {body:Body,entity:String,}
// The typed mechanics field is a record in insertion order. Object.values
// visits canonical array indices first, then all other keys in source order.
// Body IDs are independent of field keys. None means a non-record value.
record Entry {key:String,solid:Solid,}
record BodyField {status:String,entries:Option<List<Entry>>,}
fn fieldIndex(key:String)->u64 {
    let n=string_byte_len(key);
    if n==0 || n>10 || (n>1 && string_byte_at(key,0).fold(fn(v)=>v,fn(unit)=>0)==48) {return 4294967295;}
    var index:u64=0;
    var valid:Bool=true;
    for i in 0..10 {
        if i<n {
            let ch=string_byte_at(key,i).fold(fn(v)=>v,fn(unit)=>0);
            if ch>=48 && ch<=57 {index=index*10+word_widen_u32_to_u64(ch-48);}
            else {valid=false;}
        }
    }
    return if valid && index<4294967295 {index} else {4294967295};
}
pub fn fromQuery(probe:fn(String)->BodyField,bodies:String)->Result<List<Solid>,String> {
    let read=probe(bodies);
    if read.status!="ok" || read.entries==None {return Err("Carry bodies field needs a body record");}
    let entries=read.entries.fold(fn(v)=>v,fn(unit)=>[]);
    let keys=entries.map_indexed(fn(i)=>fn(row)=>wrapping_shl(fieldIndex(row.key),32)|word_widen_u32_to_u64(i));
    let blank=Body{id:"",pose:translation(r.zero()),collider:[]};
    let fallback=Entry{key:"",solid:Solid{entity:"",body:blank}};
    var solids:Buffer<Solid>=Buffer.empty();
    for key in keys.sort() {
        let index=word_narrow_u64_to_u32(key&4294967295);
        solids=solids.push(entries.at_or(index,fallback).solid);
    }
    return Ok(solids.freeze());
}
record Trace {from:Body,to:Body,other:Body,overlapOnly:Bool,}
record Sweep {time:f64,limited:Bool,}
record Contact {fromGap:f64,toGap:f64,sweep:Option<Sweep>,}
fn obstructed(q:Contact,overlap:Bool)->Bool {
    if scene.penetrating(q.toGap) {return true;}
    if overlap {return false;}
    return scene.penetrating(q.fromGap) || q.sweep.fold(fn(v)=>scene.blocked(v.time,v.limited),fn(none)=>false);
}
fn contains(keys:List<String>,key:String)->Bool {return foldl(keys,false,fn(k)=>fn(found)=>found||k==key);}
fn obstacles(s:State,place:String,world:List<Solid>,exclude:List<String>)->Result<List<Body>,String> {
    if length(world)>4096 {return Err("Carry clearance needs a bounded list of solids");}
    let keys=s.items.map(fn(row)=>row.id).concat(world.map(fn(solid)=>solid.body.id));
    let index=names.dictionary(keys).ids;
    var owned:Map<u32,Bool>=Map.empty();
    var i:u32=0;
    for row in s.items {
        owned=owned.set(index.at_or(i,0),row.held!=None && row.place==place);
        i=i+1;
    }
    var out:Buffer<Body>=Buffer.empty();
    var valid:Bool=true;
    for solid in world {
        let b=solid.body;
        let include=owned.get_or(index.at_or(i,0),true);
        if include && !contains(exclude,b.id) && !contains(exclude,solid.entity) {
            valid=valid && scene.safe_key(b.id) && finite(b.pose.offset) && length(b.collider)>0 &&
                finite(b.pose.axes.x) && finite(b.pose.axes.y) && finite(b.pose.axes.z);
            out=out.push(b);
        }
        i=i+1;
    }
    if !valid {return Err("Invalid carry world solid");}
    for row in itemsAt(s,place) {
        if row.loose!=None && !contains(exclude,row.id) {out=out.push(rigid(row,rest(row).pose));}
    }
    return Ok(out.freeze());
}
fn rest(row:Item)->Loose {
    return row.loose.fold(fn(v)=>v,fn(none)=>Loose{pose:translation(r.zero()),velocity:r.zero(),angular:r.zero()});
}
fn carrier(s:State,a:Actor)->Bool {
    return scene.identifier(a.id) && item(s,a.id)==None && finite(a.position);
}
record Plan {status:String,reason:String,id:String,solid:String,cargo:List<Body>,next:State,expected:f64,}
fn plan(s:State,status:String,cargo:List<Body>)->Plan {
    return Plan{status:status,reason:"",id:"",solid:"",cargo:cargo,next:s,expected:s.revision};
}
fn blocked(s:State,reason:String,id:String,solid:String)->Plan {
    return Plan{..plan(s,"blocked",[]),reason:reason,id:id,solid:solid};
}
fn replace(s:State,next:Item)->State {
    return State{items:s.items.map(fn(row)=>if row.id==next.id {next} else {row}),revision:s.revision+1f64};
}
record Request {key:String,place:String,actor:Actor,world:List<Solid>,via:List<r.Transform>,}
record Trial {result:Plan,path:List<Body>,obstacles:List<Body>,}
fn stop(p:Plan)->Trial {return Trial{result:p,path:[],obstacles:[]};}
// The saved grip is local to the actor's socket. The loose pose is the
// starting point on pickup and the destination on placement. A throw
// starts at the current grip, so its pose is filled after socket lookup.
record GripChange {carried:Item,loose:Loose,status:String,reason:String,reach:f64,}
fn pickupChange(s:State,q:Request,name:String,grip:r.Transform,reach:f64)->Result<GripChange,String> {
    if !carrier(s,q.actor) {return Err("Carry needs a distinct carrier ID and pose");}
    if !scene.identifier(name) || !(reach>0f64 && reach<=32f64) {return Err("Pickup needs a socket and a bounded reach");}
    let row=item(s,q.key).fold(fn(v)=>v,fn(none)=>missing());
    let prior=crew(s,q.actor.id);
    let taken=foldl(prior,false,fn(it)=>fn(found)=>found||attachment(it).socket==name);
    let elsewhere=length(prior)>0 && prior.at_or(0,row).place!=q.place;
    let why=scene.pickup_status(row.id!="" && row.place==q.place && row.loose!=None,elsewhere,taken,length(prior));
    if why=="" {
        let issue=poseError(grip);
        if issue!="" {return Err(issue);}
    }
    return Ok(GripChange{carried:held(row,q.actor.id,name,grip),loose:rest(row),status:"held",reason:why,reach:reach});
}
fn releaseChange(s:State,q:Request,target:Option<r.Transform>,velocity:r.Point,angular:r.Point)->Result<GripChange,String> {
    if target==None && (!finite(velocity)||!finite(q.actor.velocity)) {
        return Err("Throw needs a finite velocity and optional carrier velocity");
    }
    if !carrier(s,q.actor) {return Err("Carry needs a distinct carrier ID and pose");}
    let row=item(s,q.key).fold(fn(v)=>v,fn(unit)=>missing());
    let why=if row.place==q.place && attachment(row).carrier==q.actor.id {""} else {"unavailable-item"};
    let body=Loose{pose:target.fold(fn(at)=>at,fn(unit)=>translation(r.zero())),
        velocity:if target==None {r.add(velocity,q.actor.velocity)} else {r.zero()},angular:angular};
    return Ok(GripChange{carried:row,loose:body,status:if target==None {"thrown"} else {"placed"},reason:why,reach:0f64});
}
fn gripTrial(s:State,q:Request,change:GripChange,socket:Option<r.Transform>)->Result<Trial,String> {
    let row=change.carried;
    let at=posed(row,q.actor,socket)?;
    let picking=change.status=="held";
    let target=if change.status=="thrown" {at.pose} else {change.loose.pose};
    if picking && scene.distance(target.offset,at.pose.offset)>change.reach {
        return Ok(stop(blocked(s,"out-of-reach",q.key,"")));
    }
    if !picking {
        let issue=poseError(target);
        if issue!="" {return Err(issue);}
    }
    let solids=obstacles(s,q.place,q.world,[q.key,q.actor.id])?;
    let free=rigid(row,target);
    let path=if picking {[free,at]} else {[at,free]};
    let next=if picking {row} else {Item{..row,held:None,loose:Some(Loose{..change.loose,pose:target})}};
    let result=Plan{..plan(s,change.status,[if picking {at} else {free}]),id:q.key,next:replace(s,next)};
    return Ok(Trial{result:result,path:path,obstacles:solids});
}
fn companions(s:State,q:Request,t:Result<Trial,String>)->List<Item> {
    if !t.fold(fn(v)=>v.result.status!="blocked",fn(e)=>false) {return [];}
    return group(s,q.place,q.actor.id).filter(fn(it)=>it.id!=q.key);
}
fn waypoints(q:Request,row:Item,trial:Result<Trial,String>,crew:Result<List<Body>,String>)->Result<Trial,String> {
    let t=trial?;
    if t.result.status=="blocked" {return Ok(t);}
    let carried=crew?;
    if length(q.via)>12 {return Err("Carry paths support up to twelve waypoints");}
    var error:String="";
    for v in q.via {if error=="" {error=poseError(v);}}
    if error!="" {return Err(error);}
    let path=t.path.take(1).concat(q.via.map(fn(v)=>rigid(row,v))).concat(t.path.drop(1));
    return Ok(Trial{..t,path:path,obstacles:t.obstacles.concat(carried)});
}
// As in detach(), angular velocity and the combined throw velocity are
// checked only when the item clears its path and becomes loose.
fn finishGrip(p:Plan,change:GripChange)->Result<Plan,String> {
    if p.status!="blocked" && change.status!="held" && (!finite(change.loose.velocity)||!finite(change.loose.angular)) {
        return Err("Loose items need finite linear and angular velocities");
    }
    return Ok(p);
}

record GripRequest {state:State,request:Request,change:GripChange,}
fn gripRequest(s:State,q:Request,change:GripChange)->GripRequest {return GripRequest{state:s,request:q,change:change};}
fn transfer(a:GripRequest,socket:fn(Actor,String)->Option<r.Transform>)->Result<Trial,String> {
    let trial:Result<Trial,String>=if a.change.reason!="" {Ok(stop(blocked(a.state,a.change.reason,a.request.key,"")))} else {
        gripTrial(a.state,a.request,a.change,socket(a.request.actor,socketName(a.change.carried)))
    };
    let out=resolveAll(roster(companions(a.state,a.request,trial),a.request.actor),socket);
    return waypoints(a.request,a.change.carried,trial,bodies(out));
}

// One collision order for grip transfers, movement and portals. Moves
// only check overlap with earlier arrivals. Travel also sweeps those pairs.
record Motion {start:Body,end:Body,solids:List<Body>,prior:List<Body>,overlapArrivals:Bool,}
fn trace(m:Motion,i:u32)->Trace {
    let n=length(m.solids);
    if i<n {return Trace{from:m.start,to:m.end,other:m.solids.at_or(i,m.start),overlapOnly:false};}
    return Trace{from:m.end,to:m.end,other:m.prior.at_or(i-n,m.end),overlapOnly:m.overlapArrivals};
}
fn hit(m:Motion,i:u32,contact:Contact)->String {
    let prior=i>=length(m.solids);
    return if obstructed(contact,m.overlapArrivals && prior) {trace(m,i).other.id} else {""};
}
fn traceCount(m:Motion)->u32 {return length(m.solids)+length(m.prior);}
fn legs(t:Trial,travel:Bool)->List<Motion> {
    if travel {
        return t.path.map_indexed(fn(i)=>fn(end)=>Motion{start:end,end:end,solids:t.obstacles,prior:t.path.take(i),overlapArrivals:false});
    }
    return t.path.drop(1).map_indexed(fn(i)=>fn(end)=>
        Motion{start:t.path.at_or(i,end),end:end,solids:t.obstacles,prior:[],overlapArrivals:false});
}
fn stopped(s:State,p:Plan,m:Motion,solid:String)->Plan {
    return if solid=="" {p} else {blocked(s,"clearance",m.end.id,solid)};
}
// Keep repeat_until at the two probe sites. Forwarding the probe through
// another helper expands the callback beyond the pinned compiler limit.
fn clearance(s:State,t:Trial,travel:Bool,probe:fn(Trace)->Contact)->Plan {
    return foldl(legs(t,travel),t.result,fn(m)=>fn(p)=>if p.status=="blocked" {p} else {
        stopped(s,p,m,repeat_until(traceCount(m),"",fn(id)=>id!="",
            fn(i)=>fn(id)=>hit(m,i,probe(trace(m,i)))))
    });
}

pub fn pickup(s:State,q:Request,name:String,grip:r.Transform,reach:f64,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let change=pickupChange(s,q,name,grip,reach)?;
    let trial=transfer(gripRequest(s,q,change),fn(a,key)=>resolve(a,key))?;
    return finishGrip(clearance(s,trial,false,probe),change);
}
pub fn pickupWith(s:State,q:Request,name:String,grip:r.Transform,reach:f64,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let change=pickupChange(s,q,name,grip,reach)?;
    let trial=transfer(gripRequest(s,q,change),socket)?;
    return finishGrip(clearance(s,trial,false,probe),change);
}
pub fn place(s:State,q:Request,at:r.Transform,angular:r.Point,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let change=releaseChange(s,q,Some(at),r.zero(),angular)?;
    let trial=transfer(gripRequest(s,q,change),fn(a,key)=>resolve(a,key))?;
    return finishGrip(clearance(s,trial,false,probe),change);
}
pub fn placeWith(s:State,q:Request,at:r.Transform,angular:r.Point,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let change=releaseChange(s,q,Some(at),r.zero(),angular)?;
    let trial=transfer(gripRequest(s,q,change),socket)?;
    return finishGrip(clearance(s,trial,false,probe),change);
}
pub fn toss(s:State,q:Request,velocity:r.Point,angular:r.Point,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let change=releaseChange(s,q,None,velocity,angular)?;
    let trial=transfer(gripRequest(s,q,change),fn(a,key)=>resolve(a,key))?;
    return finishGrip(clearance(s,trial,false,probe),change);
}
pub fn tossWith(s:State,q:Request,velocity:r.Point,angular:r.Point,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let change=releaseChange(s,q,None,velocity,angular)?;
    let trial=transfer(gripRequest(s,q,change),socket)?;
    return finishGrip(clearance(s,trial,false,probe),change);
}
record Edit {pose:Option<r.Transform>,velocity:Option<r.Point>,angular:Option<r.Point>,data:Option<json.Json>,}
pub fn updateLoose(s:State,key:String,e:Edit)->Result<State,String> {
    let row=item(s,key).fold(fn(it)=>it,fn(unit)=>missing());
    if row.loose==None {return Err("Loose updates need a loose carry item");}
    let prior=rest(row);
    let body=Loose{pose:e.pose.fold(fn(p)=>p,fn(unit)=>prior.pose),velocity:e.velocity.fold(fn(v)=>v,fn(unit)=>prior.velocity),
        angular:e.angular.fold(fn(v)=>v,fn(unit)=>prior.angular)};
    let next=Item{..row,loose:Some(body),data:e.data.fold(fn(d)=>d,fn(unit)=>row.data)};
    let error=invalid(next);
    return if error=="" {Ok(replace(s,next))} else {Err(error)};
}

fn exclude(rows:List<Item>,id:String)->List<String> {return [id].concat(rows.map(fn(v)=>v.id));}

record MoveInput {state:State,from:Actor,to:Actor,rows:List<Item>,solids:List<Body>,}
fn prepareMove(s:State,place:String,from:Actor,to:Actor,world:List<Solid>)->Result<MoveInput,String> {
    if !carrier(s,from)||!carrier(s,to) {return Err("Carry needs a distinct carrier ID and pose");}
    if from.id!=to.id {return Err("A carry move needs the same carrier at both ends");}
    let rows=group(s,place,from.id);
    let worldBodies:Result<List<Body>,String>=if length(rows)==0 {Ok([])} else {obstacles(s,place,world,exclude(rows,from.id))};
    let solids=worldBodies?;
    return Ok(MoveInput{state:s,from:from,to:to,rows:rows,solids:solids});
}
record Arrival {item:Item,end:Body,prior:List<Body>,}
fn arrivals(rows:List<Item>,cargo:List<Body>)->List<Arrival> {
    return cargo.map_indexed(fn(i)=>fn(end)=>Arrival{item:rows.at_or(i,missing()),end:end,prior:cargo.take(i)});
}
fn startMotion(q:MoveInput,leg:Arrival,socket:Option<r.Transform>)->Result<Motion,String> {
    let start=posed(leg.item,q.from,socket)?;
    return Ok(Motion{start:start,end:leg.end,solids:q.solids,prior:leg.prior,overlapArrivals:true});
}
fn ready(result:Result<Plan,String>)->Bool {return result.fold(fn(p)=>p.status=="ready",fn(e)=>false);}
fn afterMove(s:State,p:Result<Plan,String>,m:Motion,solid:String)->Result<Plan,String> {
    return p.map(fn(current)=>stopped(s,current,m,solid));
}
// Resolve every destination first. At the source, stop on the first
// blocked item before asking the rig for any later sockets.
fn scanMove(q:MoveInput,socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let cargo=bodies(resolveAll(roster(q.rows,q.to),socket))?;
    let initial:Result<Plan,String>=Ok(plan(q.state,"ready",cargo));
    return foldl(arrivals(q.rows,cargo),initial,fn(leg)=>fn(p)=>if !ready(p) {p} else {
        startMotion(q,leg,socket(q.from,socketName(leg.item))).fold(fn(m)=>
            afterMove(q.state,p,m,repeat_until(traceCount(m),"",fn(id)=>id!="",
                fn(i)=>fn(id)=>hit(m,i,probe(trace(m,i))))),fn(e)=>Err(e))
    });
}
pub fn move(s:State,place:String,from:Actor,to:Actor,world:List<Solid>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let q=prepareMove(s,place,from,to,world)?;
    return scanMove(q,fn(a,key)=>resolve(a,key),probe);
}
pub fn moveWith(s:State,place:String,from:Actor,to:Actor,world:List<Solid>,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let q=prepareMove(s,place,from,to,world)?;
    return scanMove(q,socket,probe);
}
pub fn mapActor(s:State,source:String,a:Actor,direction:r.Matrix)->Result<Option<Actor>,String> {
    if length(group(s,source,a.id))==0 {return Ok(None);}
    let root=carrierPose(a)?;
    let axes=r.multiply(direction,root.axes);
    if a.rotation!=None {return Ok(Some(Actor{..a,rotation:Some(axes)}));}
    return Ok(Some(Actor{..a,up:r.apply(axes,r.identity().y),forward:r.apply(axes,r.point(0f64,0f64,-1f64))}));
}
record Opening {origin:r.Point,right:r.Point,up:r.Point,normal:r.Point,halfWidth:f64,halfHeight:f64,ellipse:Bool,}
fn fits(body:Body,o:Opening,travel:r.Point)->Bool {
    if r.dot(travel,o.normal)==0f64 {return false;}
    let axes=scene.projection(o.right,o.up,o.normal,travel);
    var ok:Bool=true;
    for part in body.collider {
        let pts=part.vertices.map(fn(p)=>r.place(body.pose,p));
        ok=ok && scene.fits(pts,part.radius,o.origin,axes,o.halfWidth,o.halfHeight,o.ellipse);
    }
    return ok;
}
record Travel {source:String,destination:String,actor:Actor,arrival:Actor,previous:r.Point,opening:Option<Opening>,world:Option<List<Solid>>,}

record Journey {state:State,request:Travel,rows:List<Item>,}
fn journey(s:State,q:Travel)->Journey {
    return Journey{state:s,request:q,rows:group(s,q.source,q.actor.id)};
}
fn entering(j:Journey)->List<Item> {
    return if j.request.opening==None || j.request.actor.id!=j.request.arrival.id {[]} else {j.rows};
}
fn checkOpening(q:Travel,row:Item,socket:Option<r.Transform>)->Result<String,String> {
    let body=posed(row,q.actor,socket)?;
    let delta=r.sub(q.actor.position,q.previous);
    let passes=q.opening.fold(fn(o)=>fits(body,o,delta),fn(none)=>true);
    return Ok(if passes {""} else {body.id});
}
fn refused(hit:Result<String,String>)->Bool {return hit.fold(fn(id)=>id!="",fn(error)=>true);}
fn relocate(s:State,q:Travel)->State {
    if q.source==q.destination {return s;}
    let items=s.items.map(fn(it)=>if it.place==q.source && attachment(it).carrier==q.actor.id {
        Item{..it,place:q.destination}
    } else {it});
    return State{items:items,revision:s.revision+1f64};
}
fn destination(j:Journey,door:Result<String,String>)->Result<Trial,String> {
    let q=j.request;
    let s=j.state;
    if length(j.rows)==0 {return Ok(stop(plan(s,"ready",[])));}
    if q.actor.id!=q.arrival.id {return Ok(stop(blocked(s,"carrier-identity","","")));}
    let hit=door?;
    if hit!="" {return Ok(stop(blocked(s,"aperture",hit,"")));}
    if q.world==None {return Ok(stop(blocked(s,"destination-clearance","","")));}
    let world=q.world.fold(fn(v)=>v,fn(none)=>[]);
    let solids=obstacles(s,q.destination,world,exclude(j.rows,q.actor.id))?;
    let result=Plan{..plan(s,"ready",[]),next:relocate(s,q)};
    return Ok(Trial{path:[],result:result,obstacles:solids});
}
fn arriving(rows:List<Item>,t:Trial)->List<Item> {
    return if t.result.status=="ready" {rows} else {[]};
}
fn arrive(t:Trial,bodies:Result<List<Body>,String>)->Result<Trial,String> {
    let cargo=bodies?;
    return Ok(Trial{..t,path:cargo,result:Plan{..t.result,cargo:cargo}});
}
fn crossing(j:Journey,socket:fn(Actor,String)->Option<r.Transform>)->Result<Trial,String> {
    let empty:Result<String,String>=Ok("");
    let door=foldl(entering(j),empty,fn(row)=>fn(hit)=>if refused(hit) {hit} else {
        checkOpening(j.request,row,socket(j.request.actor,socketName(row)))
    });
    let trial=destination(j,door)?;
    let out=resolveAll(roster(arriving(j.rows,trial),j.request.arrival),socket);
    return arrive(trial,bodies(out));
}
pub fn planTravel(s:State,q:Travel,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let trial=crossing(journey(s,q),fn(a,key)=>resolve(a,key))?;
    return Ok(clearance(s,trial,true,probe));
}
pub fn planTravelWith(s:State,q:Travel,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    let trial=crossing(journey(s,q),socket)?;
    return Ok(clearance(s,trial,true,probe));
}
pub fn commit(s:State,p:Plan)->Result<State,String> {
    if p.status=="blocked" {return Ok(s);}
    if s.revision!=p.expected {
        if p.status=="restore" {return Err("Carry state changed during restore");}
        if p.status=="ready" {return Err("Carry state changed during travel");}
        return Err("Carry state changed during an update");
    }
    return Ok(p.next);
}
record Checkpoint {version:u32,items:List<Item>,}
pub fn checkpoint(s:State)->Checkpoint {return Checkpoint{version:1,items:s.items};}
pub fn planRestore(s:State,saved:Checkpoint,validPlace:fn(String)->Bool)->Result<Plan,String> {
    if saved.version!=1 {return Err("Invalid carry checkpoint");}
    let next=create(saved.items)?;
    var error:String="";
    for row in next.items {
        if error=="" && !validPlace(row.place) {error=string_concat("Unknown carry checkpoint place ",row.place);}
    }
    if error!="" {return Err(error);}
    return Ok(Plan{..plan(s,"restore",[]),next:State{..next,revision:s.revision+1f64}});
}
pub fn restore(s:State,saved:Checkpoint)->Result<State,String> {
    let result=planRestore(s,saved,fn(place)=>true)?;
    return Ok(result.next);
}
