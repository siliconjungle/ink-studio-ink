module Studio.FacingColorsTest;
import "../src/facing_colors.ink" as f;
import "../src/rig.ink" as r;
import "../src/splats_frames.ink" as frames;
fn test_direction()->Bool {
    let settings=f.layer([None,Some(f.rgb(0x060911)),Some(f.rgb(0xf6dc91)),None]);
    let d=f.Layer{..settings,front:r.point(3f64,0f64,4f64),blendAngle:15f64};
    return f.prepareDirection([d]).fold(fn(p)=>p.front==r.identity().z &&
        f.shadeDirection(p,r.zero(),r.identity().y)==r.zero() &&
        f.shadeDirection(p,r.zero(),r.identity().x)==f.rgb(0x060911),fn(e)=>false);
}

fn profile()->Result<f.Profile,String> {
    let d=f.prepareDirection([f.layer([None,Some(f.rgb(0x060911)),Some(f.rgb(0xf6dc91)),None])])?;
    let bands=f.prepareFacing(false,[f.Band{maxAngle:60f64,color:Some(f.rgb(0x40546a)),steps:0f64},
        f.Band{maxAngle:90f64,color:None,steps:0f64}],[],[],false)?;
    return Ok(f.Profile{facing:bands,direction:d});
}
fn binding(p:f.Profile)->Option<f.Binding> {
    let a=f.Point{surface:1,bone:7,pixel:false,normal:r.identity().y};
    return f.table([p,p,f.none()],[a,f.Point{..a,pixel:true,surface:2},f.Point{..a,bone:8},f.Point{..a,surface:0}]);
}
fn layout(t:f.Binding)->Bool {
    let d=t.data;
    return t.count==4 && t.rows==1 && t.height==4 && length(d)==8192 &&
        t.posed==[f.Posed{index:0,base:0,slot:Some(1)},f.Posed{index:1,base:0,slot:Some(1)},f.Posed{index:2,base:0,slot:Some(2)}] &&
        d.at_or(1,0.0)==1.0 && d.at_or(3,0.0)==2.0 && d.at_or(7,0.0)== -2.0 &&
        d.at_or(15,1.0)==0.0 && d.at_or(2048,0.0)==2.0 && d.at_or(2051,0.0)==1.0 &&
        d.at_or(2052,0.0)==0.250980406999588 && d.at_or(2053,0.0)==0.3294117748737335 &&
        d.at_or(2054,0.0)==0.4156862795352936 && d.at_or(2055,0.0)==0.5 && d.at_or(2058,0.0)== -1.0 && d.at_or(2340,0.0)==1.0 &&
        d.at_or(2351,1.0)==0.0 && d.at_or(2355,0.0)==1.0 && d.at_or(2359,0.0)==1.0;
}
fn test_table_layout()->Bool {
    return profile().fold(fn(p)=>binding(p).fold(fn(t)=>layout(t),fn(e)=>false),fn(e)=>false);
}
fn moving(t:f.Binding)->Bool {
    let rot=r.Matrix{x:r.identity().z,y:r.identity().y,z:r.point(-1f64,0f64,0f64)};
    let frame=f.Frame{normal:Some(r.identity().x),covector:rot};
    let a=f.Sample{..f.rest(),frame:Some(frame),normal:r.identity().y};
    let updates=f.pose(t,[a,f.Sample{..a,pixel:true},f.Sample{..a,kind:29}]);
    let blank=f.Write{offset:0,xyz:r.zero(),w:0f64};
    let x=updates.at_or(1,blank);
    let z=updates.at_or(2,blank);
    let skip=updates.at_or(4,blank);
    return length(updates)==5 && updates.at_or(0,blank).w==3f64 && x.offset==4388 &&
        x.xyz==r.point(0f64,0f64,-1f64) && z.offset==4392 && z.xyz==r.identity().x &&
        updates.at_or(3,blank).w== -3f64 && skip.xyz==r.identity().y && skip.w==2f64;
}
fn test_pose_once_per_bone()->Bool {
    return profile().fold(fn(p)=>binding(p).fold(fn(t)=>moving(t),fn(e)=>false),fn(e)=>false);
}
fn test_inherited_shift_and_zero_area()->Bool {
    let a=f.Band{maxAngle:90f64,color:None,steps:1f64};
    let ramp=[f.rgb(0x060911),f.rgb(0x111722),f.rgb(0x1b232e)];
    let base=f.rgb(0x060911);
    return f.prepareFacing(true,[a],[],ramp,false).fold(fn(p)=>
        f.shade(p,base,r.identity().x,r.identity().y)==f.rgb(0x111722) &&
        f.shade(p,base,r.zero(),r.identity().y)==base,fn(e)=>false);
}
fn test_role_binding()->Bool {
    let role=f.Role{name:"ink",slots:[0,1,2,3]};
    return f.roleColor([0x060911,0x111722,0x1b232e,0x253443],[role],"ink","midtone",-1f64)
        .fold(fn(v)=>v==f.rgb(0x111722),fn(e)=>false);
}

