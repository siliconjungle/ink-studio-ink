module StudioTargetSelectors;
import "js_number.ink" as num;
import "rig.ink" as r;
import "geometry_math.ink" as m;

pub fn validName(size:f64,trimmed:f64,limit:f64)->Bool { return trimmed>0f64&&size<=limit; }
pub fn allowed(key:String,named:Bool,integer:Bool)->Bool {
    if key=="object"||key=="entity"||key=="material" { return named||integer; }
    if key=="part"||key=="surface"||key=="prefab"||key=="tag" { return named; }
    return named&&(key=="medium"||key=="mediumKind"||key=="mark"||key=="markLayer");
}
pub fn metadata(key:String,named:Bool,integer:Bool,flag:Bool,names:Bool)->Bool {
    if key=="castsShadow" {return flag;}
    if key=="tags"||key=="prefabs" {return names;}
    if key=="tag"||key=="prefab"||key=="object"||key=="material" {return false;}
    return allowed(key,named,integer);
}
pub fn scope(part:Bool,object:Bool,entity:Bool)->u32 {
    if !part {return 0;}
    if object {return 1;}
    return if entity {2} else {0};
}
pub fn match(key:String)->u32 {
    if key=="tag" {return 1;}
    return if key=="prefab" {2} else {0};
}
pub fn includes(values:List<String>,name:String)->Bool {
    var found:Bool=false;
    for candidate in values {if candidate==name {found=true;}}
    return found;
}
pub fn sameName(a:String,b:String)->Bool {return a==b;}
pub fn sameId(a:f64,b:f64)->Bool {return a==b;}
pub fn glass(flags:f64)->Bool {return (num.uint32(num.round(flags))&256)!=0;}
pub fn capacity(a:f64,b:f64,c:f64,d:f64)->Bool {
    let total=2f64*d*a*b*c;
    return total<=9007199254740991f64&&floor(total)==total;
}
pub fn group(ids:r.Point,dims:r.Point,slot:f64,isGlass:Bool)->f64 {
    let key=((ids.z*dims.x+ids.x)*dims.y+ids.y)*dims.z+slot;
    return key*2f64+(if isGlass {1f64} else {0f64});
}
pub fn retain(unnamed:Bool,filtered:Bool,size:f64)->Bool {return unnamed||filtered||size>1f64;}
pub fn range(value:f64,lo:f64,hi:f64)->Bool {return is_finite(value)&&value>=lo&&value<=hi;}
pub fn tint(rgb:u32)->r.Point {
    return r.point(f64_from_u32(wrapping_shr(rgb,16))/255f64,f64_from_u32(wrapping_shr(rgb,8)&255)/255f64,f64_from_u32(rgb&255)/255f64);
}
pub fn direction(p:r.Point)->r.Point {
    let d=m.len(p);
    return r.point(p.x/d,p.y/d,p.z/d);
}
pub fn reach2(d:f64)->f64 {return d*d;}
pub fn strength(day:f64,sun:f64)->f64 {return day*sun;}
pub fn changed(a:f64,b:f64,count:f64)->Bool {return a!=b||count>0f64;}
