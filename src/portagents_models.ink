module StudioSimulationModels;
import "portagents_contract.ink" as c;
import "portagents_boundary.ink" as b;
import "portauthor_records.ink" as graph;

pub fn id(name:String)->Bool {return c.identifier(name,false);}
pub fn revision(n:f64)->Bool {return c.integer(n,1f64,9007199254740991f64);}
pub fn seed(n:f64)->Bool {return c.integer(n,-9007199254740991f64,9007199254740991f64);}
pub fn timestep(n:f64)->Bool {return n>0f64&&n<=1f64;}
pub fn block(n:f64,limit:f64)->Bool {return c.integer(n,1f64,limit);}
pub fn label(trimmed:f64,size:f64)->Bool {return trimmed>0f64&&size<=256f64;}
pub fn allowed(keys:List<String>,names:List<String>)->Bool {
    var ok:Bool=true;
    for key in keys {
        var found:Bool=false;
        for name in names {found=found||name==key;}
        ok=ok&&found;
    }
    return ok;
}
pub fn cycle(edges:List<List<u32>>)->List<u32> {return graph.dependencies(edges).cycle;}
pub fn worldHeader(name:String,value:f64,dt:f64)->Bool {return id(name)&&seed(value)&&timestep(dt);}
pub fn pointer(units:List<u32>)->b.Pointer {return b.pointer(units);}
pub fn safe(key:String)->Bool {return b.safe(key);}
pub fn section(name:String)->Bool {
    return name=="domain"||name=="parameters"||name=="initial"||name=="boundaries";
}
pub fn binding(array:Bool,object:Bool,embedded:Bool,reference:Bool)->String {
    if array {return "array";}
    if !object||embedded {return "literal";}
    return if reference {"resolve"} else {"record"};
}
pub fn accepts(value:f64,lo:f64,hi:f64)->Bool {return value>=lo&&value<=hi;}
pub fn schema(numeric:Bool,minSet:Bool,maxSet:Bool,lo:f64,hi:f64)->Bool {
    if !minSet&&!maxSet {return true;}
    return numeric&&(!minSet||is_finite(lo))&&(!maxSet||is_finite(hi))&&lo<=hi;
}
pub fn probe(entity:Bool,validEntity:Bool,point:Bool,vector:Bool,socket:Bool,validSocket:Bool)->Bool {
    return if entity {validEntity&&!point&&(!socket||validSocket)} else {vector&&!socket};
}
pub fn moduleName(name:String,duplicate:Bool)->Bool {return name!="world"&&!duplicate;}
pub fn config(parameters:Bool,seeded:Bool)->List<String> {
    let base=["model","drive"];
    let fields=if parameters {base.concat(["parameters"])} else {base};
    return if seeded {fields.concat(["seed"])} else {fields};
}
record Command {action:String,port:String,}
pub fn command(port:String)->Command {return Command{action:"world/input",port:port};}
record Port {present:Bool,connected:Bool,}
pub fn firstInvalid(ports:List<Port>)->u32 {
    var index:u32=0;
    var found:Bool=false;
    for port in ports {
        found=found||!port.present||port.connected;
        if !found {index=index+1;}
    }
    return index;
}
// Resolve selector aliases against a host table of interned property keys.
// The returned indices preserve shared signal values and missing entries.
pub fn projection(source:List<u32>,aliases:List<u32>,size:u32)->List<u32> {
    var slots:Buffer<u32>=buffer_fill(size,length(source));
    var index:u32=0;
    for key in source {slots=slots.set(key,index);index=index+1;}
    let table=slots.freeze();
    return aliases.map(fn(key)=>table.at_or(key,length(source)));
}
