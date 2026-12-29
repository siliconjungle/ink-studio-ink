module Studio.MediaGraphConditions;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as keys;
import "portauthor_prefab_review.ink" as paths;
import "portauthor_packs.ink" as records;
import "animation_events.ink" as text;
import "media_graph_records.ink" as v;

// Foley conditions distinguish an absent key from an explicit null, and
// can address arrays, objects or individual UTF-16 units via JSON Pointer.
record Value {present:Bool,item:j.Json,half:Bool,}
fn missing()->Value {return Value{present:false,item:j.null(),half:false};}
fn found(x:j.Json)->Value {return Value{present:true,item:x,half:false};}
record Cursor {count:u32,unit:Value,}
fn letter(s:String,index:u32,i:u32,c:Cursor)->Cursor {
    let byte=keys.byteAt(s,i);
    let count=text.units(byte);
    if count==0 {return c;}
    if c.count+count<=index {return Cursor{..c,count:c.count+count};}
    // A single surrogate is observable via exists and length, but cannot
    // equal a well-formed scalar in a portable Ink string.
    if count==2 {return Cursor{..c,unit:Value{present:true,item:j.null(),half:true}};}
    let width:u32=if byte<128 {1} else {if byte<224 {2} else {3}};
    let piece=string_slice(s,i,i+width).fold(fn(x)=>x,fn(e)=>"");
    return Cursor{..c,unit:found(j.text(piece))};
}
fn property(value:Value,key:String)->Value {
    if !value.present {return value;}
    if value.half {
        if key=="length" {return found(j.number("1"));}
        return if key=="0" {value} else {missing()};
    }
    let x=value.item;
    if d.object(x) {return if d.has(x,key) {found(d.get(x,key))} else {missing()};}
    if !v.isArray(x) && !v.isString(x) {return missing();}
    if key=="length" {
        let n=if v.isArray(x) {length(v.items(x))} else {v.units(v.string(x))};
        return found(v.number(f64_from_u32(n)));
    }
    let raw=f64_from_decimal(key).fold(fn(n)=>n,fn(e)=>-1f64);
    if !v.integer(raw,0f64,4294967294f64) || d.token(raw)!=key {return missing();}
    let index=v.natural(raw);
    if v.isArray(x) {
        let rows=v.items(x);
        return if index<length(rows) {found(rows.at_or(index,j.null()))} else {missing()};
    }
    let s=v.string(x);
    let start=Cursor{count:0,unit:missing()};
    return repeat_until(string_byte_len(s),start,fn(c)=>c.unit.present,fn(i)=>fn(c)=>letter(s,index,i,c)).unit;
}
fn read(rule:j.Json,event:j.Json)->Result<Value,String> {
    if !d.has(rule,"path") {return Ok(found(event));}
    let path=paths.selector(d.get(rule,"path"))?;
    return Ok(foldl(path,found(event),fn(key)=>fn(value)=>property(value,if v.isString(key) {v.string(key)} else {d.token(d.number(key))})));
}
fn test(rule:j.Json,event:j.Json)->Result<Bool,String> {
    if !v.only(rule,["path","op","value"]) {return Err("Unknown condition property");}
    let actual=read(rule,event)?;
    let op=v.string(v.coalesce(rule,"op",j.text("eq")));
    let expected=d.get(rule,"value");
    if op=="exists" {return Ok(actual.present);}
    if op=="eq" || op=="ne" {
        let same=actual.present==d.has(rule,"value") && !actual.half && records.equal(actual.item,expected);
        return Ok(if op=="eq" {same} else {!same});
    }
    if op=="in" {
        return Ok(actual.present && !actual.half && foldl(v.items(expected),false,fn(x)=>fn(ok)=>ok || records.equal(actual.item,x)));
    }
    let a=d.number(actual.item);
    let b=d.number(expected);
    let numeric=is_finite(a) && is_finite(b);
    if op=="lt" {return Ok(numeric && a<b);}
    if op=="lte" {return Ok(numeric && a<=b);}
    if op=="gt" {return Ok(numeric && a>b);}
    if op=="gte" {return Ok(numeric && a>=b);}
    return Err(string_concat("Unknown condition operator ",op));
}
// Evaluate every child before combining all/any. A successful first branch
// cannot hide an invalid condition in a later branch.
record Work {op:String,rule:j.Json,count:u32,}
record Scan {pending:List<Work>,values:List<Bool>,error:String,}
fn request(rule:j.Json)->Work {return Work{op:"",rule:rule,count:0};}
fn result(s:Scan,ok:Bool,count:u32)->Scan {
    return Scan{pending:s.pending.drop(1),values:[ok].concat(s.values.drop(count)),error:""};
}
fn next(s:Scan,event:j.Json)->Scan {
    let row=s.pending.at_or(0,request(j.null()));
    if row.op=="not" {return result(s,!s.values.at_or(0,false),1);}
    if row.op!="" {
        let initial=row.op=="all";
        let pass=foldl(s.values.take(row.count),initial,fn(x)=>fn(ok)=>if initial {ok && x} else {ok || x});
        return result(s,pass,row.count);
    }
    let rule=row.rule;
    if !d.object(rule) {return Scan{..s,error:"Expected a condition"};}
    if d.has(rule,"all") || d.has(rule,"any") {
        let list=v.coalesce(rule,"all",d.get(rule,"any"));
        let items=v.items(list);
        if !v.isArray(list) || length(items)>128 {return Scan{..s,error:"Invalid logical condition"};}
        let combine=Work{op:if d.has(rule,"all") {"all"} else {"any"},rule:j.null(),count:length(items)};
        let work=items.map(fn(x)=>request(x)).concat([combine]).concat(s.pending.drop(1));
        return Scan{..s,pending:work};
    }
    if d.has(rule,"not") {
        let work=[request(d.get(rule,"not")),Work{..row,op:"not",rule:j.null()}];
        return Scan{..s,pending:work.concat(s.pending.drop(1))};
    }
    return test(rule,event).fold(fn(x)=>result(s,x,0),fn(e)=>Scan{..s,error:e});
}
pub fn condition(on:j.Json,event:j.Json)->Result<Bool,String> {
    if !d.has(on,"where") {return Ok(true);}
    let start=Scan{pending:[request(d.get(on,"where"))],values:[],error:""};
    let done=repeat_until(4294967295,start,fn(s)=>s.error!="" || length(s.pending)==0,fn(i)=>fn(s)=>next(s,event));
    if done.error!="" {return Err(done.error);}
    return Ok(done.values.at_or(0,false));
}
