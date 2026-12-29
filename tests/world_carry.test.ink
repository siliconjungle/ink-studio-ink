module Studio.WorldCarryTest;
import "std:json" as json;
import "../src/world_carry.ink" as c;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;
fn test_empty()->Bool {return c.create([]).fold(fn(s)=>length(s.items)==0,fn(e)=>false);}

// pu9-world-carry.js ee23e527e767bd90a47edc8a817c6774dbfd7a83 with the
// original combat/hammer.js and actors/equipment.js right-hand setup
// at e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc. Frame rotated .63 about Z.
fn grip()->r.Transform {return c.translation(r.scale(r.point(0f64,-0.1f64,0.004f64),-1.09f64));}
fn socket()->c.Socket {
    let frame=r.Transform{offset:r.point(1.2f64,0.8f64,-0.4f64),axes:m.rot(r.identity().z,0.63f64)};
    return c.Socket{name:"right-hand",pose:frame};
}
fn hex()->c.Actor {
    return c.Actor{..c.actor("hex",r.zero(),[socket()]),rotation:Some(r.identity())};
}
fn tilted()->c.Actor {
    return c.Actor{..hex(),rotation:None,position:r.point(-2f64,3f64,5f64),up:r.point(2f64,1f64,0f64),
        forward:r.point(1f64,-3f64,-2f64),velocity:r.point(0.75f64,-0.4f64,0.2f64)};
}
fn hammer()->c.Item {
    let part=c.box(r.point(0.25f64,0.55f64,0.15f64),r.zero(),0f64)
        .fold(fn(v)=>v,fn(e)=>c.Part{vertices:[],radius:0f64});
    let row=c.loose("war-hammer","slate-crossing",[part],c.translation(r.zero()));
    return c.held(row,"hex","right-hand",grip());
}
fn state()->c.State {
    return c.create([hammer()]).fold(fn(v)=>v,fn(e)=>c.State{items:[],revision:0f64});
}
fn first(rows:List<c.Body>)->c.Body {
    return rows.at_or(0,c.Body{id:"",collider:[],pose:c.translation(r.zero())});
}
fn near(a:r.Point,b:r.Point)->Bool {return m.dist(a,b)<1e-12f64;}
fn equipped(b:c.Body)->Bool {
    let gem=r.place(b.pose,r.scale(r.point(0f64,0.604f64,0.016f64),1.09f64));
    return b.id=="war-hammer" && b.pose.axes==socket().pose.axes &&
        near(b.pose.offset,r.point(1.1357832213842927f64,0.8880749984060246f64,-0.40436f64)) &&
        near(r.place(b.pose,r.scale(grip().offset,-1f64)),socket().pose.offset) &&
        near(gem,r.point(0.74791387854542f64,1.4200479887784128f64,-0.38692f64));
}
fn test_equipment_rows()->Bool {
    let s=state();
    return c.poses(s,"slate-crossing",hex()).fold(fn(rows)=>length(rows)==1 && equipped(first(rows)),fn(e)=>false)
        && c.poses(s,"other",hex())==Ok([]) &&
        c.poses(s,"slate-crossing",c.Actor{..hex(),id:"player2"})==Ok([]);
}
fn test_tilted_carrier()->Bool {
    return c.poses(state(),"slate-crossing",tilted()).fold(fn(rows)=>
        near(first(rows).pose.offset,r.point(-0.7798270355833745f64,2.545450136720637f64,5.739425518271718f64)) &&
        near(first(rows).pose.axes.x,r.point(0.7214972527484832f64,0.580872385958521f64,-0.3768673314407159f64)),
        fn(e)=>false);
}
fn test_bad_claims()->Bool {
    let item=hammer();
    let other=c.Item{..item,id:"other"};
    let second=c.held(other,"hex","back",grip());
    return c.create([item,item])==Err("Duplicate carry item war-hammer") &&
        c.create([item,other])==Err("Invalid carry socket claims") &&
        c.create([item,c.Item{..second,place:"garden"}])==Err("Invalid carry socket claims") &&
        c.create([item,c.held(other,"war-hammer","hand",grip())])==Err("A carrier and a carry item need distinct identities");
}
fn test_bad_pose()->Bool {
    let a=c.Actor{..hex(),sockets:[]};
    let reflected=c.Actor{..a,rotation:Some(r.diagonal(1f64,-1f64,1f64))};
    return c.poses(state(),"slate-crossing",a)==Err("Missing carry socket right-hand on hex") &&
        c.carrierPose(reflected)==Err("A carry rotation needs an orthonormal, right-handed basis") &&
        c.carrierPose(c.Actor{..tilted(),up:r.zero()})==Err("Invalid carrier orientation");
}

