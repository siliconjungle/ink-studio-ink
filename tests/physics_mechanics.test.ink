module StudioPhysicsMechanicsTests;
import "../src/physics_mechanics.ink" as m;
import "../src/physics_joints.ink" as j;
import "../src/physics_groups.ink" as b;
import "../src/physics_colliders.ink" as h;
import "../src/physics_boxpaint.ink" as boxpaint;
import "../src/physics_stamps.ink" as coat;
import "../src/physics_contacts.ink" as c;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// KIT.world.runtime.create at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Drive order and mount order diverge. The jack carries the hand but the
// remote shaft drives it backwards. Each tick is 0.05 seconds.
fn close(a:f64,d:f64)->Bool {return g.abs(a-d)<1e-8f64;}
fn limb(id:String,mass:f64)->b.Body {
    return b.Body{..b.box(id,r.zero(),r.point(0.1f64,0.1f64,0.1f64)),mass:mass};
}
fn crane(power:Bool)->m.Config {
    let bed=b.Body{..limb("bed",2f64),position:r.point(1f64,2f64,3f64),fixed:true};
    let arm=j.Mount{..j.mount("arm","hinge","hand","lift",r.point(0.8f64,0f64,0f64)),drive:"drive",ratio:-1.5f64,load:2f64};
    let driver=j.Mount{..j.mount("drive","shaft","fan","bed",r.point(-1f64,0f64,0f64)),
        speed:2f64,low:-1f64,high:0.16f64,capacity:if power {2f64} else {4f64}};
    let jack=j.Mount{..j.mount("jack","slider","lift","bed",r.point(0f64,0.8f64,0f64)),speed:1f64,
        low:0f64,high:1f64,power:power,gravityLoad:power,idle:if power {2f64} else {1f64}};
    let rows=[bed,limb("lift",3f64),limb("hand",2f64),limb("fan",1f64)];
    return m.Config{..m.settings(rows),joints:[arm,driver,jack],gravity:r.point(0f64,-10f64,0f64),drag:0f64,
        ground:-6f64,mode:"continuous"};
}
fn rig(cfg:m.Config)->m.Rig {
    return m.create(cfg).fold(fn(q)=>q,fn(e)=>m.Rig{config:m.settings([]),plan:j.Plan{spec:[],owners:[],drives:[]},
        defs:[],atlas:[],continuous:false,advanced:false});
}
fn state(value:Result<m.State,String>)->m.State {return value.fold(fn(q)=>q,fn(e)=>m.empty());}
fn step(scene:m.Rig,s:m.State)->m.State {return state(m.step(scene,s,m.idle(),0.05f64));}
fn test_gear_ratio_is_measured_after_end_stop_and_detachment_keeps_child_motion()->Bool {
    let scene=rig(crane(false));
    let first=step(scene,m.initial(scene));
    let next=step(scene,first);
    let saved=state(m.restore(scene,next));
    let released=state(m.detach(scene,saved,"arm"));
    let hit=state(m.impulse(released,"hand",r.point(2f64,1f64,1f64),r.point(0f64,2f64,0f64)));
    let after=step(scene,hit);
    let final=step(scene,after);
    let p=m.body(final,"hand");
    return close(m.joint(first,"arm").speed,-3f64) && close(m.joint(next,"drive").speed,1.2f64) &&
        close(m.joint(saved,"arm").speed,-1.8f64) && close(m.body(saved,"hand").position.z,3.190162101141708f64) &&
        !m.joint(after,"arm").active && after.events.map(fn(q)=>q.kind)==["detached","impulse"] &&
        length(final.events)==0 && p.root=="hand" && close(p.velocity.x,0.721070350655796f64) &&
        close(p.angular.y,-0.8f64) && close(p.position.x,1.8491774149472033f64) && close(p.position.y,2.975f64) &&
        close(p.position.z,3.3813852914673643f64) && close(p.rotation.x.z,-0.3145665606161178f64);
}
fn supply(amount:f64)->m.Input {
    return m.Input{..m.idle(),drives:[j.Signal{..j.signal("jack"),power:amount}]};
}
fn test_power_budget_and_shared_stall_apply_at_the_driver_once()->Bool {
    let scene=rig(crane(true));
    let first=state(m.step(scene,m.initial(scene),supply(27f64),0.05f64));
    let next=state(m.step(scene,first,supply(62f64),0.05f64));
    let jack=m.joint(first,"jack");
    let full=m.joint(next,"jack");
    return m.joint(next,"arm").stalled && m.joint(next,"drive").stalled &&
        m.joint(next,"drive").networkLoad==3f64 && jack.limited && jack.demand==52f64 &&
        jack.draw==27f64 && jack.gravity==50f64 && jack.speed==0.5f64 && !full.limited &&
        close(full.draw,52f64) && close(full.value,0.075f64) && length(next.events)==0 &&
        first.events.map(fn(q)=>q.joint)==["drive","arm","jack"] &&
        first.events.map(fn(q)=>q.kind)==["machine-stall","machine-stall","motor-power-limited"];
}
fn test_simple_boxes_keep_floor_and_horizontal_restitution()->Bool {
    let half=r.point(0.5f64,0.5f64,0.5f64);
    let a=b.Body{..b.box("a",r.point(0.3f64,0.51f64,0f64),half),velocity:r.point(1f64,-2f64,0f64)};
    let other=b.Body{..b.box("b",r.point(1.2f64,0.51f64,0f64),half),velocity:r.point(-1f64,-1f64,0f64),mass:3f64};
    let scene=rig(m.Config{..m.settings([a,other]),drag:0f64,gravity:r.point(0f64,-10f64,0f64)});
    let q=step(scene,m.initial(scene));
    let left=m.body(q,"a");
    let right=m.body(q,"b");
    return !scene.advanced && close(left.position.x,0.2f64) && close(right.position.x,1.2f64) &&
        close(left.position.y,0.5f64) && close(left.velocity.y,0.3f64) && close(right.velocity.y,0.18f64) &&
        close(left.velocity.x,-0.15f64) && close(right.velocity.x,0.15f64);
}
fn test_cycles_are_rejected_in_each_independent_dependency_order()->Bool {
    let spec=crane(false);
    let a=j.mount("a","fixed","hand","fan",r.zero());
    let d=j.mount("b","fixed","fan","hand",r.zero());
    let cycle=m.Config{..spec,joints:[a,d]};
    let separate=j.Mount{..d,parent:"bed",drive:"a"};
    let gears=m.Config{..spec,joints:[j.Mount{..a,drive:"b"},separate]};
    let good=m.Config{..spec,joints:[a,separate]};
    return m.create(cycle).fold(fn(q)=>false,fn(e)=>true) && m.create(gears).fold(fn(q)=>false,fn(e)=>true) &&
        m.create(good).fold(fn(q)=>true,fn(e)=>false);
}
fn test_paint_follows_rotated_box_face_and_survives_reshape()->Bool {
    let board=b.Body{..b.box("board",r.point(2f64,1f64,0f64),r.point(0.5f64,0.2f64,1f64)),fixed:true,
        rotation:g.rot(r.point(0f64,1f64,0f64),r.pi()*0.5f64)};
    let scene=rig(m.settings([board]));
    let brush=coat.rectangle(coat.rect(coat.uv(0.4f64,0.5f64),coat.uv(0.9f64,1f64)));
    let edit=boxpaint.Edit{body:"board",side:"+y",stamp:coat.scalar("heat",175f64,brush)};
    let marked=state(m.stamp(scene,m.initial(scene),edit));
    let changed=state(m.reshape(marked,"board",r.point(1f64,0.2f64,2f64)));
    let s=state(m.restore(scene,step(scene,changed)));
    let where=boxpaint.frame(m.body(s,"board"),r.point(3f64,1.2f64,-0.5f64),"");
    let sample=boxpaint.sample(s.atlas,"board",where).fold(fn(q)=>q.sample,fn(e)=>coat.emptySample());
    return length(s.atlas)==6 && sample.chart=="board/+y" && close(sample.uv.u,0.75f64) &&
        close(sample.uv.v,0.75f64) && coat.get(sample,"heat").scalar==175f64 &&
        boxpaint.find(s.atlas,"board","+y").chart.size==coat.uv(1f64,2f64);
}
fn test_compound_ray_hides_internal_hits_and_clearance_keeps_exclusions()->Bool {
    let cube=h.box(r.point(1f64,1f64,1f64));
    let rounded=h.capsule(r.point(0f64,0.4f64,0f64),r.point(0f64,1.15f64,0f64),0.5f64);
    let parts=b.rigid("pump",r.zero(),[cube,rounded]);
    let other=b.Body{..limb("rod",1f64),entity:"crank",position:r.point(2f64,0f64,0f64)};
    let s=m.initial(rig(m.settings([parts,other])));
    let rows=m.support(s,r.zero(),-2f64,4f64).fold(fn(q)=>q,fn(e)=>[]);
    let first=rows.at_or(0,c.absent());
    let blank=m.clearance(s,r.zero(),["crank","pump"]);
    return length(rows)==1 && first.shape=="pump" && first.index==1 && close(first.point.y,1.65f64) &&
        close(m.clearance(s,r.zero(),[]).clearance,-1f64) && close(m.clearance(s,r.zero(),["pump"]).clearance,1.9f64) &&
        blank.source=="" && !is_finite(blank.clearance);
}

