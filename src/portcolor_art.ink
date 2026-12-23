module StudioArt;
import "portcolor_artraised.ink" as k;
import "js_number.ink" as n;
import "js_math.ink" as m;

fn sat(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn defaults(name:String)->List<f64> {return k.preset(name);}
pub fn edge(x:f64,hardness:f64)->f64 {
    if x<=0f64||x>=1f64 {return x;}
    if hardness>0.5f64 {return sat(0.5f64+(x-0.5f64)*(1f64+(hardness-0.5f64)*13f64));}
    let soft=m.acos(1f64-2f64*x)/3.141592653589793f64;
    return x+(soft-x)*(1f64-2f64*hardness);
}
pub fn band(value:f64,count:f64)->f64 {
    let steps=count-1f64;
    return n.round(sat(value)*steps)/steps;
}
pub fn grade(r:f64,g:f64,b:f64,amount:f64,pivot:f64,bias:f64)->List<f64> {
    if !n.truthy(amount)&&!n.truthy(bias) {return [r,g,b];}
    let d=(0.30f64*r+0.55f64*g+0.15f64*b-pivot)*amount+bias;
    return [sat(r+d),sat(g+d),sat(b+d)];
}
pub fn foreground(depth:f64,r:f64,g:f64,b:f64,near:f64,far:f64,contrast:f64,pivot:f64)->List<f64> {
    let w=sat((far-depth)/(far-near));
    return grade(r,g,b,(contrast-1f64)*w*w*(3f64-2f64*w),pivot,0f64);
}
pub fn tick(seconds:f64,rate:f64)->f64 {
    return if n.truthy(rate) {floor(seconds*rate+1e-8f64)/rate} else {seconds};
}
fn channel(seconds:f64,rate:f64,legacy:f64)->f64 {
    return if is_nan(rate) {legacy} else {tick(seconds,rate)};
}
pub fn motion(seconds:f64,sky:f64,legacy:f64,env:f64,foliage:f64,cloth:f64,rain:f64,water:f64,emissive:f64)->List<f64> {
    let environment=tick(sky,env);
    return [legacy,environment,channel(seconds,foliage,legacy),channel(seconds,cloth,legacy),
            channel(sky,rain,environment),channel(sky,rain,legacy),channel(seconds,water,legacy),channel(seconds,emissive,legacy)];
}
pub fn opacity(a:f64)->f64 {return 1f64-a;}
pub fn remap(r:f64,g:f64,b:f64,old:f64,mapped:f64)->List<f64> {
    let gain=mapped/old;
    return [r*gain,g*gain,b*gain,1f64-mapped];
}

fn has(values:List<String>,name:String)->Bool {
    return foldl(values,false,fn(x)=>fn(found)=>found||x==name);
}
pub fn owns(alpha:f64,write:Bool,depth:f64,nearest:f64)->Bool {return k.ownsSurface(alpha,write,depth,nearest);}
pub fn part(selected:List<String>)->Bool {
    return foldl(selected,false,fn(x)=>fn(found)=>found||(x!="partId"&&has(k.partMotion(),x)));
}
pub fn surface()->List<String> {return k.surface();}
fn expand(name:String)->List<String> {
    if name=="environment" {return k.environment();}
    if name=="part-motion" {return k.partMotion();}
    if name=="strands" {return k.strands();}
    if name=="opaque-surface" {return k.opaque();}
    if name=="depth-proxy" {return k.proxies();}
    if has(k.geometrySource(),name) {return k.geometrySource();}
    if has(k.splatSource(),name) {return k.splatSource();}
    return [name];
}
pub fn select(names:List<String>)->List<String> {
    var flat:Buffer<String>=Buffer.empty();
    for name in names {for key in expand(name) {flat=flat.push(key);}}
    let all=flat.freeze();
    var result:Buffer<String>=Buffer.empty();
    var i:u32=0;
    for key in all {
        var j:u32=0;
        var seen:Bool=false;
        for other in all {
            if j<i&&key==other {seen=true;}
            j=j+1;
        }
        if !seen {result=result.push(key);}
        i=i+1;
    }
    return result.freeze();
}
pub fn validation_keys(populated:List<String>)->List<String> {
    var out:Buffer<String>=Buffer.empty();
    for key in ["motion","emissionMotion","partMotion","previousDepth","strandMotion","surfaceUV","surfaceMotion"] {
        if has(populated,key) {out=out.push(key);}
    }
    return out.freeze();
}
pub fn metadata(names:List<String>,populated:List<String>)->List<String> {
    var keys:Buffer<String>=Buffer.empty();
    if has(populated,"objectId") {keys=keys.push("objects");}
    if has(populated,"materialId") {keys=keys.push("materials");}
    if has(populated,"partId") {keys=keys.push("parts");}
    if foldl(names,false,fn(s)=>fn(found)=>found||has(k.strands(),s)) {keys=keys.push("strands");}
    if has(populated,"surfaceKind") {keys=keys.push("surfaceKinds");}
    if has(populated,"target") {keys=keys.push("targets");}
    if has(populated,"paletteOwner") {keys=keys.push("paletteOwners");}
    if has(populated,"sourceSurface") {keys=keys.push("surfaceSources");}
    if has(populated,"sourceSplat") {keys=keys.push("splatSources");}
    return keys.freeze();
}
pub fn pick(x:f64,y:f64,w:f64,h:f64)->f64 {
    return if x<0f64||y<0f64||x>=w||y>=h {-1f64} else {y*w+x};
}
pub fn tuple(p:f64,size:f64)->List<f64> {return [p*size,(p+1f64)*size];}
