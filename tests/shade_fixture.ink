module Studio.ShadeFixture;

import "std:json" as j;
import "../src/portauthor_data_text.ink" as data;
import "../src/shade_paint.ink" as p;
import "../src/js_math.ink" as math;

fn json(text:String)->j.Json {return data.parse(text).fold(fn(v)=>v,fn(issue)=>j.null());}
fn source(text:String)->p.Source {return p.Source.Document(json(text));}
fn noPaint()->p.Paint {
    let diagnostics=p.Diagnostics{source:"",observer:"",gamutMapped:false,requestedRGB:None,maxRGBError:None};
    return p.Paint{name:"",rgb:[],hex:16777216,reflectance:[],absorption:[],scattering:[],diagnostics:diagnostics};
}
fn paint(result:Result<p.Paint,String>)->p.Paint {return result.fold(fn(v)=>v,fn(e)=>noPaint());}
fn preset(name:String)->p.Paint {return paint(p.preset(name,j.object([])));}
fn swatch(text:String)->p.Paint {return paint(p.swatch(source(text)));}
fn value(a:List<f64>,i:u32)->f64 {return a.at_or(i,f64_from_bits(9221120237041090560));}
fn close(a:f64,b:f64)->Bool {return math.abs(a-b)<1e-10f64;}
fn near(a:List<f64>,b:List<f64>)->Bool {
    var equal:Bool=length(a)>0 && length(a)==length(b);
    var i:u32=0;
    for x in a {
        equal=equal && close(x,value(b,i));
        i=i+1;
    }
    return equal;
}
fn blend(a:p.Paint,b:p.Paint,t:f64)->p.Paint {
    return paint(p.mix([p.component(a,1f64-t),p.component(b,t)],None));
}
// Number.MIN_VALUE is positive, but half of it rounds to zero. A
// mixture of two such absorbers must fail before any RGB conversion.
fn faint()->p.Paint {
    let a=buffer_fill(36,f64_from_bits(1)).freeze();
    let s=buffer_fill(36,0f64).freeze();
    return paint(p.swatch(p.Source.Coefficients(p.Snapshot{name:"Trace",absorption:a,scattering:s})));
}