fn flatChecks(part:h.Primitive,body:b.Body)->Bool {
    let posed=b.geometry(body);
    let cap=h.columns(posed,0.17f64,0.12f64,-2f64,2f64);
    let misses=h.columns(posed,0.28f64,0f64,-2f64,2f64);
    let top=cap.map(fn(e)=>e.ray.point.y).at_or(0,0f64);
    let normal=cap.map(fn(e)=>e.ray.normal).at_or(0,r.zero());
    return length(part.points)==81 && length(part.faces)==81 && length(part.edges)==160 &&
        close(part.points.at_or(58,r.zero()).x,-0.14f64) && close(h.half([part]).y,0.88f64) &&
        close(h.distance(posed,r.point(0f64,-0.05f64,0f64),false),0.1f64) &&
        close(h.distance(posed,r.point(0.22f64,1.11f64,0.15f64),false),0.06687343499821996f64) &&
        length(cap)==1 && close(top,1.076804571444689f64) && close(normal.x,0.6894817632572126f64) &&
        close(normal.y,0.548124191938772f64) && close(normal.z,0.4734709794139373f64) && length(misses)==0;
}
fn flatLanding()->Result<Bool,String> {
    let a=r.point(0f64,-0.25f64,0f64);
    let q=h.flatCapsule(a,r.point(0f64,0.6f64,0f64),0.28f64)?;
    let base=b.rigid("strut",r.point(0f64,0.3f64,0f64),[q]);
    let body=b.Body{..base,rotation:g.rot(r.point(0f64,1f64,0f64),0.38f64),velocity:r.point(0f64,-3f64,0f64)};
    let world=m.create(m.Config{..m.settings([body]),gravity:r.zero(),drag:0f64,measure:true,impacts:true})?;
    let first=m.step(world,m.initial(world),m.idle(),0.05f64)?;
    let stop=m.body(first,"strut");
    let invalid=h.flatCapsule(a,a,0.28f64).fold(fn(v)=>false,fn(e)=>true);
    return Ok(invalid && close(stop.position.y,0.25f64) && stop.velocity==r.zero() && flatChecks(q,body));
}
fn test_flat_bottom_uses_the_original_facets_for_columns_distance_and_landing()->Bool {
    return flatLanding().fold(fn(v)=>v,fn(e)=>false);
}

