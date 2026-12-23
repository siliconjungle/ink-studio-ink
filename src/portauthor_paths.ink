module StudioAuthorPaths;
import "portauthor_tables.ink" as tables;
import "portauthor_records.ink" as records;

pub fn key(asset:String,revision:String)->String {return tables.assetKey(asset,revision);}
pub fn isRef(own:Bool,stringId:Bool,numericRevision:Bool)->Bool {
    return tables.isReference(own,stringId,numericRevision);
}
pub fn slots(names:List<String>)->Bool {
    var valid:Bool=true;
    for name in names {valid=valid && tables.kind(name);}
    return valid;
}
fn alphanumeric(c:u32)->Bool {
    return (c>=65 && c<=90) || (c>=97 && c<=122) || (c>=48 && c<=57);
}
fn assetId(chars:List<u32>)->Bool {
    if length(chars)>160 {return false;}
    var start:Bool=true;
    var valid:Bool=true;
    var nested:Bool=false;
    for c in chars {
        if c==47 {
            valid=valid && !start;
            start=true;
            nested=true;
        } else {
            valid=valid && (alphanumeric(c) || (!start && (c==95 || c==45 || c==46)));
            start=false;
        }
    }
    return valid && !start && nested;
}
fn digest(chars:List<u32>)->Bool {
    var valid:Bool=length(chars)==64;
    for c in chars {valid=valid && ((c>=48 && c<=57) || (c>=97 && c<=102));}
    return valid;
}
record Ref {asset:List<u32>,revision:f64,missing:Bool,sha:List<u32>,}
pub fn validRef(ref:Ref)->Bool {
    return assetId(ref.asset) && ref.revision>0f64 && ref.revision<=9007199254740991f64 &&
        floor(ref.revision)==ref.revision && (ref.missing || digest(ref.sha));
}
pub fn pathChars(chars:List<u32>,local:Bool)->Bool {
    let first=chars.at_or(0,0);
    var valid:Bool=length(chars)>0 && length(chars)<=4096 && first!=47 && first!=92;
    for c in chars {
        valid=valid && c>=32 && c!=60 && c!=62 && c!=58 && c!=34 && c!=124 && c!=63 && c!=42 && (!local || c!=92);
    }
    return valid;
}
record Entry {ref:Ref,kind:String,file:String,allowed:Bool,asset:u32,identity:u32,}
record Failure {code:u32,index:u32,}
// Interned identity and asset indices are dense but independent. Preserve
// first-error order, including the case of a duplicate with a changed kind.
pub fn compile(entries:List<Entry>,draft:Bool)->Failure {
    let n=length(entries);
    var seen:Buffer<Bool>=buffer_fill(n,false);
    var types:Buffer<String>=buffer_fill(n,"");
    var code:u32=0;
    var index:u32=0;
    var i:u32=0;
    for row in entries {
        if code==0 {
            let prior=types.at_or(row.asset,"");
            if !row.allowed || !validRef(row.ref) || (row.ref.missing && !draft) ||
                !tables.kind(row.kind) || !tables.format(row.kind,row.file) {code=1;}
            else {
                if seen.at_or(row.identity,false) {code=2;}
                else {if prior!="" && prior!=row.kind {code=3;}}
            }
            seen=seen.set(row.identity,true);
            types=types.set(row.asset,row.kind);
            index=i;
        }
        i=i+1;
    }
    return Failure{code:code,index:index};
}
pub fn bind(found:Bool,kind:String,check:Bool,expected:List<String>,same:Bool)->u32 {
    if !found {return 1;}
    var matches:Bool=!check;
    for name in expected {matches=matches || name==kind;}
    if !matches {return 2;}
    return if same {0} else {3};
}
record Routes {kinds:List<String>,paths:List<List<String>>,}
pub fn routes(category:String)->Routes {
    let rows=tables.routes(category);
    return Routes{kinds:rows.map_indexed(fn(i)=>fn(row)=>row.kind),paths:rows.map_indexed(fn(i)=>fn(row)=>row.path)};
}

// Return addresses, not the caller's string values. This preserves original
// path segments, including UTF-16 code units with no Unicode scalar value.
record Relative {outside:Bool,parts:List<u32>,}
pub fn relative(base:u32,steps:List<String>)->Relative {
    var stack:Buffer<u32>=buffer_fill(length(steps),0);
    var outside:Bool=false;
    var size:u32=0;
    var index:u32=0;
    for item in steps {
        if index>=base && item==".." {
            if size==0 {outside=true;} else {size=size-1;}
        } else {
            if index<base || (item!="" && item!=".") {
                stack=stack.set(size,index);
                size=size+1;
            }
        }
        index=index+1;
    }
    return Relative{outside:outside,parts:stack.freeze().take(size)};
}

