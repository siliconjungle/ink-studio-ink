module Studio.GraphImages;
import "std:binary64_decimal" as decimal;
import "js_math.ink" as m;
import "portimages_core.ink" as k;
import "pixel_bitmap_text.ink" as text;

// Native integer samples stay in their encoding. Only uniform inputs and
// working-space samples use normalized units. "array" is serialized storage.
record Pair {x:f64,y:f64,}
record Extent {width:u32,height:u32,}
record Tiling {u:String,v:String,}
record Raster {
    width:u32,height:u32,channels:u32,data:List<f64>,storage:String,
    pivot:Option<Pair>,colorSpace:Option<String>,
}
record Descriptor {
    intent:String,layout:String,precision:String,units:String,colorSpace:String,
    alpha:String,domain:String,tiling:Tiling,sampling:String,
    pixelPitchMm:Option<Pair>,materialSeed:Option<f64>,
    normalSpace:Option<String>,normalOrientation:Option<String>,
}
record Settings {
    intent:String,layout:Option<String>,precision:Option<String>,units:Option<String>,
    colorSpace:Option<String>,alpha:Option<String>,domain:Option<String>,
    tiling:Tiling,sampling:String,pixelPitchMm:Option<Pair>,materialSeed:Option<f64>,
    normalSpace:Option<String>,normalOrientation:Option<String>,
}
record Image {format:String,version:u32,raster:Raster,descriptor:Descriptor,}
record Inspection {extent:Extent,descriptor:Descriptor,}
record Value {value:Image,}

