module Studio.GraphImageHistogram;
import "graph_images.ink" as g;
import "graph_images_adjust.ink" as adjust;
import "graph_images_color.ink" as color;
import "graph_images_ports.ink" as ports;
import "portimages_core.ink" as k;

record Measurement {channel:u32,curve:color.Curve,}
fn measurement(image:g.Image,channel:String)->Result<Measurement,String> {
    let rgb=image.descriptor.intent=="color";
    let scalar=channel=="value" || channel=="all" || channel=="luminance";
    let component=channel=="r" || channel=="g" || channel=="b" || channel=="alpha";
    if (rgb && !(component || channel=="all" || channel=="luminance")) || (!rgb && !scalar) {
        return Err("Material correction channel does not match the image");
    }
    var id:u32=2;
    if rgb {
        if channel=="all" {id=0;}
        if channel=="luminance" {id=1;}
        if channel=="g" {id=3;}
        if channel=="b" {id=4;}
        if channel=="alpha" {id=5;}
    }
    let from=image.descriptor.colorSpace;
    return Ok(Measurement{channel:id,curve:color.prepare(from,if id==1 {"srgb-linear"} else {from})});
}
fn measured(p:color.Pixel,plan:Measurement)->f64 {
    if plan.channel==5 {return p.a;}
    return k.measurement(color.apply(plan.curve,p.rgb),p.a,plan.channel);
}
fn read(image:g.Image,channel:String,include:Bool)->Result<List<f64>,String> {
    let plan=measurement(image,channel)?;
    var out:Buffer<f64>=Buffer.empty();
    for p in adjust.native(image) {
        if include || p.a!=0f64 {
            out=out.push(measured(p,plan));
            if plan.channel==0 {out=out.push(p.rgb.y).push(p.rgb.z);}
        }
    }
    return Ok(out.freeze());
}

record Options {channel:String,bins:u32,range:g.Pair,includeTransparent:Bool,}
record Histogram {
    channel:String,range:g.Pair,counts:List<u32>,count:u32,below:u32,above:u32,
    min:Option<f64>,max:Option<f64>,inRange:Option<g.Pair>,
}
record HistogramValue {value:Histogram,}
pub fn options()->Options {
    return Options{channel:"luminance",bins:256,range:adjust.unitRange(),includeTransparent:false};
}
fn stats(values:List<f64>,domain:g.Pair,bins:u32)->k.Statistics {
    let counts:Buffer<u32>=buffer_fill(bins,0);
    let initial=k.Statistics{count:0,below:0,above:0,min:0f64,max:0f64,inMin:0f64,inMax:0f64,counts:counts.freeze()};
    return k.statistics(values,initial,domain.x,domain.y);
}
fn histogramStats(image:g.Image,o:Options)->Result<Histogram,String> {
    if o.bins<2 || o.bins>4096 || !adjust.range(o.range) {
        return Err("Material histogram needs 2–4096 bins, an increasing finite range and a boolean transparency flag");
    }
    let values=read(image,o.channel,o.includeTransparent)?;
    if !g.finite(values) {return Err("Material histogram needs finite decoded samples");}
    let s=stats(values,o.range,o.bins);
    let inside:Option<g.Pair>=if s.count>s.below+s.above {Some(g.pair(s.inMin,s.inMax))} else {None};
    return Ok(Histogram{channel:o.channel,range:o.range,counts:s.counts,count:s.count,below:s.below,above:s.above,
        min:if s.count>0 {Some(s.min)} else {None},max:if s.count>0 {Some(s.max)} else {None},inRange:inside});
}
pub fn histogram(source:g.Image,o:Options)->Result<Histogram,String> {
    let image=adjust.frame(source,false)?;
    return histogramStats(image,o);
}
record AutoOptions {channel:String,percentiles:g.Pair,outputRange:g.Pair,gamma:f64,output:adjust.Output,}
record Report {channel:String,percentiles:g.Pair,bounds:Option<g.Pair>,count:u32,flat:Bool,}
record AutoResult {value:g.Image,report:Report,}
pub fn autoOptions()->AutoOptions {
    return AutoOptions{channel:"all",percentiles:g.pair(0.01f64,0.99f64),outputRange:adjust.unitRange(),
        gamma:1f64,output:adjust.output()};
}
fn bounds(values:List<f64>,p:g.Pair)->Result<Option<g.Pair>,String> {
    if length(values)==0 {return Ok(None);}
    if !g.finite(values) {return Err("Auto levels needs finite decoded samples");}
    let s=stats(values,adjust.unitRange(),0);
    if !k.needsQuantiles(s.count,s.min,s.max,p.x,p.y) {return Ok(Some(g.pair(s.min,s.max)));}
    if s.count>16777216 {return Err("Exact auto levels exceeds its percentile sample budget. Use [0, 1] percentiles.");}
    let pair=k.quantiles(values,[p.x,p.y]);
    return Ok(Some(g.pair(pair.at_or(0,0f64),pair.at_or(1,0f64))));
}
pub fn autoLevels(source:g.Image,o:AutoOptions)->Result<AutoResult,String> {
    let image=adjust.frame(source,false)?;
    let p=o.percentiles;
    if !adjust.range(p) || !g.unit(p.x) || !g.unit(p.y) {return Err("Auto levels needs increasing percentiles from 0 to 1");}
    let values=read(image,o.channel,false)?;
    let measured=bounds(values,p)?;
    let flat=measured.fold(fn(v)=>v.x==v.y,fn(u)=>true);
    let domain=if flat {adjust.unitRange()} else {measured.fold(fn(v)=>v,fn(u)=>adjust.unitRange())};
    let levels=adjust.Levels{inputRange:domain,outputRange:o.outputRange,gamma:o.gamma,output:o.output};
    let result=adjust.applyLevels(image,levels,!flat)?;
    let report=Report{channel:o.channel,percentiles:p,bounds:measured,count:length(values),flat:flat};
    return Ok(AutoResult{value:result,report:report});
}

