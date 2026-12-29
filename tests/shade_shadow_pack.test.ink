module Studio.ShadeShadowPackTests;

import "../src/rig.ink" as r;
import "../src/shade_depth.ink" as depth;
import "../src/shade_shadow_pack.ink" as atlas;
import "../src/shade_lighting.ink" as lighting;
import "../src/shade_pbr.ink" as pbr;
import "../src/render_shadow_art.ink" as art;
import "shade_pbr_fixture.ink" as f;

fn grid(w:u32,h:u32)->depth.Grid {
    return depth.Grid{axes:r.identity(),minU:0f64,minV:0f64,width:w,height:h,texel:1f64,filter:0,bias:0f64};
}
fn layer(hi:f64,opacity:f64)->depth.Layer {
    return depth.Layer{low:hi-0.5f64,high:hi,opacity:opacity,group:0f64};
}
fn stack()->depth.Depth {
    let first=depth.Stack{index:5,layers:[layer(10f64,0.25f64),layer(8f64,0.5f64)]};
    let second=depth.Stack{index:0,layers:[layer(7f64,0.75f64)]};
    return depth.depth(grid(3,2),[1.0,2.0,3.0,4.0,5.0,6.0],[first,second]);
}
fn atlasPlan()->depth.Shadows {
    let flat=depth.depth(grid(2,1),[7.0,8.0],[]);
    let s=depth.settings([Some(stack()),None,Some(flat)],None,0f64,None);
    return depth.Shadows{..s,ramp:[0.1f64,0.4f64,1f64],strength:0.73f64,coarse:true};
}
fn test_no_shadow_only_publishes_the_empty_light_slots()->Bool {
    let absent=atlas.pack(None,4f64);
    let u=absent.uniforms;
    return length(u.u_pbrShadow)==64 && length(u.u_pbrShadow.filter(fn(v)=>v!=0.0))==0 && absent.rows==[] &&
        u.u_pbrShadowRamp==None && u.u_pbrShadowRampCount==None && u.u_pbrShadowStrength==None;
}
fn test_texel_offsets_include_aligned_pointer_planes_and_all_four_layers()->Bool {
    let encoded=atlas.pack(Some(atlasPlan()),20f64);
    let rows=encoded.rows;
    return length(rows)==36 && rows.take(8)==[1.0,2.0,3.0,4.0,5.0,6.0,0.0,0.0] &&
        rows.drop(8).take(8)==[27.0,0.0,0.0,0.0,0.0,25.0,0.0,0.0] &&
        rows.drop(16).take(8)==[10.0,0.25,8.0,0.5,0.0,0.0,0.0,0.0] &&
        rows.drop(24).take(8)==[7.0,0.75,0.0,0.0,0.0,0.0,0.0,0.0] && rows.drop(32)==[7.0,8.0,0.0,0.0];
}
fn test_shadow_uniforms_preserve_inactive_lights_and_strength_precision()->Bool {
    let encoded=atlas.pack(Some(atlasPlan()),20f64);
    let u=encoded.uniforms;
    let v=u.u_pbrShadow;
    let ramp=u.u_pbrShadowRamp.fold(fn(values)=>values,fn(e)=>[]);
    return length(v)==64 && v.take(16)==[1.0,0.0,0.0,0.0,0.0,1.0,0.0,0.0,3.0,2.0,1.0,0.0,20.0,0.0,23.0,0.0] &&
        length(v.drop(16).take(16).filter(fn(x)=>x!=0.0))==0 && v.drop(40).take(8)==[2.0,1.0,1.0,0.0,28.0,0.0,0.0,0.0] &&
        length(v.drop(48).filter(fn(x)=>x!=0.0))==0 && u.u_pbrShadowStrength==Some(0.73f64) &&
        u.u_pbrShadowRampCount==Some(3) && length(ramp)==16 && ramp.take(4)==[0.1,0.4,1.0,0.0];
}
fn test_clear_sentinel_and_unramped_zero_offset_are_distinct_from_absence()->Bool {
    let plain=depth.depth(grid(1,1),[depth.empty()],[]);
    let plan=depth.settings([Some(plain)],None,0f64,None);
    let encoded=atlas.pack(Some(plan),0f64);
    return length(encoded.rows)==4 && f32_bits(encoded.rows.at_or(0,0.0))==0xff800000 &&
        encoded.uniforms.u_pbrShadowRampCount==Some(0) && encoded.uniforms.u_pbrShadowStrength==Some(1f64) &&
        encoded.uniforms.u_pbrShadow.drop(8).take(7)==[1.0,1.0,1.0,0.0,0.0,0.0,0.0] &&
        depth.visibility(plan,0,r.point(0.5f64,0.5f64,-10f64),r.identity().z)==1f64;
}
fn test_occlusion_rejects_opaque_depth_and_multiplies_only_nearer_layers()->Bool {
    let plan=depth.settings([Some(stack()),None],None,0f64,None);
    let n=r.identity().z;
    let close=r.point(2.5f64,1.5f64,6f64);
    return depth.visibility(plan,0,r.point(2.5f64,1.5f64,5.99f64),n)==0f64 &&
        depth.visibility(plan,0,close,n)==0.375f64 && depth.visibility(plan,0,close,r.scale(n,-1f64))==0.375f64 &&
        depth.visibility(plan,0,r.point(2.5f64,1.5f64,8f64),n)==0.75f64 &&
        depth.visibility(plan,0,r.point(2.5f64,1.5f64,10f64),n)==1f64 &&
        depth.visibility(plan,0,r.point(-0.01f64,1.5f64,0f64),n)==1f64 && depth.visibility(plan,1,close,n)==1f64;
}
fn test_filter_clear_border_then_art_transfer_and_per_surface_receive_masks()->Bool {
    let g=depth.Grid{..grid(1,1),filter:1};
    let map=depth.depth(g,[1.0],[]);
    let mask=art.Mask{include:Some([art.Rule{fields:[art.text("part","rim")]}]),exclude:None};
    let s=art.Settings{..art.defaults(),receive:Some(mask),ramp:Some([0f64,0.25f64,1f64])};
    let plan=depth.settings([Some(map)],Some(s),0f64,Some([false,true]));
    let q=r.point(0.5f64,0.5f64,0f64);
    let plain=depth.settings([Some(map)],None,0f64,None);
    return depth.visibility(plain,0,q,r.identity().z)==8f64/9f64 && depth.visibility(plan,0,q,r.identity().z)==1f64 &&
        depth.receivesSurface(plan,Some(f.chart("gate","ink","rim","front"))) && !depth.receivesSurface(plan,None) &&
        !depth.receives(plan,0) && depth.receives(plan,1) && depth.receives(plain,0);
}
fn test_depth_sampler_plugs_into_the_material_brdf()->Bool {
    let plan=f.plan(pbr.prepare(f.cobalt(),None,pbr.options()));
    let map=depth.depth(grid(1,1),[1.0],[]);
    let shadows=depth.settings([Some(map)],None,0f64,None);
    let n=r.identity().z;
    let q=lighting.sample(n,r.point(0.5f64,0.5f64,0f64),n,n);
    let dark=lighting.shade(plan,1,q,fn(i,p,normal)=>depth.visibility(shadows,i,p,normal));
    let ignored=lighting.Sample{..q,receiveShadow:false};
    let lit=lighting.shade(plan,1,ignored,fn(i,p,normal)=>depth.visibility(shadows,i,p,normal));
    return dark.color==r.zero() && f.hex(lit.color)==0x60d7ce;
}
