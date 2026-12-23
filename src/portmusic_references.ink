module StudioMusicReferences;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "portmusic_measurements.ink" as raised;

// ECMAScript WhiteSpace and LineTerminator, indexed in UTF-16 code units.
fn space(c:u32)->Bool {
    return (c>=9 && c<=13) || c==32 || c==160 || c==5760 || (c>=8192 && c<=8202) ||
        c==8232 || c==8233 || c==8239 || c==8287 || c==12288 || c==65279;
}
record Bounds {first:u32,end:u32,}
pub fn trim(units:List<u32>)->Bounds {
    let n=length(units);
    let zero:u32=0;
    let first=repeat_until(n,zero,fn(i)=>!space(units.at_or(i,0)),fn(k)=>fn(i)=>i+1);
    let end=repeat_until(n-first,n,fn(i)=>!space(units.at_or(i-1,0)),fn(k)=>fn(i)=>i-1);
    return Bounds{first:first,end:end};
}
fn has(values:List<String>,key:String)->Bool {
    var found:Bool=false;
    for value in values {found=found || value==key;}
    return found;
}
pub fn distinct(values:List<String>)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for label in values {
        var j:u32=0;
        for other in values {if j<i && label==other {ok=false;} j=j+1;}
        i=i+1;
    }
    return ok;
}
// The Studio PCM identifier folds both little-endian halves of every
// binary64 sample. Process bounded chunks without resetting the accumulator.
fn quantize(x:f64)->f64 {
    let code=math.min(8388607f64,number.round(x*8388608f64));
    return if number.truthy(code) {code} else {0f64};
}
fn update(h:u32,x:f64)->u32 {
    let bits=f64_bits(x);
    let lo=word_narrow_u64_to_u32(bits);
    let hi=word_narrow_u64_to_u32(wrapping_shr(bits,32));
    return (((h^lo)*16777619)^hi)*16777619;
}
pub fn fingerprint(values:List<f64>,initial:u32,excerpt:Bool)->u32 {
    return foldl(values,initial,fn(x)=>fn(h)=>update(h,if excerpt {quantize(x)} else {x}));
}
pub fn normalized(values:List<f64>)->Bool {
    var ok:Bool=true;
    for x in values {ok=ok && x>=-1f64 && x<=1f64;}
    return ok;
}
record Range {firstSample:f64,endSample:f64,start:f64,end:f64,sampleRate:f64,channels:f64,}
pub fn range(first:f64,end:f64,rate:f64,channels:f64)->Range {
    let s=raised.seconds(first,end,rate);
    return Range{firstSample:first,endSample:end,start:s.start,end:s.end,sampleRate:rate,channels:channels};
}
pub fn indices(first:f64,end:f64,channels:f64)->raised.Shape_indices_0 {return raised.indices(first,end,channels);}
pub fn frames(length:f64,channels:f64)->f64 {return length/channels;}
pub fn short(first:f64,end:f64,rate:f64)->Bool {return (end-first)/rate<=30f64;}

record Document {kind:String,tags:List<String>,labels:List<String>,title:List<String>,note:List<String>,}
record Query {kind:String,words:List<String>,required:List<String>,}
fn relevance(doc:Document,q:Query)->u32 {
    if q.kind!="" && doc.kind!=q.kind {return 0;}
    var include:Bool=true;
    for label in q.required {include=include && has(doc.tags,label);}
    if !include {return 0;}
    // Reserve zero for a miss, including queries with no search words.
    var score:u32=1;
    for word in q.words {
        if has(doc.labels,word) {score=score+3;}
        else {
            if has(doc.title,word) {score=score+2;}
            else {if has(doc.note,word) {score=score+1;} else {include=false;}}
        }
    }
    return if include {score} else {0};
}
record Hit {index:u32,score:u32,}
pub fn search(docs:List<Document>,query:Query,limit:u32)->List<Hit> {
    // The host supplies locale-ordered IDs. Ascending packed keys perform
    // descending relevance ordering, preserving ID order for equal scores.
    // Unicode compatibility normalization can expand a single code unit into several words.
    let ceiling:u32=1+3*length(query.words);
    let ranked=docs.map_indexed(fn(i)=>fn(doc)=>(ceiling-relevance(doc,query))*512+i).sort();
    var out:Buffer<Hit>=Buffer.empty();
    var count:u32=0;
    for key in ranked {
        let score=ceiling-quot_or(key,512,0);
        if score>0 && count<limit {
            out=out.push(Hit{index:rem_or(key,512,0),score:score-1});
            count=count+1;
        }
    }
    return out.freeze();
}
