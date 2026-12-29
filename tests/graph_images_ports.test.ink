module Studio.GraphImagePortTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_ports.ink" as p;
import "graph_images_fixtures.ink" as f;

fn plan(v:Result<p.Plan,String>)->p.Plan {
    return v.fold(fn(x)=>x,fn(e)=>p.Plan{operation:"",inputs:[],outputs:[]});
}
fn test_height_declare_specializes_scalar_raster_and_preserves_units()->Bool {
    let height=g.Settings{..g.settings("height"),units:Some("world")};
    let node=p.Node{inputs:p.Binding.Missing,params:p.Binding.Wrapped(height)};
    let compiled=plan(p.specializeDeclare(node));
    let raw=g.raster(1,1,1,[-3f64]);
    let result=p.runDeclare(compiled,raw,height).fold(fn(out)=>out.value,fn(e)=>f.empty());
    return compiled.inputs==[p.port("source","scalarRaster"),p.port("descriptor","record")] &&
        compiled.outputs==[p.port("value","heightImage")] && g.valid(result,Some("height")) &&
        result.descriptor.units=="world" && result.raster.data==raw.data;
}
fn test_literal_precedence_and_runtime_shape_validation()->Bool {
    let mask=g.settings("mask");
    let bound=p.Node{inputs:p.Binding.Literal(mask),params:p.Binding.Literal(g.settings("height"))};
    let dynamic=p.Node{..bound,inputs:p.Binding.Link("variable")};
    let invalid=g.Settings{..mask,layout:Some("no-such-layout")};
    let compiled=plan(p.specializeDeclare(bound));
    let dispatch=plan(p.specializeDeclare(p.node(invalid)));
    return compiled.inputs.at_or(0,p.port("",""))==p.port("source","raster") &&
        compiled.outputs==[p.port("value","typedImage")] &&
        p.specializeDeclare(dynamic)==Err("image.declare needs a literal descriptor with an image intent") &&
        p.specializeUniform(dynamic)==Err("image.uniform needs a literal descriptor with an image intent") &&
        p.specializeUniform(p.node(invalid))==Err("image.uniform needs a valid image layout") &&
        p.runDeclare(dispatch,g.raster(1,1,1,[1f64]),invalid)==Err("Invalid graph image intent, layout, precision, units, alpha or sampling");
}
fn test_uniform_promotes_exposed_scalar_to_height()->Bool {
    let s=g.Settings{..g.settings("height"),units:Some("art-px")};
    let compiled=plan(p.specializeUniform(p.node(s)));
    let first=p.runUniform(compiled,[-2.75f64],3,2,s).fold(fn(v)=>v.value,fn(e)=>f.empty());
    let changed=p.runUniform(compiled,[7.25f64],3,2,s).fold(fn(v)=>v.value,fn(e)=>f.empty());
    return compiled.inputs.at_or(0,p.port("","")).kind=="number" &&
        compiled.outputs.at_or(0,p.port("","")).kind=="heightImage" &&
        changed.raster.data.at_or(0,0f64)==7.25f64 && first.raster.data.at_or(0,0f64)==-2.75f64;
}
fn test_uniform_port_types_for_explicit_layouts()->Bool {
    let normal=plan(p.specializeUniform(p.node(g.settings("normal"))));
    let color=plan(p.specializeUniform(p.node(g.Settings{..g.settings("color"),layout:Some("rgba")})));
    let data=plan(p.specializeUniform(p.node(g.Settings{..g.settings("data"),layout:Some("rg")})));
    return normal.outputs==[p.port("value","normalImage")] && normal.inputs.take(1)==[p.port("value","vec3")] &&
        color.outputs==[p.port("value","colorImage")] && color.inputs.take(1)==[p.port("value","array<number>")] &&
        data.outputs==[p.port("value","typedImage")] && data.inputs.take(1)==[p.port("value","array<number>")];
}
fn test_original_resize_clamp_and_wrap()->Bool {
    let source=g.Raster{..g.raster(2,1,1,[0f64,4f64]),storage:"float32"};
    let s=g.Settings{..g.settings("height"),units:Some("world"),sampling:"linear"};
    let clamp=f.image(g.resize(f.image(g.declare(source,s)),4,1));
    let wrap=f.image(g.declare(source,g.Settings{..s,tiling:g.edges("wrap","clamp")}));
    let wrapped=p.runResize(wrap,4,1).fold(fn(v)=>v.value,fn(e)=>f.empty());
    return clamp.raster.data==[0f64,1f64,3f64,4f64] && wrapped.raster.data==[1f64,1f64,3f64,3f64] &&
        wrapped.descriptor.units=="world" && wrapped.descriptor.tiling.u=="wrap" && wrapped.raster.storage=="float32";
}
fn test_original_vertical_transparency_and_pivot_rescale()->Bool {
    let source=g.Raster{..g.raster(1,2,1,[2f64,6f64]),pivot:Some(g.pair(0.5f64,-0.25f64))};
    let s=g.Settings{..g.settings("data"),sampling:"linear",tiling:g.edges("mirror","transparent")};
    let image=f.image(g.declare(source,s));
    let larger=f.image(g.resize(image,1,4));
    return larger.raster.data==[1.5f64,3f64,5f64,4.5f64] && larger.raster.pivot==Some(g.pair(0.5f64,-0.5f64)) &&
        g.resize(image,8192,8192)==Err("Image resize extent exceeds the raster budget") &&
        p.runResize(image,0,4)==Err("Image resize extent exceeds the raster budget");
}
fn test_original_resize_straight_alpha()->Bool {
    let hard=f.bytes(4,[255f64,0f64,0f64,255f64,0f64,0f64,255f64,0f64]);
    let soft=g.Image{..hard,descriptor:g.Descriptor{..hard.descriptor,sampling:"linear"}};
    let result=f.image(g.resize(soft,1,1));
    return result.raster.data==[255f64,0f64,0f64,128f64] && g.resize(hard,2,1)==Ok(hard);
}
fn test_node_inspection_and_legacy_adapters()->Bool {
    let image=f.p3();
    let extent=g.Extent{width:1,height:1};
    let info=g.Inspection{extent:extent,descriptor:image.descriptor};
    let raw=g.Raster{..image.raster,colorSpace:Some("display-p3")};
    let bad=g.Image{..image,version:0};
    return p.runInspect(image)==Ok(p.InspectionValue{value:info}) &&
        p.runToRaster(image)==Ok(p.RasterValue{value:raw}) &&
        p.runInspect(bad)==Err("Expected a valid typed image") && p.runToRaster(bad)==Err("Expected a valid typed image");
}
