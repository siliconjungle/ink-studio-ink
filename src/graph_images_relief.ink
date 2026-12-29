module Studio.GraphImageRelief;
import "graph_images.ink" as g;
import "graph_images_ports.ink" as ports;
import "graph_images_filters.ink" as filters;
import "graph_images_morphology.ink" as morph;
import "graph_images_normals.ink" as normals;
import "portimages_core.ink" as k;
import "js_math.ink" as m;

record Frame {image:g.Image,grid:k.Grid,}
fn frame(source:g.Image,border:g.Border)->Result<Frame,String> {
    let image=g.requireImage(source,Some("height"))?;
    let r=image.raster;
    if r.width*r.height>4000000 {return Err("Advanced height filter exceeds its grid budget");}
    let tiling=g.borders(border,image.descriptor.tiling)?;
    return Ok(Frame{image:image,grid:g.grid(r.width,r.height,1,tiling)});
}
fn spacing(d:g.Descriptor,override:Option<g.Pair>)->Result<g.Pair,String> {
    let p=normals.pitch(d,override);
    if !g.finitePair(p) || p.x<=0f64 || p.y<=0f64 {
        return Err("Height spacing needs two positive values in the source height units");
    }
    return Ok(p);
}
fn output(image:g.Image,data:List<f64>,precision:String)->Result<g.Image,String> {
    if !g.floating(precision) {return Err("Height output needs float32 or float64");}
    return morph.plane(image,data,"height","r",image.descriptor.units,precision);
}
fn within(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x) && x>=lo && x<=hi;}
fn code(name:String,first:String,second:String,third:String)->u32 {
    if name==first {return 0;}
    if name==second {return 1;}
    return if name==third {2} else {3};
}
record Bevel {
    width:f64,height:f64,profile:String,side:String,border:g.Border,channel:Option<String>,threshold:f64,invert:Bool,
}
pub fn bevelOptions()->Bevel {
    return Bevel{width:3f64,height:2f64,profile:"round",side:"inside",border:g.inherit(),
        channel:None,threshold:0.5f64,invert:false};
}
pub fn bevel(source:g.Image,o:Bevel)->Result<g.Image,String> {
    let shape=code(o.profile,"linear","round","smooth");
    let side=code(o.side,"inside","outside","both");
    if !within(o.width,0.125f64,128f64) || !within(o.height,-4096f64,4096f64) || shape==3 || side==3 {
        return Err("Invalid bevel width, height, profile or side");
    }
    let selection=morph.Options{..morph.options(),border:o.border,threshold:o.threshold,invert:o.invert,
        channel:o.channel,maxDistance:Some(o.width+1f64)};
    let distance=morph.signedDistance(source,selection)?;
    let input=frame(distance,o.border)?;
    let values=k.bevel(input.image.raster.data,o.width,o.height,shape,side);
    return output(input.image,values,"float32");
}
record Emboss {
    azimuth:f64,elevation:f64,strength:f64,bias:f64,border:g.Border,method:String,spacing:Option<g.Pair>,
}
pub fn embossOptions()->Emboss {
    return Emboss{azimuth:-135f64,elevation:35f64,strength:1f64,bias:0.5f64,border:g.inherit(),method:"scharr",spacing:None};
}
pub fn emboss(source:g.Image,o:Emboss)->Result<g.Image,String> {
    if !is_finite(o.azimuth) || !within(o.elevation,0f64,90f64) || !within(o.strength,0f64,8f64) || !g.unit(o.bias) {
        return Err("Invalid emboss light or strength");
    }
    let input=frame(source,o.border)?;
    let pitch=spacing(input.image.descriptor,o.spacing)?;
    let options=normals.Derivative{..normals.derivative(),method:o.method,border:o.border,spacing:Some(pitch),precision:"float64"};
    let vectors=normals.heightToNormal(input.image,options)?;
    let count=input.grid.width*input.grid.height;
    let values=k.emboss(vectors.raster.data,count,o.azimuth,o.elevation,o.strength,o.bias);
    return morph.mask(input.image,values,"float32");
}
record Shadow {
    azimuth:f64,elevation:f64,softness:f64,reach:f64,step:f64,bias:f64,
    border:g.Border,filter:String,spacing:Option<g.Pair>,opacity:f64,
}
pub fn shadowOptions()->Shadow {
    return Shadow{azimuth:-135f64,elevation:25f64,softness:0f64,reach:32f64,step:1f64,bias:0.01f64,
        border:g.inherit(),filter:"linear",spacing:None,opacity:1f64};
}
fn validShadow(o:Shadow)->Bool {
    return is_finite(o.azimuth) && within(o.elevation,0.1f64,89.9f64) && within(o.softness,0f64,30f64) &&
        within(o.reach,0f64,512f64) && within(o.step,0.25f64,16f64) && is_finite(o.bias) && o.bias>=0f64 &&
        g.sampling(o.filter) && g.unit(o.opacity);
}
fn tapCount(o:Shadow,cells:u32)->Result<u32,String> {
    let count=if o.opacity==0f64 {0f64} else {ceil(o.reach/o.step)};
    let visits=if o.filter=="linear" {4f64} else {1f64};
    if f64_from_u32(cells)*count*visits>128000000f64 {
        return Err("Height shadow exceeds its sample budget. Reduce reach or increase step.");
    }
    return Ok(u32_from_f64(count).fold(fn(n)=>n,fn(u)=>0));
}
pub fn heightShadow(source:g.Image,o:Shadow)->Result<g.Image,String> {
    if !validShadow(o) {return Err("Invalid height shadow direction, sampling, bias or softness");}
    let input=frame(source,o.border)?;
    let count=tapCount(o,input.grid.width*input.grid.height)?;
    let pitch=spacing(input.image.descriptor,o.spacing)?;
    let light=k.light(o.azimuth,o.elevation,o.softness,pitch.x,pitch.y);
    if !is_finite(light.high) || !is_finite(light.low) {return Err("Height shadow spacing exceeds its numeric range");}
    let values=k.shadow(input.image.raster.data,input.grid,light,o.reach,o.step,count,o.filter=="linear",o.bias,o.opacity);
    return morph.mask(input.image,values,"float32");
}

