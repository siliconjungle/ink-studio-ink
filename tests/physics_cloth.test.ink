module StudioPhysicsClothTests;
import "../src/physics_cloth.ink" as cloth;
import "../src/physics_solver.ink" as solver;
import "../src/physics_xpbd.ink" as xp;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// ks-xpbd.js @ ee23e527. Index structural edges by their upper or left
// endpoint, even when an earlier cell contributed shear and bend links.
fn swatch()->cloth.Sheet {
    let o=cloth.Spec{..cloth.defaults(),nu:3,nv:2};
    let ratios=cloth.ratios(o,fn(x,y)=>1.25f64+0.5f64*x+0.1f64*y);
    return cloth.cloth(o,cloth.leftEdge(o),ratios);
}
fn test_seams_and_face_indices()->Bool {
    let panel=swatch();
    let a=panel.grid;
    let zero=cloth.seam(0,0,0f64,0f64,"");
    let face=cloth.Triangle{a:2,b:5,c:4,diagonal:8};
    return length(panel.net.links)==13 && length(panel.net.faces)==4 &&
        a.horizontal==[0,5,4294967295,10,12,4294967295] && a.vertical==[1,6,9,4294967295,4294967295,4294967295] &&
        a.faces.at_or(3,cloth.Triangle{..face,a:0})==face &&
        a.links.at_or(3,zero)==cloth.seam(1,3,0.00001f64,1.625f64,"shear") &&
        a.links.at_or(4,zero)==cloth.seam(0,2,0.002f64,1.375f64,"bend") &&
        a.links.at_or(11,zero)==cloth.seam(3,5,0.002f64,1.4850000000000003f64,"bend") &&
        panel.net.pins.map(fn(t)=>t.index)==[0,3];
}
fn folded()->List<r.Point> {
    return [r.point(0f64,2f64,0.38f64),r.point(1f64,2.1f64,0.15f64),r.point(2f64,1.8f64,0.06f64),
        r.point(0f64,0.6f64,0.42f64),r.point(1f64,0.65f64,-0.5f64),r.point(2f64,0.7f64,0.04f64)].map(fn(p)=>xp.stored(p));
}
fn palette(u:f64)->List<u32> {return if u>0.8f64 {[]} else {[3219221,5452838,13605232]};}
fn dabs(panel:cloth.Sheet)->cloth.Binding {return cloth.binding(panel,2,fn(u,v)=>palette(u));}
fn blank()->cloth.Splat {
    return cloth.Splat{position:r.zero(),normal:r.zero(),covariance:r.identity(),color:0};
}
fn test_paint_omits_transparency_and_rotates_the_discs()->Bool {
    let s=swatch();
    let b=dabs(s);
    let pose=cloth.drawPose(s,folded(),b).fold(fn(v)=>v,fn(e)=>[]);
    let a=pose.at_or(0,blank());
    let f=pose.at_or(5,blank());
    let invalid=cloth.drawPose(s,[r.zero()],b).fold(fn(v)=>false,fn(e)=>true);
    return invalid && length(pose)==6 && a.color==5452838 &&
        a.position==r.point(0.25f64,1.671875f64,0.2893750071525574f64) &&
        a.covariance.x==r.point(0.19998422265052795f64,0.005504024680703878f64,-0.061425384134054184f64) &&
        f.position==r.point(1.25f64,1.0031249523162842f64,-0.24187499284744263f64) &&
        f.covariance.z.z==0.023274043574929237f64;
}
fn torn(s:cloth.Sheet)->solver.Motion {
    let original=solver.sim(s.net,solver.defaults());
    let row=solver.resetPose(original,cloth.restPose(swatch()).concat(folded())).fold(fn(q)=>q,fn(e)=>original);
    return solver.breakLink(solver.breakLink(row,s.edge,0f64),s.edge+1,0f64).motion;
}
fn test_shared_panel_tear_respects_owners_and_leaves_its_neighbor_intact()->Bool {
    let local=swatch();
    let s=cloth.shared(local.net,local);
    let m=torn(s);
    let pose=cloth.draw(s,m,dabs(s));
    let a=pose.at_or(0,blank());
    let b=pose.at_or(1,blank());
    let e=pose.at_or(4,blank());
    return s.edge==13 && s.base==6 && m.broken.at_or(13,false) && !m.broken.at_or(0,true) &&
        a.position==r.point(0f64,2f64,0.3799999952316284f64) &&
        b.position==r.point(0.9230769276618958f64,1.649999976158142f64,0.020769234746694565f64) &&
        b.covariance.y.z==0.07556144148111343f64 &&
        e.position==r.point(1.25f64,1.6843749284744263f64,0.004375003278255463f64) &&
        !cloth.sample(s,m,0.25f64,0.25f64).intact && cloth.sample(s,m,1f64,1f64).intact &&
        cloth.sample(s,m,1f64,1f64).p==folded().at_or(5,r.zero());
}

