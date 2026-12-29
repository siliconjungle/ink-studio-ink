module Studio.PaletteStats;
import "portcolor_palette.ink" as k;
import "portcolor_palette_raster.ink" as raster;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;

record Settings {
    bins:u32,alpha:String,shadow:f64,highlight:f64,neutralSaturation:f64,
    neutralChroma:f64,accentSaturation:f64,accentChroma:f64,
}
pub fn defaults()->Settings {
    return Settings{bins:12,alpha:"visible",shadow:0.40f64,highlight:0.75f64,neutralSaturation:0.10f64,
        neutralChroma:0.02f64,accentSaturation:0.65f64,accentChroma:0.10f64};
}
fn valid(s:Settings)->Bool {
    return s.bins>=2 && s.bins<=32 && raster.mode(s.alpha) && core.unit(s.shadow) && core.unit(s.highlight) &&
        s.shadow<s.highlight && core.unit(s.neutralSaturation) && core.unit(s.neutralChroma) &&
        core.unit(s.accentSaturation) && core.unit(s.accentChroma);
}
record Metrics {brightness:String,hue:String,saturation:String,}
fn metrics()->Metrics {
    return Metrics{brightness:"oklab-lightness",hue:"hsv-hue-families",saturation:"hsv-saturation"};
}
record Bin {range:List<f64>,pixels:u32,share:f64,}
record Family {family:String,swatch:String,pixels:u32,share:f64,}
record Tone {pixels:u32,share:f64,swatches:u32,families:List<Family>,}
record Tones {shadows:Tone,midtones:Tone,highlights:Tone,accents:Tone,}
// Comparison reports share one set of measurement settings and metrics.
record Inspection {
    width:u32,height:u32,bitDepth:Option<u32>,alpha:raster.Alpha,sourceSwatches:u32,
    brightness:List<Bin>,saturation:List<Bin>,hue:List<Family>,tones:Tones,
}
record Report {
    settings:Settings,metrics:Metrics,width:u32,height:u32,bitDepth:Option<u32>,alpha:raster.Alpha,
    sourceSwatches:u32,brightness:List<Bin>,saturation:List<Bin>,hue:List<Family>,tones:Tones,
}
fn family(i:u32)->String {
    return ["red","orange","yellow","lime","green","mint","cyan","azure","blue","violet",
        "magenta","rose","neutral"].at_or(i,"");
}
fn key(i:u32)->String {
    return ["#e45d62","#e68c52","#e5c663","#a6c459","#63b875","#56bf9f","#58bfc8","#629bd7",
        "#697bd5","#9a77d3","#c974c5","#d7739c","#9ba2aa"].at_or(i,"");
}
fn share(n:u32,total:u32)->f64 {return k.share(f64_from_u32(n),f64_from_u32(total));}
record Group {pixels:u32,peak:u32,color:u32,swatches:u32,}
fn empty()->Group {return Group{pixels:0,peak:0,color:0,swatches:0};}
record Accum {brightness:Buffer<u32>,saturation:Buffer<u32>,hue:Buffer<u32>,tones:Buffer<Group>,}
fn add(buf:Buffer<u32>,i:u32,count:u32)->Buffer<u32> {
    let n=buf.at_or(i,0);
    return buf.set(i,n+count);
}
fn push(rows:Buffer<Group>,role:u32,id:u32,color:u32,n:u32)->Buffer<Group> {
    let i=role*13+id;
    let old=rows.at_or(i,empty());
    let peak=n>old.peak || (n==old.peak && color<old.color);
    return rows.set(i,Group{pixels:old.pixels+n,peak:if peak {n} else {old.peak},
        color:if peak {color} else {old.color},swatches:old.swatches+1});
}
fn classify(color:u32,s:Settings)->List<f64> {
    let rgb=c.rgb(color);
    let lab=c.lab(rgb);
    return k.classify(rgb,lab.at_or(0,0f64),lab.at_or(1,0f64),lab.at_or(2,0f64),f64_from_u32(s.bins),
        s.shadow,s.highlight,s.neutralSaturation,s.neutralChroma,s.accentSaturation,s.accentChroma);
}
fn count_color(state:Accum,color:u32,n:u32,s:Settings)->Accum {
    let labels=classify(color,s);
    let id=c.index(labels.at_or(2,0f64));
    let role=c.index(labels.at_or(3,0f64));
    let rows=push(state.tones,role,id,color,n);
    return Accum{brightness:add(state.brightness,c.index(labels.at_or(0,0f64)),n),
        saturation:add(state.saturation,c.index(labels.at_or(1,0f64)),n),hue:add(state.hue,id,n),
        tones:if labels.at_or(4,0f64)>0f64 {push(rows,3,id,color,n)} else {rows}};
}
fn bins(values:List<u32>,total:u32)->List<Bin> {
    let size=f64_from_u32(length(values));
    return values.map_indexed(fn(i)=>fn(n)=>Bin{range:[f64_from_u32(i)/size,f64_from_u32(i+1)/size],
        pixels:n,share:share(n,total)});
}
fn hues(values:List<u32>,total:u32)->List<Family> {
    return values.map_indexed(fn(i)=>fn(n)=>Family{family:family(i),swatch:key(i),pixels:n,share:share(n,total)});
}
fn present(rows:List<Group>,role:u32,id:u32,pixels:u32)->Family {
    let row=rows.at_or(role*13+id,empty());
    return Family{family:family(id),swatch:c.hex(row.color),pixels:row.pixels,share:share(row.pixels,pixels)};
}
fn tone(rows:List<Group>,role:u32,total:u32)->Tone {
    var pixels:u32=0;
    var swatches:u32=0;
    var order:Buffer<u32>=Buffer.empty();
    for i in 0..13 {
        let row=rows.at_or(role*13+i,empty());
        pixels=pixels+row.pixels;
        swatches=swatches+row.swatches;
        // Equal populations retain the family order of the hue histogram.
        if row.pixels>0 {order=order.push((16777216-row.pixels)*16+i);}
    }
    let keys=order.freeze().sort();
    let families=keys.map(fn(value)=>present(rows,role,value&15,pixels));
    return Tone{pixels:pixels,share:share(pixels,total),swatches:swatches,families:families};
}
fn tones(rows:List<Group>,total:u32)->Tones {
    return Tones{shadows:tone(rows,0,total),midtones:tone(rows,1,total),highlights:tone(rows,2,total),accents:tone(rows,3,total)};
}
fn inspect(image:raster.Image,settings:Settings)->Result<Inspection,String> {
    if !valid(settings) {
        return Err("Use 2–32 bins, an alpha mode, and valid distribution thresholds with shadow below highlight");
    }
    let hist=raster.histogram(image,settings.alpha)?;
    let initial=Accum{brightness:buffer_fill(settings.bins,0),saturation:buffer_fill(settings.bins,0),
        hue:buffer_fill(13,0),tones:buffer_fill(52,empty())};
    let colors=hist.colors;
    let amounts=hist.counts;
    let counts=repeat_until(length(colors),initial,fn(a)=>false,fn(i)=>fn(a)=>
        count_color(a,colors.at_or(i,0),amounts.at_or(i,0),settings));
    let total=hist.alpha.included;
    return Ok(Inspection{width:image.width,height:image.height,bitDepth:image.bitDepth,
        alpha:hist.alpha,sourceSwatches:length(hist.colors),brightness:bins(counts.brightness.freeze(),total),
        saturation:bins(counts.saturation.freeze(),total),hue:hues(counts.hue.freeze(),total),tones:tones(counts.tones.freeze(),total)});
}

