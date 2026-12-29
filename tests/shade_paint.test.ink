module Studio.ShadePaintTests;

import "std:json" as j;
import "../src/shade_paint.ink" as paint;
import "../src/shade_spectrum.ink" as spectra;
import "../src/portcolor_core.ink" as color;
import "../src/js_math.ink" as math;
import "shade_fixture.ink" as f;

// ee23e527 tests/paint-mixing.test.js and the binary64 outputs of KIT.paint.
fn test_blue_fit_and_identity()->Bool {
    let blue=f.paint(paint.preset("blue",j.object([])));
    let waves=spectra.wavelengths();
    let error=blue.diagnostics.maxRGBError.fold(fn(x)=>x,fn(e)=>1f64);
    return length(blue.reflectance)==36 && blue.diagnostics.source=="estimated-rgb" &&
        blue.diagnostics.observer=="analytic-cie1931/white-balanced-6504K" && error<0.035f64 &&
        f.close(error,0.0000113131238539399f64) && !blue.diagnostics.gamutMapped &&
        blue.diagnostics.requestedRGB==Some(color.unpack(2971046)) && blue.hex==2971046 &&
        f.close(f.value(blue.reflectance,0),0.16791533026388564f64) &&
        f.close(f.value(blue.reflectance,17),0.08346986598205244f64) &&
        f.close(f.value(blue.reflectance,35),0.16609858918666603f64) &&
        length(waves)==36 && f.value(waves,0)==380f64 && f.value(waves,35)==730f64 &&
        paint.swatch(paint.Source.Solved(blue))==Ok(blue);
}
fn test_scalar_and_typed_spectrum_roundtrip()->Bool {
    let a=f.paint(paint.swatch(f.source("{\"name\":\"Measured\",\"wavelengths\":[380,730],\"absorption\":[1,3],\"scattering\":[2,2]}")));
    let expected=spectra.wavelengths().map_indexed(fn(i)=>fn(w)=>1f64+2f64*f64_from_u32(i)/35f64);
    let snapshot=paint.snapshot(a);
    let restored=paint.swatch(paint.Source.Coefficients(snapshot));
    let strong=f.swatch("{\"reflectance\":0.003,\"strength\":1e6,\"scattering\":5}");
    let absorber=f.swatch("{\"absorption\":1,\"scattering\":0}");
    return length(a.reflectance)==36 && a.name=="Measured" && a.hex==8752796 && f.near(a.absorption,expected) &&
        f.near(a.rgb,[0.5215926495486313f64,0.5581406196894285f64,0.6111616812204598f64]) &&
        restored==Ok(a) && a.diagnostics.requestedRGB==None && strong.hex==657930 &&
        f.near(f.paint(paint.swatch(paint.Source.Coefficients(paint.snapshot(strong)))).rgb,strong.rgb) &&
        absorber.rgb==[0f64,0f64,0f64];
}
fn test_absorption_and_scattering_follow_concentration()->Bool {
    let a=f.swatch("{\"reflectance\":0.25}");
    let b=f.swatch("{\"reflectance\":0.75}");
    let mixed=f.paint(paint.mix([paint.component(a,1f64),paint.component(b,1f64)],None));
    let ks=(1.125f64+0.0625f64/1.5f64)/2f64;
    let expected=1f64/(1f64+ks+sqrt(ks*ks+2f64*ks));
    return length(mixed.reflectance)==36 && f.near(mixed.reflectance,buffer_fill(36,expected).freeze()) &&
        mixed.diagnostics.source=="mixture" && length(mixed.rgb)==3 && length(mixed.rgb.filter(fn(x)=>!is_finite(x)))==0;
}
fn test_blue_yellow_is_green_and_reordering_conserves_pigment()->Bool {
    let blue=f.preset("blue");
    let yellow=f.preset("yellow");
    let green=f.paint(paint.mix([paint.component(blue,1f64),paint.component(yellow,1f64)],Some("Leaf")));
    let red=f.value(green.rgb,0);
    let mid=f.value(green.rgb,1);
    let last=f.value(green.rgb,2);
    let display=(f.value(blue.rgb,0)+f.value(yellow.rgb,0))/2f64;
    let exchanged=f.paint(paint.mix([paint.component(yellow,1e300f64),paint.component(blue,1e300f64)],None));
    return mid>red*1.6f64 && mid>last*1.2f64 && math.abs(red-display)>0.2f64 &&
        green.name=="Leaf" && green.hex==3699802 && f.near(green.rgb,exchanged.rgb) &&
        f.near(green.rgb,[0.22013446010475518f64,0.4550944778100074f64,0.3511197674312245f64]) &&
        f.near(f.blend(blue,yellow,0f64).rgb,blue.rgb) && f.near(f.blend(blue,yellow,1f64).rgb,yellow.rgb);
}
fn test_associative_concentrations_and_strength()->Bool {
    let flat=f.swatch("{\"reflectance\":0.4,\"scattering\":1}");
    let dense=f.swatch("{\"reflectance\":0.4,\"scattering\":4}");
    let white=f.preset("white");
    let black=f.preset("black");
    let ab=f.paint(paint.mix([paint.component(flat,1f64),paint.component(white,2f64)],None));
    let nested=f.paint(paint.mix([paint.component(ab,3f64),paint.component(black,4f64)],None));
    let combined=f.paint(paint.mix([paint.component(flat,1f64),paint.component(white,2f64),paint.component(black,4f64)],None));
    let a=f.blend(flat,white,0.5f64);
    let b=f.blend(dense,white,0.5f64);
    return a.rgb!=b.rgb && length(a.rgb)==3 && length(b.rgb)==3 && f.near(flat.rgb,dense.rgb) &&
        f.near(nested.absorption,combined.absorption) && f.near(nested.rgb,combined.rgb) &&
        f.near(f.paint(paint.swatch(paint.Source.Coefficients(paint.snapshot(combined)))).rgb,combined.rgb);
}
fn light(p:paint.Paint)->f64 {
    let rgb=p.rgb.map(fn(x)=>color.linear(x));
    return f.value(color.lab(f.value(rgb,0),f.value(rgb,1),f.value(rgb,2)),0);
}
fn test_tint_shade_and_custom_endpoints()->Bool {
    let blue=f.preset("blue");
    let white=f.preset("white");
    let black=f.preset("black");
    let tint=f.paint(paint.tint(blue,0.5f64,None));
    let shade=f.paint(paint.shade(blue,0.5f64,None));
    return light(tint)>light(blue) && light(shade)<light(blue) && tint.hex==6459603 && shade.hex==2634558 &&
        f.near(f.paint(paint.tint(blue,0f64,None)).rgb,blue.rgb) && f.near(f.paint(paint.tint(blue,1f64,None)).rgb,white.rgb) &&
        f.near(f.paint(paint.shade(blue,1f64,None)).rgb,black.rgb) &&
        f.near(f.paint(paint.shade(blue,0.5f64,Some(white))).rgb,tint.rgb) &&
        f.near(f.paint(paint.tint(blue,0.5f64,Some(black))).rgb,shade.rgb);
}
fn test_coordinates_large_small_and_empty_weights()->Bool {
    let inf=f64_from_bits(9218868437227405312);
    let four=paint.coordinates([1e300f64,2e300f64,3e300f64,4e300f64]).fold(fn(v)=>v,fn(e)=>[]);
    let tiny=paint.coordinates([1e-300f64,2e-300f64,3e-300f64,4e-300f64]).fold(fn(v)=>v,fn(e)=>[]);
    return f.near(four,[0.1f64,2f64/9f64,3f64/7f64]) && f.near(tiny,four) &&
        paint.coordinates([1f64,0f64,0f64,0f64])==Ok([1f64,0f64,0f64]) &&
        paint.coordinates([1f64])==Ok([]) && paint.coordinates([1f64,1e-14f64,0f64])==Ok([1f64/(1f64+1e-14f64),0f64]) &&
        paint.coordinates([])==Err("Paint: weights must be finite and nonnegative") &&
        paint.coordinates([0f64,0f64])==Err("Paint: a mixture needs positive total weight") &&
        paint.coordinates([-1f64,1f64])==Err("Paint: weights must be finite and nonnegative") &&
        paint.coordinates([1f64,inf])==Err("Paint: weights must be finite and nonnegative") &&
        paint.coordinates(buffer_fill(65,1f64).freeze())==Err("Paint: weights must be finite and nonnegative");
}
fn invalid(input:String)->Bool {return paint.swatch(f.source(input)).fold(fn(v)=>false,fn(e)=>true);}
fn test_invalid_sources_and_spectrum_bounds()->Bool {
    return paint.swatch(f.source("{\"reflectance\":1.1}"))==Err("Paint: invalid reflectance spectrum") &&
        invalid("{\"color\":\"#ff00ff\",\"reflectance\":0.4}") && invalid("{\"absorption\":0,\"scattering\":0}") &&
        invalid("{\"color\":\"#112233\",\"strength\":0}") && invalid("{\"reflectance\":0.1,\"strength\":1000001}") &&
        invalid("{\"wavelengths\":[400,700],\"reflectance\":[0.1,0.9]}") && invalid("{\"reflectance\":[1,2]}") &&
        invalid("{\"wavelengths\":[380,440,440,730],\"absorption\":1}") && invalid("{\"absorption\":-1}") &&
        invalid("{\"wavelengths\":[380,730],\"color\":\"#fefefe\"}") && invalid("{\"name\":\"__proto__\",\"absorption\":1}") &&
        invalid("{\"preset\":\"blue\",\"absorption\":0.2}") && invalid("{\"wrong\":true}") &&
        invalid("\"#ccc\"") && invalid("16777216") && invalid("[0,-1,0]") && invalid("[0,null,1]") && invalid("null");
}
fn test_amounts_presets_and_empty_mixtures_fail()->Bool {
    let white=f.preset("white");
    let inf=f64_from_bits(9218868437227405312);
    let nan=f64_from_bits(9221120237041090560);
    return paint.tint(white,2f64,None).fold(fn(v)=>false,fn(e)=>true) &&
        paint.shade(white,-0.1f64,None)==Err("Paint: tint/shade amount must be 0–1") &&
        paint.shade(white,nan,None)==Err("Paint: tint/shade amount must be 0–1") &&
        paint.mix([],None)==Err("Paint: mix needs 1–64 paints") &&
        paint.mix([paint.component(white,0f64)],None)==Err("Paint: a mixture needs positive total weight") &&
        paint.mix([paint.component(white,-1f64)],None)==Err("Paint: weights must be finite and nonnegative") &&
        paint.mix([paint.component(white,inf)],None)==Err("Paint: weights must be finite and nonnegative") &&
        paint.mix([paint.component(white,1f64)],Some("constructor"))==Err("Paint: invalid mixture name") &&
        paint.preset("purple",j.object([]))==Err("Paint: unknown preset") &&
        paint.preset("white",f.json("{\"reflectance\":0.6}"))==Err("Paint: invalid preset options");
}

