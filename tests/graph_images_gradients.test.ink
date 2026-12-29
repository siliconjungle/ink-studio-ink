module Studio.GraphImageGradientTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_color.ink" as color;
import "../src/graph_images_transfer.ink" as transfer;
import "../src/graph_images_gradients.ink" as t;
import "../src/graph_images_adjust.ink" as adjust;
import "graph_images_fixtures.ink" as f;

fn gray()->transfer.Ramp {
    return transfer.gradientRamp(transfer.definition([transfer.hex(0f64,"#000000"),transfer.hex(1f64,"#ffffff")]));
}
fn reds(image:g.Image)->List<f64> {
    let samples=image.raster.data;
    return [samples.at_or(0,0f64),samples.at_or(4,0f64),samples.at_or(8,0f64),samples.at_or(12,0f64)];
}
fn test_original_uv_gradient_and_repeated_segment()->Bool {
    let d=gray();
    let native=f.image(t.gradient(d,4,1,t.line()));
    let loop=transfer.Ramp{..d,curve:transfer.Definition{..d.curve,address:"repeat"}};
    let opts=t.Line{..t.line(),from:g.pair(0.25f64,0.5f64),to:g.pair(0.75f64,0.5f64)};
    let repeated=f.value(t.runGradient(loop,4,1,opts));
    let zero=t.Line{..opts,from:g.pair(0.5f64,0.5f64),to:g.pair(0.5f64,0.5f64)};
    let degenerate=t.gradient(d,2,1,zero);
    return degenerate==Err("Gradient endpoints must be distinct") && reds(native)==[0.125f64,0.375f64,0.625f64,0.875f64] &&
        reds(repeated)==[0.75f64,0.25f64,0.75f64,0.25f64] && repeated.descriptor.layout=="rgba";
}
fn test_invalid_endpoint_and_excessive_raster_reject_before_sampling()->Bool {
    let d=gray();
    let outside=t.Line{..t.line(),from:g.pair(1.1f64,0f64)};
    let invalid=t.Line{..t.line(),output:t.Output{..t.output(),outOfRange:"ignore"}};
    return t.gradient(d,4,1,outside)==Err("Gradient endpoints need normalized UV coordinates") &&
        t.gradient(d,8192,8192,t.line())==Err("Material gradient extent exceeds the raster budget") &&
        t.runGradient(d,8192,2048,invalid)==Err("Invalid material gradient range policy");
}
fn pins(v:Result<transfer.Ramp,String>)->transfer.Ramp {
    return v.fold(fn(d)=>d,fn(e)=>transfer.gradientRamp(transfer.definition([])));
}
fn entry(d:transfer.Ramp,index:u32)->transfer.Stop {return d.curve.stops.at_or(index,transfer.scalar(-1f64,0f64));}
fn pixel(d:transfer.Ramp,index:u32)->List<f64> {
    let v=entry(d,index).value;
    return match v {
        transfer.Value.RGBA(p)=>color.components(p.rgb).concat([p.a]),
        transfer.Value.Color(c)=>[],
        transfer.Value.Number(n)=>[],
    };
}
fn test_original_linear_native_path_straight_coverage()->Bool {
    let data=[65535f64,0f64,0f64,65535f64,0f64,0f64,65535f64,0f64];
    let raw=g.Raster{..g.raster(2,1,4,data),storage:"unorm16"};
    let image=f.image(g.declare(raw,g.settings("color")));
    let derived=pins(t.gradientFromImage(image,t.Path{..t.path(),count:3,filter:Some("linear")}));
    let ids=derived.curve.stops.map(fn(pin)=>g.get(pin.id,""));
    let at=derived.curve.stops.map(fn(pin)=>pin.at);
    let first=pixel(derived,0);
    let middle=pixel(derived,1);
    return middle==[1f64,0f64,0f64,0.5f64] && first==[1f64,0f64,0f64,1f64] &&
        ids==["sample-001","sample-002","sample-003"] && at==[0f64,0.5f64,1f64] && pixel(derived,2)==[0f64,0f64,0f64,0f64];
}
fn tiles()->g.Image {
    let values=[1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,1f64,1f64,0f64,0f64,1f64,1f64,1f64,0f64,1f64];
    return f.image(g.declare(g.raster(3,2,3,values),g.settings("color")));
}
fn test_original_path_uses_pixel_distance_and_rejects_coincident_points()->Bool {
    let source=tiles();
    let p=[g.pair(0f64,0f64),g.pair(1f64,0f64),g.pair(1f64,1f64)];
    let walk=pins(t.gradientFromImage(source,t.Path{..t.path(),path:p,count:6}));
    let duplicate=t.Path{..t.path(),path:[g.pair(0f64,0f64),g.pair(0f64,0f64)]};
    return pixel(walk,2)==[0f64,0f64,1f64,1f64] && pixel(walk,4)==[1f64,0f64,1f64,1f64] &&
        t.runGradientFromImage(source,duplicate)==Err("Adjacent gradient path points must be distinct") &&
        t.gradientFromImage(source,t.Path{..t.path(),count:257}).fold(fn(v)=>false,fn(e)=>true) &&
        t.gradientFromImage(source,t.Path{..t.path(),filter:Some("box")}).fold(fn(v)=>false,fn(e)=>true);
}
fn paint()->g.Image {
    let raw=g.Raster{..g.raster(2,1,4,[1f64,0f64,0f64,0.5f64,0f64,1f64,0f64,1f64]),pivot:Some(g.pair(0.25f64,0.5f64))};
    return f.image(g.declare(raw,g.Settings{..g.settings("color"),pixelPitchMm:Some(g.pair(0.3f64,0.75f64))}));
}
fn test_original_map_preserves_coverage_pivot_and_pitch()->Bool {
    let source=paint();
    let low=transfer.rgba(0f64,0f64,0f64,0f64,0.5f64);
    let high=transfer.rgba(1f64,1f64,1f64,1f64,0.75f64);
    let ramp=transfer.gradientRamp(transfer.definition([low,high]));
    let mapped=f.image(t.gradientMap(source,ramp,t.Mapping{..t.mapping(),channel:Some("r")}));
    return mapped.raster.data==[1f64,1f64,1f64,0.375f64,0f64,0f64,0f64,0.5f64] &&
        mapped.descriptor.pixelPitchMm==Some(g.pair(0.3f64,0.75f64)) && mapped.raster.pivot==Some(g.pair(0.25f64,0.5f64));
}
fn test_original_transfer_nodes_derive_preview_and_remap()->Bool {
    let source=paint();
    let d=transfer.runTransferPreset("soft-contrast").fold(fn(p)=>p.value,fn(e)=>transfer.definition([]));
    let graded=f.value(transfer.runCurve(source,d,"all",adjust.output()));
    let extracted=t.runGradientFromImage(graded,t.Path{..t.path(),count:4}).fold(fn(v)=>v.value,fn(e)=>gray());
    let preview=f.value(t.runGradient(extracted,4,1,t.line()));
    let mapped=f.value(t.runGradientMap(graded,extracted,t.mapping()));
    let expected=[0.97f64,0.04f64,0.04f64,0.5f64,0.7633333333333333f64,0.24666666666666673f64,0.04f64,0.5625f64,
        0.10199999999999994f64,0.908f64,0.04f64,0.9375f64,0.04f64,0.97f64,0.04f64,1f64];
    return preview.raster.width==4 && length(extracted.curve.stops)==4 && g.valid(mapped,Some("color")) &&
        f.near(preview.raster.data,expected,1e-12f64) &&
        f.near(mapped.raster.data,[0.97f64,0.04f64,0.04f64,0.25f64,0.04f64,0.97f64,0.04f64,1f64],1e-12f64);
}
fn test_scalar_channels_explicit_measurement_range_and_invalid_selectors()->Bool {
    let height=f.height([-1f64,0f64,1f64],"art-px");
    let map=t.Mapping{..t.mapping(),range:g.pair(-1f64,1f64)};
    let image=f.image(t.gradientMap(height,gray(),map));
    return image.raster.data==[0f64,0f64,0f64,1f64,0.5f64,0.5f64,0.5f64,1f64,1f64,1f64,1f64,1f64] &&
        f.failed(t.gradientMap(height,gray(),t.Mapping{..map,channel:Some("r")})) &&
        f.failed(t.gradientMap(paint(),gray(),t.Mapping{..map,channel:Some("value")})) &&
        f.failed(t.gradientMap(height,gray(),t.Mapping{..map,range:g.pair(0f64,0f64)}));
}
