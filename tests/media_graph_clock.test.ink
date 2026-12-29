module Studio.MediaGraphClockTests;
import "../src/media_graph_clock.ink" as c;
import "../src/animation_clock.ink" as time;
import "../src/animation_timecode.ink" as tc;

fn test_clock_defaults_and_snapped_frames()->Bool {
    let s=c.defaults();
    let negative=c.Options{..s,time:Some(-0.2f64),origin:Some(0.1f64),fps:Some(c.rate(10f64))};
    return c.clock(s)==Ok(c.Frame{frame:0f64,fps:24f64,start:0f64,end:1f64/24f64}) &&
        c.clock(negative).fold(fn(f)=>f.frame==-3f64,fn(e)=>false) &&
        c.clock(c.at(-1f64,c.ratio(30000f64,1001f64))).fold(fn(f)=>f.start==-1001f64/30000f64 && f.end==0f64,fn(e)=>false);
}
fn test_clock_validates_fps_and_index()->Bool {
    let s=c.defaults();
    return c.clock(c.at(1.5f64,c.rate(24f64)))==Err("Invalid media frame index") &&
        c.clock(c.at(-1000000001f64,c.rate(24f64)))==Err("Invalid media frame index") &&
        c.clock(c.at(0f64,c.rate(1000.1f64)))==Err("Invalid media frame rate or clock") &&
        c.clock(c.at(0f64,c.ratio(23.5f64,1f64)))==Err("Invalid media frame rate or clock") &&
        c.clock(c.at(0f64,c.ratio(1f64,0f64)))==Err("Invalid media frame rate or clock") &&
        c.clock(c.Options{..s,time:Some(1e10f64)})==Err("Invalid media frame rate or clock") &&
        c.clock(c.at(0f64,c.rate(23.5f64))).fold(fn(f)=>f.fps==23.5f64,fn(e)=>false);
}
fn test_take_priority_and_local_clock_override()->Bool {
    let take=c.Take{frame:7,picture:tc.div(time.read(30000f64),time.read(1001f64))};
    let context=c.Context{time:2f64,take:Some(take)};
    let inherited=c.mediaTime(c.defaults(),context);
    let own=c.mediaTime(c.Options{..c.defaults(),origin:Some(0f64)},context);
    return c.clock(inherited).fold(fn(f)=>f.frame==7f64 && f.start==7007f64/30000f64,fn(e)=>false) &&
        c.clock(own).fold(fn(f)=>f.frame==48f64,fn(e)=>false) &&
        c.span(inherited,c.timestamp(tc.div(time.read(1f64),time.read(3f64))),48000,0)
            .fold(fn(r)=>r.firstSample==-4789f64 && r.endSample==-3188f64,fn(e)=>false);
}
fn test_sample_boundary_large_negative_product()->Bool {
    let fps=c.ratio(999999937f64,999999929f64);
    let first=c.at(-999999999f64,fps);
    let next=c.at(-999999998f64,fps);
    let a=c.span(first,c.seconds(0f64),768000,0);
    let b=c.span(next,c.seconds(0f64),768000,0);
    let positive=c.span(c.at(999999999f64,fps),c.seconds(0f64),768000,0);
    return c.clock(first).fold(fn(x)=>x.frame==-999999999f64,fn(e)=>false) &&
        positive.fold(fn(x)=>x.firstSample==767999993087999f64 && x.endSample==767999993855999f64,fn(e)=>false) &&
        a.fold(fn(x)=>b.fold(fn(y)=>x.endSample==y.firstSample && x.firstSample==-767999993088000f64,fn(e)=>false),fn(e)=>false);
}
