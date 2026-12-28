module StudioAuthorJson;
import "std:json" as j;
import "std:binary64_decimal" as decimal;
import "portauthor_records.ink" as r;

// Typed JSON is already persistent. Check the same finite values and
// unsafe property names as the procedural clone, in source traversal order.
record Node {value:j.Json,path:String,issue:String,}
record Scan {pending:List<Node>,error:String,}
fn index(i:u32)->String {
    let n=decimal.finite(f64_from_u32(i)).fold(fn(s)=>s,fn(e)=>"");
    return string_concat("[",string_concat(n,"]"));
}
fn member(path:String,pair:j.Member)->Node {
    let issue=if r.safe(pair.key) {""} else {string_concat(path,string_concat(": unsafe key ",pair.key))};
    return Node{value:pair.value,path:string_concat(path,string_concat(".",pair.key)),issue:issue};
}
fn visit(s:Scan)->Scan {
    let row=s.pending.at_or(0,Node{value:j.null(),path:"",issue:""});
    if row.issue!="" {return Scan{pending:[],error:row.issue};}
    let valid=j.as_number(row.value).fold(fn(token)=>f64_from_decimal(token).fold(fn(n)=>is_finite(n),fn(e)=>false),fn(u)=>true);
    if !valid {return Scan{pending:[],error:string_concat(row.path,": expected finite JSON data")};}
    let fields=j.members(row.value).fold(fn(rows)=>rows,fn(e)=>[]);
    let items=j.elements(row.value).fold(fn(values)=>values,fn(e)=>[]);
    let named=fields.map(fn(pair)=>member(row.path,pair));
    let children=items.map_indexed(fn(i)=>fn(v)=>Node{value:v,path:string_concat(row.path,index(i)),issue:""});
    return Scan{pending:named.concat(children).concat(s.pending.drop(1)),error:""};
}
fn checkPath(value:j.Json,path:String)->String {
    let start=Scan{pending:[Node{value:value,path:if path=="" {"$"} else {path},issue:""}],error:""};
    let done=repeat_until(4294967295,start,fn(s)=>length(s.pending)==0,fn(i)=>fn(s)=>visit(s));
    return done.error;
}
pub fn check(value:j.Json)->String {return checkPath(value,"$");}
pub fn clone(value:j.Json)->Result<j.Json,String> {return cloneAt(value,"$");}
pub fn cloneAt(value:j.Json,path:String)->Result<j.Json,String> {
    let error=checkPath(value,path);
    if error!="" {return Err(error);}
    return Ok(value);
}
