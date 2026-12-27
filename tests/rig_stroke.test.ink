module Studio.RigStrokeTests;
import "../src/rig_stroke.ink" as stroke;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;

fn test_pectoral_retains_subharmonic_after_a_full_body_stroke()->Bool {
    let a=137.42f64*r.tau();
    let b=stroke.wrap(a,25);
    return b<25f64*r.tau() && m.abs(r.sin(a)-r.sin(b))<1e-9f64 &&
        m.abs(r.sin(0.68f64*a+1f64)-r.sin(0.68f64*b+1f64))<1e-9f64 &&
        stroke.wrap(-0.5f64*r.tau(),1)==r.pi() && stroke.wrap(a,0)==a;
}
fn test_round_to_nearest_spine_parent_before_local_hinge()->Bool {
    let a=r.Transform{axes:r.identity(),offset:r.zero()};
    let b=r.Transform{axes:r.rotate_y(r.pi()/2f64),offset:r.point(2f64,1f64,0f64)};
    let p=r.point(1f64,0f64,0f64);
    let fin=stroke.hinge([a,b],0.5f64,p,r.point(0f64,0f64,r.pi()/2f64));
    return m.dist(r.place(fin,p),r.point(2f64,1f64,-1f64))<1e-9f64 &&
        m.dist(r.place(fin,r.scale(p,2f64)),r.point(2f64,2f64,-1f64))<1e-9f64 &&
        stroke.nearest([a,b],0.499f64).offset.x==0f64 &&
        stroke.nearest([a,b],2f64).offset.x==2f64 && stroke.nearest([],0f64).axes.x.x==1f64;
}
fn test_oblique_lid_compresses_before_the_look_rotation()->Bool {
    let pin=r.point(-0.1f64,-0.151f64,0.163f64);
    let axes=r.rotate_z(r.pi()/4f64);
    let eye=stroke.orientedScale(pin,axes,r.point(1f64,0f64,1f64),r.point(0f64,r.pi()/2f64,0f64));
    let p=r.add(pin,r.point(0f64,1f64,0f64));
    return m.dist(r.place(eye,pin),pin)<1e-9f64 &&
        m.dist(r.place(eye,p),r.add(pin,r.point(0f64,0.5f64,-0.5f64)))<1e-9f64;
}
fn test_lateral_bend_carries_the_tail_axis_and_scale()->Bool {
    let root=r.Transform{axes:r.identity(),offset:r.point(0f64,3f64,0f64)};
    let line=[r.point(0.6f64,0f64,0.8f64),r.zero(),r.point(-0.6f64,0f64,-0.8f64)];
    let back=stroke.backbone(root,0f64,1f64,2f64,line,[]);
    let tail=stroke.sizedHinge(back,1f64,r.point(0f64,0f64,-1f64),r.zero(),r.point(1f64,1f64,1.5f64));
    return length(back)==3 && length(stroke.backbone(root,0f64,1f64,2f64,[],[]))==0 &&
        m.dist(r.place(tail,r.point(0f64,0f64,-2f64)),r.point(-1.5f64,3f64,-2f64))<1e-8f64;
}
fn test_unreachable_toe_keeps_its_guide_and_ground_position()->Bool {
    let hip=r.point(0f64,3f64,0f64);
    let bend=stroke.fixedKnee(hip,r.zero(),r.point(1f64,2f64,0f64),1f64,1f64);
    let tip=r.point(0f64,-1f64,0f64);
    let z=r.point(0f64,0f64,1f64);
    let shin=stroke.guidedLink(r.zero(),tip,bend,r.zero(),z);
    return bend.x>0f64 && m.abs(m.dist(hip,bend)-1f64)<1e-9f64 &&
        m.dist(r.place(shin,tip),r.zero())<1e-9f64 && m.dist(r.place(shin,r.add(tip,z)),z)<1e-9f64;
}
fn test_mirrored_flippers_level_without_moving_the_shoulder()->Bool {
    let a=r.point(0.2f64,0.3f64,0f64);
    let b=r.point(-0.8f64,1.3f64,0f64);
    let tilt=stroke.dihedral(a,b);
    let q=stroke.feather(a,b,-1f64,1f64,tilt,0f64,0f64,0f64);
    let pinned=stroke.feather(a,a,-1f64,0f64,tilt,1f64,1f64,0f64);
    return m.dist(q,r.point(0.2f64-sqrt(2f64),0.3f64,0f64))<1e-9f64 && m.dist(pinned,a)<1e-9f64;
}
fn test_planted_foot_keeps_world_target_during_parent_lift()->Bool {
    let chest=r.Transform{axes:r.identity(),offset:r.point(0f64,0.3f64,0f64)};
    let toe=r.point(1f64,0f64,0f64);
    let goal=r.point(0.75f64,0f64,0.15f64);
    let limb=stroke.planted(chest,r.zero(),r.point(0.5f64,0.25f64,0f64),toe,
        goal,r.point(0f64,0f64,2f64),r.point(0f64,1f64,0f64),r.point(0f64,0.32f64,0f64));
    return m.dist(r.place(limb.at_or(1,chest),toe),goal)<1e-9f64 &&
        m.dist(r.place(limb.at_or(2,chest),toe),goal)<1e-9f64;
}

fn test_articulated_carries_stretch_but_resets_orientation()->Bool {
    let parent=r.Transform{axes:r.rotate_z(r.pi()/2f64),offset:r.point(3f64,4f64,0f64)};
    let a=r.point(1f64,0f64,0f64);
    let b=r.point(2f64,0f64,0f64);
    let c=r.point(3f64,0f64,0f64);
    let turn=r.multiply(r.rotate_z(r.pi()/2f64),r.diagonal(2f64,1f64,1f64));
    let chain=stroke.articulated(parent,[a,b,c],[turn,r.identity(),turn]);
    let tip=r.place(chain.at_or(2,parent),c);
    return length(chain)==3 && r.magnitude(r.sub(tip,r.point(1f64,6f64,0f64)))<1e-8f64 &&
        r.magnitude(r.sub(tip,r.place(chain.at_or(1,parent),c)))<1e-8f64 &&
        length(stroke.articulated(parent,[a],[]))==0;
}

fn test_floor_chain_keeps_length_as_it_fans_out()->Bool {
    let a=r.point(0f64,1f64,0f64);
    let b=r.point(0f64,-2f64,0f64);
    let c=r.point(0f64,-4f64,0f64);
    let radial=r.point(1f64,0f64,0f64);
    let path=stroke.floorChain([a,b,c],radial,0f64,1f64,1f64);
    return length(path)==3 && r.magnitude(path.at_or(1,a))<1e-9f64 &&
        r.magnitude(r.sub(path.at_or(2,a),radial))<1e-9f64 &&
        length(stroke.floorChain([],radial,0f64,1f64,1f64))==0;
}