fn test_strength_reuses_an_rgb_fit_and_keeps_solved_paints_distinct()->Bool {
    let input=[j.text("#2d55a6"),j.number("2971046"),f.json("{\"preset\":\"blue\",\"strength\":4}")];
    let start=paint.batch();
    let result=paint.resolveAll(start,input).fold(fn(g)=>g,fn(e)=>paint.Swatches{paints:[],batch:start});
    let normal=result.paints.at_or(0,f.noPaint());
    let strong=result.paints.at_or(2,f.noPaint());
    let white=f.preset("white");
    let light=f.paint(paint.tint(normal,0.5f64,Some(white)));
    let dense=f.paint(paint.tint(strong,0.5f64,Some(white)));
    return length(result.batch.fits)==1 && length(result.paints)==3 && length(start.fits)==0 &&
        normal==result.paints.at_or(1,f.noPaint()) && f.near(normal.rgb,strong.rgb) &&
        f.near(normal.absorption.map(fn(x)=>x*4f64),strong.absorption) && light.rgb!=dense.rgb &&
        f.value(strong.scattering,15)==4f64;
}
fn test_strength_grid_and_name_limits()->Bool {
    let wavelengths=buffer_fill(512,j.null()).freeze().map_indexed(fn(i)=>fn(n)=>if i==511 {j.number("730")} else {j.number("380")});
    let malformed=j.object([j.Member{key:"wavelengths",value:j.array(wavelengths)},j.Member{key:"absorption",value:j.number("1")}]);
    let short=j.object([j.Member{key:"reflectance",value:j.array(buffer_fill(35,j.number("0.5")).freeze())}]);
    let strong=f.paint(paint.preset("white",f.json("{\"strength\":1000000,\"scattering\":2,\"name\":\"Snow\"}")));
    let unit="📘📘📘📘📘📘📘📘";
    let label=foldl(buffer_fill(8,unit).freeze(),"",fn(piece)=>fn(a)=>string_concat(a,piece));
    let accepted=paint.preset("black",j.object([j.Member{key:"name",value:j.text(label)}]));
    let longName=j.object([j.Member{key:"name",value:j.text(string_concat(label,"!"))}]);
    return strong.name=="Snow" && f.value(strong.scattering,35)==2e6f64 &&
        f.paint(accepted).name==label && paint.preset("black",longName)==Err("Paint: invalid paint name or strength") &&
        paint.swatch(paint.Source.Document(short))==Err("Paint: invalid reflectance spectrum") &&
        paint.swatch(paint.Source.Document(malformed))==Err("Paint: wavelengths must increase and cover 380–730 nm");
}

