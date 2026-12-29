module Studio.MediaGraphRecords;
import "std:json" as j;
import "std:binary64_decimal" as decimal;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as keys;
import "animation_events.ink" as text;
import "js_math.ink" as m;

// Graph record ports are persistent JSON. Missing keys are distinct from
// explicit nulls in defaulted settings and in caller-authored edit lists.
pub fn str(key:String,s:String)->j.Member {return d.member(key,j.text(s));}
fn token(value:f64)->String {
    if value>=0f64 && value<=4294967295f64 && floor(value)==value {
        return decimal.digits(word_widen_u32_to_u64(natural(value)));
    }
    return d.token(value);
}
pub fn number(value:f64)->j.Json {return j.number(token(value));}
pub fn num(key:String,value:f64)->j.Member {return d.member(key,number(value));}
pub fn whole(key:String,value:u32)->j.Member {return num(key,f64_from_u32(value));}
pub fn flag(key:String,value:Bool)->j.Member {return d.member(key,j.boolean(value));}
pub fn entries(key:String,values:List<j.Json>)->j.Member {return d.member(key,j.array(values));}
pub fn isArray(value:j.Json)->Bool {return j.elements(value).fold(fn(rows)=>true,fn(e)=>false);}
pub fn items(value:j.Json)->List<j.Json> {return j.elements(value).fold(fn(rows)=>rows,fn(e)=>[]);}
pub fn rows(value:j.Json,key:String)->List<j.Json> {return items(d.get(value,key));}
pub fn string(value:j.Json)->String {return j.as_text(value).fold(fn(s)=>s,fn(e)=>"");}
pub fn isString(value:j.Json)->Bool {return j.as_text(value).fold(fn(s)=>true,fn(e)=>false);}
pub fn boolean(value:j.Json)->Bool {return j.as_boolean(value).fold(fn(x)=>true,fn(u)=>false);}
pub fn field(row:j.Json,key:String,fallback:j.Json)->j.Json {
    return j.lookup(d.fields(row),key).fold(fn(v)=>v,fn(u)=>fallback);
}
pub fn read(row:j.Json,key:String,fallback:f64)->f64 {
    return j.lookup(d.fields(row),key).fold(fn(v)=>d.number(v),fn(u)=>fallback);
}
// Nullish defaults are opt-in. An explicitly null edit can clear a setting.
pub fn coalesce(row:j.Json,key:String,fallback:j.Json)->j.Json {
    let item=d.get(row,key);
    return if item==j.null() {fallback} else {item};
}
pub fn orNumber(row:j.Json,key:String,fallback:f64)->f64 {
    let item=d.get(row,key);
    return if item==j.null() {fallback} else {d.number(item)};
}
pub fn value(row:j.Json,key:String)->f64 {return d.number(d.get(row,key));}
pub fn key(row:j.Json)->String {return d.text(row,"id");}
pub fn inSet(s:String,names:List<String>)->Bool {return foldl(names,false,fn(x)=>fn(hit)=>hit || s==x);}
pub fn only(row:j.Json,names:List<String>)->Bool {
    return d.object(row) && foldl(d.fields(row),true,fn(pair)=>fn(ok)=>ok && inSet(pair.key,names));
}
pub fn keep(row:j.Json,names:List<String>)->List<j.Member> {
    return d.fields(row).filter(fn(pair)=>inSet(pair.key,names));
}
pub fn omit(row:j.Json,names:List<String>)->j.Json {
    return j.object(d.fields(row).filter(fn(pair)=>!inSet(pair.key,names)));
}
pub fn range(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x) && x>=lo && x<=hi;}
pub fn integer(x:f64,lo:f64,hi:f64)->Bool {return range(x,lo,hi) && floor(x)==x;}
pub fn natural(x:f64)->u32 {return u32_from_f64(x).fold(fn(n)=>n,fn(e)=>0);}
pub fn index(row:j.Json,key:String)->u32 {return natural(value(row,key));}
pub fn alpha(c:u32)->Bool {return (c>=65 && c<=90) || (c>=97 && c<=122);}
pub fn digit(c:u32)->Bool {return c>=48 && c<=57;}
pub fn id(name:String)->Bool {
    let n=string_byte_len(name);
    if n==0 || n>48 || !keys.safe(name) || !alpha(text.byte(name,0)) {return false;}
    var ok:Bool=true;
    var i:u32=1;
    while i<n && ok limit 47 {
        let c=text.byte(name,i);
        ok=alpha(c) || digit(c) || c==95 || c==45;
        i=i+1;
    }
    return ok;
}
pub fn hash(name:String)->Bool {
    if string_byte_len(name)!=64 {return false;}
    var ok:Bool=true;
    for i in 0..64 {
        let c=text.byte(name,i);
        ok=ok && (digit(c) || (c>=97 && c<=102));
    }
    return ok;
}
pub fn units(s:String)->u32 {
    return repeat_until(string_byte_len(s),0,fn(n)=>false,fn(i)=>fn(n)=>n+text.units(text.byte(s,i)));
}
pub fn label(s:String,limit:u32)->Bool {
    return string_byte_len(s)<=3*limit && text.nonblank(s) && units(s)<=limit;
}
pub fn clean(s:String,limit:u32)->Bool {
    return label(s,limit) && repeat_until(string_byte_len(s),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>text.byte(s,i)>=32);
}
pub fn optionalText(row:j.Json,key:String,limit:u32)->Bool {
    return !d.has(row,key) || label(d.text(row,key),limit);
}
// ASCII identifiers used by graph ports sort in byte order.
pub fn order(names:List<String>)->List<u32> {
    let encoded=names.map(fn(s)=>buffer_fill(string_byte_len(s),0).freeze().map_indexed(fn(i)=>fn(z)=>text.byte(s,i)));
    return keys.orderedKeys(encoded);
}
pub fn distinct(names:List<String>)->Bool {
    var seen:Bool=false;
    var previous:String="";
    var ok:Bool=true;
    for slot in order(names) {
        let s=names.at_or(slot,"");
        ok=ok && (!seen || previous!=s);
        previous=s;
        seen=true;
    }
    return ok;
}
fn quotedByte(c:u32)->u32 {
    if c==34 || c==92 || (c>=8 && c<=13 && c!=11) {return 2;}
    return if c<32 {6} else {text.units(c)};
}
fn quotedShort(s:String)->f64 {
    let n:u32=repeat_until(string_byte_len(s),2,fn(size)=>false,fn(i)=>fn(size)=>size+quotedByte(text.byte(s,i)));
    return f64_from_u32(n);
}
// Byte access in the portable interpreter is charged against the complete
// input string. Split long text at UTF-8 boundaries before counting escapes.
fn part(s:String,start:u32,end:u32)->String {
    return string_slice(s,start,end).fold(fn(value)=>value,fn(e)=>"");
}
record Piece {value:String,copies:f64,}
fn split(piece:Piece)->List<Piece> {
    let s=piece.value;
    let n=string_byte_len(s);
    if n<=64 {return [piece];}
    var cut:u32=quot_or(n,2,0);
    for i in 0..3 {
        let b=text.byte(s,cut);
        if b>=128 && b<192 {cut=cut-1;}
    }
    let left=part(s,0,cut);
    let right=part(s,cut,n);
    if left==right {return [Piece{value:left,copies:piece.copies*2f64}];}
    return [Piece{..piece,value:left},Piece{..piece,value:right}];
}
fn bisect(chunks:List<Piece>)->List<Piece> {
    var out:Buffer<Piece>=Buffer.empty();
    for s in chunks {
        for piece in split(s) {out=out.push(piece);}
    }
    return out.freeze();
}
fn quoted(s:String)->f64 {
    if string_byte_len(s)<=64 {return quotedShort(s);}
    let input=Piece{value:s,copies:1f64};
    let chunks=repeat_until(32,[input],fn(xs)=>foldl(xs,true,fn(x)=>fn(ok)=>ok && string_byte_len(x.value)<=64),fn(i)=>fn(xs)=>bisect(xs));
    return foldl(chunks,2f64,fn(x)=>fn(acc)=>acc+(quotedShort(x.value)-2f64)*x.copies);
}
record Size {pending:List<j.Json>,count:f64,}
fn measure(s:Size)->Size {
    let v=s.pending.at_or(0,j.null());
    let rest=s.pending.drop(1);
    if d.object(v) || isArray(v) {
        let pairs=d.fields(v);
        let values=items(v);
        let named=foldl(pairs,0f64,fn(p)=>fn(sum)=>sum+quoted(p.key)+1f64);
        let children=pairs.map(fn(p)=>p.value).concat(values);
        let commas=m.max(0f64,f64_from_u32(length(children))-1f64);
        return Size{pending:children.concat(rest),count:s.count+2f64+named+commas};
    }
    if isString(v) {return Size{pending:rest,count:s.count+quoted(string(v))};}
    if is_finite(d.number(v)) {return Size{pending:rest,count:s.count+f64_from_u32(string_byte_len(token(d.number(v))))};}
    return Size{pending:rest,count:s.count+choose(v==j.boolean(false),5f64,4f64)};
}
// JSON size checks count escaped UTF-16 code units. Walk iteratively so
// nested provenance and input payloads do not depend on call depth.
pub fn jsonSize(value:j.Json)->f64 {
    let first=Size{pending:[value],count:0f64};
    return repeat_until(4294967295,first,fn(s)=>length(s.pending)==0,fn(i)=>fn(s)=>measure(s)).count;
}

// Assign equal names the same nonzero slot, even when the caller deletes
// and re-adds an ID. The slot is internal and never defines event order.
pub fn slots(names:List<String>)->List<u32> {
    var n:u32=0;
    var last:String="";
    var out:Buffer<u32>=buffer_fill(length(names),0);
    for i in order(names) {
        let name=names.at_or(i,"");
        if n==0 || name!=last {n=n+1;}
        out=out.set(i,n);
        last=name;
    }
    return out.freeze();
}
