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
