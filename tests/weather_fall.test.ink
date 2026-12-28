module Studio.WeatherFallTests;
import "../src/rig.ink" as r;
import "../src/splat_builder.ink" as b;
import "../src/weather_fall.ink" as w;

// kit/kz-weather.js and builder.js ee23e527, renderMetadata false.
// A high east bank and the circular footprint reject different samples.
fn setup(kind:String)->w.Options {
    return w.Options{..w.defaults(),kind:kind,seed:4f64,n:9,rad:2f64,top:3f64,cols:[1,3],windX:3f64,windZ: -1f64};
}
fn start()->b.Builder {return b.makeBuilder(8187,[0x0b1114,0x1c3626,0x356b36,0x82b552]);}
fn ground(x:f64,z:f64)->f64 {return choose(x>0f64,3f64,0.2f64*z);}
fn compare(batch:w.Batch,expected:List<f32>,n:u32,last:f32,range:Option<w.Range>)->Bool {
    let world=b.finish(batch.next);
    var same:Bool=true;
    for i in 0..16 {if world.data.at_or(i,-999.0)!=expected.at_or(i,0.0) {same=false;}}
    return same && world.issue==None && batch.laid==n && world.count==n && batch.descriptor==range &&
        world.data.at_or(16*(n-1),0.0)==last;
}
fn rows(o:w.Options,expected:List<f32>,n:u32,last:f32,range:Option<w.Range>)->Bool {
    return compare(w.fall(start(),o,ground),expected,n,last,range);
}
fn test_slanted_rain_and_rejections()->Bool {
    return rows(setup("rain"),[-1.0083364248275757,3.0,0.8900600671768188,1.1,0.0009308571461588144,
        -0.0023605714086443186,-0.00026228572824038565,2504220.0,0.007225714158266783,0.0007868571556173265,
        0.00023142856662161648,18.0,0.660228967666626,8.94200325012207,2.821988105773926,0.0],6,-1.410787582397461,None);
}
fn test_profile_and_spatial_rain()->Bool {
    let rain=w.Options{..setup("rain"),profile:true};
    let expected:List<f32>=[-1.0083364248275757,3.0,0.8900600671768188,1.1,0.000144,0.0,0.0,2504220.0,
        0.0081,0.0,0.000144,18.0,0.660228967666626,8.94200325012207,2.821988105773926,0.0];
    return rows(w.Options{..rain,worldSpace:true},expected,6,-1.410787582397461,
        Some(w.Range{first:0,end:6,spatial:true,profile:true}));
}
fn test_wind_flag_for_profile_rain()->Bool {
    let rain=w.Options{..setup("rain"),profile:true};
    let q=w.fall(start(),rain,ground);
    return q.descriptor==None && b.finish(q.next).data.at_or(11,0.0)==8210.0;
}
fn test_leaf_orientation()->Bool {
    return rows(setup("leaf"),[-1.0083364248275757,3.0,0.8900600671768188,3.0,0.004870600998401642,
        -0.0002626465866342187,-0.0002616222482174635,2504220.0,0.002553566126152873,-0.0023372825235128403,
        0.002571833087131381,31.0,0.660228967666626,0.8826009035110474,2.821988105773926,0.48164069652557373],
        5,-0.19688335061073303,None);
}
fn test_snow_range_and_sway()->Bool {
    return rows(setup("snow"),[-1.0083364248275757,3.0,0.8900600671768188,2.2,0.000625,0.0,0.0,2504220.0,
        0.000625,0.0,0.000625,31.0,0.660228967666626,0.5884006023406982,2.821988105773926,0.16513395309448242],
        7,-0.19688335061073303,Some(w.Range{first:0,end:7,spatial:false,profile:false}));
}
fn appended()->w.Batch {
    let o=w.Options{..setup("rain"),worldSpace:true};
    let empty=start();
    let ink=b.swatch(empty.settings,0,1f64);
    return w.fall(b.iso(empty,r.zero(),0.1f64,ink),o,ground);
}
fn test_appended_rain_range()->Bool {
    let q=appended();
    return q.descriptor==Some(w.Range{first:1,end:7,spatial:true,profile:false}) &&
        b.finish(q.next).moving==[1,2,3,4,5,6];
}
