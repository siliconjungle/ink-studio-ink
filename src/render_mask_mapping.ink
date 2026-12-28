module Studio.RenderMaskMapping;

import "std:json" as json;
import "pixel_values.ink" as v;
import "surface_look.ink" as read;
import "render_mask_raster.ink" as raster;
import "render_stage_masks.ink" as masks;
import "rig.ink" as r;

fn axis(m:List<json.Member>,name:String,fallback:r.Point)->r.Point {
    return json.lookup(m,name).fold(fn(value)=>read.vector(value),fn(unit)=>fallback);
}
fn line(m:List<json.Member>,up:r.Point)->Result<masks.Projection,String> {
    let points=v.items(v.get(m,"points"));
    if length(points)<2 || length(points)>64 {return Err("Expected 2 to 64 ribbon points");}
    let rows=points.map(fn(raw)=>read.vector(raw));
    if !foldl(rows,true,fn(p)=>fn(ok)=>ok && masks.finite(p)) {return Err("Expected finite ribbon coordinates");}
    return masks.ribbon(rows,up);
}
pub fn projection(raw:Option<json.Json>)->Result<masks.Projection,String> {
    if raw==None {return Ok(masks.xz());}
    let value=raw.fold(fn(x)=>x,fn(unit)=>json.null());
    let m=v.fields(value);
    let origin=axis(m,"origin",r.zero());
    let along=axis(m,"along",r.identity().x);
    let across=axis(m,"across",r.identity().z);
    let up=axis(m,"up",r.identity().y);
    if !raster.object(value) || !masks.finite(origin) || !masks.finite(along) ||
        !masks.finite(across) || !masks.finite(up) {return Err("Expected a projection with finite XYZ axes");}
    let name=raster.option(m,"type","plane");
    if name=="plane" {return masks.plane(origin,along,across);}
    if name=="cylinder" {return masks.cylinder(origin,along,up,read.value(m,"radius",1f64));}
    if name=="ribbon" {return line(m,up);}
    return Err("Unknown mask projection");
}
pub fn prepare(kind:String,m:List<json.Member>,p:masks.Projection)->Result<masks.Source,String> {
    if kind=="texture" {return raster.texture(m,p);}
    if kind=="indexed" {return raster.indexed(v.get(m,"raster"),p);}
    return Err("Unknown projected mask source");
}
