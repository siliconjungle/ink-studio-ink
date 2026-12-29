module Studio.ShadeRampTests;

import "std:json" as j;
import "../src/shade_ramp.ink" as ramp;
import "../src/shade_paint.ink" as paint;
import "../src/shade_spectrum.ink" as spectral;
import "shade_fixture.ink" as f;

fn noGradient()->ramp.Gradient {
    let empty=spectral.Observer{response:[]};
    return ramp.Gradient{curve:ramp.Curve{positions:[],paints:[],interpolation:"",observer:empty},rgb:[],hex:[]};
}
fn gradient(result:Result<ramp.Gradient,String>)->ramp.Gradient {return result.fold(fn(v)=>v,fn(e)=>noGradient());}
fn baked(result:Result<ramp.Ramp,String>)->ramp.Ramp {return result.fold(fn(v)=>v,fn(e)=>ramp.Ramp{rgb:[],hex:[]});}
fn source(text:String)->ramp.Source {return ramp.Source.Document(f.json(text));}
fn rgb(result:Result<List<f64>,String>)->List<f64> {return result.fold(fn(v)=>v,fn(e)=>[]);}
fn linear()->ramp.Source {
    return source("{\"stops\":[{\"at\":0,\"paint\":{\"preset\":\"blue\"}},{\"at\":1,\"paint\":{\"preset\":\"yellow\"}}]}");
}
fn neutrals()->ramp.Source {
    return source("{\"stops\":[{\"at\":0,\"paint\":{\"preset\":\"black\"}},{\"at\":1,\"paint\":{\"preset\":\"white\"}}]}");
}
fn test_steps_preserve_the_solved_paint_at_a_jump()->Bool {
    let blue=f.preset("blue");
    let yellow=f.preset("yellow");
    let red=f.preset("red");
    let stops=[ramp.Stop{at:0f64,paint:blue},ramp.Stop{at:0.4f64,paint:yellow},ramp.Stop{at:1f64,paint:red}];
    let g=gradient(ramp.fromStops(stops,"step",6));
    return ramp.sample(g,0.2f64)==Ok(blue) && ramp.sample(g,0.4f64)==Ok(yellow) && ramp.sample(g,1f64)==Ok(red) &&
        ramp.sample(g,-1f64)==Ok(blue) && ramp.sample(g,2f64)==Ok(red) && ramp.gradient(ramp.Source.Prepared(g))==Ok(g) &&
        g.hex==[2971046,2971046,15913006,15913006,15913006,13519157];
}
fn test_smooth_pigment_progress_and_solved_snapshot()->Bool {
    let input=source("{\"interpolation\":\"smooth\",\"steps\":7,\"stops\":[{\"at\":0,\"paint\":\"#2d55a6\"},{\"at\":1,\"paint\":\"#f2d02e\"}]}");
    let g=gradient(ramp.gradient(input));
    let restored=gradient(ramp.gradient(ramp.Source.Document(ramp.gradientSnapshot(g))));
    let quarter=f.paint(ramp.sample(g,0.25f64));
    let copy=f.paint(ramp.sample(restored,0.25f64));
    return g.hex==[2971046,1925233,2517090,3699802,5736531,9414473,15913006] && restored.hex==g.hex &&
        f.near(quarter.rgb,[0.12611998922000223f64,0.3898738644050147f64,0.4093842167936902f64]) &&
        f.near(quarter.absorption,copy.absorption) && f.near(quarter.rgb,copy.rgb) &&
        f.paint(ramp.sample(g,0.5f64)).hex==3699802;
}
fn gridSamples(g:ramp.Gradient,r:ramp.Ramp)->Bool {
    var valid:Bool=true;
    for t in [0f64,0.125f64,0.5f64,0.875f64,1f64] {
        valid=valid && f.near(rgb(ramp.sampleRamp(r,t)),f.paint(ramp.sample(g,t)).rgb);
    }
    return valid;
}
fn test_baking_caches_rgb_and_retains_grid_samples()->Bool {
    let g=gradient(ramp.gradient(linear()));
    let large=baked(ramp.bakeRamp(ramp.Source.Prepared(g),f.json("{\"steps\":257}")));
    let small=baked(ramp.bakeRamp(ramp.Source.Prepared(g),f.json("{\"steps\":7}")));
    let filled=rgb(ramp.sampleInto(large,0.3f64,[1f64,2f64,3f64,9f64]));
    let native=ramp.sampleF32(large,0.3f64,[0.0,0.0,0.0,9.0]).fold(fn(xs)=>xs,fn(e)=>[]);
    return length(g.rgb)==17 && length(large.rgb)==257 && length(small.rgb)==7 && gridSamples(g,large) &&
        native.map(fn(v)=>f32_bits(v))==[1042476721,1054077025,1052863803,1091567616] &&
        ramp.sampleF32(large,0.3f64,[0.0,0.0])==Err("Paint: output needs three components") &&
        small.hex==[2971046,2188392,2845535,3699802,4948053,7050320,15913006] &&
        f.near(filled,[0.15911366483695624f64,0.41394333534206385f64,0.3777864911492236f64,9f64]) &&
        f.near(rgb(ramp.sampleRamp(small,0.3f64)),[0.15999926142403723f64,0.4143200685765217f64,0.3792392554183838f64]);
}
fn test_restore_rejects_short_output_and_damaged_snapshots()->Bool {
    let r=baked(ramp.bakeRamp(linear(),f.json("{\"steps\":33}")));
    let snapshot=ramp.snapshot(r);
    let restored=baked(ramp.restoreRamp(snapshot));
    let sourceRows=[[1f64,0f64,0f64],[0f64,0f64,1f64]];
    let short=ramp.Snapshot{..snapshot,rgb:[[0f64,1f64],[1f64,1f64,1f64]]};
    let nan=f64_from_bits(9221120237041090560);
    let broken=ramp.Snapshot{..snapshot,rgb:[[nan,0f64,0f64],[0f64,1f64,1f64]]};
    let valid=ramp.Snapshot{..snapshot,rgb:sourceRows};
    let expected=baked(ramp.restoreRamp(valid));
    var same:Bool=true;
    for t in [0f64,0.14f64,0.5f64,1f64] {
        same=same && ramp.sampleRamp(restored,t)==ramp.sampleRamp(r,t);
    }
    return ramp.sampleF32(restored,0.5f64,[0.0,0.0])==Err("Paint: output needs three components") &&
        ramp.sampleInto(restored,0.5f64,[0f64,0f64]).fold(fn(v)=>false,fn(e)=>true) &&
        length(restored.rgb)==33 && restored==r && same &&
        ramp.restoreRamp(short)==Err("Paint: invalid paint ramp data") && ramp.restoreRamp(broken)==Err("Paint: invalid paint ramp data") &&
        ramp.restoreRamp(ramp.Snapshot{..snapshot,version:2})==Err("Paint: invalid paint ramp format") &&
        ramp.sampleRamp(expected,0.25f64)==Ok([0.75f64,0f64,0.25f64]) && ramp.sampleRamp(expected,-1f64)==Ok([1f64,0f64,0f64]) &&
        ramp.sampleRamp(expected,1.5f64)==Ok([0f64,0f64,1f64]) && ramp.sampleRamp(expected,nan)==Err("Paint: ramp coordinate must be finite");
}
fn test_gradient_and_bake_limits()->Bool {
    let missing=source("{\"stops\":[{\"at\":0,\"paint\":\"#111111\"},{\"at\":0.9,\"paint\":\"#000000\"}]}");
    let repeated=source("{\"stops\":[{\"at\":0,\"paint\":0},{\"at\":0,\"paint\":1},{\"at\":1,\"paint\":2}]}");
    let nan=f64_from_bits(9221120237041090560);
    let g=gradient(ramp.gradient(neutrals()));
    let large=ramp.Snapshot{format:"ink-studio/paint-ramp",version:1,rgb:buffer_fill(4096,[1f64,0f64,1f64]).freeze()};
    return ramp.gradient(missing)==Err("Paint: gradient must cover 0–1") &&
        ramp.gradient(repeated)==Err("Paint: gradient stops must strictly increase") &&
        ramp.gradient(source("{\"interpolation\":\"bezier\",\"stops\":[{},{}]}"))==Err("Paint: invalid gradient settings") &&
        ramp.gradient(source("{\"steps\":2.2,\"stops\":[{},{}]}"))==Err("Paint: invalid gradient settings") &&
        ramp.gradient(source("{\"offset\":0}"))==Err("Paint: invalid paint gradient") &&
        ramp.sample(g,nan)==Err("Paint: gradient coordinate must be finite") &&
        ramp.bakeRamp(neutrals(),f.json("{\"steps\":4097}"))==Err("Paint: ramp size must be 2–4096") &&
        ramp.bakeRamp(neutrals(),f.json("{\"size\":7}"))==Err("Paint: invalid ramp settings") &&
        length(baked(ramp.restoreRamp(large)).rgb)==4096 &&
        ramp.restoreRamp(ramp.Snapshot{..large,rgb:large.rgb.concat([[1f64,0f64,0f64]])})==Err("Paint: invalid paint ramp data");
}

