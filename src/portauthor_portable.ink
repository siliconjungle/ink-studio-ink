module StudioAuthorPortable;
import "std:json" as j;
import "portauthor_paths.ink" as p;
import "portauthor_references.ink" as refs;
import "portauthor_records.ink" as r;
import "portauthor_selection.ink" as trim;
import "portauthor_document.ink" as d;

record Split {start:u32,parts:Buffer<String>,}
fn step(text:String,relative:Bool,i:u32,s:Split)->Split {
    let c=r.byteAt(text,i);
    if c!=47 && (!relative || c!=92) {return s;}
    let piece=string_slice(text,s.start,i).fold(fn(v)=>v,fn(e)=>"");
    return Split{start:i+1,parts:s.parts.push(piece)};
}
fn split(text:String,relative:Bool)->List<String> {
    let n=string_byte_len(text);
    let initial=Split{start:0,parts:Buffer.empty()};
    let s=repeat_until(n,initial,fn(state)=>false,fn(i)=>fn(state)=>step(text,relative,i,state));
    // Owners are canonical paths. Discard only their final filename.
    if !relative {return s.parts.freeze();}
    return s.parts.push(string_slice(text,s.start,n).fold(fn(v)=>v,fn(e)=>"")).freeze();
}
fn valid(text:String)->Bool {
    let n=string_byte_len(text);
    if n==0 || n>12288 {return false;}
    let b=repeat_until(n,trim.Bounds{first:0,end:0,units:0},fn(q)=>q.units>4096,fn(i)=>fn(q)=>trim.scan(text,i,q));
    return b.end>0 && b.units<=4096 && p.pathChars(refs.bytes(text).filter(fn(c)=>c<128 || c>=192),false);
}
pub fn resolvePath(owner:String,ref:String)->Result<String,String> {
    if !valid(ref) {return Err(string_concat("Project references need local relative paths: ",ref));}
    let base=split(owner,false);
    let steps=base.concat(split(ref,true));
    let path=p.relative(length(base),steps);
    if path.outside {return Err(string_concat("Project reference leaves the root: ",ref));}
    if length(path.parts)==0 {return Err("Expected a project filename");}
    var out:String="";
    var sep:String="";
    for i in path.parts {
        out=string_concat(out,string_concat(sep,steps.at_or(i,"")));
        sep="/";
    }
    return Ok(out);
}

// Visit only real image tables. Timed holds without an image do not
// consume a replacement, even in the middle of a clip.
record Atlas {tables:List<j.Json>,data:j.Json,}
fn clip(row:j.Json,maps:List<j.Json>,start:u32)->Atlas {
    var i:u32=start;
    var tables:Buffer<j.Json>=Buffer.empty();
    var frames:Buffer<j.Json>=Buffer.empty();
    for frame in refs.items(d.get(row,"frames")) {
        if d.object(d.get(frame,"images")) {
            tables=tables.push(d.get(frame,"images"));
            frames=frames.push(d.overlay(frame,[d.member("images",maps.at_or(i,j.null()))]));
            i=i+1;
        } else {frames=frames.push(frame);}
    }
    return Atlas{tables:tables.freeze(),data:d.overlay(row,[d.member("frames",j.array(frames.freeze()))])};
}
fn walk(atlas:j.Json,maps:List<j.Json>)->Atlas {
    let metadata=d.get(atlas,"metadata");
    let cels=d.get(metadata,"cels");
    var tables:Buffer<j.Json>=Buffer.empty();
    var edits:Buffer<j.Member>=Buffer.empty();
    var i:u32=0;
    for key in ["replacements","transitions","silhouettes"] {
        let data=d.get(cels,key);
        if refs.array(data) {
            var values:Buffer<j.Json>=Buffer.empty();
            for row in refs.items(data) {
                if key=="replacements" {
                    tables=tables.push(d.get(row,"images"));
                    let rest=d.fields(row).filter(fn(pair)=>pair.key!="images");
                    values=values.push(j.object(rest.concat([d.member("images",maps.at_or(i,j.null()))])));
                    i=i+1;
                } else {
                    let processed=clip(row,maps,i);
                    values=values.push(processed.data);
                    for table in processed.tables {tables=tables.push(table);}
                    i=i+length(processed.tables);
                }
            }
            edits=edits.push(d.member(key,j.array(values.freeze())));
        }
    }
    let next=if d.object(cels) {d.overlay(metadata,[d.member("cels",d.overlay(cels,edits.freeze()))])} else {metadata};
    let result=j.object([d.member("metadata",next),d.member("images",maps.at_or(i,j.null()))]);
    return Atlas{tables:tables.push(d.get(atlas,"images")).freeze(),data:result};
}
pub fn mapAtlasImages(atlas:j.Json,transform:fn(j.Json)->j.Json)->j.Json {
    var maps:Buffer<j.Json>=Buffer.empty();
    for table in walk(atlas,[]).tables {
        var next:Buffer<j.Member>=Buffer.empty();
        for pair in d.fields(table) {next=next.push(d.member(pair.key,transform(pair.value)));}
        maps=maps.push(j.object(next.freeze()));
    }
    return walk(atlas,maps.freeze()).data;
}
