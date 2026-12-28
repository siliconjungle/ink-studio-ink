module StudioPhysicsWorldTests;
import "../src/physics_world.ink" as w;
import "../src/physics_contacts.ink" as c;
import "../src/physics_xpbd.ink" as xp;
import "../src/physics_cloth.ink" as cloth;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// ku-motion.js, pu42-world-fabric-contact.js and pu43-world-deformables.js,
// ink-studio ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<0.00000001f64;}
fn test_original_span_ids_control_bend_guards()->Bool {
    let edges=xp.ropeLinks(4,0.01f64,1.5f64,0.001f64,true);
    let unguarded=xp.ropeLinks(4,0.01f64,1.5f64,0.001f64,false);
    let blank=xp.RopeLink{a:0,b:0,compliance:0f64,ratio:0f64,kind:"",guards:[]};
    let bend=edges.at_or(3,blank);
    return length(edges)==5 && edges.at_or(1,blank).guards==[0,2] &&
        bend.guards==[2,4] && bend.ratio==0f64 && bend.a==1 && bend.b==3 &&
        unguarded.at_or(3,blank).guards==[] && length(xp.ropeLinks(4,0f64,0f64,0f64,true))==3;
}
fn invalid(shape:w.Shape)->Bool {
    return w.deformables(w.settings(),[shape]).fold(fn(world)=>false,fn(message)=>true);
}
fn test_invalid_rope_dimensions_and_attachment_ownership()->Bool {
    let line=w.rope("line",[r.zero(),r.point(1f64,0f64,0f64)]);
    return !invalid(line) && invalid(w.rope("line",[r.zero(),r.zero()])) &&
        invalid(w.Shape{..line,attachments:[w.fixed("pin",2,r.zero())]}) &&
        invalid(w.Shape{..line,attachments:[w.fixed("a",0,r.zero()),w.fixed("b",0,r.zero())]}) &&
        invalid(w.Shape{..line,water:w.collector(1f64)});
}

fn scene(config:w.Config,shapes:List<w.Shape>)->w.World {
    return w.deformables(config,shapes).fold(fn(world)=>world,fn(message)=>w.World{config:config,meshes:[]});
}
fn panels()->List<c.Fabric> {
    let grid=w.fabricGrid(r.point(-1f64,1f64,-1f64),r.point(2f64,0.6f64,0f64),r.point(0f64,0f64,2f64));
    let spec=cloth.Spec{..grid,nu:2,nv:2};
    let rope=w.rope("line",[r.point(-1f64,2f64,0f64),r.point(0f64,2f64,0f64),r.point(1f64,2f64,0f64)]);
    let line=w.Shape{..rope,grid:cloth.Spec{..rope.grid,bend:0.001f64},entity:"rider",radius:0.1f64};
    let world=scene(w.settings(),[line,w.sheet("bay",spec),w.sheet("arch",spec)]);
    return w.surfaces(world,w.initial(world,[]));
}
fn test_tilted_overlapping_sheets_and_two_capsule_spans()->Bool {
    let mesh=panels();
    let hits=c.columns(mesh,0.25f64,0f64,0f64,3f64,"");
    let line=hits.at_or(0,c.absent());
    let arch=hits.at_or(1,c.absent());
    let skip=c.columns(mesh,0.25f64,0f64,0f64,3f64,"rider");
    return length(hits)==3 && line.shape=="line" && line.index==2 && !line.face &&
        line.weights==[0.75f64,0.25f64] && close(line.point.y,2.1f64) &&
        arch.shape=="arch" && arch.index==1 && arch.nodes==[1,3,2] &&
        arch.weights==[0.5f64,0.125f64,0.375f64] && close(arch.point.y,1.4167612410738215f64) &&
        close(arch.normal.y,0.9578262820785333f64) && hits.at_or(2,c.absent()).shape=="bay" &&
        length(skip)==2 && skip.at_or(0,c.absent())==arch;
}
fn test_upper_side_sweep_and_stationary_skin()->Bool {
    let mesh=panels();
    let at=r.point(0.25f64,3f64,0f64);
    let fall=r.point(0f64,-3f64,0f64);
    let hit=c.sweep(mesh,at,fall,0f64);
    let point=r.point(0.25f64,1.4f64,0f64);
    let overlap=c.sweep(mesh,point,r.zero(),0.02f64);
    return hit.hit && hit.shape=="arch" && hit.index==1 && close(hit.time,0.5277462529753928f64) &&
        close(hit.gap,1.5164676941048927f64) && close(hit.normal.y,-0.9578262820785333f64) &&
        overlap.hit && close(overlap.gap,-0.01605435722076056f64) && overlap.time==0f64 &&
        !c.sweep(mesh,point,r.zero(),0.01f64).hit && !c.sweep(mesh,r.zero(),at,0f64).hit;
}
fn test_steep_and_degenerate_faces_do_not_support()->Bool {
    let edge=r.point(1f64,0f64,0f64);
    let steep=c.triangle(r.zero(),edge,r.point(0f64,1f64,0.2f64),0.05f64);
    let flat=c.triangle(r.zero(),edge,edge,0.05f64);
    return !c.cloth_column(steep,0.1f64,0.05f64).hit && !c.cloth_column(flat,0f64,0f64).hit;
}

