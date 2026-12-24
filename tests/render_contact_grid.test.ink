module Studio.ContactTests;
import "../src/render_contact_grid.ink" as grid;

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
