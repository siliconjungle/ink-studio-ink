module Studio.WorldCarryTest;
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
fn roundTrip(plan:c.Plan)->Bool {
    let row=c.item(plan.next,"war-hammer").fold(fn(v)=>v,fn(unit)=>hammer());
    let grab=c.pickup(plan.next,request(tilted()),"right-hand",grip(),2f64,fn(q)=>doorProbe(q));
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
