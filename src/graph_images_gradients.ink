module Studio.GraphImageGradients;
import "graph_images.ink" as g;
import "graph_images_ports.ink" as ports;
import "graph_images_adjust.ink" as adjust;
import "graph_images_color.ink" as color;
import "graph_images_histogram.ink" as hist;
import "graph_images_transfer.ink" as transfer;
import "portimages_core.ink" as k;
import "rig.ink" as r;

record Output {precision:String,outOfRange:String,}
record Line {from:g.Pair,to:g.Pair,output:Output,}
record Mapping {channel:Option<String>,range:g.Pair,output:Output,}
record Coordinate {position:f64,coverage:f64,}
record Path {
    path:List<g.Pair>,count:u32,filter:Option<String>,interpolation:String,address:String,interpolationSpace:String,
}
record RampValue {value:transfer.Ramp,}
pub fn output()->Output {return Output{precision:"float64",outOfRange:"error"};}
pub fn line()->Line {return Line{from:g.pair(0f64,0.5f64),to:g.pair(1f64,0.5f64),output:output()};}
pub fn mapping()->Mapping {return Mapping{channel:None,range:adjust.unitRange(),output:output()};}
pub fn path()->Path {
    return Path{path:[line().from,line().to],count:9,filter:None,interpolation:"linear",address:"clamp",interpolationSpace:"native"};
}
fn point(p:g.Pair)->Bool {return g.unit(p.x) && g.unit(p.y);}
record Paint {grid:g.Raster,sampler:transfer.Sampler,target:g.Descriptor,policy:String,}
fn prepare(grid:g.Raster,settings:g.Settings,d:transfer.Ramp,o:Output)->Result<Paint,String> {
    if !g.policy(o.outOfRange) {return Err("Invalid material gradient range policy");}
    let sampler=transfer.ramp(d)?;
    let spec=g.Settings{..settings,precision:Some(o.precision),colorSpace:Some(sampler.colorSpace)};
    let target=g.descriptor(grid,spec)?;
    return Ok(Paint{grid:grid,sampler:sampler,target:target,policy:o.outOfRange});
}
fn paint(plan:Paint,coords:List<Coordinate>)->Result<g.Image,String> {
    let target=plan.target;
    let sampler=plan.sampler;
    var data:Buffer<f64>=Buffer.empty();
    var issue:String="";
    for c in coords {
        if issue=="" {
            let result=transfer.sample(sampler,c.position);
            issue=result.fold(fn(v)=>"",fn(e)=>e);
            let p=result.fold(fn(v)=>v,fn(e)=>color.pixel(r.zero(),0f64));
            for x in color.components(p.rgb) {
                if issue=="" {issue=g.packIssue(x,target,false,plan.policy);}
                data=data.push(g.encode(x,target,false));
            }
            data=data.push(g.encode(p.a*c.coverage,target,true));
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(g.wrap(g.Raster{..plan.grid,data:data.freeze()},target));
}
pub fn gradient(definition:transfer.Ramp,width:u32,height:u32,o:Line)->Result<g.Image,String> {
    if !point(o.from) || !point(o.to) {return Err("Gradient endpoints need normalized UV coordinates");}
    let line=k.segment(o.from.x,o.from.y,o.to.x,o.to.y,f64_from_u32(width),f64_from_u32(height));
    if line.squared==0f64 {return Err("Gradient endpoints must be distinct");}
    if !g.dimensions(width,height) {return Err("Material gradient extent exceeds the raster budget");}
    let plan=prepare(g.raster(width,height,4,[]),g.settings("color"),definition,o.output)?;
    var coords:Buffer<Coordinate>=Buffer.empty();
    for y in k.seq(height) {
        for n in k.gradientLine(line,width,f64_from_u32(y)) {coords=coords.push(Coordinate{position:n,coverage:1f64});}
    }
    return paint(plan,coords.freeze());
}
fn compatible(image:g.Image,key:String)->Bool {
    if image.descriptor.intent=="color" {
        return key=="luminance" || key=="r" || key=="g" || key=="b" || key=="alpha";
    }
    return key=="value" && image.raster.channels==1;
}
pub fn gradientMap(source:g.Image,d:transfer.Ramp,o:Mapping)->Result<g.Image,String> {
    let image=g.requireImage(source,None)?;
    let spec=image.descriptor;
    let key=g.get(o.channel,if spec.intent=="color" {"luminance"} else {"value"});
    if !compatible(image,key) || !adjust.range(o.range) {
        return Err("Gradient mapping needs a compatible typed channel and increasing finite range");
    }
    let measure=hist.measurement(image,key)?;
    let settings=g.Settings{..g.settings("color"),sampling:spec.sampling,tiling:spec.tiling,
        pixelPitchMm:spec.pixelPitchMm,materialSeed:spec.materialSeed};
    let grid=g.Raster{..g.raster(image.raster.width,image.raster.height,4,[]),pivot:image.raster.pivot};
    let plan=prepare(grid,settings,d,o.output)?;
    let coords=adjust.native(image).map(fn(p)=>Coordinate{position:k.fraction(hist.measured(p,measure),o.range.x,o.range.y),coverage:p.a});
    return paint(plan,coords);
}
fn pin(index:u32,value:k.Pin)->transfer.Stop {
    let number=index+1;
    let prefix=if number<10 {"sample-00"} else {if number<100 {"sample-0"} else {"sample-"}};
    let id=string_concat(prefix,g.number(f64_from_u32(number)));
    return transfer.named(id,transfer.rgba(value.at,value.red,value.green,value.blue,value.alpha));
}
pub fn gradientFromImage(source:g.Image,o:Path)->Result<transfer.Ramp,String> {
    let image=g.requireImage(source,Some("color"))?;
    let filter=g.get(o.filter,image.descriptor.sampling);
    let size=length(o.path);
    if size<2 || size>32 || !foldl(o.path,true,fn(p)=>fn(ok)=>ok && point(p)) ||
        o.count<2 || o.count>256 || !g.sampling(filter) {
        return Err("Image gradient needs 2–32 UV path points, 2–256 samples and a filter");
    }
    let spec=g.Descriptor{..image.descriptor,sampling:filter,tiling:g.edges("clamp","clamp")};
    let plan=g.samplingPlan(image.raster,spec);
    let path=o.path.map(fn(p)=>k.uv(p.x,p.y));
    let pins=k.pinPath(image.raster.data,plan,path,size,o.count);
    if length(pins)==0 {return Err("Adjacent gradient path points must be distinct");}
    let stops=pins.map_indexed(fn(i)=>fn(v)=>pin(i,v));
    let d=transfer.Definition{stops:stops,interpolation:o.interpolation,address:o.address};
    let ramp=transfer.Ramp{curve:d,colorSpace:spec.colorSpace,interpolationSpace:o.interpolationSpace};
    let validated=transfer.ramp(ramp)?;
    return Ok(ramp);
}
pub fn runGradient(d:transfer.Ramp,width:u32,height:u32,o:Line)->Result<g.Value,String> {
    return ports.value(gradient(d,width,height,o));
}
pub fn runGradientMap(source:g.Image,d:transfer.Ramp,o:Mapping)->Result<g.Value,String> {
    return ports.value(gradientMap(source,d,o));
}
pub fn runGradientFromImage(source:g.Image,o:Path)->Result<RampValue,String> {
    let pins=gradientFromImage(source,o)?;
    return Ok(RampValue{value:pins});
}