// The two Gaussian passes read the original height independently. Defer
// rounding until the four output images have been evaluated.
record Frequency {
    fineRadius:u32,coarseRadius:u32,fineGain:f64,midGain:f64,coarseGain:f64,precision:String,border:g.Border,
}
pub fn frequencyOptions()->Frequency {
    return Frequency{fineRadius:2,coarseRadius:12,fineGain:1f64,midGain:1f64,coarseGain:1f64,precision:"float64",border:g.inherit()};
}
record Bands {value:g.Image,fine:g.Image,mid:g.Image,coarse:g.Image,}
// An already validated height plane is a scalar float working buffer.
// Reuse the same Gaussian taps and budgets without an intermediate image.
fn blur(input:Frame,radius:u32)->Result<List<f64>,String> {
    let plans=k.gaussianPlans(radius,filters.standard(radius));
    let allowed=filters.checkWork(input.grid,"float64",filters.cost(plans),3)?;
    let values=k.filterPasses(input.image.raster.data,input.grid,plans,1f64);
    if !g.finite(values) {return Err("Image conversion needs finite samples");}
    return Ok(values);
}
fn band(image:g.Image,a:List<f64>,b:List<f64>,o:Frequency,part:u32)->Result<g.Image,String> {
    let values=k.band(image.raster.data,a,b,o.fineGain,o.midGain,o.coarseGain,part);
    return output(image,values,o.precision);
}
pub fn heightFrequency(source:g.Image,o:Frequency)->Result<Bands,String> {
    if o.fineRadius<1 || o.coarseRadius>64 || o.coarseRadius<=o.fineRadius ||
        !within(o.fineGain,-16f64,16f64) || !within(o.midGain,-16f64,16f64) || !within(o.coarseGain,-16f64,16f64) {
        return Err("Height frequency needs two increasing Gaussian radii and bounded band gains");
    }
    let input=frame(source,o.border)?;
    let a=blur(input,o.fineRadius)?;
    let b=blur(input,o.coarseRadius)?;
    let fine=band(input.image,a,b,o,1)?;
    let mid=band(input.image,a,b,o,2)?;
    let coarse=band(input.image,a,b,o,3)?;
    let value=band(input.image,a,b,o,0)?;
    return Ok(Bands{value:value,fine:fine,mid:mid,coarse:coarse});
}

record Wear {radius:u32,threshold:f64,softness:f64,amount:f64,depth:f64,edge:String,border:g.Border,}
pub fn wearOptions()->Wear {
    return Wear{radius:3,threshold:0.06f64,softness:0.24f64,amount:1f64,depth:0f64,edge:"convex",border:g.inherit()};
}
record Worn {value:g.Image,height:g.Image,}
record Selection {values:List<f64>,scale:f64,}
fn selection(image:g.Image,mask:g.Image)->Result<Selection,String> {
    let gate=g.requireImage(mask,Some("mask"))?;
    if !g.aligned(image,gate,true) || gate.descriptor.units!="unitless" {
        return Err("Edge wear mask must be an aligned unitless mask");
    }
    return Ok(Selection{values:gate.raster.data,scale:g.scale(gate.descriptor)});
}
fn cut(image:g.Image,mask:g.Image,depth:f64)->Result<g.Image,String> {
    if depth==0f64 {return Ok(image);}
    // The depth cut uses the actual rounded mask shown on the other port.
    return output(image,k.removeWear(image.raster.data,mask.raster.data,depth),image.descriptor.precision);
}
pub fn edgeWear(source:g.Image,o:Wear,mask:Option<g.Image>)->Result<Worn,String> {
    let mode=code(o.edge,"convex","concave","both");
    if o.radius<1 || o.radius>64 || !morph.positiveWidth(o.threshold) || !morph.positiveWidth(o.softness) ||
        !g.unit(o.amount) || !morph.positiveWidth(o.depth) || mode==3 {
        return Err("Invalid edge wear radius, response or removal depth");
    }
    let input=frame(source,o.border)?;
    let gate=mask.fold(fn(v)=>selection(input.image,v),fn(u)=>Ok(Selection{values:[],scale:1f64}))?;
    let low=blur(input,o.radius)?;
    let values=k.wear(input.image.raster.data,low,gate.values,gate.scale,o.threshold,o.softness,o.amount,mode);
    let value=morph.mask(input.image,values,"float32")?;
    let height=cut(input.image,value,o.depth)?;
    return Ok(Worn{value:value,height:height});
}

pub fn runBevel(source:g.Image,o:Bevel)->Result<g.Value,String> {return ports.value(bevel(source,o));}
pub fn runEmboss(source:g.Image,o:Emboss)->Result<g.Value,String> {return ports.value(emboss(source,o));}
pub fn runHeightShadow(source:g.Image,o:Shadow)->Result<g.Value,String> {return ports.value(heightShadow(source,o));}
pub fn runHeightFrequency(source:g.Image,o:Frequency)->Result<Bands,String> {return heightFrequency(source,o);}
pub fn runEdgeWear(source:g.Image,mask:Option<g.Image>,o:Wear)->Result<Worn,String> {return edgeWear(source,o,mask);}