fn crateAt(id:String,x:f64)->b.Body {
    return b.Body{..b.box(id,r.point(x,2f64,0f64),r.point(0.5f64,0.5f64,0.5f64)),material:"oak"};
}
fn scan(s:m.State,exclude:List<String>,span:f64)->m.RayHit {
    return m.raycast(s,r.point(-3f64,2f64,0f64),r.point(2f64,0f64,0f64),span,exclude)
        .fold(fn(v)=>v,fn(e)=>m.RayHit{hit:false,distance:-1f64,surface:c.absent()});
}
fn test_occlusion_ray_normalizes_orders_ties_and_excludes_entities()->Bool {
    let cab=b.Body{..crateAt("a",0f64),entity:"cab"};
    let s=m.initial(rig(m.settings([cab,crateAt("c",2f64),crateAt("b",2f64)])));
    let first=scan(s,[],2.5f64);
    let second=scan(s,["cab"],100f64);
    let miss=scan(s,["cab","b","c"],100f64);
    return first.hit && first.distance==2.5f64 && first.surface.shape=="a" && first.surface.material=="oak" &&
        g.dist(first.surface.normal,r.point(-1f64,0f64,0f64))<1e-12f64 && second.hit && second.surface.shape=="c" &&
        second.distance==4.5f64 && !miss.hit && miss.distance==100f64 && !scan(s,[],2.4f64).hit &&
        m.raycast(s,r.zero(),r.zero(),1f64,[]).fold(fn(v)=>false,fn(e)=>true);
}
fn test_move_invalidates_both_bounds_while_repaint_keeps_geometry()->Bool {
    let a=crateAt("a",0f64);
    let other=crateAt("b",2f64);
    let before=m.State{..m.empty(),bodies:[a,other]};
    let after=m.State{..before,bodies:[crateAt("a",1f64),b.Body{..other,material:"paint"}]};
    let areas=m.changedBounds(before,after).fold(fn(v)=>v,fn(e)=>[]);
    let low=areas.map(fn(q)=>q.low.x);
    return length(low)==2 && g.abs(low.at_or(0,0f64)+0.500000000002f64)<1e-14f64 &&
        g.abs(low.at_or(1,0f64)-0.499999999998f64)<1e-14f64 && m.distance(a,a.position)== -0.5f64 &&
        m.column(a,0f64,0f64,0f64,4f64).point.y==2.5f64 && !m.column(a,0f64,0f64,0f64,2f64).hit;
}