fn unpack(result:Result<w.State,String>)->w.State {
    return result.fold(fn(s)=>s,fn(e)=>w.State{shapes:[],events:[],queued:[]});
}
fn tarp()->w.Shape {
    let at=r.point(-1f64,1f64,-1f64);
    let u=r.point(2f64,0f64,0f64);
    let v=r.point(0f64,0f64,2f64);
    let grid=cloth.Spec{..w.fabricGrid(at,u,v),nu:3,nv:3,stretch:0.001f64,shear:0.001f64};
    let anchors=[w.fixed("a",0,at),w.fixed("b",2,r.add(at,u)),w.fixed("c",6,r.add(at,v)),
        w.fixed("d",8,r.add(r.add(at,u),v))];
    let rain=w.Collector{..w.collector(0.08f64),rain:0.035f64,density:160f64};
    return w.Shape{..w.sheet("tarp",grid),mass:2f64,attachments:anchors,water:rain};
}
fn farm()->w.World {
    return scene(w.Config{..w.settings(),damping:4f64,ground:-2f64},[tarp()]);
}
fn tick(world:w.World,s:w.State,time:f64)->w.State {
    return unpack(w.step(world,s,w.idle(),0.05f64,time));
}
fn test_wet_panel_starts_with_pinned_anchors()->Bool {
    let world=farm();
    let s=tick(world,w.initial(world,[]),0.05f64);
    let row=w.motion(s,"tarp");
    let at=row.motion.positions.at_or(4,r.zero());
    return close(w.water(row).retained,0.007f64) && close(at.y,0.9872923493385315f64) &&
        close(row.motion.velocities.at_or(4,r.zero()).y,-0.43900489807128906f64) &&
        row.motion.positions.at_or(0,r.zero())==r.point(-1f64,1f64,-1f64);
}

fn walk(world:w.World,s:w.State,n:u32)->w.State {
    return repeat_until(n,s,fn(q)=>false,fn(i)=>fn(q)=>tick(world,q,0.05f64*f64_from_u32(i+1)));
}
fn test_cut_under_load_removes_surface_and_spills_each_face()->Bool {
    let world=farm();
    let s=walk(world,w.initial(world,[]),22);
    let old=w.motion(s,"tarp");
    let at=old.motion.positions.at_or(4,r.zero());
    let cut=unpack(w.cut(world,s,"tarp",at,0.15f64));
    let after=tick(world,cut,1.15f64);
    let row=w.motion(after,"tarp");
    let report=w.water(row);
    let oldSeats=c.columns(w.surfaces(world,s),at.x,at.z,-1f64,2f64,"");
    let nowSeats=c.columns(w.surfaces(world,after),at.x,at.z,-1f64,2f64,"");
    return close(at.y,0.589205265045166f64) && close(report.spilled,0.1539511816054583f64) &&
        close(oldSeats.at_or(0,c.absent()).point.y,0.6314821933939273f64) &&
        close(row.motion.positions.at_or(4,r.zero()).y,0.5685798525810242f64) &&
        close(report.error,0f64) && report.retained==0f64 && length(report.runoff)==8 &&
        length(report.runoff.filter(fn(q)=>q.kind=="tear"))==8 &&
        length(oldSeats)==6 && length(nowSeats)==0 && after.events.map(fn(e)=>e.link)==[7,13,18,19];
}