fn test_sixty_four_constituents_keep_their_order_and_reject_zero_extinction()->Bool {
    let white=paint.component(f.preset("white"),1f64);
    let black=paint.component(f.preset("black"),1f64);
    let all=buffer_fill(48,white).freeze().concat(buffer_fill(16,black).freeze());
    let mixed=f.paint(paint.mix(all,None));
    let trace=paint.component(f.faint(),1f64);
    let expected=[0.5828923764421671f64,0.5828923275376703f64,0.5828922719565365f64];
    return f.near(mixed.rgb,expected) && mixed.name=="Mixture" && length(mixed.scattering)==36 &&
        paint.mix(all.concat([black]),None)==Err("Paint: mix needs 1–64 paints") &&
        trace.paint.rgb==[0f64,0f64,0f64] && paint.mix([trace,trace],None)==
            Err("Paint: mixture coefficients must be finite and have positive extinction");
}

fn estimate(rgb:String)->Bool {
    let p=f.paint(paint.swatch(paint.Source.Document(j.text(rgb))));
    let error=p.diagnostics.maxRGBError.fold(fn(x)=>x,fn(e)=>1f64);
    return length(p.reflectance)==36 && length(p.rgb)==3 && p.diagnostics.source=="estimated-rgb" &&
        length(p.reflectance.filter(fn(x)=>!(x>0f64 && x<=1f64)))==0 &&
        length(p.rgb.filter(fn(x)=>!color.unit(x)))==0 && error<0.035f64;
}
fn test_the_six_original_srgb_estimates_stay_displayable()->Bool {
    let words=["#2d55a6","#f2d02e","#ce4935","#ffffff","#000000","#ff0000"];
    let good=words.filter(fn(word)=>estimate(word));
    let values=spectra.wavelengths().map(fn(w)=>if w<460f64 {j.number("1")} else {j.number("0")});
    let raw=j.object([j.Member{key:"reflectance",value:j.array(values)}]);
    let clipped=f.paint(paint.swatch(paint.Source.Document(raw)));
    return length(good)==6 && clipped.diagnostics.gamutMapped && clipped.diagnostics.requestedRGB==None &&
        clipped.rgb==[0f64,0f64,0f64] && clipped.hex==0;
}