// The collision kernel is supplied by the caller. For the doorway probe,
// C.contact at [0,0,0] returned -0.44999999999999996. The start was clear.
fn doorProbe(q:c.Trace)->c.Contact {
    let end=if q.other.id=="door" && q.to.pose.offset==r.zero() {-0.44999999999999996f64} else {1f64};
    return c.Contact{fromGap:1f64,toGap:end,sweep:None};
}
fn request(a:c.Actor)->c.Request {
    return c.Request{key:"war-hammer",place:"slate-crossing",actor:a,world:[],via:[]};
}
fn toss()->Result<c.Plan,String> {
    return c.toss(state(),request(tilted()),r.point(1f64,2f64,-3f64),r.zero(),fn(q)=>doorProbe(q));
}
// Named adapters keep each specialized callback separate from the route's
// Result chain on the pinned compiler.
fn recover(s:c.State)->Result<c.Plan,String> {
    return c.pickup(s,request(tilted()),"right-hand",grip(),2f64,fn(q)=>doorProbe(q));
}
fn roundTrip(plan:c.Plan)->Bool {
    let row=c.item(plan.next,"war-hammer").fold(fn(v)=>v,fn(unit)=>hammer());
    let grab=recover(plan.next);
    return plan.status=="thrown" && plan.next.revision==1f64 && row.held==None &&
        near(c.rest(row).velocity,r.point(1.75f64,1.6f64,-2.8f64)) &&
        grab.fold(fn(p)=>p.status=="held" && p.next.revision==2f64 &&
            p.next.items==state().items && p.cargo==plan.cargo,fn(e)=>false);
}
fn test_throw_recover()->Bool {return toss().fold(fn(p)=>roundTrip(p),fn(e)=>false);}
fn door()->c.Solid {
    let shape=c.box(r.point(0.2f64,0.3f64,0.3f64),r.zero(),0f64).fold(fn(p)=>p,fn(e)=>c.Part{vertices:[],radius:0f64});
    return c.Solid{entity:"",body:c.Body{id:"door",pose:c.translation(r.zero()),collider:[shape]}};
}
fn placeAt(s:c.State,q:c.Request,p:r.Point)->Result<c.Plan,String> {
    return c.place(s,q,c.translation(p),r.zero(),fn(trace)=>doorProbe(trace));
}
fn test_placement_clearance()->Bool {
    let s=state();
    let q=c.Request{..request(hex()),world:[door()]};
    let blocked=placeAt(s,q,r.zero());
    let path=c.Request{..q,via:[c.translation(r.zero())]};
    let via=placeAt(s,path,r.identity().x);
    let skip=c.Request{..q,world:[c.Solid{..door(),entity:"hex"}]};
    let ok=placeAt(s,skip,r.zero());
    return blocked==via && blocked.fold(fn(p)=>p.reason=="clearance" && p.solid=="door" && p.next==s,fn(e)=>false) &&
        ok.fold(fn(p)=>p.status=="placed" && p.next.revision==1f64,fn(e)=>false);
}
fn crossing()->c.Travel {
    let o=c.Opening{origin:socket().pose.offset,right:r.identity().x,up:r.identity().y,normal:r.identity().z,
        halfWidth:0.6f64,halfHeight:0.7f64,ellipse:false};
    return c.Travel{source:"slate-crossing",destination:"abbey",actor:hex(),
        arrival:c.Actor{..hex(),position:r.point(2f64,3f64,4f64)},previous:r.point(0f64,0f64,-1f64),opening:Some(o),world:Some([])};
}
fn travel(q:c.Travel)->c.Plan {
    return c.planTravel(state(),q,fn(trace)=>doorProbe(trace)).fold(fn(p)=>p,fn(e)=>c.blocked(state(),"error","",""));
}
fn test_portal()->Bool {
    let q=crossing();
    let p=travel(q);
    let ellipse=q.opening.map(fn(o)=>c.Opening{..o,ellipse:true});
    let round=travel(c.Travel{..q,opening:ellipse});
    let changed=travel(c.Travel{..q,arrival:c.Actor{..q.arrival,id:"player2"}});
    let absent=travel(c.Travel{..q,world:None});
    return p.status=="ready" && p.next.revision==1f64 && length(c.itemsAt(p.next,"abbey"))==1 &&
        near(first(p.cargo).pose.offset,r.point(3.1357832213842927f64,3.8880749984060246f64,3.59564f64)) &&
        round.reason=="aperture" && round.next==state() && changed.reason=="carrier-identity" &&
        absent.reason=="destination-clearance";
}
fn test_checkpoint_revision_guard()->Bool {
    let s=state();
    let saved=c.checkpoint(s);
    let plan=travel(crossing());
    let restored=c.restore(s,saved);
    return restored.fold(fn(next)=>c.commit(next,plan)==Err("Carry state changed during travel"),fn(e)=>false) &&
        c.planRestore(s,saved,fn(place)=>false)==Err("Unknown carry checkpoint place slate-crossing") &&
        c.restore(s,c.Checkpoint{..saved,version:2})==Err("Invalid carry checkpoint");
}