// The initial entity frame has an unrotated socket. The first mechanics
// tick supplies its articulated rotation, then the winch is retied by hand.
fn winch()->w.World {
    let line=w.rope("rope",[r.point(0f64,1f64,0f64),r.point(1f64,1f64,0f64),r.point(2f64,1f64,0f64)]);
    let left=w.fixed("left",0,r.point(0f64,1f64,0f64));
    let right=w.socket("right",2,"winch","hook",r.point(0f64,0f64,0.2f64));
    let spec=cloth.Spec{..line.grid,bend:0.001f64,tear:1.15f64};
    return scene(w.Config{..w.settings(),ground:-2f64,gravity:r.zero()},
        [w.Shape{..line,grid:spec,attachments:[left,right]}]);
}
fn hook()->w.Pose {
    return w.Pose{entity:"winch",socket:"hook",point:r.point(2f64,1f64,0f64),rotation:r.identity()};
}
fn reel(world:w.World)->w.State {
    let s=w.initial(world,[hook()]);
    let rotated=w.Pose{..hook(),rotation:r.rotate_y(r.pi()*0.5f64)};
    return unpack(w.step(world,s,w.Input{..w.idle(),poses:[rotated]},0.05f64,0.05f64));
}
fn retie(world:w.World,s:w.State)->w.State {
    let free=unpack(w.detach(world,s,"rope","right"));
    let anchor=w.fixed("right",2,r.point(4f64,1f64,0f64));
    let set=unpack(w.attach(world,free,"rope",anchor,[]));
    return tick(world,set,0.1f64);
}
fn test_rotating_socket_tears_spans_then_guards_deactivate_bend()->Bool {
    let world=winch();
    let first=reel(world);
    let next=retie(world,first);
    let a=w.motion(first,"rope").motion;
    let b=w.motion(next,"rope").motion;
    let ratios=next.events.map(fn(e)=>e.ratio);
    return a.broken==[true,false,false] && b.broken==[true,false,true] &&
        close(a.positions.at_or(1,r.zero()).x,1.2045778036117554f64) &&
        close(a.positions.at_or(2,r.zero()).x,2.200000047683716f64) &&
        close(b.positions.at_or(1,r.zero()).x,1.420924186706543f64) &&
        close(b.velocities.at_or(2,r.zero()).x,35.99998474121094f64) &&
        next.events.map(fn(e)=>e.kind)==["deformable-detach","deformable-attach","deformable-tear"] &&
        close(ratios.at_or(2,0f64),1.1974910126351537f64);
}
fn test_pending_impulse_replays_after_restore_and_is_consumed_once()->Bool {
    let world=winch();
    let next=retie(world,reel(world));
    let pending=unpack(w.load(next,"rope",1,r.point(0f64,-0.2f64,0f64)));
    let saved=unpack(w.restore(world,pending.shapes));
    let q=tick(world,saved,0.15f64);
    let row=w.motion(q,"rope");
    let at=row.motion.positions.at_or(1,r.zero());
    return q==tick(world,pending,0.15f64) && length(row.pending)==0 && row.load.impulse.y== -0.2f64 &&
        close(at.x,1.627748966217041f64) && close(at.y,0.9833444356918335f64) &&
        close(at.z,0.24634456634521484f64) && w.motion(tick(world,q,0.2f64),"rope").load.impulse==r.zero();
}
fn test_fast_load_is_stopped_before_leaving_thin_wall()->Bool {
    let line=w.rope("line",[r.point(-1f64,1f64,-0.08f64),r.point(-1f64,1f64,0.08f64)]);
    let world=scene(w.Config{..w.settings(),gravity:r.zero(),ground:-2f64,clearance:true},[w.Shape{..line,radius:0.02f64}]);
    let impulse=r.point(25f64,0f64,0f64);
    let one=unpack(w.load(w.initial(world,[]),"line",0,impulse));
    let both=unpack(w.load(one,"line",1,impulse));
    let wall=w.box("wall",r.point(0f64,1f64,0f64),r.point(0.015f64,0.6f64,0.6f64),r.identity());
    let field=w.Fields{..w.fields(),obstacles:[wall]};
    let q=unpack(w.stepWith(world,both,w.idle(),0.05f64,0.05f64,field));
    let row=w.motion(q,"line");
    let hits=row.contacts.map(fn(h)=>h.point);
    return row.load.impulse.x==50f64 && row.motion.velocities==[r.zero(),r.zero()] &&
        close(row.motion.positions.at_or(0,r.zero()).x,-0.03500000014901161f64) &&
        close(row.motion.positions.at_or(1,r.zero()).x,-0.03500000014901161f64) &&
        close(hits.at_or(0,r.zero()).x,-0.014999748065748192f64) && q.events.map(fn(e)=>e.contact)==["wall"];
}