fn near(x:f64,y:f64)->Bool {return x-y<1e-12f64 && y-x<1e-12f64;}
fn test_signed_transition()->Bool {
    let settings=f.layer([None,Some(f.rgb(0x060911)),Some(f.rgb(0xf6dc91)),None]);
    let layer=f.Layer{..settings,front:r.point(3f64,0f64,4f64),blendAngle:15f64,strength:0.72f64};
    return f.prepareDirection([layer]).fold(fn(d)=>matches(d),fn(e)=>false);
}
fn matches(d:f.Direction)->Bool {
    let a=f.shadeDirection(d,f.rgb(0x40546a),r.point(1f64,0f64,0.8f64));
    let b=f.shadeDirection(d,f.rgb(0x40546a),r.point(1f64,0f64,-1f64));
    return near(a.x,0.22401173575458175f64) && near(a.y,0.2379135856580927f64) &&
        near(a.z,0.23735004991878347f64) && near(b.x,0.16909803921568628f64) &&
        near(b.y,0.2235294117647059f64) && near(b.z,0.29003921568627455f64);
}
fn test_reject_invalid_material()->Bool {
    let a=f.layer([None,None,None,Some(r.zero())]);
    let b=f.Band{maxAngle:70f64,color:None,steps:0f64};
    return f.prepareDirection([a,a]).fold(fn(d)=>false,fn(e)=>true) &&
        f.prepareDirection([f.Layer{..a,right:a.front}]).fold(fn(d)=>false,fn(e)=>true) &&
        f.prepareFacing(false,[b],[],[],false).fold(fn(d)=>false,fn(e)=>true);
}
fn test_null_and_unbound()->Bool {
    return f.table([f.none()],[])==None &&
        f.prepareDirection([]).fold(fn(d)=>d.strength==0f64,fn(e)=>false);
}

// FacingColors.pose: two IDs on one part share a direction block.
// The third ID uses GPU skinning, so keep its authored surface normal.
fn packed(t:f.Binding)->Bool {
    let data:Buffer<f32>=buffer_fill(64,0.0);
    let zeros:Buffer<f32>=buffer_fill(84,0.0);
    let rig=zeros.freeze().concat([0.0,0.0,1.0,0.0,1.0,0.0,-1.0,0.0,0.0,0.0,0.0,0.0]);
    let w=frames.World{..frames.world(data.set(43,29.0).freeze()),rig:rig,bid:[7,7,8,0],
        pix:[0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,1.0,0.0,0.0,0.0,0.0,1.0,0.0,0.0],
        surfaceData:[1.0,0.0,0.0,1.0,0.0,0.0,0.0,0.0,2.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
            1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0]};
    let writes=f.poseWorld(t,w);
    let live=f.poseTable(t,w);
    let unbound=f.poseTable(live.binding,frames.World{..w,rig:[]});
    let blank=f.Write{offset:0,xyz:r.zero(),w:0f64};
    return live.changed && unbound.changed && live.binding.data.take(8)==[1.0,0.0,0.0,3.0,1.0,0.0,0.0,-3.0] &&
        unbound.binding.data.take(8)==[0.0,0.0,1.0,2.0,0.0,1.0,0.0,-2.0] &&
        length(writes)==5 && writes.at_or(0,blank).xyz==r.identity().x &&
        writes.at_or(1,blank).xyz==r.point(0f64,0f64,-1f64) && writes.at_or(2,blank).xyz==r.identity().x &&
        writes.at_or(3,blank).xyz==r.identity().x && writes.at_or(3,blank).w== -3f64 &&
        writes.at_or(4,blank).xyz==r.identity().y && writes.at_or(4,blank).w==2f64;
}
fn test_packed_facing()->Bool {
    return profile().fold(fn(p)=>binding(p).fold(fn(t)=>packed(t),fn(e)=>false),fn(e)=>false);
}

