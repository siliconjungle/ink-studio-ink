module Studio.GraphImageSpatial;
import "graph_images.ink" as g;
import "graph_images_maps.ink" as maps;
import "graph_images_resample.ink" as res;
import "graph_images_ports.ink" as ports;

fn full(source:g.Image,output:res.Output)->Result<res.Frame,String> {
    let image=g.requireImage(source,None)?;
    return res.frame(image,maps.full(),output);
}
pub fn transform(source:g.Image,o:maps.Affine,output:res.Output)->Result<g.Image,String> {
    let frame=full(source,output)?;
    let geometry=maps.affineMap(frame.source.raster,o)?;
    return res.resample(frame,geometry);
}
pub fn crop(source:g.Image,o:maps.Crop,output:res.Output)->Result<g.Image,String> {
    let image=g.requireImage(source,None)?;
    let bounds=maps.bounds(image.raster,o)?;
    let frame=res.frame(image,bounds,output)?;
    return res.resample(frame,maps.cropMap(bounds));
}
pub fn symmetry(source:g.Image,o:maps.Symmetry,output:res.Output)->Result<g.Image,String> {
    let frame=full(source,output)?;
    let geometry=maps.symmetryMap(o)?;
    return res.resample(frame,geometry);
}
pub fn polar(source:g.Image,o:maps.Polar,output:res.Output)->Result<g.Image,String> {
    let frame=full(source,output)?;
    let geometry=maps.polarMap(frame.source.raster,frame.surface.extent,o)?;
    return res.resample(frame,geometry);
}
pub fn perspective(source:g.Image,o:maps.Perspective,output:res.Output)->Result<g.Image,String> {
    let frame=full(source,output)?;
    let geometry=maps.perspectiveMap(frame.surface.extent,o)?;
    return res.resample(frame,geometry);
}

pub fn runTransform(source:g.Image,o:maps.Affine,output:res.Output)->Result<g.Value,String> {
    return ports.value(transform(source,o,output));
}
pub fn runCrop(source:g.Image,o:maps.Crop,output:res.Output)->Result<g.Value,String> {
    return ports.value(crop(source,o,output));
}
pub fn runSymmetry(source:g.Image,o:maps.Symmetry,output:res.Output)->Result<g.Value,String> {
    return ports.value(symmetry(source,o,output));
}
pub fn runPolar(source:g.Image,o:maps.Polar,output:res.Output)->Result<g.Value,String> {
    return ports.value(polar(source,o,output));
}
pub fn runPerspective(source:g.Image,o:maps.Perspective,output:res.Output)->Result<g.Value,String> {
    return ports.value(perspective(source,o,output));
}