fn pair()->c.State {
    let a=hammer();
    let b=c.held(c.Item{..a,id:"spare"},"hex","back",grip());
    return c.create([a,b]).fold(fn(v)=>v,fn(e)=>state());
}
fn colliding(trace:c.Trace)->c.Contact {
    let hit=trace.overlapOnly && trace.other.id=="war-hammer" && trace.to.id=="spare" && trace.other.pose==trace.to.pose;
    return c.Contact{fromGap:1f64,toGap:if hit {-0.3f64} else {1f64},sweep:None};
}
fn step(s:c.State,a:c.Actor,b:c.Actor)->Result<c.Plan,String> {
    return c.move(s,"slate-crossing",a,b,[],fn(trace)=>colliding(trace));
}
fn test_move_arrivals()->Bool {
    let group=pair();
    let actor=c.Actor{..hex(),sockets:[socket(),c.Socket{..socket(),name:"back"}]};
    let moved=c.Actor{..actor,position:r.identity().z};
    let other=c.Actor{..actor,id:"player2"};
    return step(group,actor,moved).fold(fn(p)=>p.status=="blocked" && p.id=="spare" &&
        p.solid=="war-hammer" && p.next==group,fn(e)=>false) &&
        step(group,actor,other)==Err("A carry move needs the same carrier at both ends");
}
fn test_rotating_sweep_thresholds()->Bool {
    let hit=c.Sweep{time:0.9999999f64,limited:false};
    let touch=c.Contact{fromGap:-1e-7f64,toGap:0f64,sweep:Some(hit)};
    let limited=c.Contact{..touch,sweep:Some(c.Sweep{..hit,limited:true})};
    return !c.obstructed(touch,false) && c.obstructed(limited,false) && !c.obstructed(limited,true) &&
        c.obstructed(c.Contact{..touch,sweep:Some(c.Sweep{..hit,time:0.9999998f64})},false);
}
fn test_map_orientation()->Bool {
    let rotation=r.axes(r.identity().z,r.identity().y,r.point(-1f64,0f64,0f64));
    let a=c.mapActor(state(),"slate-crossing",hex(),rotation);
    let b=c.mapActor(state(),"slate-crossing",c.actor("hex",r.zero(),[]),rotation);
    return a==Ok(Some(c.Actor{..hex(),rotation:Some(rotation)})) &&
        b==Ok(Some(c.Actor{..c.actor("hex",r.zero(),[]),forward:r.point(-1f64,0f64,0f64)})) &&
        c.mapActor(state(),"other",hex(),rotation)==Ok(None);
}
fn test_edit_loose_only()->Bool {
    let change=c.Edit{pose:Some(c.translation(r.identity().z)),velocity:None,angular:None,data:None};
    let dropped=toss().fold(fn(p)=>p.next,fn(e)=>state());
    let updated=c.updateLoose(dropped,"war-hammer",change);
    return c.updateLoose(state(),"war-hammer",change)==Err("Loose updates need a loose carry item") &&
        updated.fold(fn(s)=>s.revision==2f64 && c.rest(s.items.at_or(0,hammer())).pose.offset==r.identity().z &&
            near(c.rest(s.items.at_or(0,hammer())).velocity,r.point(1.75f64,1.6f64,-2.8f64)),fn(e)=>false);
}
fn test_claim_limit_and_order()->Bool {
    var items:Buffer<c.Item>=Buffer.empty();
    let base=hammer();
    for i in 0..33 {
        let key=string_slice("abcdefghijklmnopqrstuvwxyz0123456",i,i+1).fold(fn(v)=>v,fn(unit)=>"");
        items=items.push(c.held(c.Item{..base,id:key},"hex",key,grip()));
    }
    let rows=items.freeze();
    return c.create(rows.take(32)).fold(fn(s)=>c.itemsAt(s,"slate-crossing")==rows.take(32),fn(e)=>false) &&
        c.create(rows)==Err("Invalid carry socket claims");
}
fn test_resolver()->Bool {
    let a=c.Actor{..hex(),sockets:[]};
    let bodies=c.posesWith(state(),"slate-crossing",a,fn(name)=>if name=="right-hand" {Some(socket().pose)} else {None});
    return bodies.fold(fn(rows)=>equipped(first(rows)),fn(e)=>false);
}

