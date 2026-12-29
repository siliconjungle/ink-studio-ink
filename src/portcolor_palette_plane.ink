module Studio.PalettePlane;
import "portcolor_palette_controls.ink" as d;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;
import "js_math.ink" as math;
import "rig.ink" as r;

record Basis {origin:r.Point,along:r.Point,across:r.Point,u:r.Point,v:r.Point,}
record Plane {
    basis:Basis,sites:List<r.Point>,inverse:List<List<f64>>,view:String,
    low:f64,span:f64,edgeWidth:f64,edgeSlot:u32,output:List<List<f64>>,
}
record Measurement {index:u32,error:f64,boundary:f64,}
fn defaultSlice(lab:Bool)->d.Slice {
    if lab {return d.Slice{origin:[0.62f64,-0.24f64,-0.24f64],along:[0f64,0.48f64,0f64],across:[0f64,0f64,0.48f64]};}
    return d.Slice{origin:[0f64,0f64,0.5f64],along:[1f64,0f64,0f64],across:[0f64,1f64,0f64]};
}
fn valid(v:List<f64>)->Bool {
    return length(v)==3 && foldl(v,true,fn(n)=>fn(ok)=>ok && core.within(n,-10f64,10f64));
}
fn point(v:List<f64>,weights:List<f64>)->r.Point {
    return r.point(v.at_or(0,0f64)*weights.at_or(0,1f64),v.at_or(1,0f64)*weights.at_or(1,1f64),
        v.at_or(2,0f64)*weights.at_or(2,1f64));
}
fn unit(v:r.Point,length:f64)->r.Point {return r.point(v.x/length,v.y/length,v.z/length);}
fn basis(slice:d.Slice,weights:List<f64>)->Result<Basis,String> {
    if !valid(slice.origin) || !valid(slice.along) || !valid(slice.across) {
        return Err("Coverage slice needs bounded XYZ vectors for origin, along and across");
    }
    let along=point(slice.along,weights);
    let across=point(slice.across,weights);
    let len=core.magnitude(along.x,along.y,along.z);
    if len<=1e-10f64 {return Err("Coverage slice axes must span a plane");}
    let u=unit(along,len);
    let perpendicular=r.sub(across,r.scale(u,r.dot(across,u)));
    let height=core.magnitude(perpendicular.x,perpendicular.y,perpendicular.z);
    if height<=1e-10f64 {return Err("Coverage slice axes must span a plane");}
    return Ok(Basis{origin:point(slice.origin,weights),along:along,across:across,u:u,v:unit(perpendicular,height)});
}
fn inverse(delta:r.Point,b:Basis)->f64 {
    return core.inverse_normal(delta.x,delta.y,delta.z,r.dot(delta,b.u),r.dot(delta,b.v));
}
record Output {palette:List<List<f64>>,slot:u32,width:f64,}
fn edge(colors:List<List<f64>>,lead:d.Edge,animated:Bool)->Result<Output,String> {
    if !c.valid(lead.color) {return Err("Coverage edge needs normalized RGB");}
    let ids=c.series(length(colors)).filter(fn(i)=>colors.at_or(i,[])==lead.color);
    let slot=if animated {length(colors)} else {ids.at_or(0,length(colors))};
    if slot==48 {return Err("Coverage edge and swatches must fit in 48 output colors");}
    let palette=if slot==length(colors) {colors.concat([lead.color])} else {colors};
    return Ok(Output{palette:palette,slot:slot,width:lead.width});
}
fn output(config:d.Definition,view:String,colors:List<List<f64>>,animated:Bool)->Result<Output,String> {
    if config.edge.fold(fn(v)=>!is_finite(v.width) || v.width<=0f64,fn(n)=>false) {
        return Err("Coverage edge requires a positive width and a color");
    }
    if view=="nearest" {
        return config.edge.fold(fn(v)=>edge(colors,v,animated),fn(n)=>Ok(Output{palette:colors,slot:0,width:0f64}));
    }
    let ramp=d.get(config.controls,"ramp");
    let diagnostic=c.palette([0x162135,0x334f77,0x597fa6,0x65b4b4,0xa3d5ae,0xf1dc8e,0xf59b65,0xed6258]);
    let palette=if ramp.name=="" {diagnostic} else {ramp.colors};
    if length(palette)<2 {return Err("A diagnostic ramp needs at least two colors");}
    return Ok(Output{palette:palette,slot:0,width:0f64});
}
pub fn prepare(config:d.Definition,reference:List<List<f64>>)->Result<Plane,String> {
    let space=config.space.fold(fn(v)=>v,fn(n)=>"rgb");
    let view=config.view.fold(fn(v)=>v,fn(n)=>"nearest");
    let lab=space=="oklab";
    if (!lab && space!="rgb") || (view!="nearest" && view!="error" && view!="boundary") {
        return Err("Coverage fields use rgb or oklab and a nearest, error or boundary view");
    }
    let range=d.endpoints(config.controls,"displayRange",0f64,if view=="boundary" {0.09f64} else {0.25f64});
    let low=range.at_or(0,0f64);
    let high=range.at_or(1,0f64);
    if low<0f64 || high<=low {return Err("Coverage display range must be finite, nonnegative and increasing");}
    let colors=d.get(config.controls,"palette").colors;
    if length(colors)==0 {return Err("A palette field needs 1–48 palette swatches");}
    let weights=if lab {[1f64,1f64,1f64]} else {core.basis_weights()};
    let slice=config.slice.fold(fn(v)=>v,fn(n)=>defaultSlice(lab));
    let axes=basis(slice,weights)?;
    let animated=length(reference)>0 && view=="nearest";
    let search=if animated {reference} else {colors};
    let sites=search.map(fn(rgb)=>point(if lab {c.lab(rgb)} else {rgb},weights));
    let normals=sites.map(fn(site)=>sites.map(fn(other)=>inverse(r.sub(other,site),axes)));
    let display=output(config,view,colors,animated)?;
    return Ok(Plane{basis:axes,sites:sites,inverse:normals,view:view,low:low,span:high-low,
        edgeWidth:display.width,edgeSlot:display.slot,output:display.palette});
}
fn squared(q:r.Point,v:r.Point)->f64 {return core.squared(q.x,q.y,q.z,v.x,v.y,v.z);}
record Best {index:u32,error:f64,}
fn nearest(squares:List<f64>)->Best {
    var error:f64=math.infinity();
    var index:u32=0;
    var i:u32=0;
    for n in squares {if n<error {error=n;index=i;}i=i+1;}
    return Best{index:index,error:error};
}
fn boundary(squares:List<f64>,normal:List<f64>,error:f64)->f64 {
    // A farther site can have a closer bisector than the runner-up.
    // Competitors perpendicular to the slice have no in-plane boundary.
    let start=math.infinity();
    return repeat_until(length(normal),start,fn(best)=>false,fn(i)=>fn(best)=>
        if normal.at_or(i,0f64)>0f64 {core.boundary(best,squares.at_or(i,0f64),error,normal.at_or(i,0f64))} else {best});
}
pub fn evaluate(p:Plane,u:f64,v:f64,edges:Bool)->Measurement {
    let b=p.basis;
    let q=r.add(r.add(b.origin,r.scale(b.along,core.sat(u))),r.scale(b.across,core.sat(v)));
    let squares=p.sites.map(fn(site)=>squared(q,site));
    let best=nearest(squares);
    let gap=if edges {boundary(squares,p.inverse.at_or(best.index,[]),best.error)} else {math.infinity()};
    return Measurement{index:best.index,error:sqrt(best.error),boundary:gap};
}
pub fn display(p:Plane,row:Measurement)->u32 {
    if p.view=="nearest" {return if p.edgeWidth>0f64 && row.boundary<=p.edgeWidth {p.edgeSlot} else {row.index};}
    let value=if p.view=="error" {row.error} else {row.boundary};
    return c.index(core.diagnostic(value,p.low,p.span,f64_from_u32(length(p.output)-1)));
}
