module StudioAuthorHybrid;
import "portauthor_policies.ink" as p;

pub fn channels()->List<String> {return p.channels();}
pub fn limits(sources:f64,parts:f64)->Bool {return p.hybridSize(sources,parts);}
pub fn stable(value:f64)->Bool {return p.stable(value);}
pub fn safe(name:String,size:u32,visible:Bool)->Bool {return size<=256 && visible && p.safe(name);}
fn has(names:List<String>,key:String)->Bool {
    var found:Bool=false;
    for name in names {found=found || name==key;}
    return found;
}
pub fn source(kind:String)->Bool {
    var ok:Bool=false;
    for channel in channels() {ok=ok || has(p.kinds(channel),kind);}
    return ok;
}
pub fn owner(channel:String,kind:String)->Bool {return has(p.kinds(channel),kind);}
pub fn defaults(kind:String)->List<String> {return p.defaults(kind);}
pub fn uses(kind:String,names:List<String>)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    var valid:Bool=true;
    for channel in channels() {
        if has(names,channel) {result=result.push(channel);}
        else {valid=valid && !has(p.required(kind),channel);}
    }
    let values=result.freeze();
    if !valid || length(values)!=length(names) {return [];}
    return values;
}
record Output {source:String,channels:List<String>,}
pub fn affected(rows:List<Output>,source:String,channel:String)->List<u32> {
    var found:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if row.source==source && has(row.channels,channel) {found=found.push(i);}
        i=i+1;
    }
    return found.freeze();
}
record Target {object:String,part:String,wildcard:Bool,}
pub fn manages(scope:Target,targets:List<Target>)->Bool {
    var found:Bool=false;
    for t in targets {
        found=found || (t.object==scope.object && (t.wildcard || scope.wildcard || t.part==scope.part));
    }
    return found;
}
// A missing channel and a removed channel are distinct from a changed
// revision. Incompatible layouts have no reusable input slots.
record Input {id:u32,kind:u32,target:u32,revision:u32,channel:String,}
record Layout {kind:u32,object:u32,part:u32,target:u32,}
record Plan {changedChannels:List<String>,status:String,}
fn find(inputs:List<Input>,key:String)->Input {
    var row:Input=Input{id:0,kind:0,target:0,revision:0,channel:""};
    for input in inputs {if input.channel==key {row=input;}}
    return row;
}
pub fn plan(current:Layout,previous:Layout,exists:Bool,incoming:List<Input>,prior:List<Input>)->Plan {
    let same=exists && current.kind==previous.kind && current.object==previous.object &&
        current.part==previous.part && current.target==previous.target;
    var changed:Buffer<String>=Buffer.empty();
    for key in channels() {
        let input=find(incoming,key);
        let old=find(if same {prior} else {[]},key);
        if input.channel!=old.channel || input.id!=old.id || input.kind!=old.kind ||
            input.revision!=old.revision || input.target!=old.target {
            changed=changed.push(key);
        }
    }
    let names=changed.freeze();
    return Plan{changedChannels:names,status:if same && length(names)==0 {"reuse"} else {"rebuild"}};
}
