module Studio.PixelLookTest;
import "../src/pixel_look.ink" as p;
import "../src/render_color_stages.ink" as c;

fn test_stipple()->Bool {
    return p.prepareTone(p.stipple()).fold(fn(t)=>t.palette==[0,0x176bfa,0x44c73d,0xe85dc9,0xff8d27,0xfff1cd] &&
        t.thresholds.at_or(0,0.0)==0.03125 && p.toneIndex(t,p.swatch(0x060911),0f64,0f64)==0 &&
        p.toneIndex(t,p.swatch(0x40546a),0f64,0f64)==2 &&
        p.toneIndex(t,p.swatch(0x40546a),-3f64,0f64)==1,fn(e)=>false);
}
// Slate Crossing scene.js Painted Palette stack, before the palette quantizer.
fn test_painted_palette()->Bool {
    let s=p.step("contrast",1.06f64);
    let plan=p.Plan{..p.empty(),steps:[p.step("saturation",0.87f64),p.Step{..s,pivot:0.35f64}]};
    return p.colorGrade([0x060911,0x40546a,0xf6dc91],[],plan).fold(fn(out)=>out==[
        c.rgb(0.005724470596760511f64,0.01657388173043728f64,0.045505646616220474f64),
        c.rgb(0.2543880045413971f64,0.32671740651130676f64,0.4062797725200653f64),
        c.rgb(0.9856736660003662f64,0.8916454315185547f64,0.620410144329071f64)],fn(e)=>false);
}

// scene.js Overcast, sampled by PixelLook.colorGrade on the original palette.
fn test_overcast()->Bool {
    let stops:List<c.Stop>=[
        c.stop(0f64,c.rgb(0f64,0f64,0f64)),
        c.stop(0.12f64,c.rgb(0.118f64,0.134f64,0.157f64)),
        c.stop(0.28f64,c.rgb(0.264f64,0.302f64,0.331f64)),
        c.stop(0.54f64,c.rgb(0.521f64,0.557f64,0.57f64)),
        c.stop(0.78f64,c.rgb(0.777f64,0.79f64,0.795f64)),
        c.stop(1f64,c.rgb(1f64,1f64,1f64))];
    let curves=p.Curves{ramp:[],channels:stops};
    let step=p.Step{..p.step("curves",1f64),curves:curves,amount:1f64};
    let plan=p.Plan{..p.empty(),steps:[p.step("saturation",0.84f64),step]};
    return p.colorGrade([0x060911,0x40546a,0xf6dc91],[],plan).fold(fn(out)=>out==[
        c.rgb(0.025173332542181015f64,0.03962196037173271f64,0.08090117573738098f64),
        c.rgb(0.24742470681667328f64,0.34880000352859497f64,0.44148072600364685f64),
        c.rgb(0.9454941749572754f64,0.8669176697731018f64,0.6389264464378357f64)],fn(e)=>false);
}

// scene.js Amber Light, sampled by PixelLook.colorGrade on the original palette.
fn test_amber()->Bool {
    let stops:List<c.Stop>=[
        c.stop(0f64,c.rgb(0f64,0f64,0f64)),
        c.stop(0.13f64,c.rgb(0.139f64,0.137f64,0.151f64)),
        c.stop(0.35f64,c.rgb(0.41f64,0.365f64,0.316f64)),
        c.stop(0.6f64,c.rgb(0.662f64,0.625f64,0.553f64)),
        c.stop(0.83f64,c.rgb(0.871f64,0.846f64,0.786f64)),
        c.stop(1f64,c.rgb(1f64,1f64,0.973f64))];
    let curves=p.Curves{ramp:[],channels:stops};
    let step=p.Step{..p.step("curves",1f64),curves:curves,amount:1f64};
    let plan=p.Plan{..p.empty(),steps:[p.step("saturation",0.88f64),step]};
    return p.colorGrade([0x060911,0x40546a,0xf6dc91],[],plan).fold(fn(out)=>out==[
        c.rgb(0.02681882306933403f64,0.0373433493077755f64,0.07322702556848526f64),
        c.rgb(0.2980543076992035f64,0.34234631061553955f64,0.3672514855861664f64),
        c.rgb(0.9627016186714172f64,0.874192476272583f64,0.5553280115127563f64)],fn(e)=>false);
}