record Adjustment {
    mode:String,range:g.Pair,bins:u32,position:f64,span:f64,softness:f64,offset:f64,output:adjust.Output,
}
pub fn adjustment()->Adjustment {
    return Adjustment{mode:"equalize",range:adjust.unitRange(),bins:256,position:0.5f64,span:0.5f64,
        softness:0f64,offset:0f64,output:adjust.output()};
}
fn equalize(image:g.Image,o:Adjustment)->Result<g.Image,String> {
    let info=histogramStats(image,Options{..options(),channel:"all",range:o.range,bins:o.bins})?;
    let cdf=k.distribution(info.counts);
    let inside=info.inRange.fold(fn(p)=>p,fn(u)=>o.range);
    let op=adjust.operation(4,[o.range.x,o.range.y,inside.x,inside.y]);
    return adjust.direct(image,o.output,length(cdf)>0,k.Adjustment{..op,cdf:cdf});
}
pub fn histogramAdjust(source:g.Image,o:Adjustment)->Result<g.Image,String> {
    let image=adjust.frame(source,false)?;
    if !adjust.range(o.range) || !is_finite(o.position) || !is_finite(o.span) || o.span<=0f64 ||
        !is_finite(o.offset) || !is_finite(o.softness) || o.softness<0f64 {
        return Err("Invalid material histogram adjustment range or controls");
    }
    let start=o.position-o.span/2f64;
    let end=o.position+o.span/2f64;
    if o.mode=="range" {
        let levels=adjust.Levels{inputRange:o.range,outputRange:g.pair(start,end),gamma:1f64,output:o.output};
        return adjust.applyLevels(image,levels,true);
    }
    if o.mode=="shift" {return adjust.direct(image,o.output,true,adjust.operation(1,[o.range.x,o.range.y,o.offset]));}
    if o.mode=="scan" {return adjust.direct(image,o.output,true,adjust.operation(2,[o.position,o.softness]));}
    if o.mode=="select" {return adjust.direct(image,o.output,true,adjust.operation(3,[start,end,o.softness]));}
    if o.mode=="equalize" {return equalize(image,o);}
    return Err(string_concat("Unknown material histogram adjustment ",o.mode));
}

record Mask {precision:String,useAlpha:Bool,invert:Bool,}
record Threshold {level:f64,softness:f64,channel:String,mask:Mask,}
pub fn mask()->Mask {return Mask{precision:"float64",useAlpha:true,invert:false};}
pub fn thresholdOptions()->Threshold {
    return Threshold{level:0.5f64,softness:0f64,channel:"luminance",mask:mask()};
}
fn makeMask(image:g.Image,weights:List<f64>,o:Mask)->Result<g.Image,String> {
    let d=image.descriptor;
    let spec=g.Settings{..g.exact(d),intent:"mask",layout:Some("r"),precision:Some(o.precision),units:Some("unitless"),
        colorSpace:Some("none"),alpha:Some("none"),domain:None};
    let raw=g.Raster{..image.raster,channels:1,colorSpace:None};
    let target=g.descriptor(raw,spec)?;
    let codes=g.packAll(weights,target,"clamp")?;
    return Ok(g.wrap(g.Raster{..raw,data:codes},target));
}
pub fn threshold(source:g.Image,o:Threshold)->Result<g.Image,String> {
    let image=adjust.frame(source,false)?;
    if !is_finite(o.level) || !is_finite(o.softness) || o.softness<0f64 || o.channel=="all" {
        return Err("Material threshold needs a finite level, softness and one measurement channel");
    }
    let plan=measurement(image,o.channel)?;
    var values:Buffer<f64>=Buffer.empty();
    for pixel in adjust.native(image) {
        let gate=if o.mask.useAlpha {pixel.a} else {1f64};
        let weight=if gate==0f64 {0f64} else {k.fade(o.level-measured(pixel,plan),o.softness)};
        values=values.push(k.mask(gate,weight,o.mask.invert));
    }
    return makeMask(image,values.freeze(),o.mask);
}
pub fn runHistogram(source:g.Image,o:Options)->Result<HistogramValue,String> {
    let result=histogram(source,o)?;
    return Ok(HistogramValue{value:result});
}
pub fn runAutoLevels(source:g.Image,o:AutoOptions)->Result<AutoResult,String> {return autoLevels(source,o);}
pub fn runHistogramAdjust(source:g.Image,o:Adjustment)->Result<g.Value,String> {
    return ports.value(histogramAdjust(source,o));
}
pub fn runThreshold(source:g.Image,o:Threshold)->Result<g.Value,String> {return ports.value(threshold(source,o));}