fn test_local_gravity_turns_after_travel_without_world_floor()->Bool {
    let load=b.Body{..limb("load",1f64),position:r.point(1f64,-2f64,0f64),velocity:r.point(0f64,1f64,0f64)};
    let scene=rig(m.Config{..m.settings([load]),gravityField:Some(c.uniform(r.zero())),align:[m.Alignment{body:"load",rate:2f64}],drag:0f64});
    let field=c.Field{..c.uniform(r.point(-4f64,0f64,0f64)),angularVelocity:r.point(0f64,0f64,1f64)};
    let first=state(m.stepField(scene,m.initial(scene),m.idle(),0.1f64,field));
    let q=m.body(state(m.restore(scene,first)),"load");
    let axis=r.apply(q.rotation,r.point(0f64,1f64,0f64));
    return scene.continuous && close(q.position.x,0.9802656015226813f64) && close(q.position.y,-1.8980199555999746f64) &&
        close(axis.x,0.2809051150790312f64) && close(axis.y,0.9597355449927008f64);
}
fn test_local_buoyancy_samples_float_at_its_own_radius()->Bool {
    let load=b.Body{..limb("boat",1f64),position:r.point(2f64,0f64,0f64)};
    let float=m.Force{..m.force("float","buoyancy","boat"),at:r.point(-1f64,0f64,0f64),displacement:1f64};
    let scene=rig(m.Config{..m.settings([load]),gravityField:Some(c.uniform(r.zero())),drag:0f64,forces:[float]});
    let field=c.Field{..c.uniform(r.zero()),kind:"radial",strength:8f64,inverseSquare:true,buoyancy:0.5f64};
    let signal=m.Reading{..m.reading("float"),sampled:true,depth:1f64};
    let input=m.Input{..m.idle(),forces:[signal]};
    let first=state(m.stepField(scene,m.initial(scene),input,0.1f64,field));
    return close(m.body(first,"boat").velocity.x,0.2f64);
}
fn test_local_wheel_uses_side_wall_and_excludes_its_own_assembly()->Bool {
    let cart=b.Body{..limb("cart",1f64),position:r.point(0.3f64,0f64,0f64)};
    let wall=b.Body{..b.box("wall",r.point(-1f64,0f64,0f64),r.point(1f64,2f64,2f64)),fixed:true};
    let wheel=m.Force{..m.force("wheel","wheel","cart"),input:1f64,magnitude:2f64};
    let field=c.uniform(r.point(-4f64,0f64,0f64));
    let scene=rig(m.Config{..m.settings([cart,wall]),gravityField:Some(field),forces:[wheel],drag:0f64});
    let start=m.initial(scene);
    let hit=m.gravityRay(start,cart.position,r.point(-1f64,0f64,0f64),0.4f64,["cart"]);
    let q=step(scene,start);
    return hit.hit && close(hit.point.x,0f64) && close(m.body(q,"cart").velocity.y,0.1f64) &&
        q.tracks.map(fn(v)=>v.support)==["wall"];
}
fn test_material_sampler_reads_restored_wet_face_without_bleeding_to_other_faces()->Bool {
    let box=b.Body{..limb("post",1f64),fixed:true,rotation:g.rot(r.point(0f64,0f64,1f64),r.pi()*0.5f64)};
    let scene=rig(m.settings([box]));
    let paint=coat.scalar("wetness",1f64,coat.rectangle(coat.full()));
    let edit=boxpaint.Edit{body:"post",side:"+y",stamp:paint};
    let marked=state(m.stamp(scene,m.initial(scene),edit));
    let saved=state(m.restore(scene,step(scene,marked)));
    let white=r.point(1f64,1f64,1f64);
    let base=boxpaint.Material{id:"oak",finish:coat.Finish{surfaceId:"",indices:[1],albedo:white,roughness:0.8f64}};
    let wet=m.materialAt(saved,"post",r.point(-0.1f64,0f64,0f64),r.point(-1f64,0f64,0f64),base,[r.zero(),r.scale(white,255f64)]);
    let dry=m.materialAt(saved,"post",r.point(0.1f64,0f64,0f64),r.point(1f64,0f64,0f64),base,[r.zero(),r.scale(white,255f64)]);
    return wet.fold(fn(q)=>q.finish.surfaceId=="post/+y" && close(q.finish.roughness,0.25f64) && close(q.finish.albedo.x,0.64f64),fn(e)=>false) &&
        dry.fold(fn(q)=>q.finish.surfaceId=="post/-y" && q.finish.roughness==0.8f64 && q.finish.albedo==white,fn(e)=>false);
}

