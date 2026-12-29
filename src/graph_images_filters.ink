module Studio.GraphImageFilters;
import "graph_images.ink" as g;
import "graph_images_color.ink" as color;
import "graph_images_adjust.ink" as adjust;
import "graph_images_ports.ink" as ports;
import "portimages_core.ink" as k;
import "rig.ink" as r;
import "js_math.ink" as m;

// Sampling uses associated colors in the working space. Neither sampling
// borders nor temporary premultiplication change the source's descriptor.
record Options {intensity:f64,border:g.Border,space:String,precision:Option<String>,outOfRange:Option<String>,}
pub fn options()->Options {
    return Options{intensity:1f64,border:g.inherit(),space:"linear",precision:None,outOfRange:None};
}
record Frame {
    image:g.Image,grid:k.Grid,target:g.Descriptor,working:String,policy:String,intensity:f64,
}
fn range(x:f64,high:f64)->Bool {return is_finite(x) && x>=0f64 && x<=high;}
fn targetSpec(d:g.Descriptor,o:Options,working:String,signed:Bool)->g.Settings {
    let intent=if signed && d.intent=="mask" {"data"} else {d.intent};
    let space=if signed && d.intent=="color" {working} else {d.colorSpace};
    let precision=g.get(o.precision,if signed {"float64"} else {d.precision});
    return g.Settings{..g.exact(d),intent:intent,domain:None,colorSpace:Some(space),precision:Some(precision)};
}
fn frame(source:g.Image,o:Options,detail:Bool,signed:Bool)->Result<Frame,String> {
    let image=g.requireImage(source,None)?;
    let d=image.descriptor;
    let grid=image.raster;
    if d.intent=="normal" || (d.intent!="color" && d.alpha!="none") {
        return Err("Material filters need color or unassociated numeric channels. Split other channels first.");
    }
    let policy=g.get(o.outOfRange,if signed {"error"} else {"clamp"});
    if !range(o.intensity,if detail {16f64} else {1f64}) || !g.policy(policy) ||
        (o.space!="linear" && (signed || o.space!="native")) {
        return Err("Invalid material filter intensity, border, space or range policy");
    }
    let u=g.get(o.border.u,d.tiling.u);
    let v=g.get(o.border.v,d.tiling.v);
    if !g.edge(u) || !g.edge(v) {return Err("Unknown material filter border");}
    let working=if d.intent=="color" && o.space=="linear" {adjust.linearSpace(d.colorSpace)} else {d.colorSpace};
    let target=g.descriptor(grid,targetSpec(d,o,working,signed))?;
    return Ok(Frame{image:image,grid:g.grid(grid.width,grid.height,grid.channels,g.edges(u,v)),target:target,
        working:working,policy:policy,intensity:o.intensity});
}
fn bytes(precision:String)->u32 {
    if precision=="unorm8" {return 1;}
    if precision=="unorm16" {return 2;}
    return if precision=="float32" {4} else {8};
}
fn checkWork(grid:k.Grid,precision:String,visits:f64,buffers:u32)->Result<Bool,String> {
    let pixels=grid.width*grid.height;
    if f64_from_u32(pixels)*visits>128000000f64 {return Err("Material filter exceeds its sample budget");}
    if pixels*grid.channels>quot_or(192*1024*1024,8*buffers+bytes(precision),0) {
        return Err("Material filter exceeds its working memory budget");
    }
    return Ok(true);
}
fn decode(input:Frame)->Result<List<f64>,String> {
    let image=input.image;
    let d=image.descriptor;
    if d.intent!="color" {return Ok(k.decoded(image.raster.data,g.scale(d)));}
    let pixels=color.colors(image,input.working,1f64,"preserve")?;
    return Ok(k.associated(color.flatten(pixels,d.alpha!="none"),input.grid.channels));
}
fn colorOutput(input:Frame,data:List<f64>)->Result<List<f64>,String> {
    let d=input.target;
    let stride=input.grid.channels;
    let w=adjust.Working{color:true,target:d,enter:color.prepare(input.working,input.working),
        leave:color.prepare(input.working,d.colorSpace),active:true,same:false,inputRange:"preserve",
        outputRange:input.policy};
    let values=buffer(k.displayChannels(data,stride,g.maximum(d.precision),d.precision=="float32"));
    var out:Buffer<f64>=Buffer.empty();
    var issue:String="";
    for p in k.seq(input.grid.width*input.grid.height) {
        if issue=="" {
            let i=p*stride;
            let rgb=r.point(values.at_or(i,0f64),values.at_or(i+1,0f64),values.at_or(i+2,0f64));
            let a=if stride==4 {values.at_or(i+3,0f64)} else {1f64};
            let result=adjust.encodeColor(rgb,w,a,true);
            issue=result.fold(fn(v)=>"",fn(e)=>e);
            let codes:List<f64>=result.fold(fn(v)=>v,fn(e)=>[]);
            for x in codes {out=out.push(x);}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}
fn encode(input:Frame,data:List<f64>)->Result<g.Image,String> {
    let target=input.target;
    let samples=if target.intent=="color" {colorOutput(input,data)} else {g.packAll(data,target,input.policy)};
    let codes=samples?;
    return Ok(g.wrap(g.Raster{..input.image.raster,data:codes},target));
}
fn unchanged(input:Frame)->Result<g.Image,String> {
    if input.image.descriptor.precision==input.target.precision {return Ok(input.image);}
    let allowed=checkWork(input.grid,input.target.precision,0f64,1)?;
    let data=decode(input)?;
    return encode(input,data);
}
fn cost(plans:List<k.Plan>)->f64 {
    var visits:u32=0;
    for plan in plans {visits=visits+plan.visits;}
    return f64_from_u32(visits);
}
// Integer tap offsets require no bilinear gather. A buffer keeps repeated
// reads constant cost even when smoothing several displacement fields.
fn tapOrigin(i:u32,grid:k.Grid)->k.UV {
    let p=quot_or(i,grid.channels,0);
    return k.uv(f64_from_u32(rem_or(p,grid.width,0)),f64_from_u32(quot_or(p,grid.width,0)));
}
fn integralPass(raw:List<f64>,grid:k.Grid,taps:List<k.Tap>)->List<f64> {
    let data=buffer(raw);
    var out:Buffer<f64>=Buffer.empty();
    for i in k.seq(length(raw)) {
        let origin=tapOrigin(i,grid);
        let c=rem_or(i,grid.channels,0);
        var total:f64=0f64;
        for tap in taps {
            let at=k.pixelIndex(grid,origin.x+tap.x,origin.y+tap.y,c);
            total=total+data.at_or(at,0f64)*tap.w;
        }
        out=out.push(total);
    }
    return out.freeze();
}
fn passes(data:List<f64>,grid:k.Grid,plans:List<k.Plan>)->List<f64> {
    var values:List<f64>=data;
    for plan in plans {
        if plan.radial || plan.linear {values=k.convolve(values,grid,plan);}
        else {values=integralPass(values,grid,plan.items);}
    }
    return values;
}
fn blur(input:Frame,plans:List<k.Plan>)->Result<g.Image,String> {
    if input.intensity==0f64 || length(plans)==0 {return unchanged(input);}
    let allowed=checkWork(input.grid,input.target.precision,cost(plans),1+length(plans))?;
    let data=decode(input)?;
    let soft=passes(data,input.grid,plans);
    return encode(input,if input.intensity==1f64 {soft} else {k.blendPass(data,soft,input.intensity)});
}
record Gaussian {radius:u32,sigma:Option<f64>,}
pub fn gaussian(radius:u32)->Gaussian {return Gaussian{radius:radius,sigma:None};}
fn standard(radius:u32)->f64 {return m.max(0.5f64,f64_from_u32(radius)/2f64);}
fn width(kernel:Gaussian)->Result<f64,String> {
    let sigma=kernel.sigma.fold(fn(x)=>x,fn(u)=>standard(kernel.radius));
    if kernel.radius>64 || !is_finite(sigma) || sigma<=0f64 {
        return Err("Blur needs a radius from 0 to 64 and a positive sigma");
    }
    return Ok(sigma);
}
pub fn gaussianBlur(source:g.Image,kernel:Gaussian,o:Options)->Result<g.Image,String> {
    let input=frame(source,o,false,false)?;
    let sigma=width(kernel)?;
    return blur(input,k.gaussianPlans(kernel.radius,sigma));
}
record Line {radius:f64,angle:f64,samples:u32,}
pub fn line()->Line {return Line{radius:4f64,angle:0f64,samples:17};}
pub fn directionalBlur(source:g.Image,row:Line,o:Options)->Result<g.Image,String> {
    if !range(row.radius,64f64) || row.samples<2 || row.samples>65 {
        return Err("Directional blur needs radius 0–64 and 2–65 samples");
    }
    if !is_finite(row.angle) {return Err("Material blur angle must be finite");}
    let input=frame(source,o,false,false)?;
    if row.radius==0f64 {return unchanged(input);}
    return blur(input,[k.directionalPlan(row.radius,row.samples,row.angle)]);
}
record Radial {radius:f64,center:g.Pair,mode:String,samples:u32,}
pub fn radial()->Radial {return Radial{radius:7f64,center:g.pair(0.5f64,0.5f64),mode:"spin",samples:17};}
pub fn radialBlur(source:g.Image,row:Radial,o:Options)->Result<g.Image,String> {
    let input=frame(source,o,false,false)?;
    if !range(row.radius,64f64) || !g.unit(row.center.x) || !g.unit(row.center.y) ||
        (row.mode!="spin" && row.mode!="zoom") || row.samples<2 || row.samples>65 {
        return Err("Radial blur needs radius 0–64, a normalized center, spin or zoom and 2–65 samples");
    }
    if row.radius==0f64 {return unchanged(input);}
    let plan=k.spinPlan(f64_from_u32(input.grid.width),f64_from_u32(input.grid.height),
        row.center.x,row.center.y,row.radius,row.samples,row.mode=="spin");
    return blur(input,[plan]);
}
record Axes {along:u32,across:u32,angle:f64,sigma:Option<g.Pair>,}
pub fn axes()->Axes {return Axes{along:7,across:2,angle:0f64,sigma:None};}
pub fn anisotropicBlur(source:g.Image,row:Axes,o:Options)->Result<g.Image,String> {
    if !is_finite(row.angle) {return Err("Material blur angle must be finite");}
    let sigma=row.sigma.fold(fn(p)=>p,fn(u)=>g.pair(standard(row.along),standard(row.across)));
    if row.along>64 || row.across>64 || !g.finitePair(sigma) || sigma.x<=0f64 || sigma.y<=0f64 {
        return Err("Anisotropic blur needs along/across radii 0–64 and optional positive sigmas");
    }
    let input=frame(source,o,false,false)?;
    return blur(input,k.anisotropicPlans(row.along,row.across,sigma.x,sigma.y,row.angle));
}

// A full-radius map is separable. Fractional radii need a two-dimensional
// footprint whose cost depends on the map, even under a partial intensity.
fn localPass(input:Frame,map:g.Image,row:List<f64>,radius:u32,counts:k.RadiusMap)->Result<g.Image,String> {
    let full=f64_from_u32(counts.full);
    let part=f64_from_u32(counts.part);
    let taps=f64_from_u32(length(row)*length(row));
    let visits=1f64+taps*(full+4f64*part)/f64_from_u32(length(map.raster.data));
    let allowed=checkWork(input.grid,input.target.precision,visits,2)?;
    let data=decode(input)?;
    let soft=k.varying(data,input.grid,row,f64_from_u32(radius),map.raster.data,g.scale(map.descriptor));
    let result=if input.intensity==1f64 {soft} else {k.blendPass(data,soft,input.intensity)};
    return encode(input,result);
}
pub fn variableBlur(source:g.Image,radiusMap:g.Image,kernel:Gaussian,o:Options)->Result<g.Image,String> {
    let input=frame(source,o,false,false)?;
    let map=g.requireImage(radiusMap,None)?;
    if kernel.radius>16 || map.raster.width!=input.grid.width || map.raster.height!=input.grid.height ||
        !g.gray(map.descriptor) {
        return Err("Variable blur needs radius 0–16 and an aligned unitless scalar radius map");
    }
    let sigma=width(kernel)?;
    let counts=k.countRadii(map.raster.data,g.scale(map.descriptor));
    if !counts.valid {return Err("Variable blur radius map samples must be in [0, 1]");}
    if counts.full+counts.part==0 || kernel.radius==0 || input.intensity==0f64 {return unchanged(input);}
    if counts.full==length(map.raster.data) {return blur(input,k.gaussianPlans(kernel.radius,sigma));}
    return localPass(input,map,k.weights(kernel.radius,sigma),kernel.radius,counts);
}

record Detail {kernel:Gaussian,threshold:f64,bias:f64,}
pub fn detail(radius:u32)->Detail {return Detail{kernel:gaussian(radius),threshold:0f64,bias:0f64};}
fn detailPlans(kernel:Gaussian,cross:Bool)->Result<List<k.Plan>,String> {
    if cross {
        if kernel.radius==0 {return Ok([]);}
        return Ok([k.crossPlan(f64_from_u32(kernel.radius))]);
    }
    let sigma=width(kernel)?;
    return Ok(k.gaussianPlans(kernel.radius,sigma));
}
fn detailFilter(source:g.Image,d:Detail,o:Options,signed:Bool,cross:Bool)->Result<g.Image,String> {
    let input=frame(source,o,true,signed)?;
    if !is_finite(d.threshold) || d.threshold<0f64 || !is_finite(d.bias) || (cross && d.kernel.radius>64) {
        return Err("Invalid detail filter radius, threshold or bias");
    }
    let planned=detailPlans(d.kernel,cross)?;
    if !signed && (length(planned)==0 || input.intensity==0f64) {return unchanged(input);}
    let plans:List<k.Plan>=if input.intensity==0f64 {[]} else {planned};
    let allowed=checkWork(input.grid,input.target.precision,cost(plans),length(plans)+1)?;
    let data=decode(input)?;
    let soft=passes(data,input.grid,plans);
    let alpha=input.target.alpha!="none";
    return encode(input,k.detailPass(data,soft,input.grid,alpha,d.threshold,input.intensity,d.bias,signed));
}
pub fn highPass(source:g.Image,d:Detail,o:Options)->Result<g.Image,String> {
    return detailFilter(source,d,o,true,false);
}
pub fn unsharpMask(source:g.Image,d:Detail,o:Options)->Result<g.Image,String> {
    return detailFilter(source,d,o,false,false);
}
pub fn sharpen(source:g.Image,d:Detail,o:Options)->Result<g.Image,String> {
    return detailFilter(source,d,o,false,true);
}
record Edge {radius:f64,threshold:f64,}
pub fn edge()->Edge {return Edge{radius:0.85f64,threshold:0.08f64};}
pub fn antialias(source:g.Image,e:Edge,o:Options)->Result<g.Image,String> {
    let input=frame(source,o,false,false)?;
    if !range(e.radius,2f64) || !is_finite(e.threshold) || e.threshold<0f64 {
        return Err("Antialias needs radius 0–2 and a nonnegative contrast threshold");
    }
    if e.radius==0f64 || input.intensity==0f64 {return unchanged(input);}
    let allowed=checkWork(input.grid,input.target.precision,17f64,2)?;
    let data=decode(input)?;
    return encode(input,k.antialias(data,input.grid,e.threshold,e.radius,input.intensity));
}

pub fn runGaussianBlur(source:g.Image,kernel:Gaussian,o:Options)->Result<g.Value,String> {
    return ports.value(gaussianBlur(source,kernel,o));
}
pub fn runDirectionalBlur(source:g.Image,row:Line,o:Options)->Result<g.Value,String> {
    return ports.value(directionalBlur(source,row,o));
}
pub fn runRadialBlur(source:g.Image,row:Radial,o:Options)->Result<g.Value,String> {
    return ports.value(radialBlur(source,row,o));
}
pub fn runAnisotropicBlur(source:g.Image,row:Axes,o:Options)->Result<g.Value,String> {
    return ports.value(anisotropicBlur(source,row,o));
}
pub fn runVariableBlur(source:g.Image,radiusMap:g.Image,kernel:Gaussian,o:Options)->Result<g.Value,String> {
    return ports.value(variableBlur(source,radiusMap,kernel,o));
}
pub fn runHighPass(source:g.Image,d:Detail,o:Options)->Result<g.Value,String> {
    return ports.value(highPass(source,d,o));
}
pub fn runUnsharpMask(source:g.Image,d:Detail,o:Options)->Result<g.Value,String> {
    return ports.value(unsharpMask(source,d,o));
}
pub fn runSharpen(source:g.Image,d:Detail,o:Options)->Result<g.Value,String> {
    return ports.value(sharpen(source,d,o));
}
pub fn runAntialias(source:g.Image,e:Edge,o:Options)->Result<g.Value,String> {
    return ports.value(antialias(source,e,o));
}
