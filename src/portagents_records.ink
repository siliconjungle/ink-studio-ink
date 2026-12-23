module StudioWorldRecords;
import "portagents_processor.ink" as p;
import "js_math.ink" as m;

pub fn id(value:String)->Bool {return p.identifier(value);}
pub fn fraction(value:f64)->Bool {return value>=0f64&&value<=1f64;}
pub fn range(low:f64,high:f64)->Bool {return high>low&&is_finite(high-low);}
pub fn policy(name:String)->Bool {return name=="fallback"||name=="hold"||name=="error";}
record Transition {sequence:Bool,cut:Bool,time:f64,previousTime:f64,source:Bool,changed:Bool,tick:f64,previousTick:f64,}
pub fn retain(t:Transition)->Bool {
    return t.sequence&&!t.cut&& !(t.time<t.previousTime)&& !(t.source&&(t.changed||t.tick<t.previousTick));
}
record Output {status:String,value:f64,clamped:Bool,}
pub fn publish(scalar:Bool,ok:Bool,valid:Bool,raw:f64,low:f64,high:f64,missing:String,held:Bool)->Output {
    if ok&&valid {
        let value=if raw<=low {0f64} else {if raw>=high {1f64} else {(raw-low)/(high-low)}};
        return Output{status:"live",value:if scalar {value} else {0f64},clamped:raw<low||raw>high};
    }
    let status=if missing=="error" {"error"} else {if missing=="hold"&&held {"held"} else {"fallback"}};
    return Output{status:status,value:0f64,clamped:false};
}
pub fn reason(source:Bool,sample:Bool,ok:Bool)->String {
    if !source {return "no world frame";}
    if !sample {return "query is not published";}
    return if ok {"query value has the wrong type"} else {""};
}
pub fn rule(count:f64,chance:f64,start:f64,interval:f64)->Bool {
    return p.integer(count,0f64,1000f64)&&fraction(chance)&&p.integer(start,-9007199254740991f64,-1f64)&&
        p.integer(interval,0f64,9007199254740991f64)&&start+m.max(0f64,count-1f64)*interval<0f64;
}
record Draw {tick:f64,selected:Bool,}
pub fn draws(keys:List<List<u32>>,seed:f64,start:f64,interval:f64,chance:f64)->List<Draw> {
    return keys.map_indexed(fn(i)=>fn(key)=>Draw{tick:start+f64_from_u32(i)*interval,
        selected:f64_from_u32(p.hashInstance(key,seed))/4294967296f64<chance});
}
pub fn choice(key:List<u32>,seed:f64,count:u32)->u32 {return rem_or(p.hashInstance(key,seed),count,0);}
pub fn before(a:f64,b:f64)->f64 {return a-b;}
pub fn trail(name:String,occupied:Bool,complete:Bool,count:f64)->Bool {
    return id(name)&& !occupied&&complete&&count>=2f64;
}
pub fn width(value:f64)->Bool {return is_finite(value)&&value>0f64;}
pub fn body(hasBody:Bool,hasEntity:Bool,same:Bool,bodyWet:Bool,entityWet:Bool)->u32 {
    if !hasBody&&!hasEntity {return 0;}
    if bodyWet {return 1;}
    if same&&entityWet {return 2;}
    return 3;
}
pub fn material(hasAsset:Bool,hasWet:Bool,wet:f64)->Bool {return !hasWet||(hasAsset&&fraction(wet));}
pub fn surface(supplied:Bool,profile:Bool)->Bool {return !supplied||profile;}
pub fn available(status:String)->Bool {return status=="ok";}
pub fn cache(present:Bool,known:Bool)->u32 {if !present {return 0;} return if known {1} else {2};}
