module Studio.MediaGraphLayerTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_audio.ink" as audio;
import "../src/media_graph_assets.ink" as assets;
import "../src/media_graph_layers.ink" as layers;
import "../src/media_graph_records.ink" as v;
import "../src/js_math.ink" as m;

fn single()->audio.Audio {return audio.Audio{sampleRate:8000,channels:1,samples:[0.25f64]};}
fn pair()->audio.Audio {
    var samples:Buffer<f64>=Buffer.empty();
    for i in 0..176 {
        let sine=0.95f64*m.sin(6.283185307179586f64*440f64*f64_from_u32(i)/8000f64);
        let x=if i==96 {-m.abs(sine)} else {sine};
        samples=samples.push(x);
        samples=samples.push(-x);
    }
    return audio.Audio{sampleRate:8000,channels:2,samples:samples.freeze()};
}
fn options()->j.Json {
    return j.object([v.whole("size",128),v.whole("hop",32),v.whole("timeMedian",7),v.whole("frequencyMedian",5)]);
}
fn clip(source:j.Json,index:u32)->j.Json {return v.rows(source,"clips").at_or(index,j.null());}
fn asset(rows:List<assets.Asset>,name:String)->List<f64> {
    return assets.get(rows,name).fold(fn(a)=>a.samples,fn(e)=>[]);
}
fn test_tiny_graph_split_defaults_to_original_grid()->Bool {
    let result=layers.separateHarmonicPercussive(single(),j.object([]));
    let data=result.fold(fn(x)=>x.harmonic.samples,fn(e)=>[]);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    return length(data)==1 && data==[0.125f64] && result.fold(fn(x)=>x.percussive.samples==[0.125f64],fn(e)=>false) &&
        v.index(report,"timeMedian")==21 && v.index(report,"frequencyMedian")==13 && v.index(report,"size")==512 &&
        v.index(report,"hop")==128 && v.value(report,"layerGain")==1f64;
}
fn test_tiny_session_emits_hit_zero_and_two_complete_takes()->Bool {
    let result=layers.session(single(),j.object([]));
    let source=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let media=result.fold(fn(x)=>x.assets,fn(e)=>[]);
    let attack=v.rows(report,"hits").at_or(0,j.null());
    let shot=v.rows(d.get(source,"picture"),"shots").at_or(0,j.null());
    return v.key(source)=="separated-audio" && v.index(shot,"frames")==1 && v.key(clip(source,0))=="harmonic" &&
        v.key(clip(source,1))=="hit-0" && v.key(attack)=="hit-0" && v.value(attack,"sample")==0f64 &&
        m.abs(v.value(attack,"strength")-0.1748965303483598f64)<1e-12f64 &&
        asset(media,"harmonic")==[0.125f64] && asset(media,"percussive")==[0.125f64];
}
fn aligned(source:List<f64>,h:List<f64>,p:List<f64>,restore:f64)->Bool {
    var ok:Bool=length(source)==length(h) && length(h)==length(p);
    var i:u32=0;
    for x in source {
        let a=h.at_or(i,0f64);
        let b=p.at_or(i,0f64);
        ok=ok && m.abs((a+b)*restore-x)<1e-14f64 && m.abs(a)<=1f64 && m.abs(b)<=1f64;
        if rem_or(i,2,0)==0 {
            ok=ok && m.abs(a+h.at_or(i+1,1f64))<1e-14f64 && m.abs(b+p.at_or(i+1,1f64))<1e-14f64;
        }
        i=i+1;
    }
    return ok;
}
fn test_stereo_mask_reconstruction_and_clipped_component_headroom()->Bool {
    let source=pair();
    let result=layers.split(source,options());
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let gain=v.value(report,"layerGain");
    let h=result.fold(fn(x)=>x.harmonic.samples,fn(e)=>[]);
    let p=result.fold(fn(x)=>x.percussive.samples,fn(e)=>[]);
    return m.abs(gain-0.7025866824570903f64)<1e-12f64 && v.value(report,"percussivePeak")==1f64 &&
        m.abs(h.at_or(192,0f64)-0.3443651563261033f64)<1e-12f64 && aligned(source.samples,h,p,1f64/gain);
}
fn test_detected_editorial_sections_preserve_handles_and_gain()->Bool {
    let detect=j.object([v.whole("size",64),v.whole("hop",8),v.whole("minGap",0),v.num("minStrength",0.02f64)]);
    let config=j.object([d.member("separation",options()),d.member("detect",detect),v.num("tail",0.1f64)]);
    let result=layers.separateEditorial(pair(),config);
    let source=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let second=clip(source,2);
    let first=clip(source,1);
    let restore=v.value(report,"restoreGain");
    let shot=v.rows(d.get(source,"picture"),"shots").at_or(0,j.null());
    return v.index(shot,"frames")==4 && restore==1f64/v.value(report,"layerGain") && v.value(second,"gain")==restore &&
        v.rows(report,"hits").map(fn(x)=>v.key(x))==["hit-0","hit-94"] && v.key(second)=="hit-94" &&
        v.index(d.get(second,"spot"),"samples")==94 && v.index(d.get(d.get(first,"takes"),"main"),"toSample")==80 &&
        v.index(d.get(d.get(second,"takes"),"main"),"fromSample")==47 &&
        v.index(d.get(second,"fades"),"inSamples")==32 && v.index(d.get(first,"fades"),"outSamples")==32;
}
fn test_disabled_detection_supplies_a_percussion_lead()->Bool {
    let o=j.object([d.member("separation",options()),v.flag("detect",false),v.str("id","fixed")]);
    let result=layers.session(single(),o);
    let source=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    return v.key(source)=="fixed" && length(v.rows(source,"clips"))==2 && v.key(clip(source,1))=="percussion-lead" &&
        !d.has(clip(source,1),"fades") && result.fold(fn(x)=>v.rows(x.report,"hits")==[],fn(e)=>false);
}
fn rejects(fields:List<j.Member>)->Bool {return layers.split(single(),j.object(fields)).fold(fn(x)=>false,fn(e)=>true);}
fn test_reject_malformed_mask_dimensions_session_and_input()->Bool {
    let bad=layers.separateHarmonicPercussive(single(),j.object([v.whole("frequencyMedian",10)]));
    let empty=audio.Audio{..single(),samples:[]};
    let invalid=j.object([d.member("detect",j.object([v.str("name","unknown")]))]);
    return bad==Err("Invalid harmonic/percussive FFT, median windows or mask settings") && rejects([v.whole("size",192)]) &&
        rejects([v.whole("hop",0)]) && rejects([v.whole("timeMedian",65)]) && rejects([v.num("balance",0.24f64)]) &&
        rejects([v.num("sharpness",4.1f64)]) && layers.split(empty,options()).fold(fn(x)=>false,fn(e)=>true) &&
        layers.separateEditorial(single(),invalid)==Err("Invalid separated session settings") &&
        layers.session(single(),j.object([v.whole("tail",9)]))==Err("Invalid separated session ID or tail");
}