// Pinned Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83, src/kit.
// Evaluate k0-math's KIT closure, p00-procedural through A.data,
// p07-convex-solids, pu0-world-data, clamp from pu3-world-fields,
// pu40-world-colliders and pu9-world-carry. Call carry.create with one
// loose war-hammer at zero and socket(actor, name) as below. The carrier's
// rotation stays identity so changing the socket and root are separable.
fn animated(a:c.Actor,name:String)->Option<r.Transform> {
    if name=="right-hand" {return Some(c.translation(r.point(a.position.x+0.5f64,1f64,-0.5f64)));}
    if name=="back" && a.position.x>0f64 {return Some(c.translation(r.point(-0.5f64,1f64,-0.5f64)));}
    return None;
}
fn owner()->c.Actor {
    return c.Actor{..hex(),sockets:[],velocity:r.point(0.75f64,-0.4f64,0.2f64)};
}
fn arrived()->c.Actor {return c.Actor{..owner(),position:r.point(2f64,3f64,4f64)};}
fn handle()->r.Transform {return c.translation(r.point(0.125f64,0f64,0f64));}
fn grab(reach:f64)->Result<c.Plan,String> {
    let item=c.loose("war-hammer","slate-crossing",hammer().collider,c.translation(r.zero()));
    let empty=c.create([item])?;
    return takeAnimated(empty,reach);
}
fn takeAnimated(empty:c.State,reach:f64)->Result<c.Plan,String> {
    return c.pickupWith(empty,request(owner()),"right-hand",handle(),reach,
        fn(a,name)=>animated(a,name),fn(t)=>doorProbe(t));
}
fn doorFrame(width:f64)->c.Travel {
    let aperture=c.Opening{origin:r.identity().y,right:r.identity().x,up:r.identity().y,normal:r.identity().z,
        halfWidth:width,halfHeight:1f64,ellipse:false};
    return c.Travel{..crossing(),actor:owner(),arrival:arrived(),opening:Some(aperture)};
}
fn cross(s:c.State,width:f64)->Result<c.Plan,String> {
    return c.planTravelWith(s,doorFrame(width),fn(a,name)=>animated(a,name),fn(t)=>doorProbe(t));
}
fn moveAnimated(s:c.State)->Result<c.Plan,String> {
    return c.moveWith(s,"slate-crossing",owner(),arrived(),[],fn(a,name)=>animated(a,name),fn(t)=>doorProbe(t));
}
fn throwAnimated(s:c.State,q:c.Request)->Result<c.Plan,String> {
    return c.tossWith(s,q,r.point(1f64,2f64,-3f64),r.zero(),fn(a,name)=>animated(a,name),fn(t)=>doorProbe(t));
}
fn placeAnimated(s:c.State,q:c.Request,at:r.Transform)->Result<c.Plan,String> {
    return c.placeWith(s,q,at,r.zero(),fn(a,name)=>animated(a,name),fn(t)=>doorProbe(t));
}
fn blockedMove(s:c.State,wall:c.Solid)->Result<c.Plan,String> {
    return c.moveWith(s,"slate-crossing",owner(),arrived(),[wall],fn(a,name)=>animated(a,name),fn(t)=>startingWall(t));
}
fn animatedRoute()->Result<Bool,String> {
    let short=grab(1f64)?;
    let held=grab(2f64)?;
    let s=held.next;
    let moved=moveAnimated(s)?;
    let narrow=cross(s,0.85f64)?;
    let wide=cross(s,0.9f64)?;
    return finishRoute(short,held,moved,narrow,wide);
}
fn finishRoute(short:c.Plan,held:c.Plan,moved:c.Plan,narrow:c.Plan,wide:c.Plan)->Result<Bool,String> {
    let s=held.next;
    let next=c.commit(s,wide)?;
    let q=c.Request{..request(arrived()),place:"abbey"};
    let thrown=throwAnimated(next,q)?;
    let loose=c.rest(thrown.next.items.at_or(0,hammer()));
    return Ok(short.reason=="out-of-reach" && held.status=="held" &&
        first(held.cargo).pose.offset==r.point(0.625f64,1f64,-0.5f64) &&
        narrow.reason=="aperture" && narrow.next==s && wide.status=="ready" &&
        moved.status=="ready" && moved.cargo==wide.cargo && first(wide.cargo).pose.offset==r.point(4.625f64,4f64,3.5f64) &&
        thrown.status=="thrown" && thrown.cargo==wide.cargo && near(loose.velocity,r.point(1.75f64,1.6f64,-2.8f64)));
}
fn test_animated_grip_follows_move_portal_and_throw()->Bool {return animatedRoute()==Ok(true);}
fn fieldEntry(key:String,id:String)->c.Entry {
    let solid=door();
    return c.Entry{key:key,solid:c.Solid{..solid,body:c.Body{..solid.body,id:id}}};
}
fn probeField(key:String)->c.BodyField {
    let rows=[fieldEntry("z","door"),fieldEntry("10","ten"),fieldEntry("02","leading"),
        fieldEntry("4294967295","sentinel"),fieldEntry("2","two"),fieldEntry("4294967294","high"),fieldEntry("a","backstop")];
    if key=="rig/bodies" {return c.BodyField{status:"ok",entries:Some(rows)};}
    if key=="empty" {return c.BodyField{status:"ok",entries:Some([])};}
    if key=="scalar" {return c.BodyField{status:"ok",entries:None};}
    return c.BodyField{status:"missing",entries:Some(rows)};
}
fn test_query_body_order_and_invalid_fields()->Bool {
    let rows=c.fromQuery(fn(key)=>probeField(key),"rig/bodies");
    let error="Carry bodies field needs a body record";
    return rows.map(fn(list)=>list.map(fn(row)=>row.body.id))==Ok(["two","ten","high","door","leading","sentinel","backstop"]) &&
        c.fromQuery(fn(key)=>probeField(key),"empty")==Ok([]) &&
        c.fromQuery(fn(key)=>probeField(key),"scalar")==Err(error) &&
        c.fromQuery(fn(key)=>probeField(key),"missing")==Err(error);
}
fn dropAnimated()->Result<Bool,String> {
    let held=grab(2f64)?;
    let rows=[fieldEntry("z","door"),fieldEntry("a","backstop")];
    let scene=c.fromQuery(fn(key)=>c.BodyField{status:"ok",entries:Some(rows)},"rig/bodies")?;
    let q=c.Request{..request(owner()),world:scene};
    let at=c.translation(r.zero());
    let blocked=placeAnimated(held.next,q,at)?;
    let placed=placeAnimated(held.next,request(owner()),at)?;
    return Ok(blocked.reason=="clearance" && blocked.solid=="door" && blocked.next==held.next &&
        placed.status=="placed" && first(placed.cargo).pose==at);
}
fn test_query_clearance_keeps_the_grip_until_placement()->Bool {return dropAnimated()==Ok(true);}
fn startingWall(t:c.Trace)->c.Contact {
    let start=r.point(0.625f64,1f64,-0.5f64);
    return c.Contact{fromGap:if t.from.pose.offset==start {-0.45f64} else {1f64},toGap:1f64,sweep:None};
}
fn earlyBlock()->Result<Bool,String> {
    let main=c.held(hammer(),"hex","right-hand",handle());
    let spare=c.held(c.Item{..main,id:"spare"},"hex","back",handle());
    let s=c.create([main,spare])?;
    let stone=door();
    let wall=c.Solid{..stone,body:c.Body{..stone.body,pose:c.translation(r.point(0.625f64,1f64,-0.5f64))}};
    let stopped=blockedMove(s,wall)?;
    let tight=cross(s,0.85f64)?;
    return Ok(stopped.reason=="clearance" && stopped.id=="war-hammer" && stopped.solid=="door" &&
        tight.reason=="aperture" && tight.id=="war-hammer" && cross(s,0.9f64)==Err("Missing carry socket back on hex"));
}
fn test_first_block_precedes_a_missing_later_socket()->Bool {return earlyBlock()==Ok(true);}