pub fn distributions(image:raster.Image,settings:Settings)->Result<Report,String> {
    let row=inspect(image,settings)?;
    return Ok(Report{settings:settings,metrics:metrics(),width:row.width,height:row.height,bitDepth:row.bitDepth,
        alpha:row.alpha,sourceSwatches:row.sourceSwatches,brightness:row.brightness,saturation:row.saturation,
        hue:row.hue,tones:row.tones});
}

record BinDelta {range:List<f64>,referenceShare:f64,studioShare:f64,change:f64,}
record HueDelta {family:String,referenceShare:f64,studioShare:f64,change:f64,}
record ToneDelta {shadows:f64,midtones:f64,highlights:f64,accents:f64,}
record Differences {brightness:List<BinDelta>,saturation:List<BinDelta>,hue:List<HueDelta>,tones:ToneDelta,}
record Comparison {settings:Settings,metrics:Metrics,reference:Inspection,studio:Inspection,differences:Differences,}
fn compareBin(a:Bin,b:Bin)->BinDelta {
    return BinDelta{range:a.range,referenceShare:a.share,studioShare:b.share,change:b.share-a.share};
}
fn compareBins(a:List<Bin>,b:List<Bin>)->List<BinDelta> {
    return a.map_indexed(fn(i)=>fn(bin)=>compareBin(bin,b.at_or(i,bin)));
}
fn compareHue(a:Family,b:Family)->HueDelta {
    return HueDelta{family:a.family,referenceShare:a.share,studioShare:b.share,change:b.share-a.share};
}
fn compareTones(a:Tones,b:Tones)->ToneDelta {
    return ToneDelta{shadows:b.shadows.share-a.shadows.share,midtones:b.midtones.share-a.midtones.share,
        highlights:b.highlights.share-a.highlights.share,accents:b.accents.share-a.accents.share};
}
pub fn compareDistributions(reference:raster.Image,studio:raster.Image,settings:Settings)->Result<Comparison,String> {
    let a=inspect(reference,settings)?;
    let b=inspect(studio,settings)?;
    let delta=Differences{brightness:compareBins(a.brightness,b.brightness),saturation:compareBins(a.saturation,b.saturation),
        hue:a.hue.map_indexed(fn(i)=>fn(row)=>compareHue(row,b.hue.at_or(i,row))),tones:compareTones(a.tones,b.tones)};
    return Ok(Comparison{settings:settings,metrics:metrics(),reference:a,studio:b,differences:delta});
}
