module Studio.RenderVolumePixelsTests;
import "../src/render_volume_pixels.ink" as air;
import "../src/render_volume_lighting.ink" as vol;
import "../src/render_grid.ink" as image;
import "../src/rig.ink" as r;

// Recorded KIT.rendering.volumeLighting.create at ee23e527. drawAir
// clears two attachments and submits ids [1,0,4]. finish supplies RGB
// primaries, a yellow lit-red swatch and airK [1,6,.9,.3]. The words
// below use render/shaders.js Gaussian and depth equations followed by
// volume-lighting.js COMPOSITE_FS, rounding both targets after each dab.
fn dab(x:f64,y:f64,z:f64,alpha:f64)->vol.Caster {
    let cov=vol.covariance(r.point(0.5f64,0f64,0f64),r.point(0.5f64,0f64,0.5f64));
    return vol.Caster{position:r.point(x,y,z),alpha:alpha,cov:cov,tag:131072};
}
fn scene()->vol.Scene {
    let a=dab(0f64,0f64,-3f64,0.5f64);
    let b=dab(0f64,0f64,-6f64,0.5f64);
    let low=dab(0f64,-31f64,-1f64,0.2f64);
    let gone=dab(0f64,0f64,-5f64,0f64);
    let ember=dab(1f64,1f64,-2f64,1f64);
    return vol.Scene{world:7,light:4,dabs:[a,b,low,gone,ember],bindings:[],bones:[],normals:[]};
}
fn screen()->air.Screen {
    let fill:Buffer<u32>=buffer_fill(9,0xff302010);
    let base=fill.freeze();
    let f=image.Frame{w:3,h:3,pixels:base,alpha:true};
    let c=vol.Camera{eye:r.zero(),view:r.identity(),ortho:true,x:1.5f64,y:1.5f64,near:0f64,far:10f64};
    let depth:List<f64>=[1f64,1f64,1f64,0.29959f64,0.6f64,0.5996f64,1f64,1f64,1f64];
    return air.Screen{base:f,camera:c,depth:depth,focal:1f64,clip:0.05f64,dilate:0f64};
}
fn colors()->List<r.Point> {
    let axes=r.identity();
    return [axes.x,axes.y,r.zero(),r.zero(),axes.z];
}
fn palette()->List<u32> {return [0xff0000,0x00ff00,0x0000ff];}
fn options()->vol.Options {
    return vol.Options{..vol.defaults(5),air:[vol.Run{first:0,end:5}]};
}
fn table(blend:Bool)->vol.Air {
    let axes=r.identity();
    let grade=[axes.x,axes.y,axes.z];
    let lit=[r.point(1f64,1f64,0f64),axes.y,axes.z];
    return vol.Air{..vol.air(palette(),grade,lit),blend:blend};
}
fn ready(w:vol.Scene)->vol.Picture {
    let lamp=vol.lampSource(r.point(0f64,0f64,-3f64),0.25f64,2f64);
    let emit=vol.Sources{..vol.sources(),lamps:[lamp]};
    return vol.picture(vol.create(),w,options(),vol.enabled(),emit,palette());
}
fn frame()->Result<air.Frame,String> {
    let w=scene();
    return air.drawAir(ready(w),w,vol.enabled(),screen(),colors());
}
fn images(f:air.Frame)->Bool {
    return f.enabled && f.order==[1,0,4] && f.layers==[
         0x21001011,0x2111000e,0x5500262f,0x552f0025,0xfdfc0000,0xfd000033,
         0,0,0xc0004080,0xc080004d,0x5500262f,0x552f0025,
         0x21001011,0x2111000e,0x5500262f,0x552f0025,0x21001011,0x2111000e];
}
fn test_draw_order_clear_depth_cutoff_and_premultiplied_attachments()->Bool {
    return frame().fold(fn(f)=>images(f),fn(error)=>false);
}
fn test_bayer_rows_and_lit_palette_follow_the_original_view()->Bool {
    return frame().fold(fn(f)=>air.present(f,table(false),0f64).pixels==[
        0xff302010,0xff302010,0xffff0000,
        0xff302010,0xff00ffff,0xff302010,
        0xff00ffff,0xff302010,0xff00ffff],fn(error)=>false);
}
fn test_blend_levels_and_maximum_coverage_over_the_finished_scene()->Bool {
    return frame().fold(fn(f)=>air.present(f,table(true),0f64).pixels==[
        0xff284538,0xff206a60,0xffdd0503,
        0xff302010,0xff08dad7,0xff206a60,
        0xff284538,0xff206a60,0xff284538],fn(error)=>false);
}
fn unchanged(f:air.Frame)->Bool {
    return length(f.layers)==0 && length(f.order)==0 && air.present(f,table(false),0f64)==f.screen.base;
}
fn test_disabling_air_needs_no_extra_attachments_and_passes_through_the_scene()->Bool {
    let w=scene();
    let s=air.Screen{..screen(),depth:[]};
    let off=vol.Disabled{..vol.enabled(),air:true};
    return air.drawAir(ready(w),w,off,s,[]).fold(fn(f)=> !f.enabled && unchanged(f),fn(error)=>false);
}
fn dormant(previous:air.Frame)->Bool {
    let w=scene();
    let gone=vol.Scene{..w,dabs:w.dabs.map(fn(d)=>vol.Caster{..d,alpha:0f64})};
    let view=vol.picture(previous.next,gone,options(),vol.enabled(),vol.sources(),palette());
    return air.drawAir(view,gone,vol.enabled(),previous.screen,[]).fold(fn(f)=>f.enabled && unchanged(f),fn(error)=>false);
}
fn test_a_frame_with_no_visible_air_clears_the_previous_sparks()->Bool {
    return frame().fold(fn(f)=>dormant(f),fn(error)=>false);
}
fn aligned(f:air.Frame)->Bool {
    // At (2,1), LBAYER=14. The ember covers the projected center, but
    // 5/6 is below 14.5/16. Only the blend mode shows it in this pixel.
    let words=air.present(f,table(true),0f64).pixels;
    return f.order==[1,4,0] && f.layers.drop(10).take(2)==[0xfcfc0000,0xfc000032] &&
        air.present(f,table(false),0f64).pixels==f.screen.base.pixels &&
        words.take(5)==f.screen.base.pixels.take(5) && words.at_or(5,0)==0xffdd0503 &&
        words.drop(6)==f.screen.base.pixels.drop(6);
}
fn test_rotated_perspective_clips_the_near_center_and_ignores_solid_recycled_slots()->Bool {
    let axes=r.identity();
    let c=vol.Camera{..screen().camera,view:r.axes(axes.y,axes.z,axes.x),ortho:false,x:1f64,y:1f64};
    let s=air.Screen{..screen(),camera:c,focal:1.5f64};
    let skip=dab(0f64,0f64,0f64,0f64);
    let solid=vol.Caster{..dab(-4f64,0f64,0f64,1f64),tag:0};
    let near=dab(-0.01f64,0f64,0f64,1f64);
    let blue=dab(-2f64,4f64/3f64,0f64,1f64);
    let w=vol.Scene{..scene(),dabs:[near,solid,skip,skip,blue]};
    return air.drawAir(ready(w),w,vol.enabled(),s,colors()).fold(fn(f)=>aligned(f),fn(error)=>false);
}
fn onlyMist()->Result<air.Frame,String> {
    let w=scene();
    let off=vol.Disabled{..vol.enabled(),air:true};
    let lamp=vol.lampSource(r.point(0f64,0f64,-3f64),3f64,2f64);
    let m=vol.mist(lamp.position,r.point(0.75f64,0.75f64,0.75f64));
    let sources=vol.Sources{..vol.sources(),mist:Some(vol.fog([m])),lamps:[lamp]};
    let view=vol.picture(vol.create(),w,options(),off,sources,palette());
    return air.drawAir(view,w,off,screen(),[]);
}
fn centerFog(f:air.Frame)->Bool {
    let words=air.present(f,table(false),0f64).pixels;
    return length(f.layers)==0 && f.next.width==3 && f.next.height==3 &&
        words.take(4)==f.screen.base.pixels.take(4) && words.at_or(4,0)!=0xff302010 &&
        words.drop(5)==f.screen.base.pixels.drop(5);
}
fn test_the_mist_only_pass_uses_the_new_view_size_and_solid_depth()->Bool {
    return onlyMist().fold(fn(f)=>centerFog(f),fn(error)=>false);
}
fn test_missing_colors_and_misaligned_depth_are_rejected_before_sampling()->Bool {
    let w=scene();
    let view=ready(w);
    let short=air.Screen{..screen(),depth:[1f64]};
    return air.drawAir(view,w,vol.enabled(),screen(),[]).fold(fn(f)=>false,fn(error)=>true) &&
        air.drawAir(view,w,vol.enabled(),short,colors()).fold(fn(f)=>false,fn(error)=>true);
}