pub fn pair(x:f64,y:f64)->Pair {return Pair{x:x,y:y};}
pub fn edges(u:String,v:String)->Tiling {return Tiling{u:u,v:v};}
pub fn raster(w:u32,h:u32,channels:u32,data:List<f64>)->Raster {
    return Raster{width:w,height:h,channels:channels,data:data,storage:"array",pivot:None,colorSpace:None};
}
pub fn infer(w:u32,h:u32,data:List<f64>)->Raster {
    return raster(w,h,quot_or(length(data),w*h,0),data);
}
pub fn settings(intent:String)->Settings {
    return Settings{intent:intent,layout:None,precision:None,units:None,colorSpace:None,alpha:None,
        domain:None,tiling:edges("clamp","clamp"),sampling:"nearest",pixelPitchMm:None,
        materialSeed:None,normalSpace:None,normalOrientation:None};
}
pub fn exact(d:Descriptor)->Settings {
    return Settings{intent:d.intent,layout:Some(d.layout),precision:Some(d.precision),units:Some(d.units),
        colorSpace:Some(d.colorSpace),alpha:Some(d.alpha),domain:Some(d.domain),tiling:d.tiling,
        sampling:d.sampling,pixelPitchMm:d.pixelPitchMm,materialSeed:d.materialSeed,
        normalSpace:d.normalSpace,normalOrientation:d.normalOrientation};
}
fn get(v:Option<String>,fallback:String)->String {return v.fold(fn(x)=>x,fn(u)=>fallback);}
fn maximum(precision:String)->f64 {
    if precision=="unorm8" {return 255f64;}
    return if precision=="unorm16" {65535f64} else {0f64};
}
fn scale(d:Descriptor)->f64 {return m.max(1f64,maximum(d.precision));}
fn floating(p:String)->Bool {return p=="float32" || p=="float64";}
fn precision(p:String)->Bool {return floating(p) || maximum(p)>0f64;}
fn linear(space:String)->Bool {return space=="srgb-linear" || space=="display-p3-linear";}
fn color(space:String)->Bool {return linear(space) || space=="srgb" || space=="display-p3";}
fn edge(s:String)->Bool {return s=="clamp" || s=="transparent" || s=="wrap" || s=="mirror";}
fn sampling(s:String)->Bool {return s=="nearest" || s=="linear";}
fn intent(s:String)->Bool {return s=="color" || s=="height" || s=="mask" || s=="normal" || s=="data";}
fn layout(s:String)->Bool {return s=="r" || s=="rg" || s=="rgb" || s=="rgba" || s=="xyz" || s=="xyza";}
fn dimensions(w:u32,h:u32)->Bool {return w>0 && h>0 && w<=8192 && h<=8192 && w*h<=16777216;}
fn safeInteger(x:f64)->Bool {return is_finite(x) && x==floor(x) && m.abs(x)<=9007199254740991f64;}
fn finitePair(p:Pair)->Bool {return is_finite(p.x) && is_finite(p.y);}
fn finite(data:List<f64>)->Bool {
    return fold_until(data,true,fn(n)=>fn(ok)=>!ok,fn(n)=>fn(ok)=>ok && is_finite(n));
}
fn bounded(r:Raster)->Bool {
    return dimensions(r.width,r.height) && r.channels>=1 && r.channels<=4 &&
        length(r.data)==r.width*r.height*r.channels &&
        r.pivot.fold(fn(p)=>finitePair(p),fn(u)=>true) && finite(r.data);
}
fn whitespace(c:u32)->Bool {
    return (c>=9 && c<=13) || c==32 || c==160 || c==5760 || (c>=8192 && c<=8202) ||
        c==8232 || c==8233 || c==8239 || c==8287 || c==12288 || c==65279;
}
fn unitName(name:String)->Bool {
    let size=string_byte_len(name);
    if size==0 || size>192 {return false;}
    var offset:u32=0;
    var units:u32=0;
    var clean:Bool=true;
    while offset<size && units<64 limit 64 {
        let c=text.scalar(name,offset);
        if (offset==0 || offset+c.bytes==size) && whitespace(c.code) {clean=false;}
        offset=offset+c.bytes;
        units=units+c.units;
    }
    return clean && offset==size && units<=64;
}
fn defaultLayout(kind:String,channels:u32)->String {
    if kind=="normal" {return if channels==4 {"xyza"} else {"xyz"};}
    return ["r","rg","rgb","rgba"].at_or(channels-1,"");
}
fn defaultAlpha(kind:String,lanes:String)->String {
    if (kind=="color" && lanes=="rgba") || (kind=="normal" && lanes=="xyza") {return "straight";}
    return "none";
}
fn domain(kind:String,encoding:String,space:String)->String {
    if maximum(encoding)>0f64 || kind=="mask" || (kind=="color" && !linear(space)) {return "unit";}
    return if kind=="normal" {"signed-unit"} else {"finite"};
}
fn resolved(r:Raster,s:Settings)->Descriptor {
    let kind=s.intent;
    let lanes=get(s.layout,defaultLayout(kind,r.channels));
    let encoding=get(s.precision,if r.storage=="array" {"float64"} else {r.storage});
    let space=get(s.colorSpace,if kind=="color" {get(r.colorSpace,"srgb")} else {"none"});
    return Descriptor{intent:kind,layout:lanes,precision:encoding,units:get(s.units,if kind=="height" {""} else {"unitless"}),
        colorSpace:space,alpha:get(s.alpha,defaultAlpha(kind,lanes)),domain:domain(kind,encoding,space),
        tiling:s.tiling,sampling:s.sampling,pixelPitchMm:s.pixelPitchMm,materialSeed:s.materialSeed,
        normalSpace:s.normalSpace,normalOrientation:s.normalOrientation};
}
fn encodingValid(d:Descriptor,channels:u32)->Bool {
    let alpha=d.alpha=="none" || ((d.alpha=="straight" || d.alpha=="premultiplied") &&
        (d.layout=="rgba" || d.layout=="xyza"));
    return intent(d.intent) && layout(d.layout) && string_byte_len(d.layout)==channels &&
        precision(d.precision) && unitName(d.units) && alpha && sampling(d.sampling);
}
fn normalMetadata(d:Descriptor)->Bool {
    let space=d.normalSpace.fold(fn(s)=>d.intent=="normal" && (s=="tangent" || s=="world"),fn(u)=>true);
    let orientation=d.normalOrientation.fold(fn(s)=>d.intent=="normal" && d.normalSpace!=Some("world") &&
        (s=="opengl" || s=="directx"),fn(u)=>true);
    return space && orientation;
}
fn compatible(d:Descriptor)->Bool {
    if d.intent=="color" {
        return color(d.colorSpace) && (d.layout=="rgb" || d.layout=="rgba") &&
            ((d.alpha=="none")== (d.layout=="rgb")) && d.units=="unitless";
    }
    if d.colorSpace!="none" {return false;}
    if d.intent=="normal" {return d.layout=="xyz" || d.layout=="xyza";}
    return d.intent=="data" || d.layout=="r";
}
fn descriptor(r:Raster,s:Settings)->Result<Descriptor,String> {
    let d=resolved(r,s);
    if !encodingValid(d,r.channels) {return Err("Invalid graph image intent, layout, precision, units, alpha or sampling");}
    if d.pixelPitchMm.fold(fn(p)=>!finitePair(p) || p.x<=0f64 || p.y<=0f64,fn(u)=>false) {
        return Err("Graph image pixel pitch needs two positive millimeter values");
    }
    if d.materialSeed.fold(fn(n)=>!safeInteger(n),fn(u)=>false) {return Err("Graph image material seed must be a safe integer");}
    if !normalMetadata(d) {return Err("Normal space and orientation must describe a tangent or world normal image");}
    if !edge(d.tiling.u) || !edge(d.tiling.v) {return Err("Invalid graph image tiling");}
    if !compatible(d) {return Err("Graph image layout or color space does not match its intent");}
    if r.colorSpace.fold(fn(c)=>c!=d.colorSpace,fn(u)=>false) {
        return Err("Graph image declaration cannot change an existing color space tag");
    }
    if d.intent=="height" && !floating(d.precision) {return Err("Height images need floating point precision");}
    if s.domain.fold(fn(c)=>c!=d.domain,fn(u)=>false) {return Err("Graph image domain does not match its encoding");}
    return Ok(d);
}
fn samples(r:Raster,d:Descriptor,serialized:Bool)->Bool {
    if r.storage!="array" && r.storage!=d.precision {return false;}
    let single=d.precision=="float32";
    let max=maximum(d.precision);
    let limited=d.domain=="unit";
    let signed=d.domain=="signed-unit";
    let alpha=d.alpha!="none";
    let associated=d.alpha=="premultiplied";
    let capped=d.intent=="color" && limited;
    let stride=r.channels;
    let data=buffer(r.data);
    var ok:Bool=true;
    var i:u32=0;
    for x in r.data {
        let last=i-rem_or(i,stride,0)+stride-1;
        let opacity=alpha && i==last;
        if single && (!is_finite(m.fround(x)) || (serialized && m.fround(x)!=x)) {ok=false;}
        if associated && !opacity && !k.validAssociation(x,data.at_or(last,0f64),capped) {ok=false;}
        if !k.validSample(x,max,opacity,limited,signed) {ok=false;}
        i=i+1;
    }
    return ok;
}
fn native(x:f64,p:String)->f64 {return if p=="float32" {m.fround(x)} else {x};}
fn wrap(r:Raster,d:Descriptor)->Image {
    let grid=Raster{..r,colorSpace:None,storage:d.precision};
    return Image{format:"ink-studio/graph-image",version:1,raster:grid,descriptor:d};
}
pub fn valid(value:Image,kind:Option<String>)->Bool {
    if value.format!="ink-studio/graph-image" || value.version!=1 || !bounded(value.raster) {return false;}
    if kind.fold(fn(i)=>i!=value.descriptor.intent,fn(u)=>false) {return false;}
    return descriptor(value.raster,exact(value.descriptor)).fold(fn(d)=>samples(value.raster,d,true),fn(e)=>false);
}
fn gray(d:Descriptor)->Bool {return (d.intent=="mask" || d.intent=="data") && d.layout=="r" && d.units=="unitless";}
pub fn validGray(value:Image)->Bool {return gray(value.descriptor) && valid(value,None);}
fn requireImage(source:Image,kind:Option<String>)->Result<Image,String> {
    if !valid(source,kind) {
        let name=kind.fold(fn(i)=>string_concat(i," "),fn(u)=>"");
        return Err(string_concat("Expected a valid typed ",string_concat(name,"image")));
    }
    return Ok(source);
}
pub fn declare(source:Raster,s:Settings)->Result<Image,String> {
    if !bounded(source) {return Err("Graph image needs a bounded source raster and a valid pivot");}
    let d=descriptor(source,s)?;
    if !samples(source,d,false) {
        return Err(string_concat("Graph image samples do not match ",string_concat(d.precision,string_concat(" ",d.domain))));
    }
    let data=if d.precision=="float32" {source.data.map(fn(x)=>m.fround(x))} else {source.data};
    return Ok(wrap(Raster{..source,data:data},d));
}
pub fn inspect(source:Image)->Result<Inspection,String> {
    let image=requireImage(source,None)?;
    return Ok(Inspection{extent:Extent{width:image.raster.width,height:image.raster.height},descriptor:image.descriptor});
}
pub fn toRaster(source:Image)->Result<Raster,String> {
    let image=requireImage(source,None)?;
    let tag:Option<String>=if image.descriptor.intent=="color" {Some(image.descriptor.colorSpace)} else {None};
    return Ok(Raster{..image.raster,colorSpace:tag});
}

