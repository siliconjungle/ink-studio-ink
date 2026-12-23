module StudioSplatProvenance;
import "js_number.ink" as num;
import "rig.ink" as r;

pub fn valid(size:f64,trimmed:f64)->Bool {return trimmed>0f64&&size<=4096f64;}
pub fn baseFits(size:f64,count:f64)->Bool {return size>=count*16f64;}
pub fn finite(x:f64,y:f64,z:f64)->Bool {return is_finite(x)&&is_finite(y)&&is_finite(z);}
pub fn flags(mark:Bool,layer:Bool,part:Bool,shadow:Bool)->u32 {
    let markers:u32=if mark||layer||part {1} else {0};
    return markers+(if part {2} else {0})+(if shadow {4} else {0});
}
pub fn duplicate(seen:Bool,index:f64)->f64 {return if seen {-1f64} else {index};}
pub fn validSelection(indices:List<f64>,count:f64)->Bool {
    var seen:Map<u64,u32>=Map.empty();
    var ok:Bool=true;
    for index in indices {
        if !is_finite(index)||index<0f64||index>=count||floor(index)!=index {ok=false;}
        let k=if index==0f64 {0} else {f64_bits(index)};
        if seen.get_or(k,0)>0 {ok=false;}
        seen=seen.set(k,1);
    }
    return ok;
}
pub fn remap(indices:List<u32>,table:List<u32>)->List<u32> {
    return indices.map(fn(i)=>table.at_or(i,0));
}
pub fn terms(degree:f64)->f64 {return (degree+1f64)*(degree+1f64)-1f64;}
fn channel(rgb:u32)->f64 {return (f64_from_u32(rgb&255)/255f64-0.5f64)/0.28209479177387814f64;}
pub fn dc(color:f64)->r.Point {
    let rgb=num.uint32(color);
    return r.point(channel(rgb),channel(wrapping_shr(rgb,8)),channel(wrapping_shr(rgb,16)));
}
pub fn source(index:f64,count:f64)->Bool {return index>=0f64&&index<count&&index==floor(index);}
pub fn range(x:f64,a:f64,b:f64)->Bool {return is_finite(x)&&a<=x&&x<=b;}
pub fn contiguous(index:f64,start:f64,i:f64,first:f64)->Bool {return index==start+i-first;}
pub fn spanEnd(start:f64,end:f64,first:f64)->f64 {return start+end-first;}
record Dictionary { ids:List<u32>,first:List<u32>, }
record Entry {key:String,id:u32,}
fn step(h:u32,key:String,i:u32)->u32 {
    let ch=string_byte_at(key,i).fold(fn(n)=>n,fn(unit)=>0);
    return word_narrow_u64_to_u32(word_widen_u32_to_u64(h^ch)*16777619);
}
fn hash(key:String)->u32 {
    let initial:u32=2166136261;
    return repeat_until(string_byte_len(key),initial,fn(h)=>false,fn(i)=>fn(h)=>step(h,key,i));
}
pub fn dictionary(keys:List<String>)->Dictionary {
    var table:Map<u32,List<Entry>>=Map.empty();
    var ids:Buffer<u32>=Buffer.empty();
    var first:Buffer<u32>=Buffer.empty();
    var next:u32=1;
    var index:u32=0;
    for key in keys {
        let h=hash(key);
        let bucket=table.get_or(h,[]);
        var prior:u32=0;
        for item in bucket { if item.key==key {prior=item.id;} }
        if key!=""&&prior==0 {
            table=table.set(h,bucket.concat([Entry{key:key,id:next}]));
            prior=next;
            first=first.push(index);
            next=next+1;
        }
        ids=ids.push(prior);
        index=index+1;
    }
    return Dictionary{ids:ids.freeze(),first:first.freeze()};
}

