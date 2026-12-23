module StudioWorldMaterial;
import "portworld_core.ink" as core;
import "portworld_resource_modes.ink" as modes;

fn member(name:String,i:u32)->Bool {
    let c=string_byte_at(name,i).fold(fn(x)=>x,fn(unit)=>0);
    return (c>=65&&c<=90)||(c>=97&&c<=122)||i>0&&((c>=48&&c<=57)||c==95||c==45||c==46);
}
pub fn valid(family:String,mode:String,name:String,keys:List<String>,label_size:u32)->Bool {
    let n=string_byte_len(name);
    return modes.accepts(family,mode,keys)&&core.safe_key(name)&&n<=100&&
        repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>member(name,i))&&
        (family!="Bitmap"||label_size<=100);
}
pub fn matches(family:String,format:String)->Bool {
    return family=="Font"&&format=="ttf"||family=="Bitmap"&&format=="bitmap"||family=="Vector"&&format=="svg";
}
// Project fields from the decoded metadata in the same order as the CLI.
// The host retains the untyped resource values, including nested pixel data.
pub fn description(family:String,label:Bool,info:List<String>,details:List<String>)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    result=result.push("id");
    if label {result=result.push("label");}
    for key in info {result=result.push(key);}
    if family!="Bitmap" {result=result.push("sha256");}
    if family=="Vector" {
        for key in details {result=result.push(key);}
    }
    return result.freeze();
}