fn test_portable_ramp_documents_validate_every_rgb_channel()->Bool {
    let good=f.json("{\"format\":\"ink-studio/paint-ramp\",\"version\":1,\"rgb\":[[0,0,1],[1,0,0]]}");
    let corrupt=f.json("{\"format\":\"ink-studio/paint-ramp\",\"version\":1,\"rgb\":[[0,0,1],[1,null,0]]}");
    let extra=f.json("{\"format\":\"ink-studio/paint-ramp\",\"version\":1,\"rgb\":[],\"private\":1}");
    let imported=baked(ramp.restoreDocument(good));
    return imported.hex==[255,16711680] && ramp.sampleRamp(imported,0.5f64)==Ok([0.5f64,0f64,0.5f64]) &&
        ramp.restoreDocument(corrupt)==Err("Paint: invalid paint ramp data") && ramp.restoreDocument(extra)==Err("Paint: invalid paint ramp format");
}

fn test_all_sixty_four_stops_switch_pigments_and_preserve_exact_knots()->Bool {
    let white=f.preset("white");
    let black=f.preset("black");
    let stops=buffer_fill(64,white).freeze().map_indexed(fn(i)=>fn(p)=>ramp.Stop{at:f64_from_u32(i)/63f64,
        paint:if rem_or(i,2,0)==0 {p} else {black}});
    let curve=gradient(ramp.fromStops(stops,"linear",127));
    let values=curve.hex;
    let expected:List<u32>=[16448250,7105644,855309,7105644];
    let trace=f.faint();
    let pair=[ramp.Stop{at:0f64,paint:trace},ramp.Stop{at:1f64,paint:trace}];
    return length(values)==127 && values.take(4)==expected && values.drop(60).take(4)==expected &&
        values.drop(124)==expected.take(3) && ramp.sample(curve,62f64/63f64)==Ok(white) &&
        ramp.fromStops(stops.concat(stops.take(1)),"linear",127)==Err("Paint: invalid gradient settings") &&
        ramp.fromStops(pair,"linear",3)==Err("Paint: mixture coefficients must be finite and have positive extinction") &&
        length(gradient(ramp.fromStops(pair,"step",3)).rgb)==3;
}
