module Studio.GraphImageTexture;
import "graph_images.ink" as g;
import "graph_images_samples.ink" as samples;
import "graph_images_ports.ink" as ports;
import "graph_images_morphology.ink" as morph;
import "portimages_core.ink" as k;
import "js_math.ink" as m;

fn bounded(source:g.Image,kind:Option<String>)->Result<g.Image,String> {
    let image=g.requireImage(source,kind)?;
    if image.raster.width*image.raster.height>4000000 {return Err("Advanced texture filter exceeds its grid budget");}
    return Ok(image);
}

// The kernels mark untouched sites, changed pixels and invalid samples.
// Only marked writes go through the color/coverage codec. In particular
// a stationary path and an unselected scan pixel keep hidden native RGB.
record Patch {value:g.Image,amounts:List<f64>,}
record Pixel {codes:List<f64>,amount:f64,next:u32,write:Bool,issue:String,}
record Stream {mode:samples.Codec,native:List<f64>,patch:List<f64>,cleanup:Bool,}
fn read(source:Stream,i:u32,p:u32)->Pixel {
    let flag=source.patch.at_or(i,-1f64);
    let lanes=source.mode.lanes;
    let stride=length(lanes);
    if flag<0f64 {
        let error=if source.cleanup {"Scan illumination multipliers must be in [1/32, 32]"} else {"Slope blur gradient exceeds its numeric range"};
        return Pixel{codes:[],amount:0f64,next:i+1,write:false,issue:error};
    }
    if flag==0f64 {
        let raw=lanes.map(fn(c)=>source.native.at_or(p*stride+c,0f64));
        return Pixel{codes:raw,amount:0f64,next:i+1,write:false,issue:""};
    }
    let amount=if source.cleanup {source.patch.at_or(i+1,0f64)} else {0f64};
    let start=if source.cleanup {i+2} else {i+1};
    let pixel=lanes.map(fn(c)=>source.patch.at_or(start+c,0f64));
    return Pixel{codes:pixel,amount:amount,next:start+stride,write:true,issue:""};
}
fn apply(image:g.Image,patch:List<f64>,cleanup:Bool)->Result<Patch,String> {
    let stream=Stream{mode:samples.codec(image.descriptor),native:image.raster.data,patch:patch,cleanup:cleanup};
    var data:Buffer<f64>=Buffer.empty();
    var repaired:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var issue:String="";
    for p in k.seq(image.raster.width*image.raster.height) {
        if issue=="" {
            let pixel=read(stream,i,p);
            let result=if pixel.write {samples.write(stream.mode,pixel.codes)} else {Ok(pixel.codes)};
            issue=result.fold(fn(v)=>pixel.issue,fn(e)=>e);
            let codes:List<f64>=result.fold(fn(v)=>v,fn(e)=>[]);
            i=pixel.next;
            if cleanup {repaired=repaired.push(pixel.amount);}
            for x in codes {data=data.push(x);}
        }
    }
    if issue!="" {return Err(issue);}
    let value=g.wrap(g.Raster{..image.raster,data:data.freeze()},image.descriptor);
    return Ok(Patch{value:value,amounts:repaired.freeze()});
}
record Changes {source:g.Image,patch:List<f64>,}
fn updated(changes:Changes)->Result<g.Image,String> {
    if length(changes.patch)==0 {return Ok(changes.source);}
    let result=apply(changes.source,changes.patch,false)?;
    return Ok(result.value);
}
record Seam {axes:String,widthU:u32,widthV:u32,strength:f64,}
pub fn seamOptions()->Seam {return Seam{axes:"both",widthU:8,widthV:8,strength:1f64};}
fn seamChanges(source:g.Image,o:Seam)->Result<Changes,String> {
    let image=bounded(source,None)?;
    if (o.axes!="u" && o.axes!="v" && o.axes!="both") || !g.unit(o.strength) ||
        o.widthU<1 || o.widthU>256 || o.widthV<1 || o.widthV>256 {
        return Err("Seam repair needs valid axes, blend widths and strength");
    }
    let du=if o.axes!="v" && image.raster.width>1 {f64_from_u32(o.widthU)} else {0f64};
    let dv=if o.axes!="u" && image.raster.height>1 {f64_from_u32(o.widthV)} else {0f64};
    if o.strength==0f64 || (du==0f64 && dv==0f64) {return Ok(Changes{source:image,patch:[]});}
    let w=samples.working(image,image.descriptor.tiling)?;
    return Ok(Changes{source:image,patch:k.seams(w.values,w.spec,du,dv,o.strength)});
}
pub fn seamRepair(source:g.Image,o:Seam)->Result<g.Image,String> {
    let changes=seamChanges(source,o)?;
    return updated(changes);
}
record Slope {
    distance:f64,samples:u32,mode:String,slopeGain:f64,border:g.Border,mapBorder:g.Border,filter:String,
}
pub fn slopeOptions()->Slope {
    return Slope{distance:6f64,samples:8,mode:"average",slopeGain:1f64,border:g.inherit(),mapBorder:g.inherit(),filter:"linear"};
}
fn slopeMode(name:String)->u32 {
    if name=="average" {return 0;}
    if name=="min" {return 1;}
    return if name=="max" {2} else {3};
}
fn slopeCost(cells:u32,count:u32,linear:Bool)->Bool {
    return cells<=quot_or(128000000,count*(if linear {20} else {17}),0);
}
record Trail {source:g.Image,driver:g.Image,tiling:g.Tiling,map:k.Grid,mode:u32,}
fn trail(source:g.Image,slopeSource:g.Image,o:Slope)->Result<Trail,String> {
    let image=bounded(source,None)?;
    let driver=bounded(slopeSource,Some("height"))?;
    let mode=slopeMode(o.mode);
    if !is_finite(o.distance) || m.abs(o.distance)>128f64 || o.samples<2 || o.samples>32 || mode==3 ||
        !is_finite(o.slopeGain) || o.slopeGain<0f64 || o.slopeGain>64f64 || !g.sampling(o.filter) {
        return Err("Slope blur needs bounded travel, samples, gain and a valid blend mode");
    }
    let tiling=g.borders(o.border,image.descriptor.tiling)?;
    let mapTiling=g.borders(o.mapBorder,driver.descriptor.tiling)?;
    let map=g.grid(driver.raster.width,driver.raster.height,1,mapTiling);
    return Ok(Trail{source:image,driver:driver,tiling:tiling,map:map,mode:mode});
}
fn slopeChanges(source:g.Image,slopeSource:g.Image,o:Slope)->Result<Changes,String> {
    let path=trail(source,slopeSource,o)?;
    if o.distance==0f64 || o.slopeGain==0f64 {return Ok(Changes{source:path.source,patch:[]});}
    if !slopeCost(source.raster.width*source.raster.height,o.samples,o.filter=="linear") {
        return Err("Slope blur exceeds its sample budget");
    }
    let w=samples.working(path.source,path.tiling)?;
    let changes=k.trailBlur(w.values,w.spec,path.driver.raster.data,path.map,o.distance,o.samples,
        o.filter=="linear",path.mode,o.slopeGain);
    return Ok(Changes{source:path.source,patch:changes});
}
pub fn slopeBlur(source:g.Image,slopeSource:g.Image,o:Slope)->Result<g.Image,String> {
    let changes=slopeChanges(source,slopeSource,o)?;
    return updated(changes);
}