// SlateSnowPlay.scarf with a level chest, a turning actor and rain .2.
// The woven rest curve differs from the initial grid along Z.
fn knit(i:u32)->r.Point {
    let x=f64_from_u32(rem_or(i,3,0));
    let y=f64_from_u32(quot_or(i,3,0));
    return r.scale(r.point(0.067f64+0.0455f64*x,0.618f64-0.0331f64*y,0.184f64+0.006f64*g.sin(y*0.47f64)),4.296f64);
}
fn scarf()->solver.Simulation {
    let o=cloth.Spec{..cloth.defaults(),nu:3,nv:7,at:knit(0),density:0.287f64,
        u:r.point(0.091f64*4.296f64,0f64,0f64),v:r.point(0f64,-0.1986f64*4.296f64,0.006f64)};
    let s=cloth.cloth(o,cloth.topEdge(o),[]);
    let initial=solver.sim(s.net,solver.Options{..solver.defaults(),damp:4.6f64,substeps:4,fixed:true});
    let rest=s.grid.points.map_indexed(fn(i)=>fn(p)=>knit(i));
    return solver.resetPose(initial,rest).fold(fn(q)=>q,fn(e)=>initial);
}
fn torso(i:u32,p:r.Point)->r.Point {
    if i<3 {return p;}
    let q=knit(i);
    let h=4.296f64*(f64_from_u32(quot_or(i,3,0))/6f64);
    return r.point(g.clamp(p.x,q.x-0.036f64*h,q.x+0.036f64*h),g.clamp(p.y,q.y-0.009f64*h,q.y+0.045f64*h),
        g.clamp(p.z,q.z-0.001f64*h,q.z+0.064f64*h));
}
fn chest(q:solver.Batch)->List<r.Point> {return q.positions.map_indexed(fn(i)=>fn(p)=>torso(i,p));}
fn direction()->r.Point {return r.point(0.9135454576426009f64,0f64,-0.40673664307580015f64);}
fn draft(t:f64,turn:f64)->solver.Drive {
    let v=xp.gust(direction(),0.81f64,0.79f64,0.58f64,0.87f64,-1.75f64,1.8f64,-19.624f64,t);
    let a=g.sin(0.02f64);
    let b=g.cos(0.02f64);
    let air=r.point(1.044f64*(v.x*b-v.z*a)-1.42f64*turn,v.y*1.044f64,1.044f64*(v.z*b+v.x*a)+0.81f64*turn);
    return solver.Drive{..solver.idle(),pins:[knit(0),knit(1),knit(2)],wind:[solver.steady(air)]};
}
fn flapping(s:solver.Simulation,t:f64,d:solver.Drive)->solver.Simulation {
    let result=solver.stepWith(s,1f64/60f64,t,4,fn(m,time)=>d,fn(row)=>chest(row));
    return result.fold(fn(q)=>q,fn(e)=>s);
}
fn turned(s:solver.Simulation,j:f64)->solver.Simulation {
    let t=1f64+j/60f64;
    return flapping(s,t,draft(t,0.4f64-0.08f64*j));
}
fn test_scarf_at_a_turn_stays_on_the_chest()->Bool {
    let one=turned(scarf(),0f64);
    let q=turned(turned(turned(one,1f64),2f64),3f64);
    let x=q.motion.positions;
    return one.motion.positions.at_or(10,r.zero())==r.point(0.48325762152671814f64,2.2286489009857178f64,0.8153092861175537f64) &&
        x.at_or(0,r.zero())==xp.stored(knit(0)) &&
        x.at_or(3,r.zero())==r.point(0.2876987159252167f64,2.5127835273742676f64,0.801421582698822f64) &&
        x.at_or(10,r.zero())==r.point(0.48327311873435974f64,2.2284679412841797f64,0.8137595057487488f64) &&
        x.at_or(20,r.zero())==r.point(0.6787608861923218f64,1.802128791809082f64,0.7990584373474121f64);
}

