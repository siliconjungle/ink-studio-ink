module StudioWorldProcessor;
import "portagents_contract.ink" as c;
import "js_number.ink" as n;
import "js_math.ink" as m;

pub fn identifier(name:String)->Bool {return c.identifier(name,false);}
pub fn integer(value:f64,lo:f64,hi:f64)->Bool {return c.integer(value,lo,hi);}
pub fn limits(samples:f64,work:f64,bytes:f64,maxBlock:f64,deadline:f64)->Bool {
    return c.integer(samples,1f64,maxBlock)&&c.integer(work,1f64,9007199254740991f64)&&
        c.integer(bytes,0f64,67108864f64)&&deadline>0f64&&deadline<=60000f64;
}
record Layout {stride:f64,count:f64,}
pub fn stateBytes(rows:List<Layout>)->f64 {
    var total:f64=0f64;
    for row in rows {total=total+row.stride*row.count;}
    return total;
}
pub fn size(count:f64,stride:f64)->f64 {return count*stride;}
pub fn encodedSize(bytes:f64)->f64 {return floor((bytes+2f64)/3f64)*4f64;}
pub fn budget(total:f64,bytes:f64)->f64 {return total+bytes;}
pub fn fits(total:f64)->Bool {return total<=8388608f64;}
record Allocation {bytes:f64,charge:f64,retained:Bool,rollback:Bool,within:Bool,portable:Bool,}
pub fn allocation(count:f64,stride:f64,role:String,allocated:f64,maxBytes:f64,stored:f64,maxState:f64,states:f64)->Allocation {
    let bytes=count*stride;
    let retained=role=="state";
    let rollback=retained||role=="output";
    let charge=if rollback {bytes*2f64} else {bytes};
    return Allocation{bytes:bytes,charge:charge,retained:retained,rollback:rollback,
        within:allocated+charge<=maxBytes,portable:!retained||(stored+bytes<=maxState&&states<64f64)};
}
pub fn effective(samples:f64,work:f64,block:f64,rate:f64)->f64 {
    if rate==0f64 {return samples;}
    return m.min(samples,floor((work-block)/rate));
}
pub fn hashInstance(units:List<u32>,seed:f64)->u32 {
    var h:u32=n.uint32(seed);
    for code in units {h=(h^code)*16777619;}
    return h;
}
pub fn randomAt(sample:f64,stream:f64,seed:u32)->f64 {
    let high=n.uint32(floor(sample/4294967296f64));
    let key=n.uint32(sample)^(high*2246822507)^seed^(n.uint32(stream)*2654435761);
    let a=(key^wrapping_shr(key,16))*2146121005;
    let b=(a^wrapping_shr(a,15))*2221713035;
    return f64_from_u32(b^wrapping_shr(b,16))/4294967296f64;
}
pub fn charge(refused:Bool,units:f64,limit:f64,work:f64)->Bool {return !refused&&units<=limit-work;}
record Request {end:f64,work:f64,valid:Bool,representable:Bool,status:String,}
pub fn request(position:f64,count:f64,block:f64,rate:f64,maximum:f64,limit:f64)->Request {
    let end=position+count;
    let work=if count==0f64 {0f64} else {block+rate*count};
    let status=if count>maximum {"sample-capacity"} else {if count>limit {"work-capacity"} else {if count==0f64 {"empty"} else {"run"}}};
    return Request{end:end,work:work,valid:c.integer(count,0f64,9007199254740991f64)&&c.integer(end,-9007199254740991f64,9007199254740991f64),
        representable:c.integer(work,0f64,9007199254740991f64),status:status};
}
record Counters {position:f64,processed:f64,completed:f64,peakSamples:f64,peakWork:f64,}
pub fn progress(stats:Counters,count:f64,work:f64,rollback:Bool)->Counters {
    let amount=if rollback {-count} else {count};
    return Counters{position:stats.position+amount,processed:stats.processed+amount,
        completed:stats.completed+(if rollback {-1f64} else {1f64}),
        peakSamples:if rollback {stats.peakSamples} else {m.max(stats.peakSamples,count)},
        peakWork:if rollback {stats.peakWork} else {m.max(stats.peakWork,work)}};
}
record Timing {elapsed:f64,peak:f64,total:f64,late:Bool,valid:Bool,}
pub fn timing(start:f64,end:f64,peak:f64,total:f64,deadline:f64)->Timing {
    let elapsed=end-start;
    return Timing{elapsed:elapsed,peak:m.max(peak,elapsed),total:total+elapsed,late:elapsed>deadline,
        valid:is_finite(elapsed)&&elapsed>=0f64};
}
pub fn mean(total:f64,count:f64)->f64 {return total/count;}
