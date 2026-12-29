module Studio.GeometryRetainedFixture;
import "../src/geometry_retained.ink" as d;
import "../src/rig.ink" as v;

// Same controls, segment order and local attachment times as the Studio
// ee23e527 retained-splines and geometry-authoring registrations.
fn at(id:String,spline:String,segment:String,t:f64)->d.Attachment {
    return d.Attachment{id:id,spline:spline,segment:segment,t:t};
}
fn guide()->d.Document {
    let a=d.Point{..d.point("a",v.point(-2f64,-0.5f64,0f64)),outHandle:v.point(0.9f64,0.8f64,-0.4f64),radius:0.04f64,tilt:0.3f64};
    let b=d.Point{..d.point("b",v.point(0.2f64,0.8f64,0.6f64)),inHandle:v.point(-1.2f64,0.37f64,0.3f64),
        outHandle:v.point(0.84f64,-0.6f64,0.2f64),radius:0.18f64,tilt:1.8f64};
    let c=d.Point{..d.point("c",v.point(2f64,-0.4f64,-0.3f64)),inHandle:v.point(-0.43f64,0.2f64,0.7f64),radius:0.1f64,tilt: -0.2f64};
    let path=d.spline("guide",[a,b,c],[d.segment("reach","a","b"),d.segment("fall","b","c")]);
    return d.document("fixture",[path],[at("sensor","guide","reach",0.17f64),at("seam","guide","reach",0.41f64),
        at("bond","guide","reach",0.73f64),at("existing-start","guide","fall",0f64),at("end","guide","fall",1f64)]);
}
fn wire()->d.Spline {
    let root=d.Point{..d.point("root",v.zero()),outHandle:v.point(1f64/3f64,0f64,0f64)};
    let tip=d.Point{..d.point("tip",v.point(1f64,0f64,0f64)),inHandle:v.point(-1f64/3f64,0f64,0f64)};
    return d.spline("wire",[root,tip],[d.segment("span","root","tip")]);
}
fn beam()->d.Document {return d.document("beam",[wire()],[at("jewel","wire","span",0.6f64)]);}
fn square()->d.Document {
    let points=[d.point("i",v.zero()),d.point("j",v.point(1f64,0f64,0f64)),d.point("k",v.point(1f64,1f64,0f64)),
        d.point("l",v.point(0f64,1f64,0f64))];
    let segments=[d.segment("bottom","i","j"),d.segment("right","j","k"),d.segment("top","k","l"),d.segment("left","l","i")];
    let loop=d.Spline{..d.spline("loop",points,segments),closed:true};
    return d.document("fixture",[loop],[at("back","loop","right",1f64),at("next","loop","top",0f64)]);
}
fn directed()->d.Document {
    let a=d.Point{..d.point("a",v.zero()),inHandle:v.point(0f64,-0.4f64,0f64),tilt:0.7f64};
    let b=d.Point{..d.point("b",v.point(-2f64,0f64,0f64)),outHandle:v.point(0.5f64,0f64,0f64)};
    let c=d.point("c",v.point(2f64,1f64,0f64));
    let end=d.Point{..d.point("d",v.zero()),inHandle:v.point(0.25f64,0.5f64,0f64),tilt:0.7f64};
    let west=d.spline("west",[a,b],[d.segment("west-segment","a","b")]);
    let east=d.spline("east",[c,end],[d.segment("east-segment","c","d")]);
    return d.document("fixture",[west,east],[at("a-attach","west","west-segment",0.24f64),at("b-attach","east","east-segment",0.37f64)]);
}
fn rolled()->d.Document {
    let points=wire().points.map(fn(p)=>d.Point{..p,tilt:1.5707963267948966f64});
    return d.Document{..beam(),splines:[d.Spline{..wire(),points:points}]};
}
