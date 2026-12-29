module Studio.GraphImageWarps;
import "graph_images.ink" as g;
import "graph_images_ports.ink" as ports;
import "graph_images_maps.ink" as maps;
import "graph_images_flow.ink" as flow;
import "graph_images_spatial.ink" as spatial;
import "graph_images_resample.ink" as res;

record Direction {control:flow.Control,angle:f64,center:f64,}
record Angular {direction:Direction,directionScale:f64,}
record Vector {control:flow.Control,encoding:Option<String>,center:Option<g.Pair>,yAxis:String,}
record Slope {control:flow.Control,slope:String,}
record Multi {direction:Direction,axes:u32,combine:String,}
pub fn direction()->Direction {return Direction{control:flow.control(),angle:0f64,center:0f64};}
pub fn angular()->Angular {return Angular{direction:direction(),directionScale:1f64};}
pub fn vector()->Vector {return Vector{control:flow.control(),encoding:None,center:None,yAxis:"down"};}
pub fn slope()->Slope {return Slope{control:flow.control(),slope:"downhill"};}
pub fn multi()->Multi {return Multi{direction:direction(),axes:2,combine:"chain"};}

fn directed(kind:String,d:Direction)->flow.Spec {
    return flow.Spec{..flow.defaults(kind,d.control),center:Some(g.pair(d.center,d.center)),angle:d.angle};
}
fn geometry(frame:res.Frame,input:flow.Inputs,o:flow.Spec)->Result<maps.Geometry,String> {
    let allowed=flow.validate(input,o,frame.surface.extent,frame.policy.automatic)?;
    let grid=frame.source.raster;
    let path=flow.prepare(input,o,grid.width,grid.height)?;
    if o.control.amount==0f64 {return Ok(maps.one(maps.Path.Project(maps.unchanged())));}
    if o.kind!="multi" || o.combine=="chain" {return Ok(maps.one(maps.Path.Displace(path)));}
    let mode:u32=if o.combine=="min" {1} else {if o.combine=="max" {2} else {0}};
    let paths=path.vectors.map(fn(v)=>maps.Path.Displace(flow.Path{..path,vectors:[v]}));
    return Ok(maps.Geometry{paths:paths,angular:false,combine:mode});
}
record Plan {frame:res.Frame,paths:maps.Geometry,}
fn prepare(source:g.Image,map:g.Image,heading:Option<g.Image>,intensity:Option<g.Image>,
    o:flow.Spec,output:res.Output)->Result<Plan,String> {
    let frame=spatial.full(source,output)?;
    let settings=flow.Inputs{map:map,angle:heading,intensity:intensity};
    let paths=geometry(frame,settings,o)?;
    return Ok(Plan{frame:frame,paths:paths});
}
fn run(source:g.Image,map:g.Image,heading:Option<g.Image>,intensity:Option<g.Image>,
    o:flow.Spec,output:res.Output)->Result<g.Image,String> {
    let plan=prepare(source,map,heading,intensity,o,output)?;
    return res.resample(plan.frame,plan.paths);
}
pub fn directionalWarp(source:g.Image,map:g.Image,o:Direction,output:res.Output,intensity:Option<g.Image>)->Result<g.Image,String> {
    return run(source,map,None,intensity,directed("directional",o),output);
}
pub fn nonuniformWarp(source:g.Image,map:g.Image,heading:g.Image,o:Angular,output:res.Output,intensity:Option<g.Image>)->Result<g.Image,String> {
    let spec=flow.Spec{..directed("nonuniform",o.direction),directionScale:o.directionScale};
    return run(source,map,Some(heading),intensity,spec,output);
}
pub fn vectorWarp(source:g.Image,map:g.Image,o:Vector,output:res.Output,intensity:Option<g.Image>)->Result<g.Image,String> {
    let spec=flow.Spec{..flow.defaults("vector",o.control),encoding:o.encoding,center:o.center,yAxis:o.yAxis};
    return run(source,map,None,intensity,spec,output);
}
pub fn slopeWarp(source:g.Image,map:g.Image,o:Slope,output:res.Output,intensity:Option<g.Image>)->Result<g.Image,String> {
    let spec=flow.Spec{..flow.defaults("slope",o.control),slope:o.slope};
    return run(source,map,None,intensity,spec,output);
}
pub fn multiDirectionalWarp(source:g.Image,map:g.Image,o:Multi,output:res.Output,intensity:Option<g.Image>)->Result<g.Image,String> {
    let spec=flow.Spec{..directed("multi",o.direction),axes:o.axes,combine:o.combine};
    return run(source,map,None,intensity,spec,output);
}

pub fn runDirectionalWarp(source:g.Image,map:g.Image,intensity:Option<g.Image>,o:Direction,output:res.Output)->Result<g.Value,String> {
    return ports.value(directionalWarp(source,map,o,output,intensity));
}
pub fn runNonuniformWarp(source:g.Image,map:g.Image,heading:g.Image,intensity:Option<g.Image>,o:Angular,output:res.Output)->Result<g.Value,String> {
    return ports.value(nonuniformWarp(source,map,heading,o,output,intensity));
}
pub fn runVectorWarp(source:g.Image,map:g.Image,intensity:Option<g.Image>,o:Vector,output:res.Output)->Result<g.Value,String> {
    return ports.value(vectorWarp(source,map,o,output,intensity));
}
pub fn runSlopeWarp(source:g.Image,map:g.Image,intensity:Option<g.Image>,o:Slope,output:res.Output)->Result<g.Value,String> {
    return ports.value(slopeWarp(source,map,o,output,intensity));
}
pub fn runMultiDirectionalWarp(source:g.Image,map:g.Image,intensity:Option<g.Image>,o:Multi,output:res.Output)->Result<g.Value,String> {
    return ports.value(multiDirectionalWarp(source,map,o,output,intensity));
}
