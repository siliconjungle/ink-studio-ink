module Studio.GraphImageAdjust;
import "graph_images.ink" as g;
import "graph_images_color.ink" as color;
import "graph_images_ports.ink" as ports;
import "portimages_core.ink" as k;
import "js_math.ink" as m;
import "rig.ink" as r;

// Corrections operate on unassociated samples. An inactive grade or a
// zero-coverage pixel preserves the native codes when precision is unchanged.
record Output {precision:Option<String>,outOfRange:String,}
pub fn output()->Output {return Output{precision:None,outOfRange:"clamp"};}
pub fn unitRange()->g.Pair {return g.pair(0f64,1f64);}
fn range(p:g.Pair)->Bool {return g.finitePair(p) && p.y>p.x && is_finite(p.y-p.x);}
fn frame(source:g.Image,colorOnly:Bool)->Result<g.Image,String> {
    let image=g.requireImage(source,None)?;
    if image.descriptor.intent=="color" {return Ok(image);}
    if colorOnly {return Err("Material correction needs a typed color image");}
    if image.raster.channels!=1 {return Err("Material correction needs a typed color image or scalar plane");}
    return Ok(image);
}
fn native(image:g.Image)->List<color.Pixel> {
    if image.descriptor.intent=="color" {return color.unpack(image);}
    let scale=g.scale(image.descriptor);
    return image.raster.data.map(fn(n)=>color.pixel(color.triple(n/scale),1f64));
}
record Working {
    target:g.Descriptor,color:Bool,enter:color.Curve,leave:color.Curve,
    active:Bool,same:Bool,inputRange:String,outputRange:String,
}
fn working(image:g.Image,space:String,o:Output,active:Bool,policy:String)->Result<Working,String> {
    if !g.policy(o.outOfRange) {return Err("Unknown material correction range policy");}
    let d=image.descriptor;
    let target=g.retag(image.raster,d,o.precision)?;
    return Ok(Working{target:target,color:d.intent=="color",enter:color.prepare(d.colorSpace,space),
        leave:color.prepare(space,d.colorSpace),active:active,same:target.precision==d.precision,
        inputRange:policy,outputRange:o.outOfRange});
}
fn unchanged()->k.Correction {return k.Correction{value:r.zero(),changed:false};}
fn adjusted(pixel:color.Pixel,w:Working,grade:k.Adjustment)->Result<k.Correction,String> {
    if !w.active || pixel.a==0f64 {return Ok(unchanged());}
    if !w.color {return Ok(k.corrected(pixel.rgb,r.zero(),grade));}
    let converted=color.apply(w.enter,pixel.rgb);
    let issue=color.rgbIssue(converted,1f64,w.inputRange);
    if issue!="" {return Err(issue);}
    return Ok(k.corrected(color.bounded(converted,1f64,w.inputRange),r.zero(),grade));
}
fn encodeColor(rgb:r.Point,w:Working,a:f64,changed:Bool)->Result<List<f64>,String> {
    let d=w.target;
    let v=if changed {color.apply(w.leave,rgb)} else {rgb};
    let policy=if d.domain=="unit" {w.outputRange} else {"preserve"};
    let issue=color.rgbIssue(v,1f64,policy);
    if issue!="" {return Err(issue);}
    let next=color.bounded(v,1f64,policy);
    let stored=g.encode(a,d,true);
    let associated=d.alpha=="premultiplied";
    let gain=if associated {if stored==0f64 {0f64} else {a}} else {1f64};
    let values=color.components(if gain==0f64 {r.zero()} else {r.scale(next,gain)});
    let encoded=g.packAll(values,d,w.outputRange)?;
    return Ok(if d.alpha=="none" {encoded} else {encoded.concat([stored])});
}
fn encodePixel(pixel:color.Pixel,w:Working,correction:k.Correction)->Result<List<f64>,String> {
    if !correction.changed && w.same {return Ok([]);}
    let v=if correction.changed {correction.value} else {pixel.rgb};
    if w.color {return encodeColor(v,w,pixel.a,correction.changed);}
    return g.packAll([v.x],w.target,w.outputRange);
}
fn encoded(pixel:color.Pixel,w:Working,grade:k.Adjustment)->Result<List<f64>,String> {
    let correction=adjusted(pixel,w,grade)?;
    return encodePixel(pixel,w,correction);
}
fn compose(image:g.Image,w:Working,grade:k.Adjustment,edits:List<k.Correction>)->Result<g.Image,String> {
    if !w.active && w.same {return Ok(image);}
    let input=buffer(image.raster.data);
    let changes=buffer(edits);
    let supplied=length(edits)>0;
    let lanes=k.seq(image.raster.channels);
    var data:Buffer<f64>=Buffer.empty();
    var issue:String="";
    var i:u32=0;
    for pixel in native(image) {
        if issue=="" {
            let result=if supplied {
                encodePixel(pixel,w,changes.at_or(quot_or(i,length(lanes),0),unchanged()))
            } else {encoded(pixel,w,grade)};
            issue=result.fold(fn(v)=>"",fn(e)=>e);
            let codes:List<f64>=result.fold(fn(v)=>v,fn(e)=>[]);
            for c in lanes {data=data.push(codes.at_or(c,input.at_or(i+c,0f64)));}
        }
        i=i+length(lanes);
    }
    if issue!="" {return Err(issue);}
    return Ok(g.wrap(g.Raster{..image.raster,data:data.freeze()},w.target));
}
fn apply(image:g.Image,w:Working,grade:k.Adjustment)->Result<g.Image,String> {
    return compose(image,w,grade,[]);
}
fn prepared(image:g.Image,o:Output,edits:List<k.Correction>)->Result<g.Image,String> {
    let w=working(image,image.descriptor.colorSpace,o,true,"preserve")?;
    return compose(image,w,operation(13,[]),edits);
}
fn adjust(image:g.Image,o:Output,active:Bool,space:String,op:k.Adjustment)->Result<g.Image,String> {
    let w=working(image,space,o,active,"preserve")?;
    return apply(image,w,op);
}
fn operation(mode:u32,args:List<f64>)->k.Adjustment {
    return k.Adjustment{mode:mode,args:args,cdf:[],palette:[]};
}
fn direct(image:g.Image,o:Output,active:Bool,op:k.Adjustment)->Result<g.Image,String> {
    return adjust(image,o,active,image.descriptor.colorSpace,op);
}

