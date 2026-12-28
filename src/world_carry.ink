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
fn resolveAll(rows:List<Item>,a:Actor,resolver:fn(String)->Option<r.Transform>)->Result<List<Body>,String> {
    var bodies:Buffer<Body>=Buffer.empty();
    var error:String="";
    for row in rows {
        if error=="" {
            let result=posed(row,a,resolver(attachment(row).socket));
            error=result.fold(fn(v)=>"",fn(e)=>e);
            if error=="" {bodies=bodies.push(result.fold(fn(v)=>v,fn(e)=>rigid(row,translation(r.zero()))));}
        }
    }
    return if error=="" {Ok(bodies.freeze())} else {Err(error)};
}
pub fn posesWith(s:State,place:String,a:Actor,resolver:fn(String)->Option<r.Transform>)->Result<List<Body>,String> {
    return resolveAll(group(s,place,a.id),a,resolver);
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
// Resolve against the particular frame at each end of a move. A socket
// pose is local to that frame and must never be baked into the saved grip.
fn endpoints(rows:List<Item>,a:Actor,socket:fn(Actor,String)->Option<r.Transform>)->Result<List<Body>,String> {
    return resolveAll(rows,a,fn(name)=>socket(a,name));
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
fn transfer(s:State,q:Request,next:Item,from:Body,to:Body,status:String,
    socket:fn(Actor,String)->Option<r.Transform>)->Result<Trial,String> {
    let rows=group(s,q.place,q.actor.id).filter(fn(it)=>it.id!=q.key);
    let sceneBodies=obstacles(s,q.place,q.world,[q.key,q.actor.id])?;
    let carried=endpoints(rows,q.actor,socket)?;
    if length(q.via)>12 {return Err("Carry paths support up to twelve waypoints");}
    var error:String="";
    for v in q.via {if error=="" {error=poseError(v);}}
    if error!="" {return Err(error);}
    let path=[from].concat(q.via.map(fn(v)=>Body{..to,pose:v})).concat([to]);
    let result=Plan{..plan(s,status,[to]),id:q.key,next:replace(s,next)};
    return Ok(Trial{result:result,path:path,obstacles:sceneBodies.concat(carried)});
}
// One collision order for grip transfers, movement and portals. Moves
// only check overlap with earlier arrivals. Travel also sweeps those pairs.
fn against(start:Body,end:Body,solids:List<Body>,overlap:Bool,probe:fn(Trace)->Contact)->String {
    return repeat_until(length(solids),"",fn(q)=>q!="",fn(i)=>fn(q)=>
        examine(start,end,solids.at_or(i,start),overlap,probe));
}
fn examine(start:Body,end:Body,other:Body,overlap:Bool,probe:fn(Trace)->Contact)->String {
    let contact=probe(Trace{from:start,to:end,other:other,overlapOnly:overlap});
    return choose(obstructed(contact,overlap),other.id,"");
}
fn sweepItem(start:Body,end:Body,solids:List<Body>,prior:List<Body>,moving:Bool,probe:fn(Trace)->Contact)->String {
    let hit=against(start,end,solids,false,probe);
    if hit!="" {return hit;}
    return against(end,end,prior,moving,probe);
}
fn clearance(s:State,t:Trial,travel:Bool,probe:fn(Trace)->Contact)->Plan {
    var result:Plan=t.result;
    var i:u32=0;
    for start in t.path {
        if result.status!="blocked" && (travel || i+1<length(t.path)) {
            let end=if travel {start} else {t.path.at_or(i+1,start)};
            let prior=if travel {t.path.take(i)} else {[]};
            let hit=sweepItem(start,end,t.obstacles,prior,false,probe);
            if hit!="" {result=blocked(s,"clearance",start.id,hit);}
        }
        i=i+1;
    }
    return result;
}
fn missing()->Item {return loose("","",[],translation(r.zero()));}
fn attach(s:State,q:Request,name:String,grip:r.Transform,reach:f64,
    socket:fn(Actor,String)->Option<r.Transform>)->Result<Trial,String> {
    if !carrier(s,q.actor) {return Err("Carry needs a distinct carrier ID and pose");}
    if !scene.identifier(name) || !(reach>0f64 && reach<=32f64) {return Err("Pickup needs a socket and a bounded reach");}
    let row=item(s,q.key).fold(fn(v)=>v,fn(none)=>missing());
    let prior=crew(s,q.actor.id);
    let taken=foldl(prior,false,fn(it)=>fn(found)=>found||attachment(it).socket==name);
    let elsewhere=length(prior)>0 && prior.at_or(0,row).place!=q.place;
    let why=scene.pickup_status(row.id!="" && row.place==q.place && row.loose!=None,elsewhere,taken,length(prior));
    if why!="" {return Ok(stop(blocked(s,why,q.key,"")));}
    let local=checked(grip)?;
    let next=held(row,q.actor.id,name,local);
    let to=posed(next,q.actor,socket(q.actor,name))?;
    let from=rigid(row,rest(row).pose);
    if scene.distance(from.pose.offset,to.pose.offset)>reach {return Ok(stop(blocked(s,"out-of-reach",q.key,"")));}
    return transfer(s,q,next,from,to,"held",socket);
}
fn detach(s:State,q:Request,target:Option<r.Transform>,velocity:r.Point,angular:r.Point,
    socket:fn(Actor,String)->Option<r.Transform>)->Result<Trial,String> {
    if !carrier(s,q.actor) {return Err("Carry needs a distinct carrier ID and pose");}
    let row=item(s,q.key).fold(fn(v)=>v,fn(unit)=>missing());
    let h=attachment(row);
    if row.place!=q.place || h.carrier!=q.actor.id {return Ok(stop(blocked(s,"unavailable-item",q.key,"")));}
    let from=posed(row,q.actor,socket(q.actor,h.socket))?;
    let at=checked(target.fold(fn(p)=>p,fn(unit)=>from.pose))?;
    let body=Loose{pose:at,velocity:velocity,angular:angular};
    if !finite(velocity)||!finite(angular) {return Err("Loose items need finite linear and angular velocities");}
    let next=Item{..row,held:None,loose:Some(body)};
    return transfer(s,q,next,from,rigid(row,at),if target==None {"thrown"} else {"placed"},socket);
}
pub fn pickup(s:State,q:Request,name:String,grip:r.Transform,reach:f64,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return pickupWith(s,q,name,grip,reach,fn(a,key)=>resolve(a,key),probe);
}
pub fn pickupWith(s:State,q:Request,name:String,grip:r.Transform,reach:f64,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return attach(s,q,name,grip,reach,socket).map(fn(t)=>clearance(s,t,false,probe));
}
pub fn place(s:State,q:Request,at:r.Transform,angular:r.Point,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return placeWith(s,q,at,angular,fn(a,key)=>resolve(a,key),probe);
}
pub fn placeWith(s:State,q:Request,at:r.Transform,angular:r.Point,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return detach(s,q,Some(at),r.zero(),angular,socket).map(fn(t)=>clearance(s,t,false,probe));
}
fn thrown(s:State,q:Request,velocity:r.Point,angular:r.Point,
    socket:fn(Actor,String)->Option<r.Transform>)->Result<Trial,String> {
    if !finite(velocity)||!finite(q.actor.velocity) {return Err("Throw needs a finite velocity and optional carrier velocity");}
    return detach(s,q,None,r.add(velocity,q.actor.velocity),angular,socket);
}
pub fn toss(s:State,q:Request,velocity:r.Point,angular:r.Point,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return tossWith(s,q,velocity,angular,fn(a,key)=>resolve(a,key),probe);
}
pub fn tossWith(s:State,q:Request,velocity:r.Point,angular:r.Point,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return thrown(s,q,velocity,angular,socket).map(fn(t)=>clearance(s,t,false,probe));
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
pub fn move(s:State,place:String,from:Actor,to:Actor,world:List<Solid>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return moveWith(s,place,from,to,world,fn(a,key)=>resolve(a,key),probe);
}
// Like carry.move, resolve every destination first. At the source stop on
// the first blocked item before asking the rig for any later sockets.
pub fn moveWith(s:State,place:String,from:Actor,to:Actor,world:List<Solid>,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    if !carrier(s,from)||!carrier(s,to) {return Err("Carry needs a distinct carrier ID and pose");}
    if from.id!=to.id {return Err("A carry move needs the same carrier at both ends");}
    let rows=group(s,place,from.id);
    if length(rows)==0 {return Ok(plan(s,"ready",[]));}
    let solids=obstacles(s,place,world,exclude(rows,from.id))?;
    let arrival=endpoints(rows,to,socket)?;
    var result:Plan=plan(s,"ready",arrival);
    var error:String="";
    var i:u32=0;
    for row in rows {
        if result.status=="ready" && error=="" {
            let start=posed(row,from,socket(from,attachment(row).socket));
            error=start.fold(fn(b)=>"",fn(e)=>e);
            let hit=start.fold(fn(b)=>sweepItem(b,arrival.at_or(i,b),solids,arrival.take(i),true,probe),fn(e)=>"");
            if hit!="" {result=blocked(s,"clearance",row.id,hit);}
            i=i+1;
        }
    }
    return if error=="" {Ok(result)} else {Err(error)};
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
fn aperture(rows:List<Item>,q:Travel,o:Opening,
    socket:fn(Actor,String)->Option<r.Transform>)->Result<String,String> {
    let delta=r.sub(q.actor.position,q.previous);
    var hit:String="";
    var error:String="";
    for row in rows {
        if hit=="" && error=="" {
            let result=posed(row,q.actor,socket(q.actor,attachment(row).socket));
            error=result.fold(fn(b)=>"",fn(e)=>e);
            hit=result.fold(fn(b)=>if fits(b,o,delta) {""} else {b.id},fn(e)=>"");
        }
    }
    return if error=="" {Ok(hit)} else {Err(error)};
}
fn relocate(s:State,q:Travel)->State {
    if q.source==q.destination {return s;}
    let items=s.items.map(fn(it)=>if it.place==q.source && attachment(it).carrier==q.actor.id {
        Item{..it,place:q.destination}
    } else {it});
    return State{items:items,revision:s.revision+1f64};
}
fn crossing(s:State,q:Travel,
    socket:fn(Actor,String)->Option<r.Transform>)->Result<Trial,String> {
    let rows=group(s,q.source,q.actor.id);
    if length(rows)==0 {return Ok(stop(plan(s,"ready",[])));}
    if q.actor.id!=q.arrival.id {return Ok(stop(blocked(s,"carrier-identity","","")));}
    let door:Result<String,String>=q.opening.fold(fn(o)=>aperture(rows,q,o,socket),fn(none)=>Ok(""));
    let hit=door?;
    if hit!="" {return Ok(stop(blocked(s,"aperture",hit,"")));}
    if q.world==None {return Ok(stop(blocked(s,"destination-clearance","","")));}
    let world=q.world.fold(fn(v)=>v,fn(none)=>[]);
    let solids=obstacles(s,q.destination,world,exclude(rows,q.actor.id))?;
    let bodies=endpoints(rows,q.arrival,socket)?;
    let result=Plan{..plan(s,"ready",bodies),next:relocate(s,q)};
    return Ok(Trial{path:bodies,result:result,obstacles:solids});
}
pub fn planTravel(s:State,q:Travel,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return planTravelWith(s,q,fn(a,key)=>resolve(a,key),probe);
}
pub fn planTravelWith(s:State,q:Travel,
    socket:fn(Actor,String)->Option<r.Transform>,probe:fn(Trace)->Contact)->Result<Plan,String> {
    return crossing(s,q,socket).map(fn(t)=>clearance(s,t,true,probe));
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
