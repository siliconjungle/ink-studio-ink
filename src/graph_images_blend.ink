module Studio.GraphImageBlend;
import "graph_images.ink" as g;
import "graph_images_ports.ink" as ports;
import "portimages_core.ink" as k;

record Crop {left:f64,right:f64,top:f64,bottom:f64,}
record Options {mode:String,opacity:f64,mask:Option<g.Image>,crop:Crop,alpha:String,clamp:String,}
pub fn crop()->Crop {return Crop{left:0f64,right:1f64,top:0f64,bottom:1f64};}
pub fn options()->Options {
    return Options{mode:"copy",opacity:1f64,mask:None,crop:crop(),alpha:"source",clamp:"auto"};
}

// RasterBlendModes shares the component formulas with the native channel
// kernel. The bounded divide mode has a separate zero-denominator rule.
fn modeId(mode:String)->u32 {
    let modes=["add","subtract","multiply","","min","max","difference","","","","",
        "copy","screen","overlay","hardLight","softLight","addSub","divide","exclusion"];
    if mode=="switch" {return 11;}
    if mode=="" {return 19;}
    var id:u32=19;
    var i:u32=0;
    for name in modes {if mode==name {id=i;} i=i+1;}
    return id;
}
fn policy(o:Options)->Bool {
    let alpha=o.alpha=="source" || o.alpha=="ignore" || o.alpha=="straight" || o.alpha=="premultiplied";
    let clamp=o.clamp=="auto" || o.clamp=="mode" || o.clamp=="output" || o.clamp=="none";
    return modeId(o.mode)<19 && g.unit(o.opacity) && alpha && clamp;
}
fn sameExtent(a:g.Raster,b:g.Raster)->Bool {return a.width==b.width && a.height==b.height;}
fn compatible(a:g.Image,b:g.Image)->Bool {
    let x=a.descriptor;
    let y=b.descriptor;
    let shape=x.intent=="color" || (a.raster.channels==1 && b.raster.channels==1);
    return sameExtent(a.raster,b.raster) && shape && x.intent==y.intent && x.units==y.units && x.colorSpace==y.colorSpace;
}
fn cropValid(c:Crop)->Bool {
    return g.unit(c.left) && g.unit(c.right) && g.unit(c.top) && g.unit(c.bottom) && c.right>=c.left && c.bottom>=c.top;
}
fn output(a:g.Image,b:g.Image,alpha:String)->Result<g.Descriptor,String> {
    let base=a.descriptor;
    let paint=b.descriptor;
    if !compatible(a,b) {
        return Err("Image blend needs aligned matching RGB(A) or scalar images with the same intent, units and color space");
    }
    if (alpha=="straight" || alpha=="premultiplied") &&
        ((base.alpha!="none" && base.alpha!=alpha) || (paint.alpha!="none" && paint.alpha!=alpha)) {
        return Err(string_concat("Image blend alpha policy requires ",string_concat(alpha," inputs. Use image.convert.")));
    }
    if base.intent!="color" || (base.alpha=="none" && paint.alpha=="none") {return Ok(base);}
    let premul=alpha=="premultiplied" || (alpha=="source" && base.alpha=="premultiplied");
    return Ok(g.Descriptor{..base,layout:"rgba",alpha:if premul {"premultiplied"} else {"straight"}});
}
record Gate {samples:List<f64>,scale:f64,}
fn mask(grid:g.Raster,value:g.Image)->Result<Gate,String> {
    let image=g.requireImage(value,Some("mask"))?;
    if !sameExtent(grid,image.raster) {return Err("Image blend opacity mask must match the image extent");}
    return Ok(Gate{samples:image.raster.data,scale:g.scale(image.descriptor)});
}
fn coverage(grid:g.Raster,input:Option<g.Image>)->Result<Gate,String> {
    return input.fold(fn(v)=>mask(grid,v),fn(u)=>Ok(Gate{samples:[],scale:1f64}));
}
fn plan(image:g.Image,target:g.Descriptor,scale:f64,o:Options)->k.Blend {
    let width=f64_from_u32(image.raster.width);
    let height=f64_from_u32(image.raster.height);
    let limited=target.domain=="unit";
    let channels=string_byte_len(target.layout);
    let copy=channels==image.raster.channels && target.alpha==image.descriptor.alpha;
    return k.Blend{op:modeId(o.mode),opacity:o.opacity,gateScale:scale,ignore:o.alpha=="ignore",
        clampMode:o.clamp=="mode" || (o.clamp=="auto" && limited),clampOutput:o.clamp=="output",
        limited:limited,premul:target.alpha=="premultiplied",copy:copy,maximum:g.maximum(target.precision),
        single:target.precision=="float32",channels:channels,colors:if target.intent=="color" {3} else {1},
        left:k.cropEdge(o.crop.left,width),right:k.cropEdge(o.crop.right,width),
        top:k.cropEdge(o.crop.top,height),bottom:k.cropEdge(o.crop.bottom,height)};
}
fn paint(image:g.Image)->k.Paint {
    let d=image.descriptor;
    return k.Paint{data:[],channels:image.raster.channels,scale:g.scale(d),premul:d.alpha=="premultiplied",alpha:d.alpha!="none"};
}
fn renderRow(back:k.Paint,front:k.Paint,mask:List<f64>,spec:k.Blend,d:g.Descriptor,width:u32,y:u32)->Result<List<f64>,String> {
    let row=k.blendRow(back,front,mask,spec,width,f64_from_u32(y));
    if row.failed {return Err(string_concat("Image blend result ",string_concat(g.number(row.error)," is outside [0, 1]")));}
    let policy=if spec.clampMode || spec.clampOutput {"clamp"} else {"error"};
    return g.packAll(row.samples,d,policy);
}
fn lines(data:List<f64>,width:u32,height:u32)->List<List<f64>> {
    if length(data)==0 {return [];}
    let words=buffer(data);
    let columns=k.seq(width);
    var rows:Buffer<List<f64>>=Buffer.empty();
    for y in k.seq(height) {
        var row:Buffer<f64>=Buffer.empty();
        for x in columns {row=row.push(words.at_or(y*width+x,0f64));}
        rows=rows.push(row.freeze());
    }
    return rows.freeze();
}
fn render(a:g.Image,b:g.Image,gate:Gate,spec:k.Blend,d:g.Descriptor)->Result<g.Image,String> {
    let width=a.raster.width;
    let height=a.raster.height;
    let back=paint(a);
    let front=paint(b);
    let backRows=buffer(lines(a.raster.data,width*back.channels,height));
    let frontRows=buffer(lines(b.raster.data,width*front.channels,height));
    let masks=buffer(lines(gate.samples,width,height));
    var issue:String="";
    var data:Buffer<f64>=Buffer.empty();
    for y in k.seq(height) {
        if issue=="" {
            let first=k.Paint{..back,data:backRows.at_or(y,[])};
            let second=k.Paint{..front,data:frontRows.at_or(y,[])};
            let encoded=renderRow(first,second,masks.at_or(y,[]),spec,d,width,y);
            issue=encoded.fold(fn(v)=>"",fn(e)=>e);
            let samples:List<f64>=encoded.fold(fn(v)=>v,fn(e)=>[]);
            for x in samples {data=data.push(x);}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(g.wrap(g.Raster{..a.raster,channels:spec.channels,data:data.freeze()},d));
}
pub fn blend(background:g.Image,foreground:g.Image,o:Options)->Result<g.Image,String> {
    let a=g.requireImage(background,None)?;
    let b=g.requireImage(foreground,None)?;
    if !policy(o) {return Err("Invalid image blend mode, opacity, alpha policy or clamp");}
    let d=output(a,b,o.alpha)?;
    let gate=coverage(a.raster,o.mask)?;
    if !cropValid(o.crop) {return Err("Image blend crop needs ordered edges from 0 to 1");}
    return render(a,b,gate,plan(a,d,gate.scale,o),d);
}
pub fn runBlend(background:g.Image,foreground:g.Image,o:Options)->Result<g.Value,String> {
    return ports.value(blend(background,foreground,o));
}
