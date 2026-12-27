module Studio.RenderPlacementShadowTests;
import "../src/render_placement_shadow.ink" as shade;

// Placement pass uses one shared atlas. Verify all four clamp ranges,
// including samples whose far bilinear neighbour would cross the seam.
fn clamped(pixel:f64,origin:f64)->f64 {
    return origin+choose(pixel<0f64,0f64,choose(pixel>767f64,767f64,pixel));
}
fn test_split_border_taps()->Bool {
    return clamped(767.5f64+0.916f64,0f64)==767f64 &&
        clamped(-0.5f64-0.91f64,768f64)==768f64 &&
        clamped(767.5f64+0.95f64,768f64)==1535f64 &&
        clamped(0.125f64,768f64)==768.125f64;
}
fn test_packed_height_reference()->Bool {
    let scaled=255f64*((8f64-4f64)/72f64+0.5f64);
    let low=floor(255f64*(scaled-floor(scaled))+0.5f64);
    return floor(scaled)==141f64 && low==170f64;
}
fn test_caster_frame()->Bool {
    let a=shade.caster_frame(-0.83f64,0.23f64,25f64,1536f64,0.642f64,-0.352f64);
    let b=shade.caster_frame(11.174f64,37.132f64,25f64,768f64,0.642f64,-0.352f64);
    return a.x> -0.830079f64 && a.x< -0.830077f64 && !shade.caster_sphere(a,21.294f64,3f64,27.514f64,8f64) &&
        shade.caster_sphere(b,21.294f64,3f64,27.514f64,8f64) &&
        shade.caster_sphere(a,-17f64,6f64,0f64,1f64) &&
        !shade.caster_sphere(a,15f64,6f64,0f64,1f64);
}
graphics {
    @group(0) @binding(1) texture lightSheet:Texture2D<f32>;
    @fragment @location(0)
    fn placementProbe(@builtin(position) point:Vec4<f32>)->Vec4<f32> {
        let shear=Vec2<f32>(0.642,-0.352);
        let lamp=shade.placementLamp(Vec2<f32>(0.0),25.0,shear,1536.0,2u,3u);
        let p=shade.placementPlane(Vec3<f32>(0.0),lamp);
        let center=shade.placementClip(p,0.5,lamp);
        let stored=shade.placementEncode(0.5);
        let light=shade.placementShade(lightSheet,lamp,p,0.5,Vec2<f32>(0.00047,0.00147),0.077);
        let cool=shade.placementDirect(0.0,0.0);
        let warm=shade.placementDirect(1.0,1.0);
        let err=abs(cool-Vec3<f32>(0.576658,0.59329,0.744762))+abs(warm-Vec3<f32>(1.144,1.096,1.02));
        return Vec4<f32>(Vec3<f32>(center.x-0.5,center.y+0.5,stored.x+stored.y/255.0-0.5)+err,light);
    }
}
