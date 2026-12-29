module Studio.WorldDurabilityTest;
import "../src/world_durability.ink" as d;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83 pu46-world-durability.js.
// Call checkStructure({sections:2}) and beam with the centre load sequence
// [1,1,-1,1], dt=.5 and the material below. Pass each returned bend forward.
fn law()->d.Material {
    return d.Material{fatigue:Some(d.Fatigue{endurance:2f64,life:4f64,exponent:2f64}),
        plastic:Some(d.Plastic{threshold:3f64,creep:0.5f64,limit:1f64})};
}
fn body()->d.Body {
    return d.Body{position:r.point(1f64,2f64,3f64),rotation:r.identity(),half:r.point(2f64,0.5f64,0.5f64),
        bend:None,velocity:r.zero(),angular:r.zero()};
}
fn spec()->d.Structure {return d.Structure{..d.structure(),sections:2};}
fn test_structure_defaults_and_limits()->Bool {
    let bad=d.Plastic{threshold:0f64,creep:0.1f64,limit:1f64};
    return d.structure().axis==0 && d.structure().sections==8 && d.checkStructure(spec())==Ok(spec()) &&
        d.checkStructure(d.Structure{..spec(),sections:13})==Err("Invalid beam structure") &&
        d.checkStructure(d.Structure{..spec(),plastic:Some(bad)})==Err("Invalid structural material plastic");
}
fn push(row:d.Beam,bend:Option<d.Bend>,force:f64)->d.Response {
    let b=d.Body{..body(),bend:bend};
    return d.beam(row,b,spec(),law(),[d.Load{point:b.position,force:r.point(0f64,force,0f64)}],0.5f64);
}
fn center(q:d.Response)->d.Cell {return q.next.cells.at_or(1,d.fresh());}
fn test_repeated_load_yields_without_fictitious_cycles()->Bool {
    let a=push(d.beamInitial(spec()),None,1f64);
    let b=push(a.next,a.bend,1f64);
    let c=push(b.next,b.bend,-1f64);
    let last=push(c.next,c.bend,1f64);
    let frame=d.Body{..body(),bend:a.bend};
    return a.hot==1 && a.next.yielded && center(a).stress.y==6f64 && center(a).curvature.y== -0.25f64 &&
        d.physicalAt(frame,0,0.5f64)==r.point(1f64,2.0625f64,3f64) &&
        center(b).channels==center(a).channels && center(b).curvature.y== -0.5f64 &&
        d.damage(center(c))==0.28125f64 && !c.next.failed && d.damage(center(last))==1f64 && last.next.failed;
}
fn test_save_validation()->Bool {
    let a=push(d.beamInitial(spec()),None,1f64);
    let bad=d.Cell{..center(a),curvature:r.identity().x};
    let b=d.Beam{..a.next,cells:[bad,center(a),center(a)]};
    let curve=d.Bend{axis:0,offsets:[r.zero(),r.identity().y,r.zero()]};
    return d.beamValidate(a.next,spec())==Ok(a.next) && d.beamValidate(b,spec())==Err("Invalid saved beam fatigue") &&
        d.beamValidate(d.Beam{..b,cells:[]},spec())==Err("Invalid saved beam fatigue") &&
        d.validateBend(curve)==Ok(curve) && d.validateBend(d.Bend{..curve,axis:1})==Err("Invalid saved permanent bend");
}
fn test_fragment_keeps_rotation_induced_velocity()->Bool {
    let offset=r.point(0f64,0.5f64,0f64);
    let parent=d.Body{..body(),bend:Some(d.Bend{axis:0,offsets:[r.zero(),offset,r.zero()]})};
    let child=d.Body{..body(),half:r.point(1f64,0.5f64,0.5f64),velocity:r.point(1f64,1f64,1f64),angular:r.point(0f64,0f64,2f64)};
    let split=d.fragment(parent,child,0,r.identity().x);
    let point=r.point(-1f64,0f64,0f64);
    let bent=d.bendPoint(parent,point);
    return bent.y==0.25f64 && d.unbendPoint(parent,bent)==point &&
        d.unbendNormal(parent,point,Some(r.identity().y))==Some(r.point(0.25f64,1f64,0f64)) &&
        split.position==r.point(1f64,2.25f64,3f64) && split.velocity==r.point(0.5f64,1f64,1f64) &&
        split.bend==Some(d.Bend{axis:0,offsets:[r.point(0f64,0.25f64,0f64),r.zero(),r.point(0f64,-0.25f64,0f64)]}) &&
        d.fragment(parent,child,1,r.identity().x)==child;
}
fn test_joint_reversal_and_backlash()->Bool {
    let w=d.Wear{..d.wear(),sectionModulus:2f64,travelRate:0.1f64,maxPlay:0.4f64};
    let first=d.joint(d.jointInitial(0f64),w,law(),0f64,1f64,12f64);
    let held=d.joint(first,w,law(),1f64,1f64,12f64);
    let flip=d.joint(held,w,law(),1f64,-1f64,12f64);
    let end=d.joint(flip,w,law(),-1f64,1f64,12f64);
    return d.checkWear(w)==Ok(w) && d.checkWear(d.Wear{..w,sectionModulus:0f64})==Err("Invalid joint wear settings") &&
        m.abs(first.actual-0.94f64)<1e-12f64 && held==first && flip.stress== -6f64 && flip.actual== -0.8f64 &&
        flip.track.damage==0.28125f64 && end.failed && end.play==0.4f64 && end.actual==0.8f64 &&
        d.jointValidate(end)==Ok(end) && d.jointValidate(d.Joint{..end,wear:1.1f64})==Err("Invalid saved joint wear");
}

// Fixed-start beam on the local Y axis rotated 90 degrees around Z.
// The load falls past the tip. Clamp its lever arm before computing stress.
fn test_rotated_cantilever_caps_creep_and_uses_the_fixed_end()->Bool {
    // KIT.M.app and r.apply store rows. Local +Y points towards world -X.
    let rotation=r.axes(r.point(0f64,-1f64,0f64),r.identity().x,r.identity().z);
    let frame=d.Body{..body(),half:r.point(0.5f64,2f64,0.5f64),rotation:rotation};
    let plastic=d.Plastic{threshold:1f64,creep:1f64,limit:0.25f64};
    let s=d.Structure{..spec(),axis:1,bearings:"fixed-start",plastic:Some(plastic)};
    let load=d.Load{point:r.point(-8f64,2f64,3f64),force:r.identity().y};
    let result=d.beam(d.beamInitial(s),frame,s,law(),[load],0.5f64);
    let bent=d.Body{..frame,bend:result.bend};
    // With the opposite rotation, the same load lies beyond the fixed
    // end. The original clamps its lever arm to zero at all stations.
    let opposite=d.Body{..frame,rotation:r.transpose(rotation)};
    let unloaded=d.beam(d.beamInitial(s),opposite,s,law(),[load],0.5f64);
    return unloaded.bend==None && d.physicalAt(opposite,1,1f64)==r.point(3f64,2f64,3f64) &&
        unloaded.next.cells.map(fn(cell)=>cell.stress.x)==[0f64,0f64,0f64] &&
        result.hot==0 && result.next.cells.map(fn(cell)=>cell.stress.x)==[24f64,12f64,0f64] &&
        result.next.cells.map(fn(cell)=>cell.curvature.x)==[0.25f64,0.25f64,0f64] &&
        d.physicalAt(bent,1,1f64)==r.point(-1f64,2.4375f64,3f64);
}
