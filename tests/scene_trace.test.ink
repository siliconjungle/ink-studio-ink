module Studio.SceneTraceTests;
import "../src/scene_trace.ink" as t;
import "../src/scene_mesh.ink" as mesh;
import "../src/scene_shapes.ink" as s;
import "../src/portscene_core.ink" as c;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as math;
// ee23e527e767bd90a47edc8a817c6774dbfd7a83, par-geometry-trace.js,
// CameraLens.frame/rays and SceneOptics.slab, 9 x 7 tagged sphere.
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn shot(ortho:Bool,intervals:Bool)->Result<t.Frame,String> {
    let base=s.shape("sphere",s.defaults())?;
    let field=s.tagSDF(base,"","lake",1)?;
    let cam=t.Camera{..t.options().camera,ortho:ortho};
    let o=t.Options{..t.options(),width:9,height:7,camera:cam,transparent:ortho,intervals:intervals};
    return t.render(field,o,[c.Swatch{id:1,rgb:r.point(0.2f64,0.4f64,0.6f64)}]);
}
fn check(f:t.Frame,q:u32,rgba:u32,depth:u32,p:u32,n:u32)->Bool {
    return f.hits==9&&f.queries==q&&hash(f.value.data.map(fn(v)=>math.unsigned(v)))==rgba&&digest(f.depth)==depth&&
        digest(mesh.flatten(f.position))==p&&digest(mesh.flatten(f.normal))==n&&hash(f.objectId)==3229586910&&hash(f.materialId)==3148561669;
}
fn test_perspective()->Bool {return shot(false,false).fold(fn(f)=>check(f,145,3014200132,1746025708,3183044033,3632690925),fn(e)=>false);}
fn test_ortho()->Bool {return shot(true,false).fold(fn(f)=>check(f,148,3773329206,3259184218,2902215739,1523418927),fn(e)=>false);}

fn test_interval_ortho()->Bool {
    return shot(true,true).fold(fn(f)=>f.intervalRays==21&&check(f,0,3773329206,1578622755,348016521,53634767),fn(e)=>false);
}
fn test_interval_perspective()->Bool {
    return shot(false,true).fold(fn(f)=>f.intervalRays==21&&check(f,0,3014200132,2100828332,3665674451,1286037702),fn(e)=>false);
}

fn solid(kind:String)->Result<s.Field,String> {
    if kind=="boolean" {
        let a=s.shape("box",s.defaults())?;
        let b=s.shape("sphere",s.defaults())?;
        return s.combineSDF([a,b],"subtract");
    }
    let radius=if kind=="capsule" {0.32f64} else {0.55f64};
    return s.shape(kind,s.Shape{..s.defaults(),radius:radius,round:if kind=="box" {0.21f64} else {0f64}});
}
fn compare(kind:String,hits:u32,rays:u32,rgba:u32,depth:u32,pos:u32,ns:u32)->Result<Bool,String> {
    let field=solid(kind)?;
    let o=t.Options{..t.options(),width:9,height:7,intervals:true};
    let f=t.render(field,o,[])?;
    return Ok(f.hits==hits&&f.intervalRays==rays&&f.queries==(if kind=="torus" {77} else {0})&&
        hash(f.value.data.map(fn(v)=>math.unsigned(v)))==rgba&&digest(f.depth)==depth&&
        digest(mesh.flatten(f.position))==pos&&digest(mesh.flatten(f.normal))==ns);
}
fn test_rounded_box()->Bool {return compare("box",12,20,49957039,621943847,2182047946,2619529030)==Ok(true);}
fn test_capsule()->Bool {return compare("capsule",5,19,1723949858,77314266,4003326552,214681964)==Ok(true);}
fn test_cylinder()->Bool {return compare("cylinder",10,22,461359964,2084501215,2045873408,1451223466)==Ok(true);}
fn test_torus_march_fallback()->Bool {return compare("torus",3,0,1993937408,3880396702,3271744648,1986990895)==Ok(true);}
fn test_boolean_intervals()->Bool {return compare("boolean",13,17,4136571430,2187071022,456906222,2644223395)==Ok(true);}

fn pointLight(shades:u32,queries:u32,rgba:u32)->Result<Bool,String> {
    let base=s.shape("sphere",s.defaults())?;
    let field=s.tagSDF(base,"","lake",1)?;
    let lamp=t.Light{at:r.point(0f64,1f64,1f64),radius:3f64,normal:r.point(0f64,0f64,1f64),line:true,twoSided:true,
        intensity:1.2f64,rgb:math.divide(r.point(248f64,121f64,18f64),255f64),shadows:true};
    let o=t.Options{..t.options(),width:9,height:7,shades:shades,locals:[lamp]};
    let f=t.render(field,o,[c.Swatch{id:1,rgb:r.point(0.2f64,0.4f64,0.6f64)}])?;
    return Ok(f.queries==queries&&hash(f.value.data.map(fn(x)=>math.unsigned(x)))==rgba);
}
fn test_bounded_light_visibility()->Bool {
    return pointLight(2,180,1985006596)==Ok(true)&&pointLight(4,180,354199534)==Ok(true)&&pointLight(8,221,2149645875)==Ok(true);
}
