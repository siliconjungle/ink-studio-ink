module Studio.GraphImageFixtures;
import "../src/graph_images.ink" as g;
import "../src/js_math.ink" as m;

// A failed construction has no samples and cannot pass g.valid.
fn empty()->g.Image {
    let r=g.raster(0,0,0,[]);
    return g.wrap(r,g.resolved(r,g.settings("data")));
}
fn image(value:Result<g.Image,String>)->g.Image {return value.fold(fn(i)=>i,fn(e)=>empty());}
fn failed(value:Result<g.Image,String>)->Bool {return value.fold(fn(i)=>false,fn(e)=>true);}
fn ok(value:Result<Bool,String>)->Bool {return value.fold(fn(b)=>b,fn(e)=>false);}
fn gray(data:List<f64>)->g.Image {return image(g.declare(g.raster(length(data),1,1,data),g.settings("data")));}
fn mask(data:List<f64>)->g.Image {return image(g.declare(g.raster(length(data),1,1,data),g.settings("mask")));}
fn bytes(channels:u32,data:List<f64>)->g.Image {
    let r=g.raster(quot_or(length(data),channels,0),1,channels,data);
    return image(g.declare(g.Raster{..r,storage:"unorm8"},g.settings("color")));
}
fn close(a:f64,b:f64,tolerance:f64)->Bool {return is_finite(a) && is_finite(b) && m.abs(a-b)<=tolerance;}
fn near(a:List<f64>,b:List<f64>,tolerance:f64)->Bool {
    var good:Bool=length(a)==length(b);
    var i:u32=0;
    for x in a {if !close(x,b.at_or(i,0f64),tolerance) {good=false;} i=i+1;}
    return good;
}
fn p3()->g.Image {
    let r=g.Raster{..g.raster(1,1,4,[16384f64,8192f64,0f64,32768f64]),storage:"unorm16"};
    return image(g.declare(r,g.Settings{..g.settings("color"),colorSpace:Some("display-p3"),alpha:Some("premultiplied")}));
}
fn value(result:Result<g.Value,String>)->g.Image {return result.fold(fn(v)=>v.value,fn(e)=>empty());}
fn height(data:List<f64>,units:String)->g.Image {
    return image(g.declare(g.raster(length(data),1,1,data),g.Settings{..g.settings("height"),units:Some(units)}));
}
fn normals(data:List<f64>,channels:u32,settings:g.Settings)->g.Image {
    return image(g.declare(g.raster(quot_or(length(data),channels,0),1,channels,data),settings));
}
fn normal(data:List<f64>)->g.Image {return normals(data,3,g.settings("normal"));}
fn lift(data:List<f64>,channels:u32,s:g.Settings)->g.Image {
    let raw=g.raster(quot_or(length(data),channels,0),1,channels,data);
    return image(g.declare(g.Raster{..raw,pivot:Some(g.pair(0.5f64,0.5f64))},s));
}
