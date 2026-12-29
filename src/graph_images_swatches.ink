module Studio.GraphImageSwatches;
import "graph_images.ink" as g;
import "graph_images_color.ink" as color;
import "graph_images_ports.ink" as ports;
import "graph_images_adjust.ink" as adjust;
import "graph_images_histogram.ink" as histogram;
import "portimages_core.ink" as k;
import "portcolor_core.ink" as space;
import "pixel_labels.ink" as labels;
import "rig.ink" as r;

// Numeric triples use the image's own space and may carry HDR. Packed
// and hexadecimal colors are display sRGB, converted once at binding.
enum Swatch {RGB(r.Point),Packed(u32),Hex(String),}
pub fn rgb(red:f64,green:f64,blue:f64)->Swatch {return Swatch.RGB(r.point(red,green,blue));}
fn digit(c:u32)->u32 {
    if c>=48 && c<=57 {return c-48;}
    if c>=65 && c<=70 {return c-55;}
    return if c>=97 && c<=102 {c-87} else {16};
}
fn hex(value:String)->u32 {
    if string_byte_len(value)!=7 || labels.byte(value,0)!=35 {return 16777216;}
    var packed:u32=0;
    var valid:Bool=true;
    for i in 0..6 {
        let n=digit(labels.byte(value,i+1));
        if n>=16 {valid=false;}
        packed=packed*16+n;
    }
    return if valid {packed} else {16777216};
}
fn packed(n:u32,target:String,clamp:Bool)->Result<r.Point,String> {
    if n>16777215 {return Err("Ramp colors need #rrggbb, packed RGB or a normalized RGB triple");}
    let input=color.fromList(space.unpack(n));
    let value=color.apply(color.prepare("srgb",target),input);
    return Ok(if clamp {color.bounded(value,1f64,"clamp")} else {value});
}
fn resolve(value:Swatch,target:String,clamp:Bool)->Result<r.Point,String> {
    return match value {
        Swatch.RGB(v)=>if color.finite(v) {Ok(v)} else {Err("Ramp colors need #rrggbb, packed RGB or a normalized RGB triple")},
        Swatch.Packed(n)=>packed(n,target,clamp),
        Swatch.Hex(s)=>packed(hex(s),target,clamp),
    };
}
record Posterize {steps:u32,range:g.Pair,palette:Option<List<Swatch>>,output:adjust.Output,}
pub fn posterOptions()->Posterize {
    return Posterize{steps:4,range:adjust.unitRange(),palette:None,output:adjust.output()};
}
fn palette(image:g.Image,swatches:List<Swatch>,o:adjust.Output)->Result<g.Image,String> {
    let size=length(swatches);
    if size==0 || size>256 || image.raster.width*image.raster.height>quot_or(64000000,size,0) {
        return Err("Material posterize needs a palette within its swatch visit budget");
    }
    let target=image.descriptor.colorSpace;
    var entries:Buffer<r.Point>=Buffer.empty();
    var issue:String="";
    for value in swatches {
        let entry=resolve(value,target,false);
        if issue=="" {issue=entry.fold(fn(v)=>"",fn(e)=>e);}
        entries=entries.push(entry.fold(fn(v)=>v,fn(e)=>r.zero()));
    }
    if issue!="" {return Err(issue);}
    let op=k.Adjustment{..adjust.operation(9,[]),palette:entries.freeze()};
    return adjust.direct(image,o,true,op);
}
pub fn posterize(source:g.Image,o:Posterize)->Result<g.Image,String> {
    let image=adjust.frame(source,o.palette!=None)?;
    if o.palette!=None {return palette(image,o.palette.fold(fn(v)=>v,fn(u)=>[]),o.output);}
    if o.steps<2 || o.steps>65536 || !adjust.range(o.range) {
        return Err("Material posterize needs 2–65536 steps and an increasing finite range");
    }
    let args=[o.range.x,o.range.y,f64_from_u32(o.steps)];
    return adjust.direct(image,o.output,true,adjust.operation(8,args));
}

record Match {metric:String,tolerance:f64,softness:f64,}
record Matcher {target:r.Point,metric:String,curve:color.Curve,tolerance:f64,softness:f64,}
pub fn matchOptions()->Match {return Match{metric:"perceptual",tolerance:0.04f64,softness:0f64};}
fn feature(value:r.Point,curve:color.Curve,metric:String)->r.Point {
    if metric=="rgb" {return value;}
    let v=color.apply(curve,value);
    return color.fromList(space.lab(space.linear(v.x),space.linear(v.y),space.linear(v.z)));
}
fn matcher(image:g.Image,from:Swatch,o:Match)->Result<Matcher,String> {
    if (o.metric!="rgb" && o.metric!="perceptual" && o.metric!="chroma") ||
        !is_finite(o.tolerance) || o.tolerance<0f64 || !is_finite(o.softness) || o.softness<0f64 {
        return Err("Invalid material color selection metric, tolerance or softness");
    }
    let name=image.descriptor.colorSpace;
    let original=resolve(from,name,false)?;
    let curve=color.prepare(name,"srgb");
    return Ok(Matcher{target:feature(original,curve,o.metric),metric:o.metric,curve:curve,
        tolerance:o.tolerance,softness:o.softness});
}
fn weight(pixel:color.Pixel,selection:Matcher)->f64 {
    let point=feature(pixel.rgb,selection.curve,selection.metric);
    return k.colorWeight(point,selection.target,selection.metric=="chroma",selection.tolerance,selection.softness);
}
pub fn colorSelect(source:g.Image,from:Swatch,o:Match,mask:histogram.Mask)->Result<g.Image,String> {
    let image=adjust.frame(source,true)?;
    let selection=matcher(image,from,o)?;
    var data:Buffer<f64>=Buffer.empty();
    for p in adjust.native(image) {
        let gate=if mask.useAlpha {p.a} else {1f64};
        let w=if gate==0f64 {0f64} else {weight(p,selection)};
        data=data.push(k.mask(gate,w,mask.invert));
    }
    return histogram.makeMask(image,data.freeze(),mask);
}
fn replace(p:color.Pixel,selection:Matcher,to:r.Point,amount:f64)->k.Correction {
    if p.a==0f64 {return adjust.unchanged();}
    let w=amount*weight(p,selection);
    if w==0f64 {return adjust.unchanged();}
    let v=r.point(k.mix(p.rgb.x,to.x,w),k.mix(p.rgb.y,to.y,w),k.mix(p.rgb.z,to.z,w));
    return k.Correction{value:v,changed:true};
}
pub fn colorReplace(source:g.Image,from:Swatch,to:Swatch,o:Match,amount:f64,out:adjust.Output)->Result<g.Image,String> {
    let image=adjust.frame(source,true)?;
    if !g.unit(amount) {return Err("Material color replacement amount needs to be in [0, 1]");}
    let selection=matcher(image,from,o)?;
    let replacement=resolve(to,image.descriptor.colorSpace,false)?;
    let edits=adjust.native(image).map(fn(p)=>replace(p,selection,replacement,amount));
    return adjust.prepared(image,out,edits);
}
pub fn runColorSelect(source:g.Image,swatch:Swatch,o:Match,mask:histogram.Mask)->Result<g.Value,String> {
    return ports.value(colorSelect(source,swatch,o,mask));
}
pub fn runColorReplace(source:g.Image,from:Swatch,to:Swatch,o:Match,amount:f64,out:adjust.Output)->Result<g.Value,String> {
    return ports.value(colorReplace(source,from,to,o,amount,out));
}
pub fn runPosterize(source:g.Image,o:Posterize)->Result<g.Value,String> {return ports.value(posterize(source,o));}