// scene.js Ink Wash Ramp, sampled by PixelLook.colorGrade on the original palette.
fn test_wash()->Bool {
    let stops:List<c.Stop>=[
        c.stop(0f64,p.swatch(0x050810)),
        c.stop(0.075f64,p.swatch(0x151d2c)),
        c.stop(0.2f64,p.swatch(0x303d50)),
        c.stop(0.36f64,p.swatch(0x586765)),
        c.stop(0.54f64,p.swatch(0x8c8876)),
        c.stop(0.75f64,p.swatch(0xc7b393)),
        c.stop(1f64,p.swatch(0xfff1d1))];
    let curves=p.Curves{ramp:stops,channels:[]};
    let step=p.Step{..p.step("curves",1f64),curves:curves,amount:0.57f64};
    let plan=p.Plan{..p.empty(),steps:[step]};
    return p.colorGrade([0x060911,0x40546a,0xf6dc91],[],plan).fold(fn(out)=>out==[
        c.rgb(0.03868558257818222f64,0.05588512122631073f64,0.09486643970012665f64),
        c.rgb(0.28161707520484924f64,0.3477214574813843f64,0.3924293518066406f64),
        c.rgb(0.9093249440193176f64,0.8260985612869263f64,0.6280985474586487f64)],fn(e)=>false);
}

fn test_tile_wrap_and_uniforms()->Bool {
    let s=p.Settings{..p.stipple(),pattern:"blue-noise",seed:5412f64};
    return p.withRanks(s,2,2,[0,3,1,2]).fold(fn(t)=>length(p.toneStops(t))==192 &&
        p.toneStops(t).at_or(7,0.0)==0.14 && p.toneStops(t).at_or(23,0.0)==1.0 &&
        t.thresholds.at_or(1,0.0)==0.875 && p.toneIndex(t,p.swatch(0xf6dc91),-1f64,0f64)==4,fn(e)=>false);
}
fn test_cube_interpolation()->Bool {
    let z=p.swatch(0);
    let l=p.Cube{..p.noCube(),size:2,data:[z,z,z,z,z,z,z,p.swatch(16777215)]};
    let v=c.rgb(0.25f64,0.5f64,0.75f64);
    return p.lookup(l,v)==c.rgb(0.25f64,0.25f64,0.25f64) &&
        p.lookup(p.Cube{..l,trilinear:true},v)==c.rgb(0.09375f64,0.09375f64,0.09375f64);
}
fn test_locks_outlive_remap()->Bool {
    let overrides=p.Remap{rules:[p.Rule{slot:0,target:p.swatch(0)},p.Rule{slot:1,target:p.swatch(0)},
        p.Rule{slot:1,target:p.swatch(0xf6dc91)}],protect:[]};
    let s=p.Step{..p.step("paletteRemap",1f64),remap:p.Remap{rules:[],protect:[0]}};
    let plan=p.Plan{..p.empty(),steps:[s],remap:overrides};
    return p.colorGrade([0x060911,0x40546a,0x060911],[p.swatch(0),p.swatch(0),p.swatch(0x111722)],plan)
        .fold(fn(out)=>p.gradePalette(out)==[0x060911,0xf6dc91,0x111722],fn(e)=>false);
}
fn test_invalid_tone()->Bool {
    return p.prepareTone(p.Settings{..p.stipple(),cutoff:1f64}).fold(fn(t)=>false,fn(e)=>true) &&
        p.prepareTone(p.Settings{..p.stipple(),pattern:"other"}).fold(fn(t)=>false,fn(e)=>true);
}

fn test_ordered_stack()->Bool {
    let swap=p.Step{..p.step("swatchReplace",1f64),replacements:[p.Replacement{from:0x060911,to:0x304255}]};
    let mixer=p.Step{..p.step("channelMix",1f64),offset:c.rgb(0.01f64,0f64,0f64),
        matrix:[c.rgb(0f64,1f64,0f64),c.rgb(1f64,0f64,0f64),c.rgb(0f64,0f64,1f64)]};
    let correction=p.Step{..p.step("oklabChroma",0.14f64),
        matrix:[c.rgb(0.03f64,0.01f64,0f64),c.rgb(0f64,0.04f64,0.1f64)]};
    let plan=p.Plan{..p.empty(),strength:0.82f64,steps:[swap,p.step("exposure",-0.3f64),p.step("hue",-35f64),mixer,correction]};
    return p.colorGrade([0x060911,0x40546a,0xf6dc91],[],plan).fold(fn(out)=>out==[
        c.rgb(0.24628426134586334f64,0.12213124334812164f64,0.22769904136657715f64),
        c.rgb(0.34480518102645874f64,0.21522711217403412f64,0.3457946479320526f64),
        c.rgb(0.6638805270195007f64,0.7829422950744629f64,0.4667923152446747f64)],fn(e)=>false);
}