fn bridge()->w.World {
    let a=r.point(-0.9f64,1.5f64,-0.75f64);
    let b=r.point(0.9f64,1.5f64,-0.75f64);
    let line=w.rope("line",[a,r.point(0f64,1.5f64,-0.75f64),b]);
    let anchors=[w.fixed("left",0,a),w.fixed("right",2,b)];
    let rope=w.Shape{..line,grid:cloth.Spec{..line.grid,bend:0.002f64},attachments:anchors};
    return scene(w.Config{..w.settings(),ground:-2f64,damping:4f64,wind:true},[tarp(),rope]);
}
fn storm()->w.Fields {
    // Sample the original wind (0.4,-0.8+0.1*x,0) and rain 0.12+0.08*x.
    let low=w.Sample{..w.openAir(),rain:0.04f64,wind:r.point(0.4f64,-0.9f64,0f64)};
    let high=w.Sample{..w.openAir(),rain:0.2f64,wind:r.point(0.4f64,-0.7f64,0f64)};
    return w.Fields{..w.fields(),nx:1,ny:1,nz:1,origin:r.point(-0.5f64,0f64,-0.5f64),cell:2f64,
        samples:[low,high,low,high,low,high,low,high]};
}
fn crate()->c.Body {
    return c.Body{id:"crate",position:r.point(-0.375f64,1.32f64,-0.25f64),half:r.point(0.2f64,0.2f64,0.2f64),
        velocity:r.point(0.5f64,-3f64,0.125f64),angular:r.point(0f64,1f64,0f64),mass:1.75f64};
}
fn test_crate_resting_on_net_preserves_tangential_motion()->Bool {
    let world=bridge();
    let mesh=w.surfaces(world,w.initial(world,[]));
    let path=c.sweepFabric(mesh,crate(),0.05f64,4);
    let times=path.impacts.map(fn(q)=>q.at);
    let slips=path.impacts.map(fn(q)=>q.slip);
    let rows=w.reactions(world,path);
    let load=rows.at_or(0,w.direct("",0,r.zero()));
    return !path.limited && length(path.impacts)==1 && close(times.at_or(0,0f64),0.5333333333333339f64) &&
        slips.at_or(0,r.zero())==r.point(0.5f64,0f64,0.125f64) && close(path.body.position.y,1.24f64) &&
        close(path.body.position.x,-0.35f64) && close(path.body.position.z,-0.24375f64) &&
        path.body.velocity==r.point(0.5f64,0f64,0.125f64) &&
        length(rows)==1 && load.index==1 && load.body=="crate" && load.impulse.y== -5.25f64 &&
        close(load.weights.y,0.39166666666666666f64) && close(load.point.x,-0.36166666666666664f64);
}
fn test_shared_snapshot_combines_crate_and_footfalls_with_rain_and_wind()->Bool {
    let world=bridge();
    let s=w.initial(world,[]);
    let path=c.sweepFabric(w.surfaces(world,s),crate(),0.05f64,4);
    let foot=w.Traffic{support:"tarp",point:r.point(0.4f64,1f64,0.1f64),weight:0.95f64};
    let rope=w.Traffic{support:"line",point:r.point(-0.15f64,1.56f64,-0.75f64),weight:0.42f64};
    let high=w.Traffic{support:"tarp",point:r.point(-0.1f64,2f64,0.1f64),weight:50f64};
    let input=w.Input{..w.idle(),loads:w.reactions(world,path),traffic:[foot,rope,high]};
    let q=unpack(w.stepWith(world,s,input,0.05f64,0.05f64,storm()));
    let sheet=w.motion(q,"tarp");
    let line=w.motion(q,"line");
    let at=sheet.motion.positions.at_or(4,r.zero());
    let middle=line.motion.positions.at_or(1,r.zero());
    return q.events.map(fn(e)=>e.contact)==["crate"] && sheet.load.traffic==1 && line.load.traffic==1 &&
        close(sheet.load.impulse.y,-6.647925f64) && close(line.load.impulse.y,-0.61803f64) &&
        close(at.x,0.000049632151785772294f64) && close(at.y,0.937071681022644f64) &&
        close(at.z,0.00008419684309046715f64) && close(w.water(sheet).retained,0.031f64) &&
        close(middle.x,0.0015430143103003502f64) && close(middle.y,1.4473212957382202f64);
}
fn test_shallow_overlap_releases_separating_body()->Bool {
    let world=bridge();
    let mesh=w.surfaces(world,w.initial(world,[]));
    let velocity=r.point(0f64,0.8f64,0f64);
    let moving=c.Body{..crate(),position:r.point(-0.375f64,1.22f64,-0.25f64),velocity:velocity};
    let path=c.settleFabric(mesh,moving,4);
    return length(path.impacts)==0 && path.body.velocity==velocity && close(path.body.position.y,1.24f64);
}