// Literal node shapes are resolved before execution. Declaration infers
// channels from its raster, while uniform and conversion use these defaults.
fn literal(s:Settings,source:Option<Descriptor>,name:String)->Result<String,String> {
    if !intent(s.intent) {return Err(string_concat(name," needs a literal descriptor with an image intent"));}
    let fallback=defaultLayout(s.intent,if s.intent=="color" {3} else {1});
    let preferred=source.fold(fn(d)=>if d.intent==s.intent {d.layout} else {fallback},fn(u)=>fallback);
    let lanes=get(s.layout,preferred);
    if !layout(lanes) {return Err(string_concat(name," needs a valid image layout"));}
    return Ok(lanes);
}
fn policy(s:String)->Bool {return s=="error" || s=="clamp";}
fn number(x:f64)->String {return decimal.finite(x).fold(fn(s)=>s,fn(u)=>"nonfinite");}
fn rangeError(x:f64,signed:Bool)->String {
    let suffix=if signed {" is outside [-1, 1]"} else {" is outside [0, 1]"};
    return string_concat("Image sample ",string_concat(number(x),suffix));
}
fn packIssue(x:f64,d:Descriptor,opacity:Bool,range:String)->String {
    if !is_finite(x) {return "Image conversion needs finite samples";}
    let signed=!opacity && d.domain=="signed-unit";
    if opacity || d.domain!="finite" {
        let lo=if signed {-1f64} else {0f64};
        if range=="error" && (x<lo || x>1f64) {return rangeError(x,signed);}
    } else {
        if d.precision=="float32" && !is_finite(m.fround(x)) {return "Image sample exceeds float32 range";}
    }
    return "";
}
fn encode(x:f64,d:Descriptor,opacity:Bool)->f64 {
    let max=maximum(d.precision);
    if max>0f64 {return k.quantize(k.unit(x),max);}
    if opacity || d.domain=="unit" {return native(k.unit(x),d.precision);}
    if d.domain=="signed-unit" {return native(k.bounded(x,-1f64,1f64),d.precision);}
    return native(x,d.precision);
}
fn packAll(data:List<f64>,d:Descriptor,range:String)->Result<List<f64>,String> {
    let stride=string_byte_len(d.layout);
    let alpha=d.alpha!="none";
    var out:Buffer<f64>=Buffer.empty();
    var issue:String="";
    var i:u32=0;
    for x in data {
        let opacity=alpha && rem_or(i,stride,0)==stride-1;
        if issue=="" {issue=packIssue(x,d,opacity,range);}
        out=out.push(encode(x,d,opacity));
        i=i+1;
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}
fn unassociated(input:List<f64>,d:Descriptor)->Bool {
    if d.alpha!="premultiplied" {return false;}
    let last=length(input)-1;
    let coverage=input.at_or(last,0f64);
    let limited=d.intent=="color" && d.domain=="unit";
    var bad:Bool=false;
    for x in input.take(last) {if !k.validAssociation(x,coverage,limited) {bad=true;}}
    return bad;
}
pub fn uniform(input:List<f64>,width:u32,height:u32,s:Settings)->Result<Image,String> {
    if !dimensions(width,height) {return Err("Uniform image extent exceeds the raster budget");}
    let lanes=literal(s,None,"image.uniform")?;
    let n=string_byte_len(lanes);
    if length(input)!=n || !finite(input) {
        let need=string_concat(number(f64_from_u32(n))," finite sample values");
        return Err(string_concat("Uniform ",string_concat(lanes,string_concat(" image needs ",need))));
    }
    let raw=raster(1,1,n,input);
    let d=descriptor(raw,Settings{..s,layout:Some(lanes)})?;
    if unassociated(input,d) {return Err("Uniform image samples do not match its premultiplied alpha");}
    let pixel=packAll(input,d,"error")?;
    if !samples(Raster{..raw,data:pixel},d,true) {return Err("Uniform image samples do not match its alpha encoding");}
    return Ok(wrap(raster(width,height,n,k.repeatPixel(pixel,width*height)),d));
}
fn axis(s:String)->u32 {
    if s=="clamp" {return 0;}
    if s=="transparent" {return 1;}
    return if s=="wrap" {2} else {3};
}
fn grid(width:u32,height:u32,channels:u32,tiling:Tiling)->k.Grid {
    return k.Grid{width:width,height:height,channels:channels,u:axis(tiling.u),v:axis(tiling.v)};
}
fn samplingPlan(r:Raster,d:Descriptor)->k.Native {
    let domainId:u32=if d.domain=="unit" {1} else {if d.domain=="signed-unit" {2} else {0}};
    return k.Native{grid:grid(r.width,r.height,r.channels,d.tiling),straight:d.alpha=="straight",
        alpha:d.alpha!="none",linear:d.sampling=="linear",maximum:maximum(d.precision),domain:domainId};
}
fn pivotAt(p:Pair,w:u32,h:u32,fromW:u32,fromH:u32)->Pair {
    return pair(k.pivot(p.x,f64_from_u32(w),f64_from_u32(fromW)),k.pivot(p.y,f64_from_u32(h),f64_from_u32(fromH)));
}
pub fn resize(source:Image,width:u32,height:u32)->Result<Image,String> {
    let image=requireImage(source,None)?;
    if !dimensions(width,height) {return Err("Image resize extent exceeds the raster budget");}
    let r=image.raster;
    let d=image.descriptor;
    let samples=k.resize(r.data,samplingPlan(r,d),width,height);
    let data=if d.precision=="float32" {samples.map(fn(x)=>m.fround(x))} else {samples};
    let pivot:Option<Pair>=r.pivot.fold(fn(p)=>Some(pivotAt(p,width,height,r.width,r.height)),fn(u)=>None);
    return declare(Raster{..r,width:width,height:height,data:data,pivot:pivot,storage:d.precision},exact(d));
}

// A missing pivot or physical pitch is a wildcard only for operations
// allowing differently annotated inputs. Channel packing requires equality.
fn alignedPair(a:Option<Pair>,b:Option<Pair>,allowMissing:Bool)->Bool {
    return a==b || (allowMissing && (a==None || b==None));
}
fn aligned(a:Image,b:Image,allowMissing:Bool)->Bool {
    return a.raster.width==b.raster.width && a.raster.height==b.raster.height &&
        alignedPair(a.raster.pivot,b.raster.pivot,allowMissing) &&
        alignedPair(a.descriptor.pixelPitchMm,b.descriptor.pixelPitchMm,allowMissing);
}
fn unit(x:f64)->Bool {return is_finite(x) && x>=0f64 && x<=1f64;}
record Border {u:Option<String>,v:Option<String>,}
pub fn inherit()->Border {return Border{u:None,v:None};}
pub fn border(mode:String)->Border {return Border{u:Some(mode),v:Some(mode)};}
fn borders(b:Border,fallback:Tiling)->Result<Tiling,String> {
    let t=edges(get(b.u,fallback.u),get(b.v,fallback.v));
    if !edge(t.u) || !edge(t.v) {return Err("Unknown image border policy");}
    return Ok(t);
}
fn retag(r:Raster,d:Descriptor,p:Option<String>)->Result<Descriptor,String> {
    return descriptor(r,Settings{..exact(d),precision:Some(get(p,d.precision)),domain:None});
}