record Pointer {valid:Bool,values:List<List<u32>>,}
pub fn pointer(chars:List<u32>)->Pointer {
    var valid:Bool=chars.at_or(0,0)==47;
    var escaped:Bool=false;
    var first:Bool=true;
    var segments:Buffer<List<u32>>=Buffer.empty();
    var current:Buffer<u32>=Buffer.empty();
    for c in chars {
        if first {first=false;}
        else {
            if escaped {
                valid=valid && (c==48 || c==49);
                current=current.push(if c==48 {126} else {47});
                escaped=false;
            } else {
                if c==47 {segments=segments.push(current.freeze()); current=Buffer.empty();}
                else {if c==126 {escaped=true;} else {current=current.push(c);}}
            }
        }
    }
    return Pointer{valid:valid && !escaped,values:segments.push(current.freeze()).freeze()};
}
pub fn validPath(parts:List<Bool>)->Bool {
    var ok:Bool=length(parts)>0 && length(parts)<=64;
    for valid in parts {ok=ok && valid;}
    return ok;
}
pub fn component(key:String)->Bool {return records.named(key);}
pub fn pathNumber(value:f64)->Bool {return floor(value)==value && value>=0f64 && value<=9007199254740991f64;}

// Replacement cels precede the two clip families. Only frames with an
// image map invoke the caller's transformation callback.
record ImageMap {track:u32,clip:u32,cel:u32,}
pub fn imageMaps(replacements:u32,tracks:List<List<List<Bool>>>)->List<ImageMap> {
    var out:Buffer<ImageMap>=Buffer.empty();
    var clip:u32=0;
    for unused in buffer_fill(replacements,false).freeze() {
        out=out.push(ImageMap{track:0,clip:clip,cel:0});
        clip=clip+1;
    }
    return appendTrack(appendTrack(out,1,tracks.at_or(0,[])),2,tracks.at_or(1,[])).freeze();
}
fn appendTrack(rows:Buffer<ImageMap>,track:u32,clips:List<List<Bool>>)->Buffer<ImageMap> {
    var out:Buffer<ImageMap>=rows;
    var clip:u32=0;
    for frames in clips {
        var cel:u32=0;
        for shown in frames {
            if shown {out=out.push(ImageMap{track:track,clip:clip,cel:cel});}
            cel=cel+1;
        }
        clip=clip+1;
    }
    return out;
}

// Story manifests use a stricter first character than world IDs. The
// remaining ASCII alphabet is identical, with a separate 100-byte limit.
pub fn storyKind(format:String)->String {
    if format=="ink-studio/story-pack" {return "story-pack";}
    return if format=="ink-studio/story-run" {"story-run"} else {""};
}
pub fn storyName(name:String)->Bool {
    let size=string_byte_len(name);
    if size==0 || size>100 || !records.safe(name) {return false;}
    var ok:Bool=true;
    for i in 0..100 {
        if i<size {
            let c=string_byte_at(name,i).fold(fn(x)=>x,fn(unit)=>0);
            ok=ok && ((c>=65 && c<=90) || (c>=97 && c<=122) ||
                (i>0 && ((c>=48 && c<=57) || c==95 || c==46 || c==45)));
        }
    }
    return ok;
}
fn storyField(key:String,pack:Bool)->Bool {
    if key=="format" || key=="version" || key=="id" || key=="revision" || key=="inputs" || key=="media" {return true;}
    if !pack {return key=="pack" || key=="events" || key=="recording";}
    return key=="documents" || key=="templates" || key=="assetRegistry" || key=="assets" || key=="assetPacks";
}
pub fn storyHeader(kind:String,fields:List<String>,version:f64,id:String,revision:f64)->Bool {
    var ok:Bool=kind!="" && version==1f64 && storyName(id) && records.validCounter(revision) && revision>0f64;
    for field in fields {ok=ok && storyField(field,kind=="story-pack");}
    return ok;
}
pub fn storyPath(size:u32,trimmed:Bool,json:Bool,extension:String)->Bool {
    return trimmed && size<=4096 && (!json || extension==".json");
}
pub fn storySection(names:List<String>)->Bool {
    if length(names)>256 {return false;}
    var ok:Bool=true;
    for name in names {ok=ok && storyName(name);}
    return ok;
}
pub fn storyFileCount(size:u32,assets:Bool)->Bool {
    return if assets {size<=128} else {size<=32};
}
pub fn storyFiles(size:u32,unique:u32,valid:List<Bool>)->Bool {
    var ok:Bool=size==unique;
    for file in valid {ok=ok && file;}
    return ok;
}
pub fn storySources(files:u32,templates:u32)->Bool {
    return files+templates>0 && templates<=32;
}
pub fn storyRegistry(assets:u32,present:Bool,valid:Bool,files:Bool)->Bool {
    return files && (if present {valid} else {assets==0});
}
pub fn storyRun(events:Bool,hasPack:Bool,pack:Bool,hasRecording:Bool,recording:Bool)->Bool {
    return events && (!hasPack || pack) && (!hasRecording || recording);
}
