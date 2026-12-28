module Studio.FieldReflectionMaterialTests;
import "../src/field_reflection_material.ink" as a;
import "../src/field_reflection.ink" as f;
import "../src/pixel_values.ink" as v;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;
import "std:json" as j;

fn prop(key:String,value:j.Json)->j.Member {return j.Member{key:key,value:value};}
fn get(x:j.Json,key:String)->j.Json {return v.get(v.fields(x),key);}
fn layers(x:j.Json)->j.Json {return get(get(x,"surface"),"layers");}
fn test_mirror_and_probe_layer_merge()->Bool {
    let prior=j.object([prop("strength",j.number("0.4")),prop("detail",j.object([prop("core",j.number("0.2"))])),
        prop("lightingRamp",j.object([prop("role",j.text("old"))]))]);
    let base=j.object([prop("r",j.array([j.number("2")])),prop("surface",j.object([prop("layers",j.object([prop("mirror",prior)]))]))]);
    let ramp=j.object([prop("stops",j.array([j.number("2")]))]);
    let edit=j.object([prop("plane",j.text("bad")),prop("detail",j.object([prop("rotation",j.number("0.35"))])),prop("lightingRamp",ramp)]);
    let mirror=a.material(base,"lake",edit);
    let rough=j.array([j.number("0.5"),j.number("0.7")]);
    let result=a.localMaterial(mirror,"pool",j.object([prop("roughness",rough)]));
    let row=get(layers(result),"mirror");
    let probe=get(layers(result),"local");
    return get(row,"strength")==j.number("0.4")&&get(row,"lightingRamp")==ramp&&get(row,"plane")==j.text("lake")&&
        get(row,"type")==j.text("planarReflection")&&get(get(row,"detail"),"core")==j.number("0.2")&&
        get(get(row,"detail"),"rotation")==j.number("0.35")&&get(probe,"type")==j.text("localReflection")&&
        get(probe,"probe")==j.text("pool")&&get(probe,"roughness")==rough&&get(layers(base),"mirror")==prior;
}
fn test_palette_array_material()->Bool {
    let base=j.array([j.number("1")]);
    let result=a.material(base,"a",j.object([]));
    return get(result,"r")==base&&get(get(layers(result),"mirror"),"plane")==j.text("a");
}
fn capture(q:a.Request)->Option<a.Sample> {
    if q.ray.x!= -0.6f64||q.ray.y!=0.8f64||q.ray.z!=0f64||q.grain!=None||q.axis!=None {return None;}
    return Some(a.Sample{rgb:r.point(0.5f64,0.75f64,0.25f64),coverage:0.8f64});
}
fn test_receiver_light_and_backface()->Bool {
    let n=r.point(0f64,1f64,0f64);
    let q=a.Receiver{normal:n,geometric:n,view:r.point(0.6f64,0.8f64,0f64),tangent:r.point(1f64,0f64,0f64),bitangent:r.point(0f64,0f64,1f64)};
    let g=a.Grain{along:0.5f64,across:0.5f64,rotation:0f64};
    let tint=r.point(0.2f64,0.4f64,0.8f64);
    let result=a.localLight(q,g,None,tint,0.04f64,5f64,fn(request)=>capture(request));
    let back=a.localLight(a.Receiver{..q,view:r.scale(n,-1f64)},g,Some(f.detail()),tint,0.04f64,5f64,
        fn(request)=>Some(a.Sample{rgb:n,coverage:1f64}));
    return m.abs(result.weight-0.03224576f64)<1e-12f64&&result.rgb.x==0.1f64&&m.abs(result.rgb.y-0.3f64)<1e-12f64&&
        result.rgb.z==0.2f64&&back.weight==0f64&&back.rgb==tint;
}
