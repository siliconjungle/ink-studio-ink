module StudioKernelSessions;
import "portagents_processor.ink" as p;
import "portagents_changes.ink" as change;

pub fn id(name:String)->Bool {return p.identifier(name);}
pub fn validRegistration(kind:String,revision:f64,size:f64)->Bool {
    return id(kind)&&size<=100f64&&p.integer(revision,1f64,9007199254740991f64);
}
pub fn name(kind:String,revision:String)->String {
    return string_concat(string_concat("kernel.",kind),string_concat(".v",revision));
}
pub fn alias(key:String)->String {return string_concat("solver/",key);}
pub fn graphTick(time:f64,dt:f64)->f64 {return floor(time/dt+1e-10f64);}
pub fn changed(flags:List<Bool>)->Bool {return foldl(flags,false,fn(changed)=>fn(any)=>any||changed);}
pub fn settings(seed:f64,dt:f64)->Bool {return p.integer(seed,-9007199254740991f64,9007199254740991f64)&&dt>0f64&&dt<=1f64;}
pub fn ready(status:String)->Bool {return status!="sample-capacity"&&status!="work-capacity";}
pub fn refreshed(dirty:Bool,steps:f64,position:f64)->Bool {return dirty||steps!=position;}
pub fn next(position:f64)->f64 {return position+1f64;}
pub fn time(tick:f64,dt:f64)->f64 {return tick*dt;}
pub fn validClock(steps:f64,tick:f64,time:f64,dt:f64)->Bool {
    return p.integer(steps,1f64,9007199254740991f64)&&p.integer(tick,1f64,9007199254740991f64)&&
        is_finite(time)&&time>=0f64&&is_finite(dt)&&dt>0f64;
}
pub fn random(key:List<u32>,seed:f64)->f64 {return f64_from_u32(p.hashInstance(key,seed))/4294967296f64;}
pub fn block(start:f64,end:f64,position:f64)->Bool {
    return start==position&&p.integer(end,start,9007199254740991f64)&&end-start<=65536f64;
}
pub fn samples(start:f64,end:f64)->f64 {return end-start;}
record Stamp {valid:Bool,from:f64,to:f64,endpoint:Bool,}
pub fn stamp(sample:f64,start:f64,end:f64,dt:f64)->Stamp {
    return Stamp{valid:p.integer(sample,start,end-1f64),from:sample*dt,to:(sample+1f64)*dt,endpoint:sample==end-1f64};
}
pub fn ordered(sample:f64,fraction:f64,previous:f64,prior:f64)->Bool {
    return sample>previous||(sample==previous&&fraction>=prior);
}
record Span {valid:Bool,srcEnd:f64,dstEnd:f64,destination:u32,start:f64,count:f64,}
pub fn span(a:f64,b:f64,count:f64,src:f64,dst:f64,destination:u32)->Span {
    let valid=p.integer(a,0f64,src)&&p.integer(b,0f64,dst)&&p.integer(count,1f64,src-a)&&count<=dst-b;
    return Span{valid:valid,srcEnd:a+count,dstEnd:b+count,destination:destination,start:b,count:count};
}
pub fn transfer(spans:List<Span>)->f64 {
    var elements:f64=0f64;
    var overlap:Bool=false;
    var i:u32=0;
    for a in spans {
        for b in spans.take(i) {
            if a.destination==b.destination&&a.start<b.dstEnd&&b.start<a.dstEnd {overlap=true;}
        }
        elements=elements+a.count;
        i=i+1;
    }
    return if overlap {-1f64} else {elements};
}
pub fn accepted(status:String)->Bool {return change.accepted(status);}
record Outcome {rollback:Bool,status:String,}
pub fn pair(first:String,second:String)->Outcome {
    let ok=accepted(second);
    return Outcome{rollback: !ok,status:if ok&&first=="deadline" {"deadline"} else {second}};
}
