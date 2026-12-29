module Studio.GraphImageColor;
import "graph_images.ink" as g;
import "graph_images_normals.ink" as normals;
import "graph_images_ports.ink" as ports;
import "portimages_core.ink" as k;
import "portcolor_raised.ink" as transfer;
import "js_math.ink" as m;
import "rig.ink" as r;

// The color conversion kernel keeps extended, unassociated components
// until the destination explicitly requests a bounded range.
record Pixel {rgb:r.Point,a:f64,}
record Curve {decode:Bool,encode:Bool,changePrimaries:Bool,toP3:Bool,}
fn pixel(rgb:r.Point,a:f64)->Pixel {return Pixel{rgb:rgb,a:a};}
fn triple(x:f64)->r.Point {return r.point(x,x,x);}
fn fromList(x:List<f64>)->r.Point {return r.point(x.at_or(0,0f64),x.at_or(1,0f64),x.at_or(2,0f64));}
fn components(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
fn luminance(v:r.Point)->f64 {return k.luminance(v.x,v.y,v.z);}
fn p3(name:String)->Bool {return name=="display-p3" || name=="display-p3-linear";}
fn prepare(from:String,to:String)->Curve {
    return Curve{decode:from!=to && !g.linear(from),encode:from!=to && !g.linear(to),
        changePrimaries:p3(from)!=p3(to),toP3:p3(to)};
}
fn apply(curve:Curve,input:r.Point)->r.Point {
    let v=if curve.decode {r.point(transfer.decode(input.x),transfer.decode(input.y),transfer.decode(input.z))} else {input};
    let p=if curve.changePrimaries {
        fromList(if curve.toP3 {transfer.to_p3(v.x,v.y,v.z)} else {transfer.to_srgb(v.x,v.y,v.z)})
    } else {v};
    return if curve.encode {r.point(transfer.encode(p.x),transfer.encode(p.y),transfer.encode(p.z))} else {p};
}
fn finite(v:r.Point)->Bool {return is_finite(v.x) && is_finite(v.y) && is_finite(v.z);}
fn componentIssue(v:f64,span:f64,policy:String)->String {
    if !is_finite(v) {return "Color conversion needs finite RGB components";}
    let epsilon=3.552713678800501e-15f64*span;
    if policy=="error" && (v< -epsilon || v>span+epsilon) {
        let suffix=string_concat(" is outside [0, ",string_concat(g.number(span),"]"));
        return string_concat("RGB component ",string_concat(g.number(v),suffix));
    }
    return "";
}
fn rgbIssue(rgb:r.Point,span:f64,policy:String)->String {
    let x=componentIssue(rgb.x,span,policy);
    if x!="" {return x;}
    let y=componentIssue(rgb.y,span,policy);
    return if y!="" {y} else {componentIssue(rgb.z,span,policy)};
}
fn bounded(v:r.Point,span:f64,policy:String)->r.Point {
    if policy=="preserve" {return v;}
    return r.point(k.bounded(v.x,0f64,span),k.bounded(v.y,0f64,span),k.bounded(v.z,0f64,span));
}
fn unassociate(rgb:r.Point,divisor:f64,a:f64,associated:Bool)->r.Point {
    let gain=k.gain(divisor,a,associated);
    if is_finite(gain) {return r.scale(rgb,gain);}
    return r.point(rgb.x/divisor/a,rgb.y/divisor/a,rgb.z/divisor/a);
}
fn unpack(image:g.Image)->List<Pixel> {
    let grid=image.raster;
    let data=buffer(grid.data);
    let stride=grid.channels;
    let d=image.descriptor;
    let divisor=g.scale(d);
    let alpha=d.alpha!="none";
    let premul=d.alpha=="premultiplied";
    var i:u32=0;
    var out:Buffer<Pixel>=Buffer.empty();
    for p in k.seq(grid.width*grid.height) {
        let a=if alpha {data.at_or(i+stride-1,0f64)/divisor} else {1f64};
        let v=r.point(data.at_or(i,0f64),data.at_or(i+1,0f64),data.at_or(i+2,0f64));
        out=out.push(pixel(unassociate(v,divisor,a,premul),a));
        i=i+stride;
    }
    return out.freeze();
}
fn colors(image:g.Image,to:String,span:f64,policy:String)->Result<List<Pixel>,String> {
    let curve=prepare(image.descriptor.colorSpace,to);
    var issue:String="";
    var out:Buffer<Pixel>=Buffer.empty();
    for p in unpack(image) {
        let v=r.scale(apply(curve,p.rgb),span);
        if issue=="" {
            issue=if finite(p.rgb) {rgbIssue(v,span,policy)} else {"Color conversion needs finite RGB components"};
        }
        out=out.push(pixel(bounded(v,span,policy),p.a));
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}
fn flatten(pixels:List<Pixel>,alpha:Bool)->List<f64> {
    var data:Buffer<f64>=Buffer.empty();
    for p in pixels {
        data=data.push(p.rgb.x).push(p.rgb.y).push(p.rgb.z);
        if alpha {data=data.push(p.a);}
    }
    return data.freeze();
}
pub fn displaySamples(source:g.Image,bitDepth:u32,policy:String)->Result<g.Raster,String> {
    let image=g.requireImage(source,Some("color"))?;
    if (bitDepth!=8 && bitDepth!=16) || !g.policy(policy) {
        return Err("Display output needs 8 or 16 bits and clamp or error range handling");
    }
    let precision=if bitDepth==8 {"unorm8"} else {"unorm16"};
    let maximum=g.maximum(precision);
    let pixels=colors(image,"srgb",maximum,policy)?;
    let grid=image.raster;
    let data=k.displayBatch(flatten(pixels,grid.channels==4),grid.channels,maximum);
    return Ok(g.Raster{..grid,data:data,storage:precision,colorSpace:Some("srgb")});
}
pub fn toDisplay(source:g.Image,policy:String)->Result<g.Raster,String> {return displaySamples(source,8,policy);}
pub fn runToDisplay(source:g.Image,policy:Option<String>)->Result<ports.RasterValue,String> {
    let raw=toDisplay(source,g.get(policy,"clamp"))?;
    return Ok(ports.RasterValue{value:raw});
}

record Relief {scale:f64,offset:f64,units:String,channel:String,}
pub fn relief(scale:f64)->Relief {return Relief{scale:scale,offset:0f64,units:"art-px",channel:"luminance"};}
fn channel(p:Pixel,key:String)->f64 {
    if key=="alpha" {return p.a;}
    if key=="r" {return p.rgb.x;}
    if key=="g" {return p.rgb.y;}
    if key=="b" {return p.rgb.z;}
    return luminance(p.rgb);
}
fn heightData(image:g.Image,o:Relief)->Result<List<f64>,String> {
    let key=o.channel;
    let valid=key=="r" || key=="g" || key=="b" || key=="alpha" || key=="luminance";
    if !valid || !g.unitName(o.units) || !is_finite(o.scale) || !is_finite(o.offset) {
        return Err("Height conversion needs finite scale and offset, units and a channel");
    }
    if image.descriptor.intent!="color" {
        if image.raster.channels!=1 || key!="luminance" {return Err("Height conversion needs RGB(A) or one scalar channel");}
        return Ok(k.reliefBatch(image.raster.data,g.scale(image.descriptor),o.scale,o.offset));
    }
    let pixels=colors(image,"srgb-linear",1f64,"preserve")?;
    return Ok(pixels.map(fn(p)=>k.relief(channel(p,key),o.scale,o.offset)));
}
pub fn toHeight(source:g.Image,options:Relief)->Result<g.Image,String> {
    let image=g.requireImage(source,None)?;
    let data=heightData(image,options)?;
    if !g.finite(data) {return Err("Height conversion produced a nonfinite sample");}
    let d=image.descriptor;
    let settings=g.Settings{..g.settings("height"),units:Some(options.units),tiling:d.tiling,sampling:d.sampling,
        pixelPitchMm:d.pixelPitchMm,materialSeed:d.materialSeed};
    let raster=g.Raster{..image.raster,data:data,channels:1,storage:"float64",colorSpace:None};
    return g.declare(raster,settings);
}
pub fn runToHeight(source:g.Image,options:Relief)->Result<g.Value,String> {return ports.value(toHeight(source,options));}

// Only these five fields may change on conversion. In particular the
// target cannot silently replace physical units, sampling, pivot or pitch.
record Target {intent:String,layout:Option<String>,precision:Option<String>,colorSpace:Option<String>,alpha:Option<String>,}
record Options {outOfRange:String,dropAlpha:Bool,}
record Clip {pixel:u32,low:f64,high:f64,}
record Conversion {value:g.Image,materialClips:List<Clip>,}
pub fn target(intent:String)->Target {return Target{intent:intent,layout:None,precision:None,colorSpace:None,alpha:None};}
pub fn strict()->Options {return Options{outOfRange:"error",dropAlpha:false};}
fn shape(from:g.Descriptor,to:g.Descriptor)->Bool {return from.intent==to.intent && from.layout==to.layout;}
fn compatible(from:g.Descriptor,kind:String,layout:String)->Bool {
    if from.intent==kind && from.layout==layout {return true;}
    let next=g.Descriptor{..from,intent:kind,layout:layout};
    return (from.intent=="color" || g.gray(from)) && (kind=="color" || g.gray(next));
}
fn destination(image:g.Image,t:Target)->Result<g.Descriptor,String> {
    let from=image.descriptor;
    let settings=g.Settings{..g.settings(t.intent),layout:t.layout};
    let layout=g.literal(settings,Some(from),"image.convert")?;
    if !compatible(from,t.intent,layout) {
        return Err("Image conversion needs compatible layouts and units. Use image.toHeight for relief.");
    }
    let wasColor=from.intent=="color";
    let isColor=t.intent=="color";
    let same=from.intent==t.intent && from.layout==layout;
    let keep=same || (wasColor && isColor && layout=="rgba" && from.alpha!="none");
    let alpha:Option<String>=if keep {Some(g.get(t.alpha,from.alpha))} else {t.alpha};
    let space=if isColor {if wasColor {from.colorSpace} else {"srgb-linear"}} else {"none"};
    let spec=g.Settings{..g.exact(from),intent:t.intent,layout:Some(layout),precision:Some(g.get(t.precision,from.precision)),
        alpha:alpha,colorSpace:Some(g.get(t.colorSpace,space)),domain:None};
    let to=g.descriptor(g.Raster{..image.raster,channels:string_byte_len(layout)},spec)?;
    if !wasColor && !isColor && from.alpha!=to.alpha {return Err("Non-color image conversion must keep its alpha convention");}
    return Ok(to);
}
fn conversionPlan(from:g.Descriptor,to:g.Descriptor,measure:Bool)->k.ConvertPlan {
    let reencode=shape(from,to) && from.colorSpace==to.colorSpace && from.alpha==to.alpha && from.domain==to.domain;
    let source=from.intent=="color";
    let dest=to.intent=="color";
    let stride=string_byte_len(to.layout);
    let count=if to.alpha=="none" {stride} else {stride-1};
    return k.ConvertPlan{stride:string_byte_len(from.layout),count:count,divisor:g.scale(from),sourceAlpha:from.alpha!="none",
        sourceColor:source,targetColor:dest,colorTransform:(source || dest) && !reencode,
        associated:to.alpha=="premultiplied",measure:measure && to.domain=="unit"};
}
record ConversionStep {plan:k.ConvertPlan,curve:Curve,colorPolicy:String,options:Options,dest:g.Descriptor,}
fn step(from:g.Descriptor,to:g.Descriptor,o:Options,measure:Bool)->ConversionStep {
    let a=if from.intent=="color" {from.colorSpace} else {"srgb-linear"};
    let b=if to.intent=="color" {to.colorSpace} else {"srgb-linear"};
    let policy=if to.intent=="color" && to.domain=="unit" {o.outOfRange} else {"preserve"};
    return ConversionStep{plan:conversionPlan(from,to,measure && o.outOfRange=="clamp"),curve:prepare(a,b),
        colorPolicy:policy,options:o,dest:to};
}
fn converted(raw:List<f64>,s:ConversionStep,associated:Bool)->Result<k.Converted,String> {
    let plan=s.plan;
    if !plan.colorTransform {return Ok(k.convertedPixel(raw,0,plan,r.zero(),r.zero()));}
    let a=if plan.sourceAlpha {raw.at_or(plan.stride-1,0f64)/plan.divisor} else {1f64};
    let rgb=if plan.sourceColor {unassociate(fromList(raw),plan.divisor,a,associated)} else {triple(raw.at_or(0,0f64)/plan.divisor)};
    if !finite(rgb) {return Err("Color conversion needs finite RGB components");}
    let unlimited=apply(s.curve,rgb);
    let issue=rgbIssue(unlimited,1f64,s.colorPolicy);
    if issue!="" {return Err(issue);}
    let color=bounded(unlimited,1f64,s.colorPolicy);
    return Ok(k.convertedPixel(raw,0,plan,color,unlimited));
}
record StoredPixel {data:List<f64>,clip:Bool,lo:f64,hi:f64,issue:String,}
fn failure(message:String)->StoredPixel {return StoredPixel{data:[],clip:false,lo:0f64,hi:0f64,issue:message};}
fn storePixel(q:k.Converted,s:ConversionStep)->StoredPixel {
    let alpha=s.dest.alpha!="none";
    if q.discard && !alpha && !s.options.dropAlpha {
        return failure("Image conversion would discard coverage. Set dropAlpha to acknowledge it.");
    }
    let a=if alpha {g.encode(q.a,s.dest,true)} else {1f64};
    let hidden=k.zeroCoverage(s.plan.associated,a);
    var issue:String="";
    var out:Buffer<f64>=Buffer.empty();
    for x in q.values {
        if issue=="" {issue=g.packIssue(x,s.dest,false,s.options.outOfRange);}
        out=out.push(if hidden {0f64} else {g.encode(x,s.dest,false)});
    }
    if alpha {out=out.push(a);}
    return StoredPixel{data:out.freeze(),clip:q.clip,lo:q.low,hi:q.high,issue:issue};
}
fn convertPixels(image:g.Image,s:ConversionStep)->Result<Conversion,String> {
    let grid=image.raster;
    let input=buffer(grid.data);
    let lanes=k.seq(grid.channels);
    let associated=image.descriptor.alpha=="premultiplied";
    var out:Buffer<f64>=Buffer.empty();
    var clips:Buffer<Clip>=Buffer.empty();
    var issue:String="";
    var index:u32=0;
    for p in k.seq(grid.width*grid.height) {
        if issue=="" {
            var raw:Buffer<f64>=Buffer.empty();
            for lane in lanes {raw=raw.push(input.at_or(index+lane,0f64));}
            let q=converted(raw.freeze(),s,associated).fold(fn(c)=>storePixel(c,s),fn(e)=>failure(e));
            if q.clip {clips=clips.push(Clip{pixel:p,low:q.lo,high:q.hi});}
            for x in q.data {out=out.push(x);}
            issue=q.issue;
            index=index+s.plan.stride;
        }
    }
    if issue!="" {return Err(issue);}
    let raster=g.Raster{..grid,channels:string_byte_len(s.dest.layout),data:out.freeze()};
    return Ok(Conversion{value:g.wrap(raster,s.dest),materialClips:clips.freeze()});
}
fn perform(source:g.Image,t:Target,o:Options,measure:Bool)->Result<Conversion,String> {
    let image=g.requireImage(source,None)?;
    if !g.policy(o.outOfRange) {return Err("Invalid image conversion target or range policy");}
    let to=destination(image,t)?;
    if to==image.descriptor {return Ok(Conversion{value:image,materialClips:[]});}
    if to.intent=="normal" {
        let value=normals.reencode(image,to.precision,o.outOfRange)?;
        return Ok(Conversion{value:value,materialClips:[]});
    }
    return convertPixels(image,step(image.descriptor,to,o,measure));
}
pub fn convert(source:g.Image,t:Target,options:Options)->Result<g.Image,String> {
    let result=perform(source,t,options,false)?;
    return Ok(result.value);
}
pub fn measured(source:g.Image,t:Target,options:Options)->Result<Conversion,String> {
    return perform(source,t,options,true);
}
pub fn specializeConvert(node:ports.Node)->Result<ports.Plan,String> {
    let s=ports.literal(node);
    let layout=g.literal(s,None,"image.convert")?;
    let range=ports.Port{name:"outOfRange",kind:"string",fallback:ports.Default.Text("error")};
    let drop=ports.Port{name:"dropAlpha",kind:"boolean",fallback:ports.Default.Flag(false)};
    return Ok(ports.plan("image.convert",[ports.port("source","typedImage"),ports.port("descriptor","record"),range,drop],s.intent));
}
pub fn runConvert(plan:ports.Plan,source:g.Image,t:Target,options:Options,materialDiagnostics:Bool)->Result<Conversion,String> {
    if plan.operation!="image.convert" {return Err("Expected an image.convert plan");}
    return perform(source,t,options,materialDiagnostics);
}