record Levels {inputRange:g.Pair,outputRange:g.Pair,gamma:f64,output:Output,}
pub fn levelOptions()->Levels {return Levels{inputRange:unitRange(),outputRange:unitRange(),gamma:1f64,output:output()};}
fn applyLevels(image:g.Image,o:Levels,active:Bool)->Result<g.Image,String> {
    let input=o.inputRange;
    let dest=o.outputRange;
    if !range(input) || !g.finitePair(dest) || !is_finite(dest.y-dest.x) ||
        !is_finite(o.gamma) || o.gamma<=0f64 || !is_finite(1f64/o.gamma) {
        return Err("Material levels need finite input and output ranges and positive gamma");
    }
    return direct(image,o.output,active,operation(0,[input.x,input.y,dest.x,dest.y,1f64/o.gamma]));
}
pub fn levels(source:g.Image,o:Levels)->Result<g.Image,String> {
    let image=frame(source,false)?;
    return applyLevels(image,o,true);
}
fn linearSpace(name:String)->String {
    if name=="srgb" {return "srgb-linear";}
    return if name=="display-p3" {"display-p3-linear"} else {name};
}
pub fn exposure(source:g.Image,stops:f64,o:Output)->Result<g.Image,String> {
    let image=frame(source,false)?;
    let gain=k.stops(stops);
    if !is_finite(stops) || !is_finite(gain) {return Err("Material exposure needs finite stops and gain");}
    return adjust(image,o,stops!=0f64,linearSpace(image.descriptor.colorSpace),operation(5,[gain]));
}
pub fn contrast(source:g.Image,factor:f64,pivot:f64,o:Output)->Result<g.Image,String> {
    if !is_finite(factor) || factor<0f64 || !is_finite(pivot) {
        return Err("Material contrast needs a nonnegative factor and finite pivot");
    }
    let image=frame(source,false)?;
    return direct(image,o,factor!=1f64,operation(6,[pivot,factor]));
}
pub fn invert(source:g.Image,pivot:f64,o:Output)->Result<g.Image,String> {
    if !is_finite(pivot) {return Err("Material inversion needs a finite pivot");}
    let image=frame(source,false)?;
    return direct(image,o,true,operation(7,[pivot]));
}
record Hue {degrees:f64,saturation:f64,lightness:f64,valueFactor:f64,inputRange:String,output:Output,}
pub fn hue()->Hue {
    return Hue{degrees:0f64,saturation:1f64,lightness:0f64,valueFactor:1f64,inputRange:"error",output:output()};
}
fn validHue(o:Hue)->Bool {
    return is_finite(o.degrees) && is_finite(o.saturation) && o.saturation>=0f64 &&
        is_finite(o.lightness) && m.abs(o.lightness)<=1f64 && is_finite(o.valueFactor) && o.valueFactor>=0f64 &&
        g.policy(o.inputRange);
}
fn hueGrade(source:g.Image,o:Hue,hsl:Bool)->Result<g.Image,String> {
    let image=frame(source,true)?;
    if !validHue(o) {return Err("Invalid HSL or HSV adjustment");}
    let shift=k.hueShift(o.degrees);
    let skip=k.neutralHue(hsl,shift,o.saturation,o.lightness,o.valueFactor,o.inputRange=="error");
    let display=if color.p3(image.descriptor.colorSpace) {"display-p3"} else {"srgb"};
    let w=working(image,display,o.output,!skip,o.inputRange)?;
    let op=operation(if hsl {10} else {11},[shift,o.saturation,o.lightness,o.valueFactor]);
    return apply(image,w,op);
}
pub fn hsl(source:g.Image,o:Hue)->Result<g.Image,String> {return hueGrade(source,o,true);}
pub fn hsv(source:g.Image,o:Hue)->Result<g.Image,String> {return hueGrade(source,o,false);}

pub fn runLevels(source:g.Image,o:Levels)->Result<g.Value,String> {return ports.value(levels(source,o));}
pub fn runExposure(source:g.Image,stops:f64,o:Output)->Result<g.Value,String> {return ports.value(exposure(source,stops,o));}
pub fn runContrast(source:g.Image,factor:f64,pivot:f64,o:Output)->Result<g.Value,String> {
    return ports.value(contrast(source,factor,pivot,o));
}
pub fn runInvert(source:g.Image,pivot:f64,o:Output)->Result<g.Value,String> {return ports.value(invert(source,pivot,o));}
pub fn runHsl(source:g.Image,o:Hue)->Result<g.Value,String> {return ports.value(hsl(source,o));}
pub fn runHsv(source:g.Image,o:Hue)->Result<g.Value,String> {return ports.value(hsv(source,o));}