// Destination sockets are resolved before the first source probe. Invalid
// world records fail even earlier. Missing sockets after a hit are covered above.
fn wallContact(t:c.Trace)->c.Contact {
    return c.Contact{fromGap:-0.45f64,toGap:1f64,sweep:None};
}
fn obstructedMove(s:c.State,from:c.Actor,to:c.Actor,solids:List<c.Solid>)->Result<c.Plan,String> {
    return c.move(s,"slate-crossing",from,to,solids,fn(t)=>wallContact(t));
}
fn malformedSolid()->c.Solid {
    let wall=door();
    return c.Solid{..wall,body:c.Body{..wall.body,id:""}};
}
fn test_destination_sockets_precede_the_first_possible_source_block()->Bool {
    let s=pair();
    let from=c.Actor{..hex(),sockets:[socket(),c.Socket{..socket(),name:"back"}]};
    let bad=obstructedMove(s,from,hex(),[malformedSolid()]);
    let missing=obstructedMove(s,from,hex(),[door()]);
    let hit=obstructedMove(s,from,from,[door(),fieldEntry("a","backstop").solid]);
    return bad==Err("Invalid carry world solid") && missing==Err("Missing carry socket back on hex") &&
        hit.fold(fn(p)=>p.status=="blocked" && p.solid=="door" && p.id=="war-hammer" && p.next==s,fn(e)=>false);
}

