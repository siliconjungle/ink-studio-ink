module Studio.MediaGraphImpulseTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_impulse.ink" as ir;
import "../src/media_graph_audio.ink" as audio;
import "../src/portmedia_core.ink" as core;
import "../src/js_math.ink" as m;

fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-12f64;}
fn pcm(rate:u32,channels:u32,data:List<f64>)->audio.Audio {
    return audio.Audio{sampleRate:rate,channels:channels,samples:data};
}
fn mono()->audio.Audio {return pcm(8000,1,[0.75f64,-0.5f64,0.25f64]);}
fn test_additive_mono_impulse_preserves_unused_output_and_reuses_plan()->Bool {
    let plan=ir.prepareImpulseResponse("echo",mono(),8000f64);
    let data=[0.2f64,-0.1f64,0.4f64,0.3f64,0f64,-0.1f64];
    let initial=buffer_fill(16,0.125f64).freeze();
    let full=plan.fold(fn(p)=>ir.block(p,data,initial,false),fn(e)=>ir.Render{samples:[],report:j.null()});
    let short=plan.fold(fn(p)=>ir.block(p,data,initial.take(4),false).samples,fn(e)=>[]);
    return plan.fold(fn(p)=>p.cost==26f64 && p.tail==2,fn(e)=>false) && full.samples.take(4)==short &&
        near(short.at_or(0,0f64),0.275f64) && near(short.at_or(3,0f64),0.4f64) &&
        near(full.samples.at_or(4,0f64),-0.025f64) && near(full.samples.at_or(9,0f64),0.1f64) &&
        full.samples.drop(10)==initial.drop(10) && d.text(full.report,"impulse")=="echo" &&
        v.index(full.report,"impulseFrames")==3 && v.index(full.report,"fftSize")==64 &&
        v.index(full.report,"partitions")==1 && v.index(full.report,"predelayFrames")==0;
}
fn test_stereo_upsampling_retains_independent_channels_and_edge_weights()->Bool {
    let source=pcm(8000,2,[1f64,-0.5f64,0.25f64,0.1f64,-0.75f64,0.5f64]);
    let plan=ir.prepareImpulseResponse("echo",source,16000f64);
    let input=[1f64,1f64,0f64,0f64];
    let data=plan.fold(fn(p)=>ir.block(p,input,buffer_fill(18,0f64).freeze(),false).samples,fn(e)=>[]);
    return plan.fold(fn(p)=>p.tail==5,fn(e)=>false) && near(data.at_or(0,0f64),1f64) &&
        near(data.at_or(1,0f64),-0.5f64) && near(data.at_or(2,0f64),0.8834217563071551f64) &&
        near(data.at_or(3,0f64),-0.33156016684727907f64) && near(data.at_or(10,0f64),-0.7711689622630497f64) &&
        near(data.at_or(11,0f64),0.44858467527282353f64) && data.drop(14)==[0f64,0f64,0f64,0f64];
}
fn test_bandlimited_downsampling_accumulates_in_float32_destination()->Bool {
    let response=pcm(16000,1,[0.4f64,0.1f64,-0.1f64,-0.25f64,0.3f64,-0.25f64,0.2f64,0.5f64]);
    let plan=ir.prepareImpulseResponse("echo",response,8000f64);
    let input=[1f64,-0.5f64,0.2f64,0.9f64,0f64,0f64,0.5f64,0.1f64];
    let data=plan.fold(fn(p)=>ir.block(p,input,buffer_fill(14,0.1f64).freeze(),true).samples,fn(e)=>[]);
    return data==[0.3870953321456909f64,-0.04354765638709068f64,0.12974612414836884f64,0.37222224473953247f64,
        0.006044045090675354f64,0.11930504441261292f64,0.4325619637966156f64,-0.05421898514032364f64,
        0.12750324606895447f64,0.28326141834259033f64,0.055789317935705185f64,0.09115786105394363f64,
        0.2033492922782898f64,0.12066985666751862f64];
}
fn decay(i:u32)->f64 {
    let t=f64_from_u32(i);
    return m.exp(-0.12f64*t)*m.cos(0.26f64*t);
}
fn test_overlap_add_spills_into_second_block_then_stops_at_exact_tail()->Bool {
    let response=pcm(8000,1,core.indices(65).map(fn(i)=>decay(i)));
    let plan=ir.prepareImpulseResponse("echo",response,8000f64);
    let input=core.indices(202).map(fn(i)=>m.sin(f64_from_u32(i+1)*0.137f64)*0.42f64);
    let data=plan.fold(fn(p)=>ir.block(p,input,buffer_fill(340,0.1f64).freeze(),false).samples,fn(e)=>[]);
    return plan.fold(fn(p)=>p.tail==64 && p.plan.size==256 && p.cost==32f64,fn(e)=>false) &&
        near(data.at_or(0,0f64),0.15736017413057007f64) && near(data.at_or(125,0f64),-1.9147799640539485f64) &&
        near(data.at_or(255,0f64),0.10837801304445337f64) && near(data.at_or(256,0f64),0.0947276594706924f64) &&
        near(data.at_or(329,0f64),0.09993465007374971f64) && data.drop(330)==buffer_fill(10,0.1f64).freeze();
}
fn fails(source:audio.Audio,rate:f64)->Bool {
    return ir.prepareImpulseResponse("x",source,rate).fold(fn(x)=>false,fn(e)=>true);
}
fn test_maximum_partition_plan_step_bounds_and_duration_limits()->Bool {
    let full=ir.prepareImpulseResponse("room",pcm(48000,1,buffer_fill(262144,0f64).freeze()),48000f64);
    let tiny=ir.prepareImpulseResponse("fast",mono(),1024000f64);
    return full.fold(fn(p)=>p.cost==112f64 && p.tail==262143 && p.plan.partitions==8 && p.plan.size==65536,fn(e)=>false) &&
        tiny.fold(fn(p)=>p.plan.frames==384,fn(e)=>false) && !fails(mono(),500f64) &&
        fails(mono(),1024001f64) && fails(mono(),499f64) && fails(pcm(8000,1,[]),8000f64) &&
        fails(pcm(8000,3,[0f64,0f64,0f64]),8000f64) && fails(pcm(8000,2,[0f64]),8000f64) &&
        fails(pcm(8000,1,buffer_fill(64001,0f64).freeze()),8000f64) &&
        fails(pcm(48000,1,buffer_fill(262145,0f64).freeze()),48000f64);
}
