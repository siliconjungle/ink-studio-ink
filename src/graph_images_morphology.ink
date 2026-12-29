module Studio.GraphImageMorphology;
import "graph_images.ink" as g;
import "graph_images_ports.ink" as ports;
import "graph_images_histogram.ink" as hist;
import "graph_images_color.ink" as color;
import "portimages_core.ink" as k;
import "js_math.ink" as m;

// Analysis defaults to alpha on RGBA. Explicit color channels use straight
// samples, with hidden colors suppressed even for a straight source.
record Measurement {image:g.Image,values:List<f64>,}
fn analysisChannel(d:g.Descriptor,channel:Option<String>)->String {
    if d.intent!="color" {return g.get(channel,"value");}
    return g.get(channel,if d.alpha=="none" {"luminance"} else {"alpha"});
}
fn read(image:g.Image,name:String)->Result<List<f64>,String> {
    let d=image.descriptor;
    if d.intent!="color" {
        if name=="value" && image.raster.channels==1 && d.intent!="normal" {
            return Ok(k.decoded(image.raster.data,g.scale(d)));
        }
        return Err("Typed image analysis needs a color channel or a single-plane numeric image");
    }
    if name!="luminance" && name!="r" && name!="g" && name!="b" && name!="alpha" {
        return Err("Typed image analysis needs a color channel or a single-plane numeric image");
    }
    let plan=hist.measurement(image,name)?;
    let pixels=color.unpack(image);
    return Ok(pixels.map(fn(p)=>if p.a==0f64 {0f64} else {hist.measured(p,plan)}));
}
fn measure(source:g.Image,channel:Option<String>,maxCells:u32)->Result<Measurement,String> {
    let image=g.requireImage(source,None)?;
    if image.raster.width*image.raster.height>maxCells {return Err("Typed image analysis exceeds its grid budget");}
    let values=read(image,analysisChannel(image.descriptor,channel))?;
    return Ok(Measurement{image:image,values:values});
}
fn borders(image:g.Image,b:g.Border)->Result<k.Grid,String> {
    let u=g.get(b.u,image.descriptor.tiling.u);
    let v=g.get(b.v,image.descriptor.tiling.v);
    if !g.edge(u) || !g.edge(v) {return Err("Unknown material morphology border");}
    return Ok(g.grid(image.raster.width,image.raster.height,1,g.edges(u,v)));
}
fn plane(image:g.Image,values:List<f64>,kind:String,layout:String,units:String,precision:String)->Result<g.Image,String> {
    let settings=g.Settings{..g.exact(image.descriptor),intent:kind,layout:Some(layout),precision:Some(precision),
        units:Some(units),alpha:Some("none"),colorSpace:Some("none"),domain:None};
    let raster=g.Raster{..image.raster,channels:string_byte_len(layout),data:values};
    let d=g.descriptor(raster,settings)?;
    let data=g.packAll(values,d,"error")?;
    return Ok(g.wrap(g.Raster{..raster,data:data},d));
}
fn mask(image:g.Image,coverage:List<f64>,precision:String)->Result<g.Image,String> {
    if !g.precision(precision) {return Err("Unknown material morphology precision");}
    return plane(image,coverage,"mask","r","unitless",precision);
}

record Options {
    units:String,threshold:f64,invert:Bool,border:g.Border,channel:Option<String>,
    precision:String,maxDistance:Option<f64>,
}
pub fn options()->Options {
    return Options{units:"pixels",threshold:0.5f64,invert:false,border:g.inherit(),channel:None,
        precision:"float64",maxDistance:None};
}
record Features {source:g.Image,scale:f64,units:String,transform:k.Distances,}
fn features(source:g.Image,o:Options,signed:Bool,owners:Bool)->Result<Features,String> {
    let measured=measure(source,o.channel,6000000)?;
    if (o.units!="pixels" && o.units!="normalized") || !is_finite(o.threshold) {
        return Err("Distance needs pixels or normalized units, a finite threshold and a boolean invert flag");
    }
    let grid=borders(measured.image,o.border)?;
    if !g.finite(measured.values) {return Err("Material morphology needs finite decoded samples");}
    let result=k.euclidean(measured.values,grid,o.threshold,o.invert,signed,owners);
    let scale=if o.units=="pixels" {1f64} else {m.min(f64_from_u32(grid.width),f64_from_u32(grid.height))};
    let units=if o.units=="pixels" {"art-px"} else {"normalized"};
    return Ok(Features{source:measured.image,scale:scale,units:units,transform:result});
}
fn distances(field:Features,o:Options)->Result<g.Image,String> {
    let r=field.source.raster;
    let cap=o.maxDistance.fold(fn(x)=>x,fn(u)=>m.hypot(f64_from_u32(r.width),f64_from_u32(r.height))/field.scale);
    if !is_finite(cap) || cap<0f64 || !g.floating(o.precision) ||
        (o.precision=="float32" && !is_finite(m.fround(cap))) {
        return Err("Distance needs a finite nonnegative cap and float32 or float64 precision");
    }
    let values=k.limitDistances(field.transform.distance,cap,field.scale);
    return plane(field.source,values,"height","r",field.units,o.precision);
}
record Distance {value:g.Image,nearest:g.Image,valid:g.Image,}
pub fn distance(source:g.Image,o:Options)->Result<Distance,String> {
    let field=features(source,o,false,true)?;
    let sites=k.siteCoords(field.transform.nearest,f64_from_u32(field.source.raster.width));
    let value=distances(field,o)?;
    let nearest=plane(field.source,sites.coords,"data","rg","art-px","float32")?;
    let valid=mask(field.source,sites.valid,"unorm8")?;
    return Ok(Distance{value:value,nearest:nearest,valid:valid});
}
pub fn signedDistance(source:g.Image,o:Options)->Result<g.Image,String> {
    let field=features(source,o,true,false)?;
    return distances(field,o);
}

