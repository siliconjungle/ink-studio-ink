module Studio.RenderTableFixture;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "../src/render_color_stages.ink" as c;
import "../src/js_math.ink" as math;

// Input to the pinned ColorLUT.prepare, ColorSpace.prepare and
// color-stages.js upload probes. Each consecutive pair is one row
// along red. The deliberately asymmetric corners distinguish all
// three axes, the six tetrahedra and the trilinear result.
fn numbers(row:List<String>)->json.Json {return json.array(row.map(fn(s)=>f.number(s)));}
fn key(name:String,value:String)->json.Member {return f.pair(name,json.text(value));}
fn data()->json.Json {
    return numbers(["0","0.125","0.04","0.8","0.25","0.1",
        "0.2","1","0.2","0.75","0.6","0.15",
        "0.01","0.5","0.96","0.91","0.16","0.69",
        "0.2","0.98","0.81","1","0.88","0.89"]);
}
fn document(extra:List<json.Member>)->json.Json {
    return json.object([f.pair("size",f.number("2")),key("title","Cloud"),f.pair("data",data())].concat(extra));
}
fn low()->json.Json {return numbers(["-0.25","0","0.1"]);}
fn high()->json.Json {return numbers(["0.75","2","0.9"]);}
fn p3Input()->json.Json {
    let range=json.object([f.pair("min",low()),f.pair("max",high())]);
    return json.object([key("space","display-p3-linear"),f.pair("range",range)]);
}
fn wide()->json.Json {
    let output=json.object([key("space","display-p3"),f.pair("range",numbers(["-0.1","1.1"]))]);
    return json.object([f.pair("input",p3Input()),f.pair("output",output)]);
}
fn wideTable()->json.Json {
    return document([f.pair("color",wide()),f.pair("domainMin",low()),f.pair("domainMax",high())]);
}
fn linear()->json.Json {return json.object([key("input","srgb-linear"),key("output","srgb-linear")]);}
fn near(a:c.RGB,b:c.RGB)->Bool {
    return math.abs(a.r-b.r)<1e-10f64 && math.abs(a.g-b.g)<1e-10f64 && math.abs(a.b-b.b)<1e-10f64;
}
fn unit()->c.RGB {return c.rgb(0.2f64,0.45f64,0.6f64);}
fn extended()->c.RGB {return c.rgb(-0.3f64,0.7f64,1.2f64);}

// color-curves.js prepare with an explicit output contract. Numbers
// in stop triples are authored units. Packed hex values start in sRGB.
fn two(a:String,b:String,x:String,y:String)->json.Json {
    return f.obj("stops",json.array([numbers([a,b]),numbers([x,y])]));
}
fn ramp()->json.Json {
    let a=json.array([f.number("0"),json.text("#224466")]);
    let b=json.array([f.number("0.5"),numbers(["0.15","0.95","1.05"])]);
    let d=json.array([f.number("1"),json.text("#996644")]);
    let ribbon=f.obj("stops",json.array([a,b,d]));
    let channels=f.obj("green",two("-1","-1","2","1.9"));
    return json.object([f.pair("color",wide()),f.pair("ramp",ribbon),f.pair("channels",channels)]);
}
fn redOnly()->json.Json {
    let channels=f.obj("red",two("-0.25","-0.05","0.75","0.9"));
    return json.object([f.pair("color",wide()),f.pair("channels",channels)]);
}
fn bezier()->json.Json {
    let a=json.object([f.pair("at",f.number("-1")),f.pair("value",f.number("-1")),
        key("interpolation","bezier"),f.pair("out",numbers(["0","-0.2"]))]);
    let b=json.object([f.pair("at",f.number("1")),f.pair("value",f.number("1.15")),
        f.pair("in",numbers(["0.8","1.2"]))]);
    let stops=f.obj("stops",json.array([a,b]));
    return json.object([f.pair("color",json.object([])),f.pair("channels",f.obj("blue",stops))]);
}
fn curve(doc:json.Json,extra:List<json.Member>)->json.Json {
    return json.object([key("type","curves"),f.pair("curves",doc)].concat(extra));
}
