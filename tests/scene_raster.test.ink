module Studio.SceneRasterTests;
import "../src/scene_raster.ink" as v;
import "../src/scene_shapes.ink" as f;
import "../src/rig.ink" as r;
import "../src/portscene_core.ink" as graph;
import "../src/geometry_interchange.ink" as io;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83: par-geometry-raster.js,
// par-geometry-sdf.js with the actual paq-raster-core.js channel readers.
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn diagonal()->v.Image {
    return v.Image{width:2,height:2,channels:4,data:[255f64,0f64,0f64,255f64,0f64,0f64,0f64,127f64,
        0f64,0f64,0f64,0f64,0f64,128f64,255f64,128f64]};
}
fn extruded()->Result<Bool,String> {
    let edge=r.point(0.1f64,0.2f64,0.3f64);
    let o=v.Options{..v.options(),step:r.point(0.5f64,0.75f64,5f64),axis:"x",edge:Some(edge)};
    let res=v.extrudeImage(diagonal(),0.3f64,o)?;
    let a=res.value;
    return Ok(res.report.solid==2 && res.report.vertices==16 && res.report.axis=="z" &&
        digest(a.pos)==3617144005 && hash(a.tri)==3562744509 && hash(a.tmat)==1338494841 && digest(a.uvs)==2536170565 &&
        a.mats.take(1)==[io.Material{name:"cell-26,51,77",rgb:edge}] &&
        res.front.fold(fn(b)=>digest(b.pos)==3796714309 && hash(b.tri)==981806565 &&
            hash(b.tmat)==3964367191 && digest(b.uvs)==2137594117 && b.mats==a.mats,fn(unit)=>false));
}
fn test_diagonal_and_front_materials()->Bool {return extruded()==Ok(true);}
fn slices()->Result<Bool,String> {
    let shape=f.shape("cylinder",f.Shape{..f.defaults(),radius:0.6f64})?;
    let tagged=f.tagSDF(shape,"body","blue",1)?;
    let palette=[graph.Swatch{id:1,rgb:r.point(0.2f64,0.4f64,0.6f64)}];
    let options=v.SliceOptions{..v.defaults(),width:4,height:4,count:2,axis:"y"};
    let stack=v.sdfSlices(tagged,palette,options)?;
    let res=v.sliceStack(stack.value,v.aligned(stack.layout))?;
    return Ok(stack.layout.objects==["","body"] && stack.layout.materials==["","blue"] &&
        stack.objectId==stack.materialId && stack.objectId.at_or(0,diagonal()).data==[0f64,1f64,1f64,0f64,1f64,1f64,1f64,1f64,
            1f64,1f64,1f64,1f64,0f64,1f64,1f64,0f64] && res.report.solid==24 &&
        digest(res.value.pos)==2141491 && hash(res.value.tri)==2227806605 && hash(res.value.tmat)==3207564421 &&
        digest(res.value.uvs)==1729695701);
}
fn test_field_layers_roundtrip()->Bool {return slices()==Ok(true);}
