module Studio.DioramaData;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portsky_diorama.ink" as sky;

fn contains(xs:List<String>,word:String)->Bool {return foldl(xs,false,fn(x)=>fn(ok)=>ok || x==word);}
fn unary(kind:String)->Bool {
    return contains(["fold","warp","shell","swell","rough","bubbles"],kind);
}
// Solid dependencies follow the kind schema. The endpoints of a fence
// and the arbitrary fields of an unknown kind are not solid references.
pub fn operandFields(solid:j.Json)->List<String> {
    let kind=d.text(solid,"kind");
    if kind=="join" {return ["a","b"];}
    return if unary(kind) {["of"]} else {[]};
}
fn modifiers(solid:j.Json,activeOnly:Bool)->List<j.Json> {
    let list=refs.items(d.get(solid,"modifiers"));
    return if activeOnly {list.filter(fn(m)=>d.get(m,"enabled")!=j.boolean(false))} else {list};
}
fn children(solid:j.Json,activeOnly:Bool)->List<j.Json> {
    let operands=operandFields(solid).map(fn(key)=>d.get(solid,key));
    let tools=modifiers(solid,activeOnly).map(fn(m)=>d.get(m,"shape"));
    return operands.concat(tools).filter(fn(v)=>d.object(v));
}
record Walk {pending:List<j.Json>,visited:Buffer<j.Json>,}
fn visit(state:Walk,activeOnly:Bool)->Walk {
    let row=state.pending.at_or(0,j.null());
    let next=children(row,activeOnly).concat(state.pending.drop(1));
    return Walk{pending:next,visited:state.visited.push(row)};
}
pub fn solids(spec:j.Json,activeOnly:Bool)->List<j.Json> {
    let roots=refs.items(d.get(spec,"solids")).filter(fn(node)=>d.object(node));
    let start=Walk{pending:roots,visited:Buffer.empty()};
    let done=repeat_until(4294967295,start,fn(state)=>length(state.pending)==0,fn(i)=>fn(state)=>visit(state,activeOnly));
    return done.visited.freeze();
}

record Problem {level:String,path:String,problem:String,hint:String,}
pub fn error(path:String,message:String,hint:String)->Problem {
    return Problem{level:"error",path:path,problem:message,hint:hint};
}
pub fn warning(path:String,message:String,hint:String)->Problem {
    return Problem{level:"warning",path:path,problem:message,hint:hint};
}
pub fn report(issues:List<Problem>)->String {
    var text:String="";
    for p in issues {
        let next=sky.reportLine(p.level,p.path,p.problem,p.hint);
        text=string_concat(if text=="" {text} else {string_concat(text,"\n")},next);
    }
    return text;
}
