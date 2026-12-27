module Studio.ContactTests;
import "../src/render_contact_grid.ink" as grid;
import "../src/rig.ink" as rig;

// Recorded from Ink Studio ee23e527, rendering/contact-grid.js.
// Includes negative coordinates, overlap, inactive slots and a zero axis.
fn sample()->grid.Grid {
    let main=grid.Body{x:-2.5f64,y:3f64,z:0.25f64,radius:0.25f64,strength:0.9f64,pressure:0.125f64};
    let extra=grid.Body{x:1f64,y:2f64,z:0.4f64,radius:2f64,strength:0.25f64,pressure:0f64};
    let a=grid.pin(1.125f64,0.75f64,-2f64,3f64,4f64,2f64,1f64,-0.4f64);
    let b=grid.pin(-4f64,0.5f64,-2f64,0f64,0f64,1f64,0.3f64,0.15f64);
    return grid.finish([main,extra,grid.empty()],a.concat(b),1,0f64);
}
fn test_original_uniform_rows()->Bool {
    let g=sample();
    let head=[0.9,4098.0,4099.0,1.0,0.25,4098.0,2.0,0.0];
    let tail=[0.125,0.0,0.0,0.0,0.0,8192.0,4096.0,0.0,0.0,8193.0,12288.0,0.0,0.0,4098.0,12291.0,0.0];
    return g.valid && g.cells==head.concat(buffer_fill(40,0.0).freeze()).concat(tail);
}
fn test_negative_strips_and_wrap()->Bool {
    let g=sample();
    return grid.mask(g,-6f64,-2f64)==8192 && grid.mask(g,-4f64,-2f64)==8193 && grid.mask(g,0f64,0f64)==4098 &&
        grid.mask(g,32f64,-32f64)==4098 && grid.mask(g,8f64,0f64)==0;
}
fn test_tangent_and_fallback()->Bool {
    let a=grid.pin(0f64,0f64,0f64,3f64,4f64,2f64,1f64,-0.4f64).at_or(0,grid.zero());
    let b=grid.pin(0f64,0f64,0f64,0f64,0f64,1f64,0.3f64,0.15f64).at_or(0,grid.zero());
    return f32_from_f64(a.ux)==0.3 && f32_from_f64(a.uz)==0.4 && f32_from_f64(a.vx)== -0.8 &&
        f32_from_f64(a.vz)==0.6 && b.ux==0f64 && b.uz==1f64 && f32_from_f64(b.vx)== -3.3333333;
}
fn test_bad_counts_and_axes()->Bool {
    return !grid.finish([],[],1,0f64).valid && !grid.finish(buffer_fill(13,grid.empty()).freeze(),[],0,0f64).valid &&
        length(grid.pin(0f64,0f64,0f64,1f64,0f64,0f64,1f64,1f64))==0 &&
        length(grid.pin(0f64,0f64,0f64,1f64,0f64,1f64,1f64,0.003f64))==0;
}
fn test_full_width_and_reserved_profile()->Bool {
    let p=grid.pin(0f64,0f64,0f64,1f64,0f64,0.1f64,0.1f64,-1.1f64);
    let a=grid.finish([],p,0,16f64);
    let b=grid.finish([],p,0,0f64);
    return grid.mask(a,12f64,-14f64)==4096 && grid.mask(b,12f64,-14f64)==0;
}

// Float32Array assignment underflows before finish can stamp the body
// or copy its pressure. The other seat must remain in its original slot.
fn test_fully_faded_player_does_not_press_the_floor()->Bool {
    let faded=grid.Body{x:0f64,y:0f64,z:0f64,radius:0.539f64,strength:1e-50f64,pressure:1f64};
    let active=grid.Body{..faded,strength:0.535f64};
    let g=grid.finish([faded,active],[],2,0f64);
    return g.valid && grid.mask(g,0f64,0f64)==2 && g.cells.at_or(3,1.0)==0.0 &&
        g.cells.at_or(48,1.0)==0.0 && g.cells.at_or(52,0.0)==1.0;
}

// SlateContactShadows.traveller with one planted boot and a nearby
// orchard root. The two detail bits share strip zero with the body.
fn test_boot_and_orchard_root_from_original_grid()->Bool {
    let body=grid.Body{x:0f64,y:0f64,z:0f64,radius:0.539f64,strength:0.535f64,pressure:1f64};
    let foot=grid.pin(0f64,0f64,0.32f64*0.41f64,0f64,0.32f64,0.224f64,0.147f64,0.557f64);
    let r=0.12f64+0.506f64*1.82f64;
    let tree=grid.pin(1.6f64,0f64,0.15f64,0f64,1f64,r,r,0.39f64);
    let g=grid.finish([body],foot.concat(tree),1,0f64);
    let tip=foot.at_or(0,grid.zero());
    return g.cells.take(8)==[0.535,12289.0,12289.0,1.0,0.0,8192.0,0.0,0.0] &&
        g.cells.at_or(48,0.0)==1.0 && tip.uz==4.464285850524902f64 && tip.vx== -6.80272102355957f64 &&
        tree.at_or(0,grid.zero()).uz==0.9606886506080627f64;
}