// Host typed-array copies preserve all payload bits. Ink decides the order,
// contiguous spans and per-part table references used by those copies.
record Copy {first:u32,end:u32,dest:u32,}
pub fn gather(indices:List<u32>)->List<Copy> {
    var copies:Buffer<Copy>=Buffer.empty();
    var start:u32=0;
    var dest:u32=0;
    var i:u32=0;
    for index in indices {
        if i==dest {start=index;}
        if i+1==length(indices)||indices.at_or(i+1,0)!=index+1 {
            copies=copies.push(Copy{first:start,end:index+1,dest:dest});
            dest=i+1;
        }
        i=i+1;
    }
    return copies.freeze();
}
pub fn additions(count:u32,sources:List<f64>)->List<Copy> {
    var copies:Buffer<Copy>=Buffer.empty();
    var dest:u32=count;
    for value in sources {
        if value>=0f64 {
            let i=num.uint32(value);
            copies=copies.push(Copy{first:i,end:i+1,dest:dest});
        }
        dest=dest+1;
    }
    return copies.freeze();
}
pub fn spans(counts:List<u32>)->List<Copy> {
    var copies:Buffer<Copy>=Buffer.empty();
    var dest:u32=0;
    for count in counts {
        copies=copies.push(Copy{first:0,end:count,dest:dest});
        dest=dest+count;
    }
    return copies.freeze();
}
pub fn shift(indices:List<f64>,offset:f64)->List<f64> {
    return indices.map(fn(i)=>if num.truthy(i) {i+offset} else {i});
}
fn slot(table:List<u32>,id:f64)->f64 {
    if id<1f64||floor(id)!=id {return 0f64;}
    return f64_from_u32(table.at_or(num.uint32(id)-1,0));
}
record Slots {surface:f64,ramp:f64,pattern:f64,shadow:f64,}
fn remapRow(row:Slots,base:f64,ramps:List<u32>,patterns:List<u32>)->Slots {
    return Slots{surface:if num.truthy(row.surface) {row.surface+base} else {row.surface},
        ramp:if num.truthy(row.ramp) {slot(ramps,row.ramp)} else {row.ramp},
        pattern:if num.truthy(row.ramp) {slot(patterns,row.pattern)} else {row.pattern},
        shadow:if num.truthy(row.shadow) {slot(ramps,row.shadow)} else {row.shadow}};
}
pub fn bindings(rows:List<Slots>,base:f64,ramps:List<u32>,patterns:List<u32>)->List<Slots> {
    return rows.map(fn(row)=>remapRow(row,base,ramps,patterns));
}
pub fn retained(selection:List<u32>,indices:List<u32>)->List<u32> {
    var table:Map<u32,u32>=Map.empty();
    var i:u32=1;
    for id in selection {table=table.set(id,i);i=i+1;}
    var rows:Buffer<u32>=Buffer.empty();
    for id in indices {
        let slot=table.get_or(id,0);
        if slot!=0 {rows=rows.push(slot-1);}
    }
    return rows.freeze();
}
pub fn guard(kind:String,count:u32)->Bool {
    return count>0&&count<=128&&(kind=="card"||kind=="strand"||kind=="relief-normal"||kind=="relief-painted");
}
// Reuse the last existing slot for duplicates. Clones can refer to earlier
// additions, including rows whose own metadata was inherited.
record Extension {ids:List<u32>,added:List<u32>,}
pub fn extendSlots(keys:List<String>,existing:u32,sources:List<f64>,prior:List<u32>,count:u32)->Extension {
    let ids=dictionary(keys).ids;
    var table:Map<u32,u32>=Map.empty();
    var next:u32=existing+1;
    var added:Buffer<u32>=Buffer.empty();
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for id in ids {
        if i<existing {
            if id!=0 {table=table.set(id,i+1);}
        } else {
            let row=i-existing;
            let source=sources.at_or(row,-1f64);
            if source>=0f64 {
                let j=num.uint32(source);
                let slot=if j<count {prior.at_or(row,0)} else {out.at_or(j-count,0)};
                out=out.push(slot);
            } else {
                let old=table.get_or(id,0);
                if old==0&&id!=0 {
                    table=table.set(id,next);
                    added=added.push(row);
                    out=out.push(next);
                    next=next+1;
                } else {out=out.push(old);}
            }
        }
        i=i+1;
    }
    return Extension{ids:out.freeze(),added:added.freeze()};
}
pub fn offsetRows(rows:List<f64>,offset:f64)->List<f64> {
    return rows.map(fn(v)=>v+offset);
}