fn archRig()->m.Rig {
    let box=b.box("rail",r.point(0f64,2f64,0f64),r.point(2f64,0.5f64,0.5f64));
    let offsets=[r.zero(),r.point(0f64,1f64,0f64),r.zero()];
    let rail=b.bent(box,0,offsets).fold(fn(v)=>v,fn(e)=>b.blank());
    let moving=b.Body{..rail,material:"oak",entity:"bridge",velocity:r.point(2f64,0f64,0f64)};
    let brush=coat.rectangle(coat.rect(coat.uv(0f64,0f64),coat.uv(0.3f64,1f64)));
    let edit=boxpaint.Edit{body:"rail",side:"+y",stamp:coat.scalar("heat",120f64,brush)};
    return rig(m.Config{..m.settings([moving]),gravity:r.zero(),drag:0f64,paints:[edit]});
}
fn archSample(s:m.State,x:f64,height:f64)->Bool {
    let rail=m.body(s,"rail");
    let hit=m.column(rail,x,0f64,-4f64,8f64);
    let field=m.clearance(s,r.point(x,height+0.5f64,0f64),[]);
    let at=m.surfaceState(s,"bridge",true,"",None,Some(hit.point));
    return hit.hit && hit.index==0 && close(hit.point.y,height) && close(hit.normal.x,-0.4472135954999579f64) &&
        close(field.clearance,0.44721359549995787f64) && close(m.distance(rail,r.point(x,height+0.5f64,0f64)),field.clearance) &&
        at.fold(fn(q)=>q.face=="+y" && q.uv==coat.uv(0.25f64,0.5f64) && coat.get(q.sample,"heat").scalar==120f64,fn(e)=>false);
}
fn savedArch()->Result<Bool,String> {
    let scene=archRig();
    let start=m.initial(scene);
    let moved=m.step(scene,start,m.idle(),0.1f64)?;
    let wide=m.reshape(moved,"rail",r.point(4f64,0.5f64,0.5f64))?;
    let archive=m.retain(scene,wide)?;
    let restored=m.open(scene,archive)?;
    let at=m.surfaceState(restored,"rail",false,"+y",Some(coat.uv(0.75f64,0.5f64)),Some(r.zero()));
    return Ok(archSample(start,-1f64,3f64) && archSample(moved,-0.8f64,3f64) && archSample(restored,-1.8f64,3.5f64) &&
        length(archive.surfaces.charts)==6 && at.fold(fn(q)=>coat.get(q.sample,"heat").scalar==20f64,fn(e)=>false));
}
fn test_moving_bent_columns_reshape_and_reopen_at_the_same_painted_rest_uv()->Bool {
    return savedArch().fold(fn(q)=>q,fn(e)=>false);
}
fn liftedSpeed(f:m.Force,v:m.Reading)->f64 {
    let hull=b.Body{..limb("raft",2f64),position:r.point(0f64,2f64,0f64)};
    let scene=rig(m.Config{..m.settings([hull]),gravity:r.point(0f64,-10f64,0f64),drag:0f64,forces:[f]});
    let q=state(m.step(scene,m.initial(scene),m.Input{..m.idle(),forces:[v]},0.1f64));
    return m.body(q,"raft").velocity.y;
}
fn test_surface_height_follows_the_mount_and_density_is_only_used_for_displacement()->Bool {
    let float=m.Force{..m.force("float","buoyancy","raft"),at:r.point(0f64,-0.5f64,0f64),radius:0.5f64,magnitude:60f64};
    let displacement=m.Force{..float,displacement:2f64};
    let half=m.water("float",None,Some(1.75f64),Some(-1f64));
    let full=m.water("float",Some(0.75f64),Some(0f64),Some(3f64));
    return close(liftedSpeed(float,half),0.5f64) && close(liftedSpeed(displacement,half),-1f64) &&
        close(liftedSpeed(displacement,full),2f64) && close(liftedSpeed(m.Force{..displacement,density:2f64},half),0f64) &&
        close(liftedSpeed(float,m.water("float",None,None,None)),-1f64);
}

