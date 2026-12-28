module Studio.RenderFieldQuery;

import "std:json" as json;
import "std:binary64_decimal" as decimal;
import "pixel_values.ink" as values;
import "render_shadow_art.ink" as art;
import "rig.ink" as r;

// Shared by splat-effects.js queried() and look-inputs.js readQuery().
// Keep an absent target distinct from a point at the origin. Arguments
// and successful values are authored data, not executable look code.
enum Target {Unset,Point(r.Point),Selector(json.Json),}
record Address {field:String,target:Target,args:Option<json.Json>,}
record Reply {status:String,value:json.Json,}
record Query {field:String,path:List<String>,args:Option<json.Json>,fallback:Option<f64>,}

pub fn unavailable()->Reply {return Reply{status:"unavailable",value:json.null()};}
pub fn ok(raw:json.Json)->Reply {return Reply{status:"ok",value:raw};}
pub fn scalar(n:f64)->json.Json {
    return decimal.finite(n).fold(fn(text)=>json.number(text),fn(unit)=>json.null());
}
pub fn field(name:String)->Query {
    return Query{field:name,path:[],args:None,fallback:None};
}
fn content(s:String,i:u32)->Bool {
    let b=art.byte(s,i);
    return (b<128 || b>=192) && !art.blank(s,i,b);
}
fn named(s:String)->Bool {
    return repeat_until(string_byte_len(s),false,fn(yes)=>yes,fn(i)=>fn(yes)=>content(s,i));
}
fn object(raw:json.Json)->Bool {
    return json.members(raw).fold(fn(items)=>true,fn(issue)=>false);
}
fn arguments(args:Option<json.Json>)->Bool {
    return args.fold(fn(raw)=>object(raw),fn(unit)=>true);
}
// Native paths are already property names. As in Object.hasOwn, an
// integer index and its canonical decimal name address the same key.
fn pathOk(path:List<String>,driver:Bool)->Bool {
    let limitKeys:u32=choose(driver,32,64);
    return length(path)<=limitKeys && foldl(path,true,fn(s)=>fn(valid)=>
        valid && (if driver {named(s)} else {s!=""}));
}
pub fn valid(q:Query)->Bool {
    return named(q.field) && arguments(q.args) && pathOk(q.path,false) &&
        q.fallback.fold(fn(v)=>is_finite(v),fn(unit)=>true);
}
fn subscript(s:String)->Option<u32> {
    let n=string_byte_len(s);
    if n==0 || n>10 || (n>1 && art.byte(s,0)==48) {return None;}
    var x:f64=0f64;
    var digits:Bool=true;
    for i in 0..10 {
        if i<n {
            let d=art.byte(s,i);
            digits=digits && d>=48 && d<=57;
            x=10f64*x+f64_from_u32(d)-48f64;
        }
    }
    return if digits {u32_from_f64(x)} else {None};
}
fn item(rows:List<json.Json>,i:u32)->Option<json.Json> {
    if i>=length(rows) {return None;}
    return Some(rows.at_or(i,json.null()));
}
fn listKey(rows:List<json.Json>,s:String)->Option<json.Json> {
    if s=="length" {return Some(scalar(f64_from_u32(length(rows))));}
    return subscript(s).fold(fn(i)=>item(rows,i),fn(unit)=>None);
}
fn units(s:String,i:u32)->u32 {
    let b=art.byte(s,i);
    return choose(b<128 || b>=192,choose(b>=240,2,1),0);
}
record Cursor {count:u32,byte:u32,}
fn textKey(s:String,key:String)->Option<json.Json> {
    let n=string_byte_len(s);
    if key=="length" {
        let count:u32=repeat_until(n,0,fn(at)=>false,fn(i)=>fn(at)=>at+units(s,i));
        return Some(scalar(f64_from_u32(count)));
    }
    let id=subscript(key).fold(fn(i)=>i,fn(unit)=>n);
    if id>=n {return None;}
    let start=Cursor{count:0,byte:0};
    let pos=repeat_until(n,start,fn(at)=>at.count>id,
        fn(i)=>fn(at)=>Cursor{count:at.count+units(s,i),byte:i});
    if pos.count<=id {return None;}
    // JSON text in Ink is scalar-valued. A single unpaired surrogate
    // from a two-unit character is not a representable text result.
    let first=art.byte(s,pos.byte);
    if first>=240 {return None;}
    let width:u32=choose(first<128,1,choose(first<224,2,3));
    return string_slice(s,pos.byte,pos.byte+width).fold(fn(v)=>Some(json.text(v)),fn(unit)=>None);
}
fn property(raw:json.Json,s:String)->Option<json.Json> {
    return json.members(raw).fold(fn(fields)=>json.lookup(fields,s),fn(issue)=>
        json.elements(raw).fold(fn(rows)=>listKey(rows,s),fn(e)=>
            json.as_text(raw).fold(fn(str)=>textKey(str,s),fn(err)=>None)));
}
pub fn read(reply:Reply,path:List<String>)->Option<json.Json> {
    if reply.status!="ok" {return None;}
    let root:Option<json.Json>=Some(reply.value);
    return foldl(path,root,fn(s)=>fn(prev)=>prev.fold(fn(raw)=>property(raw,s),fn(unit)=>None));
}
pub fn sample(q:Query,p:r.Point,probe:fn(Address)->Reply)->Option<f64> {
    let address=Address{field:q.field,target:Target.Point(p),args:q.args};
    return answer(q,probe(address));
}
pub fn answer(q:Query,reply:Reply)->Option<f64> {
    let x=read(reply,q.path).fold(fn(raw)=>values.number(raw),fn(unit)=>values.missing_number());
    if is_finite(x) {return Some(x);}
    return q.fallback;
}