// SlateWashing.fit uses a five-substep sheet. Move both pegs, then
// release by handing the exact solver state to a free panel.
fn linen()->cloth.Sheet {
    let spec=cloth.Spec{..cloth.defaults(),nu:9,nv:11,at:r.point(-0.06f64,0.83f64,0.17f64),
        u:r.point(0.696f64,0f64,0f64),v:r.point(0f64,-0.84f64,0.01f64),density:0.42f64,air:0.91f64,
        stretch:0.0000003f64,shear:0.000005f64,bend:0.0036f64};
    return cloth.cloth(spec,[1,7],[]);
}
fn line(panel:cloth.Sheet)->solver.Simulation {
    return solver.sim(panel.net,solver.Options{..solver.defaults(),damp:3.9f64,substeps:5,fixed:true,substepPins:true});
}
fn pegs(s:solver.Simulation,t:f64)->solver.Drive {
    let change=r.point(0.005f64*t,0.001f64*t,0f64);
    let pins=s.net.pins.map(fn(q)=>r.add(q.at,change));
    let air=solver.Wind{base:direction(),gust:true,strength:0.92f64,turn:0.82f64,freq:0.43f64,scale:0.84f64};
    return solver.Drive{..solver.idle(),pins:pins,wind:[air]};
}
fn lift(s:solver.Simulation)->solver.Simulation {
    let result=solver.stepWith(s,1f64/120f64,2.31f64,5,fn(q,t)=>pegs(s,t),fn(b)=>b.positions);
    return result.fold(fn(q)=>q,fn(e)=>s);
}
fn loose(s:solver.Simulation,m:solver.Motion)->solver.Simulation {
    let next=solver.restoreMotion(s,m).fold(fn(q)=>q,fn(e)=>s);
    return solver.step(next,1f64/120f64,2.31f64+1f64/120f64,pegs(s,0f64));
}
fn test_moving_pegs_and_a_free_sheet_keep_the_same_motion()->Bool {
    let sheet=linen();
    let held=lift(line(sheet)).motion;
    let free=loose(line(cloth.proxy(sheet,[])),held).motion;
    return length(held.positions)==99 && length(held.broken)==496 &&
        held.positions.at_or(1,r.zero())==r.point(0.0385500006377697f64,0.8323100209236145f64,0.17000000178813934f64) &&
        held.velocities.at_or(48,r.zero())==r.point(0.6273776292800903f64,0.20248889923095703f64,-0.010326504707336426f64) &&
        held.positions.at_or(98,r.zero())==r.point(0.6355522274971008f64,-0.011267698369920254f64,0.1800055056810379f64) &&
        free.positions.at_or(1,r.zero())==r.point(0.03970862925052643f64,0.8361185789108276f64,0.16992835700511932f64) &&
        free.velocities.at_or(7,r.zero())==r.point(0.7177591323852539f64,-0.35036802291870117f64,0.001278519630432129f64) &&
        free.positions.at_or(98,r.zero())==r.point(0.6342928409576416f64,-0.016798416152596474f64,0.18004590272903442f64);
}

fn test_fixed_binding_rejects_live_tears_but_accepts_review_proxy()->Bool {
    let panel=swatch();
    let paint=cloth.binding(panel,2,fn(u,v)=>[1,2,3]);
    let proxy=cloth.proxy(panel,[]);
    return cloth.splatBinding(panel,paint).fold(fn(v)=>false,fn(e)=>true) &&
        cloth.splatBinding(proxy,paint).fold(fn(v)=>v.nu==3 && v.nv==2 && length(v.paint.dabs)==8,fn(e)=>false);
}