fn contacts()->grid.Contacts {
    let a=grid.Body{x:1f64,y:2f64,z:3f64,radius:0.6f64,strength:0.8f64,pressure:0.75f64};
    let c=grid.setBody(grid.setBody(grid.create(),0,a),1,grid.Body{..a,radius:1.4f64,strength:0.4f64});
    let d=grid.setPin(c,1,1f64,2f64,3f64,3f64,4f64,0.7f64,0.3f64,-0.35f64);
    let e=grid.setPin(d.next,0,1f64,2f64,3f64,0f64,0f64,0.22f64,0.08f64,0.24f64);
    return grid.finishSlots(e.next,2,2,1,0f64).fold(fn(v)=>v,fn(err)=>grid.create());
}
fn test_slots()->Bool {
    let c=contacts();
    let fail=grid.setPin(c,1,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64);
    return !fail.accepted && fail.next.pins==c.pins &&
        c.pins.drop(48).take(8)==[0.0,4.5454545,-12.5,0.0,0.85714287,1.1428572,-2.6666667,2.0] &&
        c.cells.take(12)==[0.8,12291.0,2.0,1.0,0.4,2.0,12291.0,0.0,0.0,0.0,2.0,0.0] &&
        grid.finishSlots(c,13,0,0,0f64).fold(fn(v)=>false,fn(err)=>err=="Contact grid capacity exceeded");
}
fn test_overlap_receiver_and_reset()->Bool {
    let c=contacts();
    let next=grid.finishSlots(c,1,0,0,0f64).fold(fn(v)=>v,fn(err)=>c);
    return grid.shade(c,rig.point(1f64,2.5f64,3f64),0.5f64)==0.6516000012993812f64 &&
        grid.shade(c,rig.point(1f64,3f64,3f64),0f64)==0f64 &&
        grid.shade(c,rig.point(33f64,2f64,3f64),0f64)==0f64 &&
        next.cells==[0.8,1.0,0.0,0.0,0.0,0.0,1.0].concat(buffer_fill(57,0.0).freeze());
}
fn sparse()->grid.Contacts {
    let p=grid.setPin(grid.create(),11,0f64,0f64,0f64,1f64,0f64,1f64,1f64,-1.5f64);
    return grid.finishSlots(p.next,0,12,0,7f64).fold(fn(v)=>v,fn(e)=>grid.create());
}
fn custom(c:grid.Contacts)->f64 {
    return grid.shadeWith(c,rig.point(4f64,1f64,1f64),0.5f64,fn(d)=>Some(d.above));
}
fn test_sparse_custom_detail()->Bool {
    let c=sparse();
    return c.cells.take(8)==[0.0,16773120.0,16773120.0,0.0,0.0,8388608.0,8388608.0,0.0] &&
        custom(c)==0.5f64 &&
        !grid.setPin(c,12,0f64,0f64,0f64,1f64,0f64,1f64,1f64,-1.5f64).accepted;
}

// Fourth player, final body and two oriented pins crossing the 32 m seam.
// Slot 15 supplies both strip masks and the fourth pressure component.
fn seam()->grid.Contacts {
    let player=grid.Body{x:-0.125f64,y:1.25f64,z:31.875f64,radius:0.625f64,strength:0.8125f64,pressure:0.625f64};
    let prop=grid.Body{..player,x:0.25f64,z:32.125f64,radius:0.1875f64,strength:0.125f64};
    let c=grid.setBody(grid.setBody(grid.create(),3,player),11,prop);
    let box=grid.setPin(c,10,player.x,player.y,player.z,3f64,4f64,0.5f64,0.25f64,-0.375f64);
    let special=grid.setPin(box.next,11,prop.x,prop.y,prop.z,1f64,0f64,0.25f64,0.25f64,-1.5f64);
    return grid.finishSlots(special.next,12,12,4,7f64).fold(fn(v)=>v,fn(e)=>grid.create());
}
fn closeShade(x:f64,y:f64)->Bool {return x-y<0.0000001f64 && y-x<0.0000001f64;}
fn seamPoint()->rig.Point {return rig.point(0.25f64,1.875f64,32.125f64);}
fn test_shader_strip_pressure_and_seam()->Bool {
    let c=seam();
    return c.cells.take(4)==[0.0,16775176.0,16775176.0,0.0] &&
        c.cells.drop(60)==[0.625,12582920.0,12584968.0,0.0] &&
        closeShade(grid.shade(c,seamPoint(),0.5f64),0.9024693105651234f64);
}
fn overrideShade(scale:f64)->f64 {
    return grid.shadeWith(seam(),seamPoint(),0.5f64,fn(d)=>if d.foot.opacity< -1f64 {Some(d.above*scale)} else {None});
}
fn test_shader_detail_override()->Bool {
    return closeShade(overrideShade(0f64),0.44004507300933005f64) &&
        closeShade(overrideShade(2f64),0.5244186470330952f64);
}

graphics {
    @group(0) @binding(0) uniform probeBodies:Array<Vec4<f32>,12>;
    @group(0) @binding(1) uniform probeCells:Array<Vec4<f32>,16>;
    @group(0) @binding(2) uniform probePins:Array<Vec4<f32>,24>;
    // With seam() uploaded, each channel measures error against shadeWith.
    @fragment @location(0)
    fn contactGridProbe()->Vec4<f32> {
        let p=Vec3<f32>(0.25,1.875,32.125);
        var values:Array<f32,12>;
        let normal=grid.contactShade(p,0.5,probeBodies,probeCells,probePins);
        let skipped=grid.contactShadeWith(p,0.5,probeBodies,probeCells,probePins,2048u,values);
        values[11u]=2.0*(p.y-0.5-probePins[11u].y);
        let replaced=grid.contactShadeWith(p,0.5,probeBodies,probeCells,probePins,2048u,values);
        let box=grid.contactProjectedPin(Vec2<f32>(0.85,-0.6),0.125,0.375,true);
        return abs(Vec4<f32>(normal,skipped,replaced,box)-Vec4<f32>(0.90246931,0.44004507,0.52441865,0.11694142));
    }
}
