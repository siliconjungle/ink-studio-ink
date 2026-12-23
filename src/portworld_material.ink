module StudioWorldMaterial;
import "portworld_core.ink" as core;
import "portworld_resource_modes.ink" as modes;

fn member(name:String,i:u32)->Bool {
    let c=string_byte_at(name,i).fold(fn(x)=>x,fn(unit)=>0);
    return (c>=65&&c<=90)||(c>=97&&c<=122)||i>0&&((c>=48&&c<=57)||c==95||c==45||c==46);
}
pub fn identifier(name:String,limit:u32)->Bool {
    let n=string_byte_len(name);
    return core.safe_key(name)&&n<=limit&&repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>member(name,i));
}
pub fn valid(family:String,mode:String,name:String,keys:List<String>,label_size:u32)->Bool {
    return modes.accepts(family,mode,keys)&&identifier(name,100)&&(family!="Bitmap"||label_size<=100);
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

pub fn allowed(keys:List<String>,options:List<String>)->Bool {return core.allowed(keys,options);}
pub fn accepts(family:String,mode:String,keys:List<String>)->Bool {return modes.accepts(family,mode,keys);}
pub fn host_request(kind:String,direction:String,format:String,absent:Bool,file:Bool)->Bool {
    let mode=direction=="read"&&absent&&(kind=="network"||kind=="device")||
        direction=="write"&&kind=="network"&&file;
    return mode&&(format=="audio"||format=="inputs"||format=="raster"||format=="json");
}
pub fn adapter(names:List<String>,keys:List<String>)->Bool {
    return length(names)>0&&core.allowed(names,keys);
}
pub fn origin(extension:Bool,different:Bool,stock:Bool)->String {
    if extension&&different {return "host";}
    return if stock {"headless"} else {"toolkit"};
}
pub fn port_fields(quantity:Bool,input:Bool,defaults:Bool,description:Bool,properties:Bool)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    result=result.push("type").push("unit").push("constraints");
    if quantity {result=result.push("quantity");}
    if input {result=result.push("required");}
    if defaults {result=result.push("default");}
    if description {result=result.push("description");}
    if properties {result=result.push("properties");}
    return result.freeze();
}
pub fn status(before:Bool,after:Bool,output:Bool)->String {
    if !before {return "added";}
    if !after {return "removed";}
    return if output {"affected"} else {"changed"};
}
// The host interns change paths. Each traversal combines ordered causes
// without retaining duplicates as links converge at a shared output.
pub fn causes(rows:List<List<u32>>,size:u32)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var seen:Buffer<Bool>=buffer_fill(size,false);
    for row in rows {
        for key in row {
            if !seen.at_or(key,false) {
                result=result.push(key);
                seen=seen.set(key,true);
            }
        }
    }
    return result.freeze();
}
pub fn dependency(op:String)->String {
    if op=="time" {return "/settings/time";}
    if op=="seed" {return "/settings/seed";}
    if op=="size" {return "/settings/base";}
    return "";
}
pub fn slot(inputs:Bool,params:Bool)->String {return if inputs||!params {"inputs"} else {"params"};}
pub fn keep(keys:List<String>,removed:List<String>)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    for key in keys {
        var drop:Bool=false;
        for check in removed {drop=drop||key==check;}
        if !drop {result=result.push(key);}
    }
    return result.freeze();
}
pub fn copied_label(label:String,size:u32,target:String)->String {
    return if size<=115 {string_concat(label," copy")} else {target};
}
pub fn sorted(keys:List<String>)->List<String> {return core.agent_order([keys]).map(fn(row)=>row.id);}
pub fn selection(keys:List<String>)->Bool {
    var previous:String="";
    var valid:Bool=true;
    for key in sorted(keys) {
        valid=valid&&key!=previous&&identifier(key,100);
        previous=key;
    }
    return valid;
}
pub fn change_slots(changed:List<Bool>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for include in changed {
        if include {out=out.push(index);}
        index=index+1;
    }
    return out.freeze();
}
