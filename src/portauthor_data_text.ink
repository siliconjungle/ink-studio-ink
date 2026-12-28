module StudioAuthorDataText;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as r;
import "portauthor_references.ink" as a;

// The retained document remains the source of truth. String import builds
// ordered JSON, then runs the same validation as an in-memory document.
fn slice(s:String,start:u32,end:u32)->String {return string_slice(s,start,end).fold(fn(v)=>v,fn(e)=>"");}
fn space(c:u32)->Bool {return c==32 || c==10 || c==13 || c==9;}
fn digit(n:u32)->Bool {return n>=48 && n<=57;}
fn hex(c:u32)->u32 {
    if digit(c) {return c-48;}
    if c>=65 && c<=70 {return c-55;}
    if c>=97 && c<=102 {return c-87;}
    return 16;
}
fn ascii(code:u32)->String {
    if code==9 {return "\t";}
    if code==10 {return "\n";}
    if code==13 {return "\r";}
    if code<32 || code>126 {return "";}
    return slice(" !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~",code-32,code-31);
}
fn escape(s:String,i:u32)->String {
    let c=r.byteAt(s,i);
    if c==34 || c==47 || c==92 {return ascii(c);}
    if c==110 {return "\n";}
    if c==114 {return "\r";}
    if c==116 {return "\t";}
    if c!=117 {return "";}
    var n:u32=0;
    for k in 1..5 {
        let v=hex(r.byteAt(s,i+k));
        n=if v>15 {256} else {n*16+v};
    }
    return ascii(n);
}
record Text {at:u32,start:u32,value:String,done:Bool,issue:String,}
fn advance(s:String,t:Text)->Text {
    let i=t.at;
    let c=r.byteAt(s,i);
    if c<32 {return Text{..t,issue:"Invalid JSON string"};}
    if c!=34 && c!=92 {return Text{..t,at:i+1};}
    let value=string_concat(t.value,slice(s,t.start,i));
    if c==34 {return Text{..t,at:i+1,value:value,done:true};}
    let char=escape(s,i+1);
    if char=="" {return Text{..t,issue:"Invalid or unsupported JSON escape. Use literal UTF-8 for non-ASCII characters"};}
    let next=i+if r.byteAt(s,i+1)==117 {6} else {2};
    return Text{..t,at:next,start:next,value:string_concat(value,char)};
}
fn stringValue(s:String,at:u32)->Text {
    let start=Text{at:at+1,start:at+1,value:"",done:false,issue:""};
    return repeat_until(string_byte_len(s)+1,start,fn(t)=>t.done || t.issue!="",fn(i)=>fn(t)=>advance(s,t));
}
fn digits(s:String,start:u32)->u32 {
    return repeat_until(string_byte_len(s),start,fn(i)=>!digit(r.byteAt(s,i)),fn(k)=>fn(i)=>i+1);
}
fn numeric(s:String,at:u32)->u32 {
    let start=if r.byteAt(s,at)==45 {at+1} else {at};
    if !digit(r.byteAt(s,start)) {return at;}
    let integer=if r.byteAt(s,start)==48 {start+1} else {digits(s,start)};
    let fraction=r.byteAt(s,integer)==46;
    let end=if fraction {digits(s,integer+1)} else {integer};
    if fraction && end==integer+1 {return at;}
    if r.byteAt(s,end)!=101 && r.byteAt(s,end)!=69 {return end;}
    let sign=r.byteAt(s,end+1);
    let power=if sign==43 || sign==45 {end+2} else {end+1};
    return if digit(r.byteAt(s,power)) {digits(s,power)} else {at};
}
record Frame {shape:String,stage:String,key:String,value:j.Json,}
record Parser {at:u32,current:Frame,parents:List<Frame>,issue:String,}
fn fail(state:Parser,issue:String)->Parser {return Parser{..state,issue:issue};}
fn push(state:Parser,at:u32,value:j.Json)->Parser {
    let row=state.current;
    let next=if row.shape=="array" {j.array(a.items(row.value).concat([value]))} else {
        if row.shape=="object" {d.overlay(row.value,[d.member(row.key,value)])} else {value}};
    return Parser{..state,at:at,current:Frame{..row,stage:"complete",value:next}};
}
fn consume(state:Parser,s:String,c:u32)->Parser {
    let i=state.at;
    if c==123 || c==91 {
        let child=Frame{shape:if c==123 {"object"} else {"array"},stage:"start",key:"",value:if c==123 {j.object([])} else {j.array([])}};
        return Parser{..state,at:i+1,current:child,parents:state.parents.concat([state.current])};
    }
    if c==34 {
        let text=stringValue(s,i);
        if text.issue!="" {return fail(state,text.issue);}
        return push(state,text.at,j.text(text.value));
    }
    if c==110 && slice(s,i,i+4)=="null" {return push(state,i+4,j.null());}
    if c==116 && slice(s,i,i+4)=="true" {return push(state,i+4,j.boolean(true));}
    if c==102 && slice(s,i,i+5)=="false" {return push(state,i+5,j.boolean(false));}
    let end=numeric(s,i);
    if end==i {return fail(state,"Expected a JSON value");}
    return push(state,end,j.number(slice(s,i,end)));
}
fn close(state:Parser)->Parser {
    let index=length(state.parents)-1;
    let parent=state.parents.at_or(index,state.current);
    return push(Parser{..state,current:parent,parents:state.parents.take(index)},state.at+1,state.current.value);
}
fn step(state:Parser,s:String)->Parser {
    let row=state.current;
    let c=r.byteAt(s,state.at);
    let next=Parser{..state,at:state.at+1};
    if space(c) {return next;}
    let object=row.shape=="object";
    let array=row.shape=="array";
    if ((object && c==125) || (array && c==93)) && (row.stage=="start" || row.stage=="complete") {return close(state);}
    if row.stage=="complete" {
        if (!array && !object) || c!=44 {return fail(state,"Unexpected data after JSON value");}
        return Parser{..next,current:Frame{..row,stage:"more"}};
    }
    if row.stage=="colon" {
        if c!=58 {return fail(state,"Expected JSON member separator");}
        return Parser{..next,current:Frame{..row,stage:"value"}};
    }
    if object && row.stage!="value" {
        if c!=34 {return fail(state,"Expected a JSON member name");}
        let text=stringValue(s,state.at);
        if text.issue!="" {return fail(state,text.issue);}
        return Parser{..state,at:text.at,current:Frame{..row,key:text.value,stage:"colon"}};
    }
    return consume(state,s,c);
}
fn parse(s:String)->Result<j.Json,String> {
    let root=Frame{shape:"root",stage:"start",key:"",value:j.null()};
    let start=Parser{at:0,current:root,parents:[],issue:""};
    let n=string_byte_len(s);
    let result=repeat_until(n,start,fn(v)=>v.at>=n || v.issue!="",fn(i)=>fn(v)=>step(v,s));
    if result.issue!="" {return Err(result.issue);}
    if length(result.parents)>0 || result.current.stage!="complete" {return Err("Incomplete JSON document");}
    return Ok(result.current.value);
}
pub fn validateText(text:String)->Result<j.Json,String> {
    let spec=parse(text)?;
    return d.validateData(spec);
}
pub fn documentView(text:String)->d.View {
    return parse(text).fold(fn(spec)=>d.documentView(spec),fn(err)=>d.View{snapshot:j.null(),error:err});
}
pub fn open(text:String,limit:u32)->d.Editor {return d.document(documentView(text),limit);}

