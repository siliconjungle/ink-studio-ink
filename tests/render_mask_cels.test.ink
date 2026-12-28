module Studio.RenderMaskCelsTests;
import "render_cel_fixture.ink" as f;
import "../src/render_mask_cels.ink" as cels;
import "../src/render_stage_masks.ink" as masks;
import "../src/render_color_stages.ink" as color;
import "../src/splats_effects.ink" as fx;
import "../src/rig.ink" as r;

// PixelStamps.prepare, SpriteCels.playback and SplatEffects.prepareMask
// at ee23e527. Times bracket the first transition and the wrap epsilon.
fn stamps()->List<f64> {
    return [-0.25f64,-0.125f64,0f64,0.175f64-1e-13f64,0.175f64-1e-16f64,0.175f64,
        0.25f64,0.375f64,0.5f64,0.875f64-1e-16f64,0.875f64,4.375f64,12.675f64];
}
fn seeks(a:cels.Art)->List<u32> {
    return cels.prepare(a).fold(fn(s)=>stamps().map(fn(t)=>cels.at(s,t)),fn(e)=>[]);
}
fn test_loop_wraps_negative_phases_and_snaps_near_the_terminal_boundary()->Bool {
    return seeks(f.clip())==[2,0,0,0,1,1,1,2,2,0,0,2,2];
}
fn test_once_holds_both_ends_while_respecting_mixed_authored_and_default_durations()->Bool {
    return seeks(cels.Art{..f.clip(),once:true})==[0,0,0,0,1,1,1,2,2,2,2,2,2];
}
fn colors(s:masks.Source,time:f64)->List<u32> {
    return f.points().map(fn(p)=>masks.sample(s,p,time).fold(fn(v)=>color.byte(v),fn(unit)=>256));
}
fn sequence(s:masks.Source)->Bool {
    return colors(s,0f64)==[128,64,0,255,0] && colors(s,0.2f64)==[0,240,32,96,0] &&
        colors(s,0.4f64)==[200,250,0,168,0] && colors(s,1f64)==colors(s,0f64);
}
fn test_top_left_slots_and_alpha_match_each_original_frame_including_slot_zero()->Bool {
    return f.mask().fold(fn(s)=>sequence(s),fn(e)=>false);
}
fn original(s:cels.Strip)->Bool {
    return s.clock.duration==1f64 && cels.frame(s,0f64).slots==[-1,0,1,36] &&
        cels.frame(s,0.4f64).slots==[-1,4,5,6] &&
        cels.frame(s,f64_from_bits(9221120237041090560))==cels.frame(s,0f64);
}
fn test_hidden_slots_are_removed_after_row_decoding_and_nonfinite_clock_uses_the_phase()->Bool {
    return cels.prepare(f.clip()).fold(fn(s)=>original(s),fn(e)=>false);
}
fn invalid(a:cels.Art)->Bool {return cels.prepare(a).fold(fn(s)=>false,fn(e)=>true);}
fn test_palette_validation_happens_before_transparency_and_invalid_rows_are_rejected()->Bool {
    let hidden=cels.Art{..cels.art(1,1,[cels.cel([4],[0])]),paletteSize:Some(4)};
    let malformed=cels.Cel{..cels.cel([],[]),rows:["@."]};
    let both=cels.Cel{..cels.cel([1,2],[]),rows:["01"]};
    return invalid(hidden) && invalid(cels.art(2,1,[malformed])) && invalid(cels.art(2,1,[both])) &&
        invalid(cels.art(2,1,[cels.cel([0,1],[255,256])]));
}
fn test_aggregate_cell_budget_and_invalid_timebase_fail_before_rasterization()->Bool {
    let empty=cels.cel([],[]);
    let bad=cels.Cel{..empty,duration:Some(0f64)};
    let many:Buffer<cels.Cel>=buffer_fill(2049,empty);
    return invalid(cels.art(1024,1024,[empty,empty])) && invalid(cels.art(1,1,many.freeze())) &&
        invalid(cels.art(1,1,[])) && invalid(cels.art(1,1,[bad])) && invalid(cels.Art{..f.clip(),fps:0f64});
}
fn test_a_blank_exposure_is_not_a_missing_projected_value()->Bool {
    let a=cels.art(1,1,[cels.cel([],[])]);
    let source=masks.animated(a,fx.UV{u:1f64,v:1f64},false,true,masks.xz());
    return source.fold(fn(s)=>masks.sample(s,r.zero(),0f64)==Some(0f64),fn(e)=>false);
}