fn test_transfer_resolves_companions_after_world_but_before_waypoints()->Bool {
    let s=pair();
    let at=c.translation(r.zero());
    let bad=r.Transform{..at,axes:r.diagonal(1f64,-1f64,1f64)};
    let long=c.Request{..request(owner()),via:buffer_fill(13,at).freeze()};
    let invalid=c.Request{..long,world:[malformedSolid()]};
    return placeAnimated(s,invalid,bad)==Err("A carry rotation needs an orthonormal, right-handed basis") &&
        placeAnimated(s,invalid,at)==Err("Invalid carry world solid") &&
        placeAnimated(s,long,at)==Err("Missing carry socket back on hex") &&
        placeAnimated(state(),long,at)==Err("Carry paths support up to twelve waypoints");
}

fn invalidSpeed()->r.Point {return r.point(f64_from_bits(9218868437227405312),0f64,0f64);}
fn releaseWithBadSpin(q:c.Request)->Result<c.Plan,String> {
    return c.place(state(),q,c.translation(r.zero()),invalidSpeed(),fn(t)=>doorProbe(t));
}
fn test_blocked_placement_precedes_angular_validation_but_throw_validates_speed_first()->Bool {
    let q=request(hex());
    let blocked=releaseWithBadSpin(c.Request{..q,world:[door()]});
    let missing=c.Request{..q,key:"absent",actor:c.Actor{..hex(),velocity:invalidSpeed()}};
    return blocked.fold(fn(p)=>p.reason=="clearance" && p.solid=="door" && p.next==state(),fn(e)=>false) &&
        releaseWithBadSpin(q)==Err("Loose items need finite linear and angular velocities") &&
        throwAnimated(state(),missing)==Err("Throw needs a finite velocity and optional carrier velocity");
}

