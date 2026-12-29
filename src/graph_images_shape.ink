module Studio.GraphImageShape;
import "graph_images.ink" as g;
import "graph_images_planar.ink" as planar;
import "portimages_patterns.ink" as p;
import "portimages_core.ink" as k;

// Signed distance and relief are measured at the pixel center. Coverage
// and the clipped scalar profile are integrated over the subpixel grid.
record Bounds {left:f64,top:f64,right:f64,bottom:f64,}
record Options {bounds:Bounds,samples:u32,precision:String,}
record Info {kind:String,bounds:Bounds,spacing:g.Pair,units:String,samples:u32,}
record Output {value:g.Image,mask:g.Image,distance:g.Image,height:g.Image,info:Info,}
pub fn bounds(left:f64,top:f64,right:f64,bottom:f64)->Bounds {
    return Bounds{left:left,top:top,right:right,bottom:bottom};
}
pub fn options()->Options {return Options{bounds:bounds(0f64,0f64,1f64,1f64),samples:1,precision:"float32"};}
fn samples(n:u32)->Bool {return n==1 || n==2 || n==4;}
fn validBounds(b:Bounds)->Bool {
    return planar.coord(b.left) && planar.coord(b.top) && planar.coord(b.right) && planar.coord(b.bottom) &&
        b.left<b.right && b.top<b.bottom;
}
fn layout(width:u32,height:u32,o:Options)->Result<p.Bake,String> {
    if !g.dimensions(width,height) || width*height>4000000 {return Err("Shape bake exceeds its four-million-texel budget");}
    let b=o.bounds;
    if !validBounds(b) || !samples(o.samples) || !g.floating(o.precision) {
        return Err("Shape bake needs increasing planar bounds, 1, 2 or 4 samples per axis and floating precision");
    }
    return Ok(p.bake([b.left,b.top,b.right,b.bottom],width,height,o.samples));
}
fn hit(source:planar.Shape,q:p.Point,single:Bool)->p.Hit {
    let d=planar.distance(source.steps,q.x,q.y);
    let h=if q.center {planar.elevation(source.relief,d)} else {0f64};
    let v=if d<=0f64 && (single || !q.center) {planar.scalar(source,q.x,q.y)} else {0f64};
    return p.Hit{distance:d,value:v,height:h};
}
fn line(source:planar.Shape,b:p.Bake,y:u32,width:u32)->List<p.Plane> {
    let points=p.bakeLine(b,y,width);
    let hits=buffer(points.map(fn(q)=>hit(source,q,b.samples==1)));
    let outside=p.Hit{distance:1f64,value:0f64,height:0f64};
    let count=b.samples*b.samples;
    let denominator=f64_from_u32(count);
    var out:Buffer<p.Plane>=Buffer.empty();
    for i in k.seq(width) {
        let start=i*b.stride;
        let middle=hits.at_or(start,outside);
        var coverage:f64=0f64;
        var level:f64=0f64;
        for j in k.seq(count) {
            let q=hits.at_or(start+b.stride-count+j,outside);
            if q.distance<=0f64 {coverage=coverage+1f64;level=level+q.value;}
        }
        out=out.push(p.Plane{signed:middle.distance,height:middle.height,coverage:coverage/denominator,
            value:level/denominator});
    }
    return out.freeze();
}
record Data {coverage:List<f64>,distance:List<f64>,height:List<f64>,value:List<f64>,}
fn bake(source:planar.Shape,b:p.Bake,w:u32,h:u32)->Data {
    var coverage:Buffer<f64>=Buffer.empty();
    var distance:Buffer<f64>=Buffer.empty();
    var raised:Buffer<f64>=Buffer.empty();
    var output:Buffer<f64>=Buffer.empty();
    for y in k.seq(h) {
        for pixel in line(source,b,y,w) {
            coverage=coverage.push(pixel.coverage);
            distance=distance.push(pixel.signed);
            raised=raised.push(pixel.height);
            output=output.push(pixel.value);
        }
    }
    return Data{coverage:coverage.freeze(),distance:distance.freeze(),height:raised.freeze(),value:output.freeze()};
}
fn plane(w:u32,h:u32,raw:List<f64>,intent:String,o:Options)->Result<g.Image,String> {
    let units=if intent=="height" {"shape-units"} else {"unitless"};
    let filter=if intent=="mask" && o.samples==1 {"nearest"} else {"linear"};
    let settings=g.Settings{..g.settings(intent),precision:Some(o.precision),sampling:filter,units:Some(units)};
    return g.declare(g.raster(w,h,1,raw),settings);
}
fn finish(w:u32,h:u32,o:Options,source:planar.Shape,data:Data,spacing:g.Pair)->Result<Output,String> {
    let mask=plane(w,h,data.coverage,"mask",o)?;
    let profile:Result<g.Image,String>=if source.profile==planar.Profile.Flat {Ok(mask)} else {plane(w,h,data.value,"data",o)};
    let value=profile?;
    let distance=plane(w,h,data.distance,"height",o)?;
    let height=plane(w,h,data.height,"height",o)?;
    let info=Info{kind:source.kind,bounds:o.bounds,spacing:spacing,units:"shape-units",samples:o.samples};
    return Ok(Output{value:value,mask:mask,distance:distance,height:height,info:info});
}
pub fn shape(source:planar.Definition,width:u32,height:u32,o:Options)->Result<Output,String> {
    let grid=layout(width,height,o)?;
    let definition=planar.compile(source)?;
    if width*height>quot_or(160000000,definition.cost*grid.stride,0) {return Err("Shape bake exceeds its sample budget");}
    let data=bake(definition,grid,width,height);
    return finish(width,height,o,definition,data,g.pair(grid.dx,grid.dy));
}
pub fn runShape(source:planar.Definition,width:u32,height:u32,o:Options)->Result<Output,String> {
    return shape(source,width,height,o);
}
