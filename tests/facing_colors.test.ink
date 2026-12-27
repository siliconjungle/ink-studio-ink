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
    let blank=f.Write{offset:0,xyz:r.zero(),w:0f64};
    return length(writes)==5 && writes.at_or(0,blank).xyz==r.identity().x &&
        writes.at_or(1,blank).xyz==r.point(0f64,0f64,-1f64) && writes.at_or(2,blank).xyz==r.identity().x &&
        writes.at_or(3,blank).xyz==r.identity().x && writes.at_or(3,blank).w== -3f64 &&
        writes.at_or(4,blank).xyz==r.identity().y && writes.at_or(4,blank).w==2f64;
}
fn test_packed_facing()->Bool {
    return profile().fold(fn(p)=>binding(p).fold(fn(t)=>packed(t),fn(e)=>false),fn(e)=>false);
}