// ee23e527 tests/world-carry.test.js:49. Both endpoint contacts were
// empty. The injected sweep time comes from world.colliders.sweepRotation
// for this crate and rail. Only this exact motion should hit the rail.
fn yardBox(half:r.Point)->List<c.Part> {
    return c.box(half,r.zero(),0f64).fold(fn(part)=>[part],fn(e)=>[]);
}
fn crateStart()->r.Point {return r.point(0.48f64,1f64,0.7f64);}
fn crateEnd()->r.Point {return r.point(2.55f64,1.28f64,0.7f64);}
fn crate()->c.Item {
    let row=c.loose("crate","yard",yardBox(r.point(0.2f64,0.2f64,0.2f64)),c.translation(crateStart()));
    return c.Item{..row,data:json.object([json.Member{key:"condition",value:json.text("original")}])};
}
fn maker(moved:Bool)->c.Actor {
    let hand=if moved {r.point(0.55f64,0.28f64,-0.3f64)} else {r.point(0.48f64,0f64,-0.3f64)};
    return c.actor("maker",r.point(if moved {2f64} else {0f64},1f64,1f64),
        [c.Socket{name:"hand",pose:c.translation(hand)},c.Socket{name:"back",pose:c.translation(r.point(-0.48f64,0f64,0f64))}]);
}
fn yardRequest(a:c.Actor)->c.Request {return c.Request{..request(a),key:"crate",place:"yard"};}
fn rail()->c.Solid {
    return c.Solid{entity:"",body:c.Body{id:"rail",pose:c.translation(r.point(1.35f64,1f64,0.7f64)),
        collider:yardBox(r.point(0.025f64,0.8f64,0.8f64))}};
}
fn railContact(t:c.Trace)->c.Contact {
    let crosses=t.from.id=="crate" && t.to.id=="crate" && t.other==rail().body && !t.overlapOnly &&
        near(t.from.pose.offset,crateStart()) && near(t.to.pose.offset,crateEnd());
    let hit=c.Sweep{time:0.3115942028985509f64,limited:false};
    return c.Contact{fromGap:1f64,toGap:1f64,sweep:if crosses {Some(hit)} else {None}};
}
fn liftCrate(s:c.State)->Result<c.Plan,String> {
    return c.pickup(s,yardRequest(maker(false)),"hand",c.translation(r.zero()),2f64,fn(t)=>railContact(t));
}
fn moveCrate(s:c.State,world:List<c.Solid>)->Result<c.Plan,String> {
    return c.move(s,"yard",maker(false),maker(true),world,fn(t)=>railContact(t));
}
fn throwCrate(s:c.State)->Result<c.Plan,String> {
    return c.toss(s,yardRequest(c.Actor{..maker(true),velocity:r.point(2f64,0f64,0f64)}),
        r.point(1f64,3f64,-2f64),r.point(0f64,2f64,0f64),fn(t)=>railContact(t));
}
fn yardRoute()->Result<Bool,String> {
    let loaded=c.create([crate()])?;
    let grab=liftCrate(loaded)?;
    let s=grab.next;
    let blocked=moveCrate(s,[rail()])?;
    let moved=moveCrate(s,[])?;
    let thrown=throwCrate(s)?;
    return Ok(validCarry(grab,blocked,moved,thrown));
}
fn validCarry(grab:c.Plan,blocked:c.Plan,moved:c.Plan,thrown:c.Plan)->Bool {
    let row=thrown.next.items.at_or(0,hammer());
    let free=c.rest(row);
    return grab.status=="held" && blocked.status=="blocked" && blocked.reason=="clearance" &&
        blocked.id=="crate" && blocked.solid=="rail" && blocked.next==grab.next &&
        moved.status=="ready" && first(moved.cargo).pose.offset==crateEnd() &&
        thrown.status=="thrown" && free.pose==first(moved.cargo).pose &&
        free.velocity==r.point(3f64,3f64,-2f64) && free.angular==r.point(0f64,2f64,0f64) &&
        row.data==crate().data && row.held==None;
}
fn test_animated_crate_clears_endpoints_but_sweeps_the_rail()->Bool {return yardRoute()==Ok(true);}

