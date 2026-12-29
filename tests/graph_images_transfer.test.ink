module Studio.GraphImageTransferTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_adjust.ink" as adjust;
import "../src/graph_images_transfer.ink" as t;
import "../src/graph_images_gradients.ink" as gradient;
import "../src/graph_images_color.ink" as color;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn cubic()->t.Definition {
    let low=t.Stop{..t.scalar(0f64,0f64),id:Some("low"),outgoing:Some(g.pair(1f64/3f64,0f64))};
    let high=t.Stop{..t.scalar(1f64,1f64),id:Some("high"),incoming:Some(g.pair(2f64/3f64,0f64))};
    return t.Definition{..t.definition([low,high]),interpolation:"bezier"};
}
fn grade(data:List<f64>,d:t.Definition)->List<f64> {
    return f.image(t.curve(f.gray(data),d,"value",adjust.output())).raster.data;
}
fn test_original_cubic_named_stops_and_repeat_addressing()->Bool {
    let d=cubic();
    let clamp=grade([-1f64,0.25f64,0.5f64,0.75f64,1f64,1.25f64],d);
    let repeated=grade([-0.25f64,0.5f64,1f64,1.25f64,2f64],t.Definition{..d,address:"repeat"});
    let step=t.Stop{..t.scalar(0f64,-0.25f64),id:Some("a"),interpolation:Some("step")};
    let smooth=t.Stop{..t.scalar(0.5f64,0.5f64),id:Some("mid"),interpolation:Some("smooth")};
    let mixed=t.definition([step,smooth,t.named("b",t.scalar(1f64,2f64))]);
    return f.near(clamp,[0f64,0.015625f64,0.125f64,0.421875f64,1f64,1f64],1e-10f64) &&
        f.near(repeated,[0.421875f64,0.125f64,0f64,0.015625f64,0f64],1e-10f64) &&
        grade([0.49f64,0.5f64,0.75f64,1f64],mixed)==[-0.25f64,0.5f64,1.25f64,2f64];
}
fn test_invalid_curve_ids_handles_and_coordinates()->Bool {
    let d=cubic();
    let low=d.stops.at_or(0,t.scalar(0f64,0f64));
    let high=d.stops.at_or(1,low);
    let image=f.gray([0f64]);
    let duplicate=t.Definition{..d,stops:[low,t.Stop{..high,id:Some("low")}]};
    let crossed=t.Definition{..d,stops:[low,t.Stop{..high,incoming:Some(g.pair(0.2f64,0f64))}]};
    let badId=t.Definition{..d,stops:[low,t.Stop{..high,id:Some("0bad")}]};
    let duplicateAt=t.Definition{..d,stops:[low,t.Stop{..high,at:0f64}]};
    return t.curve(image,duplicate,"all",adjust.output())==Err("Curve stop IDs must be unique and valid") &&
        t.curve(image,crossed,"all",adjust.output())==Err("Bezier handles must be ordered inside their segment") &&
        f.failed(t.curve(image,badId,"all",adjust.output())) &&
        f.failed(t.curve(image,duplicateAt,"all",adjust.output())) &&
        f.failed(t.curve(image,d,"r",adjust.output()));
}
fn preset(value:Result<t.Preset,String>)->t.Preset {
    return value.fold(fn(p)=>p,fn(e)=>t.Preset{kind:"",label:"",value:t.definition([])});
}
fn test_original_presets_are_independent_and_complete()->Bool {
    let copper=preset(t.preset("copper-tide"));
    let soft=preset(t.runTransferPreset("soft-contrast"));
    let first=soft.value.stops.at_or(0,t.scalar(0f64,0f64));
    let edited=t.Stop{..first,value:t.Value.Number(0.99f64)};
    let unchanged=preset(t.preset("soft-contrast")).value.stops.at_or(0,edited);
    let names=["linear","soft-contrast","lifted-ink","copper-tide","silver-mist","night-signal"];
    let sizes=names.map(fn(v)=>length(preset(t.preset(v)).value.stops));
    return copper.kind=="ramp" && copper.label=="Copper Tide" && sizes==[2,3,3,4,3,4] &&
        edited!=unchanged && unchanged.value==t.Value.Number(0.04f64) &&
        t.runTransferPreset("bad")==Err("Unknown material transfer preset bad");
}
fn test_original_channel_curve_hdr_preserves_association_and_pivot()->Bool {
    let settings=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear"),alpha:Some("premultiplied"),
        precision:Some("float32"),pixelPitchMm:Some(g.pair(0.5f64,0.8f64))};
    let source=f.lift([0.125f64,0.25f64,0.375f64,0.5f64,0f64,0f64,0f64,0f64],4,settings);
    let d=t.definition([t.scalar(0f64,0f64),t.scalar(1f64,4f64)]);
    let graded=f.image(t.curve(source,d,"r",adjust.output()));
    let signed=t.definition([t.scalar(-3f64,-6f64),t.scalar(3f64,6f64)]);
    let height=f.value(t.runCurve(f.height([-2f64,2f64],"art-px"),signed,"all",adjust.output()));
    return graded.raster.data==[0.5f64,0.25f64,0.375f64,0.5f64,0f64,0f64,0f64,0f64] &&
        graded.descriptor==source.descriptor && graded.raster.pivot==source.raster.pivot && height.raster.data==[-4f64,4f64];
}
fn gray()->t.Ramp {return t.gradientRamp(t.definition([t.hex(0f64,"#000000"),t.hex(1f64,"#ffffff")]));}
fn sample(def:t.Ramp,value:f64)->List<f64> {
    return t.ramp(def).fold(fn(s)=>t.sample(s,value).fold(fn(p)=>color.components(p.rgb).concat([p.a]),fn(e)=>[]),fn(e)=>[]);
}
fn test_original_native_linear_light_and_transparent_pins()->Bool {
    let native=t.ramp(gray());
    let midpoint=native.fold(fn(s)=>t.sample(s,0.5f64).fold(fn(p)=>color.components(p.rgb).concat([p.a]),fn(e)=>[]),fn(e)=>[]);
    let linear=t.Ramp{..gray(),interpolationSpace:"linear"};
    let fade=t.gradientRamp(t.definition([t.rgba(0f64,1f64,0f64,0f64,0f64),t.rgba(1f64,0f64,0f64,1f64,1f64)]));
    let white=0.7353569830524495f64;
    return midpoint==[0.5f64,0.5f64,0.5f64,1f64] && f.near(sample(linear,0.5f64),[white,white,white,1f64],1e-10f64) &&
        sample(fade,0.5f64)==[0f64,0f64,1f64,0.5f64] && sample(fade,0f64)==[0f64,0f64,0f64,0f64];
}
fn test_original_step_discontinuity_and_hdr_pin_output_policy()->Bool {
    let step=t.Stop{..t.hex(0f64,"#000000"),interpolation:Some("step")};
    let d=t.gradientRamp(t.definition([step,t.hex(0.5f64,"#ff0000"),t.hex(1f64,"#ffffff")]));
    let pins=[t.rgba(0f64,-1f64,0f64,1f64,1f64),t.rgba(1f64,3f64,2f64,0f64,1f64)];
    let hdr=t.Ramp{..t.gradientRamp(t.definition(pins)),colorSpace:"srgb-linear"};
    let strict=gradient.Line{..gradient.line(),output:gradient.Output{precision:"unorm16",outOfRange:"error"}};
    let clamp=gradient.Line{..strict,output:gradient.Output{..strict.output,outOfRange:"clamp"}};
    return sample(d,0.49f64)==[0f64,0f64,0f64,1f64] && sample(d,0.5f64)==[1f64,0f64,0f64,1f64] &&
        sample(hdr,0.5f64)==[1f64,1f64,0.5f64,1f64] && f.failed(gradient.gradient(hdr,4,1,strict)) &&
        g.valid(f.image(gradient.gradient(hdr,4,1,clamp)),Some("color"));
}
fn test_invalid_color_pin_alpha_space_and_range()->Bool {
    let a=t.rgba(0f64,0f64,0f64,0f64,1f64);
    let alpha=t.rgba(1f64,1f64,0f64,0f64,1.1f64);
    let wide=t.rgba(1f64,2f64,0f64,0f64,1f64);
    let bad=t.ramp(t.gradientRamp(t.definition([a,alpha])));
    let gamut=t.ramp(t.gradientRamp(t.definition([a,wide])));
    let invalid=t.ramp(t.Ramp{..gray(),interpolationSpace:"oklab"});
    let nonfinite=t.ramp(gray()).fold(fn(s)=>t.sample(s,m.nan()).fold(fn(p)=>false,fn(e)=>true),fn(e)=>false);
    return bad==Err("Ramp pins need finite RGB and unit alpha") && gamut==Err("Display-encoded ramp pin RGB must be in [0, 1]") &&
        invalid==Err("Material gradient needs a supported color space and native or linear interpolation") && nonfinite;
}