// Captured pose/restore sequence from FacingColors.pose, studio
// ee23e527e767bd90a47edc8a817c6774dbfd7a83. The first two splats share
// a profile and bone. Kind 29 (low nibble 13) stays shader-owned.
fn restored(t:f.Binding)->Bool {
    let rot=r.Matrix{x:r.identity().z,y:r.identity().y,z:r.point(-1f64,0f64,0f64)};
    let frame=f.Frame{normal:Some(r.identity().x),covector:rot};
    let a=f.Sample{..f.rest(),frame:Some(frame),normal:r.identity().y};
    let b=f.Sample{..a,normal:r.identity().z,pixel:true};
    let gpu=f.Sample{..a,kind:29,normal:r.identity().x};
    let moved=f.commitPose(t,f.pose(t,[a,b,gpu]));
    let freed=f.commitPose(moved.binding,f.pose(moved.binding,[f.Sample{..a,free:true},f.Sample{..b,free:true},gpu]));
    let axes=moved.binding.data.drop(4388).take(8);
    return moved.changed && freed.changed && !f.commitPose(t,[]).changed &&
        moved.binding.data.take(12)==[1.0,0.0,0.0,3.0,1.0,0.0,0.0,-3.0,1.0,0.0,0.0,2.0] &&
        freed.binding.data.take(12)==[0.0,1.0,0.0,2.0,0.0,0.0,1.0,-2.0,1.0,0.0,0.0,2.0] &&
        axes==[0.0,0.0,-1.0,0.0,1.0,0.0,0.0,1.0] && freed.binding.data.drop(4388).take(8)==axes;
}
fn test_pose_releases_axes()->Bool {
    return profile().fold(fn(p)=>binding(p).fold(fn(t)=>restored(t),fn(e)=>false),fn(e)=>false);
}
fn lens()->f.Lens {
    return f.Lens{view:r.identity(),ortho:true,width:320f64,height:180f64,focal:90f64,disabled:0};
}
fn samePoint(a:r.Point,b:r.Point)->Bool {return f.norm(r.sub(a,b))<1e-6f64;}
fn pattern(t:f.Binding)->Bool {
    let dark=f.rgb(0x181818);
    let yellow=f.rgb(0xf6dc91);
    let p=f.Fragment{x:10f64,y:17f64,scale:2f64,patternOwner:true,color:dark,fog:r.zero(),amount:0.25f64};
    let image=frames.world([]);
    let id=r.identity();
    return samePoint(f.facingFragment(t,0,id,lens(),p),r.scale(yellow,0.75f64)) &&
        f.facingFragment(t,1,id,lens(),p)==dark && f.facingFragment(t,7,id,lens(),p)==dark &&
        f.facingFragment(t,0,id,lens(),f.Fragment{..p,amount:0.999f64})==dark &&
        f.facingIndexed(t,0,image,0f64,lens(),0f64,0f64,dark)==dark &&
        samePoint(f.facingIndexed(t,1,image,0f64,lens(),0f64,0f64,dark),yellow) &&
        f.facingIndexed(t,1,image,0f64,f.Lens{..lens(),disabled:3},0f64,0f64,dark)==dark;
}
fn test_pattern_ownership_and_fog()->Bool {
    return profile().fold(fn(p)=>binding(p).fold(fn(t)=>pattern(t),fn(e)=>false),fn(e)=>false);
}
fn test_explicit_output_survives_null_band()->Bool {
    let saved=f.rgb(0xabcdef);
    let axes=r.identity();
    return profile().fold(fn(p)=>f.shadeInto(p.facing,r.zero(),axes.z,axes.x,saved)==saved &&
        f.shadeInto(p.facing,r.zero(),axes.z,axes.z,saved)==f.rgb(0x40546a),fn(e)=>false);
}
fn test_indexed_orbit_and_bone()->Bool {
    let rows:Buffer<f32>=buffer_fill(32,0.0);
    let code=rows.set(11,5.0).set(13,2.0).set(27,12.0).freeze();
    let world=frames.World{..frames.world(code),bones:[2.0,0.0,0.0,0.0,1.0,0.0,0.0,0.0,0.5,5.0,7.0,9.0]};
    let orbit=f.indexedPose(world,0,r.pi()/4f64);
    let bone=f.indexedPose(world,1,0f64);
    return samePoint(r.apply(orbit,r.identity().z),r.identity().x) &&
        f.viewTransform(r.identity(),bone)==r.diagonal(0.5f64,1f64,2f64) &&
        f.viewTransform(orbit,r.diagonal(1f64,0f64,1f64))==orbit;
}
fn shiftedRow(facing:f.Facing)->Bool {
    let point=f.Point{surface:1,normal:r.identity().z,bone:0,pixel:false};
    let profileRow=f.Profile{..f.none(),facing:facing};
    let initial=f.table([profileRow],[point]);
    let input=f.Fragment{x:0f64,y:0f64,scale:1f64,patternOwner:false,color:f.rgb(0x445566),fog:r.zero(),amount:0f64};
    return initial.fold(fn(b)=>!f.poseTable(b,frames.world([])).changed &&
        samePoint(f.facingFragment(b,0,r.identity(),lens(),input),f.rgb(0xaabbcc)),fn(e)=>false);
}
fn test_packed_shift_clamps_to_last_swatch()->Bool {
    let band=f.Band{maxAngle:90f64,color:None,steps:2f64};
    let ramp=[f.rgb(0x112233),f.rgb(0x445566),f.rgb(0xaabbcc)];
    return f.prepareFacing(true,[band],[],ramp,false).fold(fn(face)=>shiftedRow(face),fn(e)=>false);
}