record Cleanup {
    radius:u32,threshold:f64,support:f64,amount:f64,border:g.Border,illuminationStrength:f64,reference:f64,
}
pub fn cleanupOptions()->Cleanup {
    return Cleanup{radius:1,threshold:0.15f64,support:0.8f64,amount:1f64,border:g.inherit(),
        illuminationStrength:1f64,reference:1f64};
}
record Cleaned {value:g.Image,repaired:g.Image,}
fn plane(image:g.Image,other:g.Image,mask:Bool)->Result<List<f64>,String> {
    let gate=g.requireImage(other,None)?;
    if !g.aligned(image,gate,true) || !g.gray(gate.descriptor) || (mask && gate.descriptor.intent!="mask") {
        let kind=if mask {"mask"} else {"illumination"};
        return Err(string_concat(string_concat("Scan cleanup ",kind)," must be an aligned unitless scalar image"));
    }
    return Ok(k.decoded(gate.raster.data,g.scale(gate.descriptor)));
}
fn coverage(image:g.Image)->List<f64> {
    let r=image.raster;
    let cells=r.width*r.height;
    if image.descriptor.alpha=="none" {return buffer_fill(cells,1f64).freeze();}
    let scale=g.scale(image.descriptor);
    let data=buffer(r.data);
    let stride=r.channels;
    return k.seq(cells).map(fn(i)=>data.at_or((i+1)*stride-1,0f64)/scale);
}
fn cleanupScan(image:g.Image,mask:Option<g.Image>,illumination:Option<g.Image>)->Result<k.Scan,String> {
    let color=image.descriptor.intent=="color";
    let channel=if color {"luminance"} else {"value"};
    let measured=morph.measure(image,Some(channel),4000000)?;
    let gate=mask.fold(fn(v)=>plane(image,v,true),fn(u)=>Ok([]))?;
    if illumination!=None && !color {return Err("Scan illumination compensation needs a color source");}
    let gain=illumination.fold(fn(v)=>plane(image,v,false),fn(u)=>Ok([]))?;
    return Ok(k.Scan{values:measured.values,coverage:coverage(image),gate:gate,gain:gain});
}
fn validCleanup(o:Cleanup)->Bool {
    return o.radius>=1 && o.radius<=4 && morph.positiveWidth(o.threshold) && g.unit(o.support) &&
        o.support>=0.5f64 && g.unit(o.amount) && g.unit(o.illuminationStrength) &&
        is_finite(o.reference) && o.reference>=0.03125f64 && o.reference<=32f64;
}
fn cleanupPass(image:g.Image,o:Cleanup,scan:k.Scan)->Result<Changes,String> {
    let span=2*o.radius+1;
    if o.amount>0f64 && image.raster.width*image.raster.height>quot_or(24000000,span*span,0) {
        return Err("Scan cleanup exceeds its neighborhood budget");
    }
    let tiling=g.borders(o.border,image.descriptor.tiling)?;
    if !g.finite(scan.values) {return Err("Scan cleanup received a nonfinite measurement");}
    let w=samples.working(image,tiling)?;
    let config=k.Cleanup{threshold:o.threshold,support:o.support,amount:o.amount,radius:o.radius,
        reference:o.reference,illumination:o.illuminationStrength};
    return Ok(Changes{source:image,patch:k.cleanup(w.values,w.spec,scan,config)});
}
fn scanChanges(source:g.Image,o:Cleanup,mask:Option<g.Image>,illumination:Option<g.Image>)->Result<Changes,String> {
    let image=bounded(source,None)?;
    if !validCleanup(o) {return Err("Invalid scan cleanup outlier or illumination options");}
    let scan=cleanupScan(image,mask,illumination)?;
    return cleanupPass(image,o,scan);
}
pub fn scanCleanup(source:g.Image,o:Cleanup,mask:Option<g.Image>,illumination:Option<g.Image>)->Result<Cleaned,String> {
    let changes=scanChanges(source,o,mask,illumination)?;
    let result=apply(changes.source,changes.patch,true)?;
    let repaired=morph.mask(changes.source,result.amounts,"float32")?;
    return Ok(Cleaned{value:result.value,repaired:repaired});
}
pub fn runSeamRepair(source:g.Image,o:Seam)->Result<g.Value,String> {return ports.value(seamRepair(source,o));}
pub fn runSlopeBlur(source:g.Image,slope:g.Image,o:Slope)->Result<g.Value,String> {
    return ports.value(slopeBlur(source,slope,o));
}
pub fn runScanCleanup(source:g.Image,mask:Option<g.Image>,illumination:Option<g.Image>,o:Cleanup)->Result<Cleaned,String> {
    return scanCleanup(source,o,mask,illumination);
}
