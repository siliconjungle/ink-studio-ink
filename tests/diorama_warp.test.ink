module Studio.DioramaWarpTest;
import "../src/diorama_warp.ink" as warp;
import "../src/geometry_math.ink" as g;
import "../src/portauthor_data_text.ink" as parser;
import "../src/rig.ink" as r;

record Sample {bound:warp.Bound,reach:f64,values:List<f64>,}
fn source()->warp.Bound {return warp.Bound{center:r.point(1.3f64,0.5f64,-0.2f64),radius:1.2f64};}
fn near(a:f64,b:f64)->Bool {return a-b<1e-12f64&&b-a<1e-12f64;}
fn read(text:String)->Result<warp.Warp,String> {
    let row=parser.parse(text)?;
    return warp.make(row,source(),0f64);
}
pub fn probe(text:String,queries:List<r.Point>)->Result<Sample,String> {
    let w=read(text)?;
    let bound=warp.bounds(w,source());
    let values=queries.map(fn(p)=>(g.dist(warp.inverse(w,p),source().center)-source().radius)/w.lip);
    return Ok(Sample{bound:bound,reach:w.reach,values:values});
}
fn sample(text:String)->Sample {
    let query=r.point(0.2f64,-0.7f64,0.3f64);
    return probe(text,[query]).fold(fn(v)=>v,fn(e)=>Sample{bound:source(),reach:0f64,values:[]});
}
fn test_stretch_uses_smallest_factor_for_distance_and_largest_for_sampling()->Bool {
    let spec="{\"kind\":\"warp\",\"stretch\":[2,0.7,3],\"centre\":[0.4,0.1,0.7]}";
    let a=sample(spec);
    return read(spec).fold(fn(w)=>w.sampleScale==3f64&&w.lip==1f64/0.7f64,fn(e)=>false) &&
        g.dist(a.bound.center,r.point(2.2f64,0.38f64,-2f64))<1e-12f64 && near(a.bound.radius,4.40744824132967f64) &&
        near(a.values.at_or(0,0f64),0.5544214252194748f64);
}
fn test_bend_twist_and_taper_use_source_envelope_samples()->Bool {
    let a=sample("{\"kind\":\"warp\",\"bend\":-0.6,\"centre\":[0.4,0.1,0.7]}");
    let b=sample("{\"kind\":\"warp\",\"twist\":0.2,\"wide\":1,\"centre\":[0.4,0.1,0.7]}");
    let c=sample("{\"kind\":\"warp\",\"taper\":[0.4,1.5],\"centre\":[0.4,0.1,0.7]}");
    return near(a.bound.radius,2.650880457646618f64)&&near(a.values.at_or(0,0f64),0.38004626248454465f64) &&
        near(b.bound.radius,2.635939521288217f64)&&near(b.values.at_or(0,0f64),0.4442402741625791f64) &&
        near(c.bound.radius,2.8142494558940574f64)&&near(c.values.at_or(0,0f64),0.2586474125047755f64);
}
fn test_polar_axis_and_mirror_use_the_source_side()->Bool {
    let a=sample("{\"kind\":\"fold\",\"polar\":4,\"axis\":\"x\",\"centre\":[0.4,0.1,0.7]}");
    let b=sample("{\"kind\":\"fold\",\"polar\":5,\"centre\":[0.4,0.1,0.7]}");
    let c=sample("{\"kind\":\"fold\",\"mirror\":\"x\",\"centre\":[0.4,0.1,0.7]}");
    return near(a.bound.radius,2.18488578017961f64)&&near(a.values.at_or(0,0f64),-0.09546389828127366f64) &&
        near(b.bound.radius,2.472792206135786f64)&&near(b.values.at_or(0,0f64),0.25657572560655195f64) &&
        near(c.bound.center.x,0.4f64)&&near(c.bound.radius,2.1f64);
}
fn test_repetition_keeps_negative_step_and_ignores_unrelated_rotation_center()->Bool {
    let spec="{\"kind\":\"fold\",\"repeat\":[2,-3,2],\"count\":[2,3,2],\"centre\":[0.4,0.1,0.7]}";
    let a=sample(spec);
    let last=read(spec).fold(fn(w)=>warp.forward(w,source().center,w.copies-1),fn(e)=>r.zero());
    return near(a.bound.radius,4.5166247903554f64)&&near(a.values.at_or(0,0f64),0.50293863659264f64)&&
        last==r.point(3.3f64,-5.5f64,1.8f64) && read("{\"kind\":\"fold\",\"repeat\":[1,0,1],\"count\":[0,1,1]}")==Err("Invalid repeat counts");
}
