module StudioAuthorCache;
import "portauthor_tables.ink" as schema;

pub fn channels()->List<String> {return schema.cacheChannels();}
pub fn globals()->List<String> {return schema.cacheGlobals();}
pub fn packedChannels(present:List<Bool>)->List<String> {
    let keys=channels();
    var index:u32=0;
    var result:Buffer<String>=Buffer.empty();
    for included in present {
        if included {result=result.push(keys.at_or(index,""));}
        index=index+1;
    }
    return result.freeze();
}
pub fn packed(count:f64,size:u32,data:Bool,moving:Bool,back:Bool)->Bool {
    return count>=0f64 && count<=9007199254740991f64 && floor(count)==count &&
        data && moving && back && f64_from_u32(size)==count*16f64;
}
pub fn comparable(wasPacked:Bool,sameCount:Bool,anim:Bool,corrected:Bool)->Bool {
    return wasPacked && sameCount && !anim && !corrected;
}
// Treat floats as words, including negative zero and individual NaN payloads.
// The adapter chunks on whole texture rows to bound temporary allocations.
pub fn changed(before:List<u32>,after:List<u32>,stride:u32,base:u32)->List<u32> {
    var rows:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    var col:u32=0;
    var row:u32=base;
    var found:Bool=false;
    for word in after {
        if !found && word!=before.at_or(i,0) {rows=rows.push(row); found=true;}
        i=i+1;
        col=col+1;
        if col==stride {col=0; row=row+1; found=false;}
    }
    return rows.freeze();
}

pub fn limit(value:f64)->Bool {return value>=0f64 && floor(value)==value && value<=9007199254740991f64;}
pub fn leafSize(string:Bool,view:Bool,size:f64)->f64 {
    return if string {size*2f64} else {if view {size+48f64} else {8f64}};
}
record Field {units:f64,bytes:f64,}
pub fn containerSize(entries:List<Field>)->f64 {
    var size:f64=32f64;
    for entry in entries {size=size+entry.units*2f64+16f64+entry.bytes;}
    return size;
}
record Admission {accept:Bool,size:f64,evict:u32,bytes:f64,}
pub fn admit(maxBytes:f64,bytes:f64,keyLength:f64,payload:f64,prior:f64,oldest:List<f64>)->Admission {
    let size=keyLength*2f64+payload;
    if size>maxBytes {return Admission{accept:false,size:size,evict:0,bytes:bytes};}
    var remaining:f64=bytes-prior;
    var evict:u32=0;
    for entry in oldest {
        if remaining+size>maxBytes {remaining=remaining-entry;evict=evict+1;}
    }
    return Admission{accept:true,size:size,evict:evict,bytes:remaining+size};
}
record Counters {hits:f64,misses:f64,stored:f64,}
pub fn event(c:Counters,read:Bool,success:Bool)->Counters {
    return Counters{hits:if read && success {c.hits+1f64} else {c.hits},
        misses:if read && !success {c.misses+1f64} else {c.misses},
        stored:if !read && success {c.stored+1f64} else {c.stored}};
}

// The host quotes JavaScript scalars, including lone surrogates. Ink owns
// tag choice, object key framing, comma placement and container nesting.
record Token {kind:String,key:String,value:String,first:Bool,}
fn concatenate(a:String,b:String)->String {return string_concat(a,b);}
fn tagged(kind:String,value:String)->String {
    let prefix=concatenate("[\"",kind);
    if value=="" {return concatenate(prefix,"\"]");}
    return concatenate(concatenate(prefix,"\","),concatenate(value,"]"));
}
fn encode(t:Token)->String {
    if t.kind=="close" {return "]]";}
    if t.kind=="pair" {return "]";}
    if t.kind=="array" {return "[\"array\",[";}
    if t.kind=="object" {return "[\"object\",[";}
    if t.kind=="hole" {return "null";}
    return tagged(t.kind,t.value);
}
pub fn signature(tokens:List<Token>)->List<String> {
    var output:Buffer<String>=Buffer.empty();
    output=output.push("[1,");
    for t in tokens {
        if !t.first {output=output.push(",");}
        if t.key!="" {output=output.push(concatenate(concatenate("[",t.key),","));}
        output=output.push(encode(t));
    }
    return output.push("]").freeze();
}
pub fn include(name:String)->Bool {
    return name!="camera" && name!="name" && name!="blurb" && name!="surfaceDecals";
}
