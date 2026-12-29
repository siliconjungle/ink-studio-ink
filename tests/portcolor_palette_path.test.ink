module Studio.PalettePathTests;
import "../src/portcolor_palette_path.ink" as p;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/js_math.ink" as math;

fn channels(l:p.Channel,chroma:f64,h:p.Channel)->p.Channels {
    return p.Channels{lightness:Some(l),chroma:Some(p.constant(chroma)),hue:Some(h)};
}
fn inspect(value:Result<p.Path,String>,t:f64)->Result<p.Inspection,String> {
    return value.fold(fn(v)=>p.inspect(v,t),fn(e)=>Err(e));
}
fn valueAt(value:Result<p.Path,String>,t:f64)->List<f64> {
    return value.fold(fn(v)=>p.lch(v,t),fn(e)=>Err(e)).fold(fn(v)=>v,fn(e)=>[]);
}
fn sample(value:Result<p.Path,String>,t:f64)->Result<List<f64>,String> {
    return value.fold(fn(v)=>p.sample(v,t),fn(e)=>Err(e));
}
fn test_independent_channels_and_gamut_mapping()->Bool {
    let hue=p.curve([0f64,1f64],[200f64,320f64],"linear");
    let light=p.curve([0f64,0.4f64,1f64],[0.2f64,0.8f64,0.95f64],"smooth");
    let a=p.path(p.Definition{..p.absolute(channels(light,0.06f64,hue)),steps:11});
    let b=p.path(p.absolute(channels(p.constant(0.5f64),0.06f64,hue)));
    let high=p.path(p.absolute(channels(p.constant(0.6f64),1f64,p.constant(200f64))));
    let report=inspect(high,0.5f64);
    let lo=[0f64,0.2f64,0.4f64,0.8f64,1f64].map(fn(t)=>valueAt(a,t));
    let hi=[0f64,0.2f64,0.4f64,0.8f64,1f64].map(fn(t)=>valueAt(b,t));
    let mapped=report.map(fn(v)=>v.mapped).fold(fn(v)=>v,fn(e)=>[]);
    return report.map(fn(v)=>v.gamutMapped)==Ok(true) &&
        report.map(fn(v)=>v.hex)==Ok(0x009298) && math.abs(mapped.at_or(0,0f64)-0.6f64)<1e-5f64 &&
        math.abs(mapped.at_or(2,0f64)+160f64)<1e-3f64 &&
        lo.map(fn(row)=>row.at_or(1,0f64))==hi.map(fn(row)=>row.at_or(1,1f64)) &&
        lo.map(fn(row)=>row.at_or(2,0f64))==hi.map(fn(row)=>row.at_or(2,1f64)) &&
        a.map(fn(v)=>c.checked(v.rgb))==Ok(true) &&
        a.map(fn(v)=>v.hex)==Ok([0x001b1c,0x00333b,0x3a6b7d,0x7ca7c1,0xa0c2e3,0xabc3e9,0xbcc9f2,0xd0d1fd,0xe4dcff,0xf2e5ff,0xfbe7ff]);
}
fn test_preserve_anchors_clamp_and_absolute_hue_winding()->Bool {
    let words:List<u32>=[0x032445,0xd98250,0xf3e9cb];
    let a=p.path(p.Definition{..p.words(words),steps:3});
    let hue=p.curve([0f64,1f64],[350f64,370f64],"linear");
    let b=p.path(p.absolute(channels(p.constant(0.6f64),0.05f64,hue)));
    let gray=p.path(p.words([0x888888,0xcccccc]));
    let raw=[0.103f64,0.255f64,0.763f64];
    let exact=p.path(p.colors([raw,c.rgb(0xbaddef)]));
    return a.map(fn(v)=>v.hex)==Ok(words) && valueAt(b,0.5f64).at_or(2,0f64)==360f64 &&
        sample(a, -2f64)==sample(a,0f64) && sample(a,4f64)==sample(a,1f64) &&
        sample(a,math.nan())==Err("Path coordinate must be finite") && sample(gray,0.5f64).map(fn(v)=>c.valid(v))==Ok(true) &&
        sample(exact,0f64)==Ok(raw) && valueAt(gray,0.5f64).at_or(2,1f64)==0f64;
}
fn test_step_changes_exactly_at_anchor()->Bool {
    let stops=[p.Stop{at:None,color:c.rgb(0)},p.stop(0.5f64,c.rgb(0xff0000)),p.Stop{at:None,color:c.rgb(0xffffff)}];
    let value=p.path(p.Definition{..p.anchors(stops),interpolation:"step"});
    return inspect(value,0.5f64).map(fn(v)=>v.hex)==Ok(0xff0000) &&
        valueAt(value,0.5f64)==p.point(c.rgb(0xff0000)) && inspect(value,0.499f64).map(fn(v)=>v.hex)==Ok(0) &&
        value.map(fn(v)=>v.hex)==Ok([0,0,0,0xff0000,0xff0000,0xff0000,0xffffff]);
}
fn test_neutral_borrows_nearest_hue_and_routes_unwrap()->Bool {
    let def=p.words([0x001280,0x777777,0xbc1122]);
    let a=p.path(def);
    let b=p.path(p.Definition{..def,hue:"decreasing"});
    let up=p.path(p.Definition{..def,hue:"increasing"});
    let long=p.path(p.Definition{..def,hue:"long"});
    let h=valueAt(a,0f64).at_or(2,0f64);
    let end=valueAt(up,1f64).at_or(2,0f64);
    let down=valueAt(b,1f64).at_or(2,0f64);
    return a.map(fn(v)=>v.hex)==Ok([0x001280,0x223e81,0x4c5c7e,0x777777,0x7a6891,0x9e477d,0xbc1122]) &&
        h==valueAt(a,0.5f64).at_or(2,0f64) && down<h && end>h && math.abs(end-down-360f64)<1e-12f64 &&
        valueAt(long,1f64)==valueAt(b,1f64) && sample(b,0.5f64)==Ok(c.rgb(0x777777));
}
fn test_absolute_bezier_and_channel_override()->Bool {
    let hue=p.curve([0f64,0.61f64,1f64],[ -653f64,182f64,1676f64],"bezier");
    let def=p.words([0x101a31,0x28516c,0x6da9b0,0xe5e6c9]);
    let base=p.path(def);
    let override=p.path(p.Definition{..def,curves:p.Channels{..p.channels(),hue:Some(hue)},steps:12});
    let midpoint=valueAt(override,0.5f64);
    let original=valueAt(base,0.5f64);
    return valueAt(override,0.61f64).at_or(2,0f64)==182f64 && midpoint.at_or(0,0f64)==original.at_or(0,1f64) &&
        midpoint.at_or(1,0f64)==original.at_or(1,1f64) && sample(override,0f64)!=sample(base,0f64) &&
        override.map(fn(v)=>c.checked(v.rgb) && length(v.hex)==12)==Ok(true);
}
fn test_anchor_step_curve_and_coordinate_limits()->Bool {
    let def=p.words([0x123456,0xabcdef]);
    let badPositions=p.anchors([p.stop(0f64,c.rgb(0)),p.stop(0f64,c.rgb(1)),p.stop(1f64,c.rgb(2))]);
    let badRange=p.curve([0f64,0.5f64],[0.2f64,0.8f64],"linear");
    let badMode=p.curve([0f64,1f64],[0f64,1f64],"linearized");
    let repeated=p.curve([0f64,0.5f64,0.5f64,1f64],[0f64,1f64,0f64,1f64],"linear");
    let invalid=[badPositions,p.words([0]),p.words(c.series(65)),p.colors([[0f64,1f64],c.rgb(1)]),p.absolute(p.channels()),
        p.absolute(channels(p.constant(0.5f64),2f64,p.constant(0f64))),p.Definition{..def,hue:"direct"},
        p.absolute(channels(badRange,0.1f64,p.constant(0f64))),p.absolute(channels(repeated,0.1f64,p.constant(0f64))),
        p.absolute(channels(badMode,0.1f64,p.constant(0f64))),p.absolute(channels(p.constant(1f64),0.1f64,p.constant(36001f64))),
        p.Definition{..def,steps:1},p.Definition{..def,steps:4097},p.Definition{..def,interpolation:"bezier"}];
    let errors=invalid.map(fn(s)=>p.path(s).fold(fn(v)=>false,fn(e)=>true));
    let ok=p.path(p.Definition{..p.words(c.series(64)),steps:2});
    return errors==buffer_fill(length(errors),true).freeze() && ok.map(fn(v)=>v.hex)==Ok([0,63]) &&
        inspect(ok,math.infinity())==Err("Path coordinate must be finite") &&
        ok.fold(fn(v)=>p.lch(v,math.nan()),fn(e)=>Err(e))==Err("Path coordinate must be finite");
}
fn reference()->p.Definition {return p.words([0x101a31,0x28516c,0x6da9b0,0xe5e6c9]);}
fn test_transfer_pivot_profile_and_snapshot()->Bool {
    let target=c.rgb(0xd88b64);
    let a=p.transfer(reference(),target,p.Options{..p.defaults(),steps:13,pivot:0.45f64});
    let b=a.fold(fn(v)=>p.path(p.snapshot(v)),fn(e)=>Err(e));
    let times=[0f64,0.2f64,0.45f64,0.7f64,1f64];
    let pivot=valueAt(a,0.45f64).at_or(0,0f64);
    return inspect(a,0.45f64).map(fn(v)=>v.hex)==Ok(0xd88b64) && sample(a,0.45f64)==Ok(target) &&
        valueAt(a,0f64).at_or(0,0f64)<pivot && valueAt(a,1f64).at_or(0,0f64)>pivot &&
        times.map(fn(t)=>sample(a,t))==times.map(fn(t)=>sample(b,t)) &&
        a.map(fn(v)=>v.hex)==Ok([0x3d2c00,0x563a00,0x724800,0x8c5718,0xa7672e,0xca8055,0xe29172,
            0xf29c89,0xffa9a2,0xffb6ca,0xfec3ee,0xf0d9ff,0xedecff]);
}
fn test_neutral_reference_and_boundary_pivots()->Bool {
    let gray=p.words([0,0x818181,0xffffff]);
    let target=c.rgb(0x3355f8);
    let a=p.transfer(gray,target,p.Options{..p.defaults(),pivot:0f64});
    let b=p.transfer(gray,target,p.Options{..p.defaults(),pivot:1f64});
    let zero=p.transfer(reference(),target,p.Options{..p.defaults(),strength:0f64});
    let raw=[0.19f64,0.85f64,0.33f64];
    let neutral=p.transfer(p.words([0,0x808080,0xffffff]),raw,p.defaults());
    return a.map(fn(v)=>v.hex)==Ok([0x3355f8,0x557dff,0x7ea1ff,0xa9c1ff,0xc5d6ff,0xe2ebff,0xffffff]) &&
        b.map(fn(v)=>v.hex)==Ok([0,0x01001e,0x06005b,0x1100a0,0x191ac6,0x243bdf,0x3355f8]) &&
        zero.map(fn(v)=>v.hex)==Ok(buffer_fill(7,c.packed(target)).freeze()) &&
        sample(neutral,0.5f64)==Ok(raw) && neutral.map(fn(v)=>v.hex)==Ok([0,0x002d08,0x007e26,0x30d954,0x53f26d,0xa8ffaf,0xffffff]);
}
fn test_nested_reference_paths_and_invalid_transfer_settings()->Bool {
    let first=p.reference(reference(),c.rgb(0xd88b64),p.Options{..p.defaults(),pivot:0.32f64,hueStrength:0.4f64});
    let target=[0.456f64,0.963f64,0.342f64];
    let s=p.Options{..p.defaults(),pivot:0.18f64,strength:0.52f64,hueStrength:0.98f64};
    let result=p.transfer(first,target,s);
    let copy=result.fold(fn(v)=>p.path(p.snapshot(v)),fn(e)=>Err(e));
    let invalid=[p.Options{..s,pivot:1.1f64},p.Options{..s,hueStrength: -0.1f64},p.Options{..s,strength:math.nan()},
        p.Options{..s,steps:4097}];
    let errors=invalid.map(fn(opts)=>p.transfer(first,target,opts).fold(fn(v)=>false,fn(e)=>true));
    return result.map(fn(v)=>v.hex)==Ok([0x3ec43d,0x70f255,0x7ffe44,0x95ff37,0xaaff39,0xd1f920,0xeef33a]) &&
        sample(result,0.18f64)==Ok(target) && copy==result && errors==[true,true,true,true] &&
        p.transfer(first,[0f64,0f64],s)==Err("Invalid reference transfer settings");
}
fn test_maximum_preview_and_channel_stop_count()->Bool {
    let values=buffer_fill(256,200f64).freeze();
    let at=c.series(256).map(fn(i)=>f64_from_u32(i)/255f64);
    let light=p.constant(0.6f64);
    let high=channels(light,1f64,p.curve(at,values,"step"));
    let def=p.Definition{..p.absolute(high),steps:4096};
    let fitted=p.path(def);
    let overflow=p.curve(at.concat([1f64]),values.concat([200f64]),"step");
    let bad=p.Definition{..def,curves:channels(light,1f64,overflow)};
    return fitted.map(fn(v)=>length(v.rgb))==Ok(4096) &&
        fitted.map(fn(v)=>length(v.hex.filter(fn(word)=>word==0x009298)))==Ok(4096) &&
        p.path(bad)==Err("Invalid absolute channel or curve");
}
fn test_snapshot_recompiles_overrides_independently_of_preview_resolution()->Bool {
    let hue=p.curve([0f64,1f64],[350f64,730f64],"linear");
    let def=p.Definition{..p.words([0x14255a,0xfaf5f5]),curves:p.Channels{..p.channels(),hue:Some(hue)},steps:3};
    let first=p.path(def);
    let saved=first.map(fn(v)=>p.snapshot(v));
    let copy=saved.fold(fn(v)=>p.path(p.Definition{..v,steps:11}),fn(e)=>Err(e));
    return saved==Ok(def) && first.map(fn(v)=>length(v.rgb))==Ok(3) && copy.map(fn(v)=>length(v.rgb))==Ok(11) &&
        sample(first,0.327f64)==sample(copy,0.327f64) && valueAt(copy,0.5f64).at_or(2,0f64)==540f64;
}