fn square()->w.World {
    let a=r.point(0f64,1f64,0f64);
    let u=r.point(1f64,0f64,0f64);
    let v=r.point(0f64,0f64,1f64);
    let grid=cloth.Spec{..w.fabricGrid(a,u,v),nu:2,nv:2,tear:1.15f64};
    let anchors=[w.fixed("a",0,a),w.fixed("b",1,r.add(a,u)),w.fixed("c",2,r.add(a,v)),w.fixed("d",3,r.add(r.add(a,u),v))];
    let wet=w.Collector{..w.collector(0.01f64),rain:0.3f64,drain:2f64};
    return scene(w.settings(),[w.Shape{..w.sheet("square",grid),attachments:anchors,water:wet}]);
}
fn test_pin_tension_spills_water_at_new_centroid_after_drain()->Bool {
    let world=square();
    let old=unpack(w.detach(world,w.initial(world,[]),"square","b"));
    let pin=w.fixed("b",1,r.point(2f64,1f64,0f64));
    let next=tick(world,unpack(w.attach(world,old,"square",pin,[])),0.05f64);
    let row=w.motion(next,"square");
    let report=w.water(row);
    let centers=report.runoff.map(fn(q)=>q.point.x);
    let ratios=next.events.filter(fn(e)=>e.kind=="deformable-tear").map(fn(e)=>e.ratio);
    return row.motion.broken==[true,false,false,false,true,false] && ratios.at_or(0,0f64)==1.25f64 &&
        close(ratios.at_or(1,0f64),1.1792476415070754f64) && report.retained==0f64 && close(report.error,0f64) &&
        close(report.captured,0.015f64) && close(report.drained,0.0009516258196404048f64) &&
        close(report.spilled,0.014048374180359594f64) && close(centers.at_or(0,0f64),1f64/3f64) &&
        close(centers.at_or(4,0f64),2f64/3f64) && close(centers.at_or(5,0f64),1f64) &&
        report.runoff.map(fn(q)=>q.kind)==["overflow","drain","overflow","drain","tear","tear"];
}
fn bed()->w.Fields {
    let a=w.Sample{..w.openAir(),bed:0.03f64};
    let b=w.Sample{..w.openAir(),bed:0.13f64};
    return w.Fields{..w.fields(),nx:1,ny:1,nz:1,samples:[a,a,a,a,b,b,b,b]};
}
fn test_lost_socket_and_ground_friction_survive_cold_restore()->Bool {
    let a=r.point(0f64,0.09f64,0.2f64);
    let b=r.point(1f64,0.09f64,0.2f64);
    let anchor=w.socket("free",1,"cart","",r.zero());
    let world=scene(w.Config{..w.settings(),friction:0.4f64},[w.Shape{..w.rope("line",[a,b]),attachments:[anchor]}]);
    let impulse=r.point(0.2f64,0f64,0f64);
    let one=unpack(w.load(w.initial(world,[]),"line",0,impulse));
    let both=unpack(w.load(one,"line",1,impulse));
    let q=unpack(w.stepWith(world,both,w.idle(),0.05f64,0.05f64,bed()));
    let saved=unpack(w.restore(world,q.shapes));
    let after=unpack(w.stepWith(world,saved,w.idle(),0.05f64,0.1f64,bed()));
    let first=w.motion(q,"line");
    let next=w.motion(after,"line");
    return q.events.map(fn(e)=>e.reason)==["target-lost",""] && q.events.map(fn(e)=>e.contact)==["","ground"] &&
        length(first.attachments)==0 && close(first.motion.positions.at_or(0,r.zero()).x,0.0030422001145780087f64) &&
        close(first.motion.velocities.at_or(0,r.zero()).x,0.0731772929430008f64) &&
        close(next.motion.positions.at_or(0,r.zero()).x,0.003707819152623415f64) &&
        close(next.motion.positions.at_or(0,r.zero()).y,0.08999999612569809f64) &&
        next.contacts.map(fn(h)=>h.source)==["ground"] && length(after.events)==0;
}
fn failed(x:Result<w.State,String>)->Bool {return x.fold(fn(s)=>false,fn(message)=>true);}
fn test_malformed_checkpoints_loads_and_duplicate_anchors_are_rejected()->Bool {
    let world=winch();
    let s=w.initial(world,[hook()]);
    let old=w.motion(s,"rope");
    let bad=w.Body{..old,water:[-1f64]};
    let input=w.Input{..w.idle(),loads:[w.direct("rope",3,r.zero())]};
    return failed(w.restore(world,[bad])) && failed(w.restore(world,[])) &&
        failed(w.attach(world,s,"rope",w.fixed("left",1,r.zero()),[])) &&
        failed(w.attach(world,s,"rope",w.socket("extra",1,"absent","",r.zero()),[])) &&
        failed(w.detach(world,s,"rope","missing")) && failed(w.load(s,"rope",3,r.zero())) &&
        failed(w.step(world,s,input,0.05f64,0.05f64)) && failed(w.cut(world,s,"rope",r.zero(),0f64));
}
fn test_stale_face_load_is_ignored_and_cut_only_crosses_structural_edges()->Bool {
    let world=square();
    let s=w.initial(world,[]);
    let p=r.point(0.5f64,1f64,0f64);
    let q=unpack(w.cut(world,s,"square",p,0.02f64));
    let again=unpack(w.cut(world,q,"square",p,0.02f64));
    let h=c.sweep(w.surfaces(world,s),r.point(0.25f64,2f64,0.25f64),r.point(0f64,-2f64,0f64),0f64);
    let load=w.reaction(h,"crate",r.point(0f64,-5f64,0f64));
    let ignored=w.Reaction{..load,shape:"missing",system:"other"};
    let input=w.Input{..w.idle(),loads:[load,ignored]};
    let next=unpack(w.step(world,again,input,0.05f64,0.05f64));
    let row=w.motion(next,"square");
    let invalid=w.Input{..input,loads:[w.Reaction{..load,weights:r.zero()}]};
    return h.hit && row.motion.broken==[true,false,false,false,false,false] &&
        next.events.map(fn(e)=>e.link)==[0] && row.load.impulse==r.zero() &&
        length(row.contacts)==0 && failed(w.step(world,again,invalid,0.05f64,0.05f64));
}

