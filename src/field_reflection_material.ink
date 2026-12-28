module Studio.FieldReflectionMaterial;
import "std:json" as j;
import "pixel_values.ink" as v;
import "field_reflection.ink" as f;
import "portlook_core.ink" as light;
import "rig.ink" as r;
import "js_math.ink" as m;

// KIT.reflection builds an authored material, prior to SurfaceLook preparation.
// Preserve sibling layers and the original order of overridden properties.
fn put(fields:List<j.Member>,key:String,x:j.Json)->List<j.Member> {
    let pair=j.Member{key:key,value:x};
    if !v.has(fields,key) {return fields.concat([pair]);}
    return fields.map(fn(a)=>if a.key==key {pair} else {a});
}
fn options(prior:j.Json,changes:j.Json)->List<j.Member> {
    var out:List<j.Member>=v.fields(prior);
    for item in v.fields(changes) {
        let nested=j.members(item.value).fold(fn(entries)=>true,fn(err)=>false);
        if nested&&item.key!="lightingRamp" {
            let old=v.fields(v.get(out,item.key));
            let merged=foldl(v.fields(item.value),old,fn(q)=>fn(acc)=>put(acc,q.key,q.value));
            out=put(out,item.key,j.object(merged));
        } else {out=put(out,item.key,item.value);}
    }
    return out;
}
fn layer(base:j.Json,id:String,kind:String,key:String,name:String,changes:j.Json)->j.Json {
    let source=j.elements(base).fold(fn(items)=>[j.Member{key:"r",value:base}],fn(err)=>v.fields(base));
    let surface=v.fields(v.get(source,"surface"));
    let layers=v.fields(v.get(surface,"layers"));
    let edited=options(v.get(layers,id),changes);
    let finish=put(put(edited,"type",j.text(kind)),key,j.text(name));
    let stack=put(layers,id,j.object(finish));
    return j.object(put(source,"surface",j.object(put(surface,"layers",j.object(stack)))));
}
pub fn material(base:j.Json,plane:String,changes:j.Json)->j.Json {
    return layer(base,"mirror","planarReflection","plane",plane,changes);
}
pub fn localMaterial(base:j.Json,probe:String,changes:j.Json)->j.Json {
    return layer(base,"local","localReflection","probe",probe,changes);
}

record Sample {rgb:r.Point,coverage:f64,}
record Lit {rgb:r.Point,weight:f64,}
pub fn illuminate(color:r.Point,capture:Option<Sample>,cosine:f64,f0:f64,power:f64)->Lit {
    let q=capture.fold(fn(s)=>s,fn(unit)=>Sample{rgb:r.point(1f64,1f64,1f64),coverage:0f64});
    return Lit{rgb:r.point(color.x*q.rgb.x,color.y*q.rgb.y,color.z*q.rgb.z),
        weight:q.coverage*light.fresnel(f0,r.sat(cosine),power)};
}
// Receiver basis and view are unit vectors already transformed into capture space.
record Receiver {normal:r.Point,geometric:r.Point,view:r.Point,tangent:r.Point,bitangent:r.Point,}
record Grain {along:f64,across:f64,rotation:f64,}
record Request {ray:r.Point,sharp:r.Point,grain:Option<r.Point>,axis:Option<r.Point>,}
fn projectTangent(direction:r.Point,n:r.Point)->r.Point {
    let t=r.sub(direction,r.scale(n,r.dot(direction,n)));
    let fallback=if m.abs(n.x)<0.8f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    return if r.magnitude(t)>1e-8f64 {r.unit(t)} else {r.unit(r.cross(fallback,n))};
}
fn grainAxis(q:Receiver,g:Grain,ray:r.Point)->Option<r.Point> {
    if g.along==g.across {return None;}
    let c=m.cos(g.rotation);
    let s=m.sin(g.rotation);
    let grain=if g.along>g.across {r.add(r.scale(q.tangent,c),r.scale(q.bitangent,s))}
        else {r.sub(r.scale(q.bitangent,c),r.scale(q.tangent,s))};
    return Some(projectTangent(grain,ray));
}
pub fn localLight(q:Receiver,g:Grain,d:Option<f.Detail>,color:r.Point,f0:f64,power:f64,read:fn(Request)->Option<Sample>)->Lit {
    let facing=r.dot(q.normal,q.view);
    if facing<=0f64 {return Lit{rgb:color,weight:0f64};}
    let ray=f.reflected(q.view,q.normal);
    let sharp=if d!=None&&r.dot(q.geometric,q.view)>0f64 {f.reflected(q.view,q.geometric)} else {ray};
    let axis:Option<r.Point>=d.fold(fn(detail)=>Some(f.axis(detail,q.geometric,q.normal,q.tangent)),fn(unit)=>None);
    let request=Request{ray:ray,sharp:sharp,axis:axis,grain:grainAxis(q,g,ray)};
    return illuminate(color,read(request),facing,f0,power);
}
