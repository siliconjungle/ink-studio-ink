module Studio.MediaGraphFFTTests;
import "../src/media_graph_fft.ink" as fft;
import "../src/portmedia_core.ink" as kernel;
import "../src/portmedia_spectral.ink" as spectral;
import "../src/js_math.ink" as m;

fn samples(n:u32)->List<f64> {
    return kernel.indices(n).map(fn(i)=>m.cos(f64_from_u32(i)*0.17f64)*0.75f64+f64_from_u32(rem_or(i,11,0))*0.024f64);
}
fn test_scratch_transform_preserves_full_complex_axis_output()->Bool {
    let axis=spectral.axis(128);
    let re=samples(128);
    let im=samples(131).drop(3);
    let src=spectral.Complex{re:re,im:im};
    let expected=spectral.transform(axis.forward,src);
    let transformed=fft.transform(axis.forward,re,im,false);
    let actual=spectral.Complex{re:transformed.re.freeze(),im:transformed.im.freeze()};
    let inverse=fft.transform(axis.inverse,actual.re,actual.im,false);
    let back=spectral.Complex{re:inverse.re.freeze(),im:inverse.im.freeze()};
    return actual==expected && back==spectral.transform(axis.inverse,expected);
}
fn same(kind:String,flux:Bool)->Bool {
    let data=samples(128);
    let plan=kernel.plan(128,kind);
    return fft.spectrum(data,plan,flux)==kernel.spectrum(data,plan,flux);
}
fn test_scratch_magnitudes_preserve_windows_and_transient_flux()->Bool {
    return same("hann",true) && same("hann",false) && same("hamming",true) && same("blackman",false) && same("rect",false);
}