// ee23e527 world.colliders.contact for the two co-located hammer bodies
// and the door at the grip. Travel checks each stationary arrival in full.
fn arrivalProbe(t:c.Trace)->c.Contact {
    let overlap=t.other.id=="war-hammer" && t.to.id=="spare" && t.other.pose==t.to.pose;
    let wall=t.other.id=="door" && near(t.other.pose.offset,t.to.pose.offset);
    let hit=if overlap {-0.29999999999999993f64} else {if wall {-0.44999999999999996f64} else {1f64}};
    let gap=if t.overlapOnly || t.from!=t.to {1f64} else {hit};
    return c.Contact{fromGap:gap,toGap:gap,sweep:None};
}
fn arrivalPlan(q:c.Travel)->Result<c.Plan,String> {
    return c.planTravel(pair(),q,fn(t)=>arrivalProbe(t));
}
fn test_portal_checks_world_before_earlier_arrivals_and_keeps_group_atomic()->Bool {
    let a=c.Actor{..hex(),sockets:[socket(),c.Socket{..socket(),name:"back"}]};
    let q=c.Travel{..crossing(),actor:a,arrival:a,opening:None};
    let p=arrivalPlan(q);
    let wall=door();
    let at=c.translation(r.point(1.1357832213842927f64,0.8880749984060246f64,-0.40436f64));
    let obstacle=c.Solid{..wall,body:c.Body{..wall.body,pose:at}};
    let b=arrivalPlan(c.Travel{..q,world:Some([obstacle])});
    return p.fold(fn(v)=>v.status=="blocked" && v.reason=="clearance" && v.id=="spare" &&
        v.solid=="war-hammer" && v.next==pair(),fn(e)=>false) &&
        b.fold(fn(v)=>v.status=="blocked" && v.reason=="clearance" && v.id=="war-hammer" &&
        v.solid=="door" && v.next==pair(),fn(e)=>false);
}
