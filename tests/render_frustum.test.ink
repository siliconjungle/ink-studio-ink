module Studio.RenderFrustumTests;
import "../src/render_frustum.ink" as clip;

fn visible(x:f64,y:f64,z:f64,r:f64)->Bool {
    return clip.sphere(x,y,z,1f64,2f64,sqrt(2f64),sqrt(5f64),r);
}
fn test_camera_can_be_inside_a_visible_sphere()->Bool {
    return visible(0f64,0f64,-0.8f64,1f64) && !visible(0f64,0f64,-1.01f64,1f64);
}
fn test_asymmetric_projection_retains_both_tangent_faces()->Bool {
    return visible(5f64+sqrt(2f64),0f64,5f64,1f64) &&
        visible(0f64,-0.5f64*(5f64+sqrt(5f64)),5f64,1f64) &&
        !visible(-6.42f64,0f64,5f64,1f64) && !visible(0f64,3.62f64,5f64,1f64);
}
fn test_guard_band_accounts_for_camera_shake_without_expanding_the_back_plane()->Bool {
    let a=clip.guarded(50.5f64,0f64,50f64,1f64,2f64,sqrt(2f64),sqrt(5f64),0.1f64,1.025f64);
    let b=clip.guarded(52f64,0f64,50f64,1f64,2f64,sqrt(2f64),sqrt(5f64),0.1f64,1.025f64);
    let c=clip.guarded(0f64,0f64,-1.1f64,1f64,2f64,sqrt(2f64),sqrt(5f64),1f64,1.025f64);
    return a && !b && !c && !visible(50.5f64,0f64,50f64,0.1f64);
}