record Piece {prefix:String,value:j.Json,end:Bool,}
record Stream {output:String,pending:List<Piece>,}
fn quote(s:String)->String {return string_concat("\"",string_concat(d.quoted(s),"\""));}
fn piece(prefix:String,value:j.Json)->Piece {return Piece{prefix:prefix,value:value,end:false};}
fn named(row:j.Member,i:u32)->Piece {
    let key=string_concat(quote(row.key),":");
    return piece(if i==0 {key} else {string_concat(",",key)},row.value);
}
fn scalar(v:j.Json)->String {
    if a.string(v) {return quote(j.as_text(v).fold(fn(s)=>s,fn(e)=>""));}
    if v==j.null() {return "null";}
    if v==j.boolean(true) {return "true";}
    if v==j.boolean(false) {return "false";}
    let n=d.number(v);
    return if n==0f64 {"0"} else {d.token(n)};
}
fn emit(stream:Stream)->Stream {
    let row=stream.pending.at_or(0,piece("",j.null()));
    let output=string_concat(stream.output,row.prefix);
    let rest=stream.pending.drop(1);
    if row.end {return Stream{output:output,pending:rest};}
    let v=row.value;
    let obj=d.object(v);
    if !obj && !a.array(v) {return Stream{output:string_concat(output,scalar(v)),pending:rest};}
    let children=if obj {d.fields(v).map_indexed(fn(i)=>fn(field)=>named(field,i))} else {
        a.items(v).map_indexed(fn(i)=>fn(item)=>piece(if i==0 {""} else {","},item))};
    let end=Piece{prefix:if obj {"}"} else {"]"},value:j.null(),end:true};
    return Stream{output:string_concat(output,if obj {"{"} else {"["}),pending:children.concat([end]).concat(rest)};
}
pub fn serialize(editor:d.Editor)->Result<String,String> {
    let problem=d.validate(editor.current);
    if problem!="" {return Err(problem);}
    let stream=Stream{output:"",pending:[piece("",editor.current)]};
    let result=repeat_until(4294967295,stream,fn(v)=>length(v.pending)==0,fn(i)=>fn(v)=>emit(v));
    return Ok(result.output);
}