fn mixed(id:String)->w.Shape {
    let grid=w.fabricGrid(r.zero(),r.point(2f64,0f64,0f64),r.point(0f64,0f64,2f64));
    return w.Shape{..w.sheet(id,cloth.Spec{..grid,nu:2,nv:2}),style:"net",look:[3,2,1]};
}
fn test_query_order_differs_from_sweep_ties_and_respects_spatial_epsilon()->Bool {
    let world=scene(w.settings(),[mixed("Zed"),mixed("arch"),mixed("Arch"),mixed("_rib")]);
    let mesh=w.surfaces(world,w.initial(world,[]));
    let hits=c.columns(mesh,2.00000008f64,0.5f64,-1f64,1f64,"");
    let fall=r.point(0f64,-2f64,0f64);
    let inRange=c.sweep(mesh,r.point(2.00000008f64,1f64,0.5f64),fall,0f64);
    let outside=c.sweep(mesh,r.point(2.00000015f64,1f64,0.5f64),fall,0f64);
    return hits.map(fn(h)=>h.shape)==["_rib","arch","Arch","Zed"] &&
        inRange.shape=="Arch" && !outside.hit && length(c.columns(mesh,2.00000015f64,0.5f64,-1f64,1f64,""))==0 &&
        length(mesh.filter(fn(s)=>s.style=="net" && s.look==[3,2,1]))==4;
}
