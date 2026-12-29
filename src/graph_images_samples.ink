module Studio.GraphImageSamples;
import "graph_images.ink" as g;
import "graph_images_color.ink" as color;
import "rig.ink" as r;
import "portimages_core.ink" as k;
import "portcolor_raised.ink" as transfer;

// The texture sampler uses straight linear RGB for transfer-encoded sources.
// Linear premultiplied inputs retain their stored association. Deferring
// coverage multiplication to the tap preserves the original rounding order.
record Codec {d:g.Descriptor,convert:Bool,lanes:List<u32>,alpha:Bool,count:u32,}
record Working {spec:k.Working,values:List<f64>,}
fn codec(d:g.Descriptor)->Codec {
    let channels=string_byte_len(d.layout);
    let alpha=d.alpha!="none";
    let convert=d.intent=="color" && !g.linear(d.colorSpace);
    return Codec{d:d,convert:convert,lanes:k.seq(channels),alpha:alpha,count:if alpha {channels-1} else {channels}};
}
fn linear(pixel:color.Pixel)->color.Pixel {
    let v=pixel.rgb;
    return color.pixel(r.point(transfer.decode(v.x),transfer.decode(v.y),transfer.decode(v.z)),pixel.a);
}
fn decode(image:g.Image,mode:Codec)->Result<List<f64>,String> {
    if !mode.convert {return Ok(k.decoded(image.raster.data,g.scale(mode.d)));}
    let pixels=color.unpack(image).map(fn(p)=>linear(p));
    let data=color.flatten(pixels,mode.alpha);
    if !g.finite(data) {return Err("Color conversion needs finite RGB components");}
    return Ok(data);
}
fn working(image:g.Image,tiling:g.Tiling)->Result<Working,String> {
    let mode=codec(image.descriptor);
    let grid=g.grid(image.raster.width,image.raster.height,image.raster.channels,tiling);
    let spec=k.Working{grid:grid,alpha:mode.alpha,associated:mode.d.alpha=="premultiplied" && !mode.convert};
    let data=decode(image,mode)?;
    return Ok(Working{spec:spec,values:data});
}
fn lane(x:f64,a:f64,mode:Codec)->f64 {
    if mode.convert {
        let v=x/a;
        let encoded=if v>=1f64 {1f64} else {k.unit(transfer.encode(v))};
        return if mode.d.alpha=="premultiplied" {encoded*a} else {encoded};
    }
    return if mode.d.alpha=="straight" {x/a} else {x};
}
fn write(mode:Codec,pixel:List<f64>)->Result<List<f64>,String> {
    let coverage=if mode.alpha {k.unit(pixel.at_or(mode.count,0f64))} else {1f64};
    if mode.alpha && g.encode(coverage,mode.d,true)==0f64 {return Ok(buffer_fill(length(mode.lanes),0f64).freeze());}
    if !g.finite(pixel) {return Err("Image conversion needs finite samples");}
    let values=mode.lanes.map(fn(i)=>if i==mode.count {coverage} else {lane(pixel.at_or(i,0f64),coverage,mode)});
    return g.packAll(values,mode.d,"clamp");
}