// Coordinates refer to original pixels, including across periodic seams.
// (-1,-1) is the explicit no-owner sentinel and preserves the source lane.
pub fn propagate(source:g.Image,nearest:g.Image)->Result<g.Image,String> {
    let image=g.requireImage(source,None)?;
    let owners=g.requireImage(nearest,Some("data"))?;
    let r=image.raster;
    if r.width*r.height>6000000 || owners.descriptor.layout!="rg" || owners.descriptor.units!="art-px" ||
        !g.aligned(image,owners,false) {
        return Err("Material propagation needs an aligned nearest-seed coordinate image");
    }
    let grid=g.grid(r.width,r.height,r.channels,image.descriptor.tiling);
    let result=k.propagate(r.data,owners.raster.data,grid);
    if result.invalid>=0f64 {return Err(string_concat("Invalid nearest-seed coordinate at index ",g.number(result.invalid)));}
    return Ok(g.wrap(g.Raster{..r,data:result.data},image.descriptor));
}
fn positiveWidth(x:f64)->Bool {return is_finite(x) && x>=0f64;}
fn radiusMask(source:g.Image,radius:f64,o:Options,shrink:Bool)->Result<g.Image,String> {
    if !positiveWidth(radius) {return Err("Material morphology needs a finite nonnegative radius");}
    let field=features(source,o,shrink,false)?;
    return mask(field.source,k.radiusMask(field.transform.distance,field.scale,radius,shrink),o.precision);
}
pub fn dilate(source:g.Image,radius:f64,o:Options)->Result<g.Image,String> {
    return radiusMask(source,radius,o,false);
}
pub fn erode(source:g.Image,radius:f64,o:Options)->Result<g.Image,String> {
    return radiusMask(source,radius,o,true);
}
record Widths {inner:f64,outer:f64,feather:f64,}
pub fn widths()->Widths {return Widths{inner:0f64,outer:1f64,feather:0f64};}
record Outline {value:g.Image,inner:g.Image,outer:g.Image,}
pub fn outline(source:g.Image,w:Widths,o:Options)->Result<Outline,String> {
    if !positiveWidth(w.inner) || !positiveWidth(w.outer) || !positiveWidth(w.feather) {
        return Err("Material outline widths and feather must be finite and nonnegative");
    }
    let field=features(source,o,true,false)?;
    let data=field.transform.distance;
    let sides=k.outlines(data,field.scale,w.inner,w.outer,w.feather);
    let combined=mask(field.source,sides,o.precision)?;
    let values=buffer(sides);
    let inside=data.map_indexed(fn(i)=>fn(x)=>if x<0f64 {values.at_or(i,0f64)} else {0f64});
    let outside=data.map_indexed(fn(i)=>fn(x)=>if x<0f64 {0f64} else {values.at_or(i,0f64)});
    let inner=mask(field.source,inside,o.precision)?;
    let outer=mask(field.source,outside,o.precision)?;
    return Ok(Outline{value:combined,inner:inner,outer:outer});
}
record Edge {method:String,threshold:f64,softness:f64,border:g.Border,channel:Option<String>,precision:String,}
pub fn edge()->Edge {
    return Edge{method:"sobel",threshold:0.08f64,softness:0f64,border:g.inherit(),channel:None,precision:"float64"};
}
record Edges {value:g.Image,magnitude:g.Image,}
pub fn edgeDetect(source:g.Image,o:Edge)->Result<Edges,String> {
    let measured=measure(source,o.channel,6000000)?;
    if (o.method!="sobel" && o.method!="scharr") || !positiveWidth(o.threshold) || !positiveWidth(o.softness) {
        return Err("Edge detection needs sobel or scharr and nonnegative threshold and softness");
    }
    let grid=borders(measured.image,o.border)?;
    let field=k.edgeField(measured.values,grid,if o.method=="sobel" {1} else {2},o.threshold,o.softness);
    if !g.finite(field.magnitude) {return Err("Edge derivative exceeds the finite sample range");}
    let value=mask(measured.image,field.coverage,o.precision)?;
    let magnitude=plane(measured.image,field.magnitude,"data","r",measured.image.descriptor.units,"float64")?;
    return Ok(Edges{value:value,magnitude:magnitude});
}

pub fn runDistance(source:g.Image,o:Options)->Result<Distance,String> {return distance(source,o);}
pub fn runSignedDistance(source:g.Image,o:Options)->Result<g.Value,String> {
    return ports.value(signedDistance(source,o));
}
pub fn runPropagate(source:g.Image,nearest:g.Image)->Result<g.Value,String> {
    return ports.value(propagate(source,nearest));
}
pub fn runDilate(source:g.Image,radius:f64,o:Options)->Result<g.Value,String> {
    return ports.value(dilate(source,radius,o));
}
pub fn runErode(source:g.Image,radius:f64,o:Options)->Result<g.Value,String> {
    return ports.value(erode(source,radius,o));
}
pub fn runOutline(source:g.Image,w:Widths,o:Options)->Result<Outline,String> {return outline(source,w,o);}
pub fn runEdgeDetect(source:g.Image,o:Edge)->Result<Edges,String> {return edgeDetect(source,o);}
