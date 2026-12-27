module Studio.RenderSamplingTests;
import "../src/render_sampling.ink" as tap;

// A solitary discarded stipple over the path, then a wider opening,
// an unsupported edge, an absent sample and two taps of equal depth.
fn test_gap_taps()->Bool {
    return tap.gapTap(0.53f64,0.321f64,0.322f64)==1 &&
        tap.gapTap(0.53f64,0.531f64,0.322f64)==0 &&
        tap.gapTap(0.53f64,0.12f64,0.39f64)==0 &&
        tap.gapTap(0.53f64,-1f64,-1f64)==0 &&
        tap.gapTap(0.53f64,0.32f64,0.32f64)==2;
}
fn test_gap_strict_thresholds()->Bool {
    return tap.gapTap(0.004f64,0f64,0f64)==0 &&
        tap.gapTap(0.0041f64,0f64,0f64)==2 &&
        tap.gapTap(0.75f64,0.5f64,0.3499f64)==0 &&
        tap.gapTap(0.75f64,0.5f64,0.3501f64)==2;
}
graphics {
    @fragment @location(0)
    fn triangleWeightProbe()->Vec4<f32> {
        let a=tap.triangleWeights(Vec2<f32>(0.25,0.5));
        let b=tap.triangleWeights(Vec2<f32>(0.875,0.625));
        let c=tap.triangleWeights(Vec2<f32>(0.75,0.25));
        let normal=a-Vec4<f32>(0.25,0.25,0.5,0.0);
        let flipped=b-Vec4<f32>(0.5,0.375,0.125,3.0);
        return abs(normal)+abs(flipped)+abs(c-Vec4<f32>(0.0,0.75,0.25,0.0));
    }

    @fragment @location(0)
    fn depthGapProbe()->Vec4<f32> {
        return Vec4<f32>(f32(tap.depthGapStep(0.53,0.321,0.322)-1),
            f32(tap.depthGapStep(0.53,0.531,0.322)),f32(tap.depthGapStep(0.53,-1.0,-1.0)),
            f32(tap.depthGapStep(0.53,0.32,0.32)+1));
    }
}
