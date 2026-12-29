module Studio.ShadeUniformTests;

import "../src/shade_pbr.ink" as pbr;
import "../src/shade_uniforms.ink" as data;
import "../src/studio_linked.ink" as linked;
import "shade_pbr_fixture.ink" as f;

fn zero(row:List<f32>,start:u32)->Bool {
    return length(row.drop(start).filter(fn(item)=>item!=0.0))==0;
}
fn test_encoded_normal_fold_uses_zero_sentinel_and_preserves_octants()->Bool {
    return linked.encodeNormal([0f64,0f64,0f64])==[2f64,2f64] &&
        linked.encodeNormal([0f64,0f64,9f64])==[0f64,0f64] &&
        linked.encodeNormal([-0f64,0f64,-1f64])==[1f64,1f64] &&
        linked.encodeNormal([1f64,-2f64,1f64])==[0.25f64,-0.5f64] &&
        linked.encodeNormal([-2f64,1f64,-1f64])==[-0.75f64,0.5f64] &&
        linked.encodeNormal([-2f64,-1f64,-1f64])==[-0.75f64,-0.5f64];
}
fn test_two_ramps_share_one_exact_texel_stream()->Bool {
    let plan=f.plan(pbr.prepare(f.ramp(),None,f.sea()));
    let table=data.rampTable(plan);
    let uniforms=data.uniforms(plan,Some(table));
    return table.indices==[[1f64,10f64]] && table.bands==[0] && length(table.rows)==64 &&
        table.rows.take(4)==[4.0,0.0,1.0,0.16] && table.rows.drop(12).take(5)==[36.0/255.0,69.0/255.0,78.0/255.0,0.26,0.92] &&
        table.rows.drop(36).take(4)==[3.0,2.0,1.0,0.0] && table.rows.drop(40).take(5)==[21.0/255.0,70.0/255.0,48.0/255.0,0.0,0.0] &&
        table.rows.drop(56).take(5)==[216.0/255.0,1.0,204.0/255.0,1.0,1.0] &&
        uniforms.u_pbrMaterial.drop(16).take(4)==[0.18,0.6,1.0,10.0] && data.uniforms(plan,None)==uniforms;
}
fn test_packed_band_points_include_termination_and_advance_the_next_ramp()->Bool {
    let plan=f.plan(pbr.prepare(f.band(),None,pbr.options()));
    let both=pbr.Plan{..plan,materials:plan.materials.concat(plan.materials)};
    let table=data.rampTable(both);
    let uniforms=data.uniforms(both,Some(table));
    return table.indices==[[1f64,0f64],[19f64,0f64]] && table.bands==[8,26] && length(table.rows)==144 &&
        table.rows.drop(8).take(4)==[-1.0,0.0,0.0,0.0] && table.rows.drop(28).take(4)==[2.0,0.0,0.0,0.0] &&
        table.rows.drop(32).take(8)==[-1.5,-0.5,-0.5,0.5,-0.5,0.5,0.5,0.0] &&
        table.rows.drop(40).take(8)==[1.0,0.3,0.0,0.0,-1.0,0.0,0.0,1.0] &&
        table.rows.drop(48).take(4)==[0.0,0.0,0.0,0.0] && length(uniforms.u_pbrBands)==16 &&
        uniforms.u_pbrBands.take(3)==[8,26,0] && uniforms.u_pbrMaterial.drop(38).take(2)==[19.0,0.0];
}
fn test_packed_uniform_channels_gates_counts_and_zero_padding()->Bool {
    let plan=f.plan(pbr.prepare(f.alloy(),None,pbr.options()));
    let a=data.uniforms(plan,None);
    return a.u_pbrLights==1 && a.u_pbrProjections==1 && length(a.u_pbrLight)==32 && length(a.u_pbrProjection)==224 &&
        length(a.u_pbrMaterial)==320 && length(a.u_pbrBands)==16 && a.u_pbrLight.take(8)==[0.0,0.0,1.0,1.0,2.3,2.3,2.3,0.0] &&
        a.u_pbrMaterial.take(8)==[0.0,0.0,0.0,0.0,0.46,1.0,0.04,0.0] && a.u_pbrMaterial.drop(24).take(2)==[-1.0,-1.0] &&
        a.u_pbrProjection.take(8)==[-2.7,0.11,0.18,0.5,1.0/5.6,0.0,0.0,0.0] &&
        a.u_pbrProjection.drop(12).take(4)==[0.0,0.0,1.0,1.0] && a.u_pbrProjection.drop(19).take(5)==[1.0,0.8,0.0,-1.0,0.0] &&
        a.u_pbrSky.at_or(3,0f64)==0.28f64 && a.u_pbrHorizon.at_or(3,0f64)==1f64 && length(a.u_pbrGround)==3 &&
        zero(a.u_pbrMaterial,40) && zero(a.u_pbrLight,8) && zero(a.u_pbrProjection,28);
}
fn test_empty_atlas_bezier_mode_and_an_external_address_table()->Bool {
    let empty=f.plan(pbr.prepare(f.cobalt(),None,pbr.options()));
    let table=data.rampTable(empty);
    let rebased=data.RampTable{..table,indices:[[214f64,240f64]],bands:[274]};
    let u=data.uniforms(empty,Some(rebased));
    let plan=f.load("{\"materials\":{\"c\":{\"lightingRamp\":{\"interpolation\":\"bezier\",\"stops\":[[0.25,\"#000000\"],[0.75,\"#eeeeee\"]]}}}}");
    let curved=data.rampTable(plan);
    return table.rows==[] && table.indices==[[0f64,0f64]] && table.bands==[0] &&
        u.u_pbrMaterial.drop(18).take(2)==[214.0,240.0] && u.u_pbrBands.take(2)==[274,0] &&
        u.u_pbrMaterial.at_or(3,0.0)==1.0 && curved.rows.take(4)==[2.0,-1.0,1.0,0.0] &&
        curved.rows.drop(7).take(2)==[0.25,-1.0] && curved.rows.drop(15).take(2)==[0.75,-1.0];
}

fn test_full_256_knot_bezier_atlas_retains_positions_and_missing_weights()->Bool {
    let source=f.spectrum(256);
    let plan=f.plan(pbr.prepare(source,None,pbr.options()));
    let table=data.rampTable(plan);
    return length(table.rows)==2052 && table.rows.take(4)==[256.0,-1.0,1.0,0.0] &&
        table.rows.drop(7).take(2)==[0.0,-1.0] && table.rows.drop(1023).take(2)==[127.0/255.0,-1.0] &&
        table.rows.drop(2047).take(2)==[1.0,-1.0] && table.indices==[[1f64,0f64]];
}
