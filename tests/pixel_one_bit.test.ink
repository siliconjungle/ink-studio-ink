module Studio.PixelOneBitTests;
import "../src/pixel_one_bit.ink" as mono;

fn test_anchors_require_dither_and_direction_requires_perspective()->Bool {
    return mono.effectiveAnchor("off","surface",false)=="screen" &&
        mono.effectiveAnchor("gray","direction",false)=="screen" &&
        mono.effectiveAnchor("clean","surface",true)=="screen" &&
        mono.effectiveAnchor("bayer","surface",true)=="surface" &&
        mono.effectiveAnchor("bayer","direction",true)=="screen" &&
        mono.effectiveAnchor("blue-noise","direction",false)=="direction" &&
        mono.effectiveAnchor("blue-noise","unknown",false)=="screen";
}
fn test_bayer_and_bad_pattern()->Bool {
    let a=mono.thresholds("bayer");
    return length(a)==16 && a.at_or(0,0)==f32_bits(0.03125) &&
        a.at_or(1,0)==f32_bits(0.53125) && length(mono.thresholds("missing"))==0;
}