// pu41-world-contact-motion, a downward 10 m/s hit on the first span.
fn test_swept_crate_hits_sloping_span_and_slides_with_the_measured_impulse()->Bool {
    let source=archRig();
    let rail=b.Body{..b.find(source.config.bodies,"rail"),fixed:true,velocity:r.zero()};
    let cube=b.Body{..limb("cube",1f64),position:r.point(-1f64,4f64,0f64),velocity:r.point(0f64,-10f64,0f64)};
    let scene=rig(m.Config{..m.settings([rail,cube]),gravity:r.zero(),drag:0f64,measure:true});
    let q=state(m.step(scene,m.initial(scene),m.idle(),0.1f64));
    let end=m.body(q,"cube");
    return q.impacts.map(fn(v)=>v.a=="cube" && v.b=="rail" && v.partB==0 && close(v.at,0.85f64) &&
        close(v.speed,8.94427190999916f64) && close(v.impulse.x,4f64) && close(v.impulse.y,-8f64))==[true] &&
        g.dist(end.position,r.point(-1.06f64,3.12f64,0f64))<1e-8f64 &&
        g.dist(end.velocity,r.point(-4f64,-2f64,0f64))<1e-8f64;
}
fn test_restore_rejects_bends_with_axial_displacement_and_missing_surface_payloads()->Bool {
    let scene=archRig();
    let start=m.initial(scene);
    let bad=b.Bend{axis:0,offsets:[r.zero(),r.point(1f64,0f64,0f64),r.zero()]};
    let body=b.Body{..m.body(start,"rail"),bend:Some(bad)};
    let changed=m.State{..start,bodies:[body]};
    let damaged=m.Saved{state:m.State{..start,atlas:[]},surfaces:boxpaint.Archive{faces:start.atlas.map(fn(q)=>boxpaint.mapping(q)),charts:[]}};
    return length(start.atlas)==6 && m.restore(scene,changed).fold(fn(v)=>false,fn(e)=>true) &&
        m.open(scene,damaged).fold(fn(v)=>false,fn(e)=>true);
}
