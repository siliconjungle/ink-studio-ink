module StudioIncidentDecisions;
import "js_number.ink" as n;
import "js_math.ink" as m;

// The source hashes UTF-16 code units, including both halves of a surrogate pair.
pub fn drawWord(units:List<u32>)->f64 {
    var h:u32=2166136261;
    for unit in units {h=(h^unit)*16777619;}
    let a=(h^wrapping_shr(h,16))*2146121005;
    let b=(a^wrapping_shr(a,15))*2221713035;
    return f64_from_u32(b^wrapping_shr(b,16));
}
pub fn ceiling(weight:f64)->f64 {return 4294967296f64-n.remainder(4294967296f64,weight);}
pub fn ticket(word:f64,weight:f64)->f64 {return n.remainder(word,weight);}
pub fn validWeight(total:f64)->Bool {return total>0f64&&total<=4294967296f64;}
pub fn precedes(value:f64,limit:f64)->Bool {return value<limit;}
pub fn advance(value:f64,amount:f64)->f64 {return value+amount;}
pub fn difference(a:f64,b:f64)->f64 {return a-b;}
pub fn eligibility(ready:Bool,zero:Bool)->String {
    if !ready {return "blocked";}
    return if zero {"zero-weight"} else {"eligible"};
}
pub fn pending(start:f64,tick:f64,end:f64)->Bool {return start<=tick&&tick<end;}
pub fn filterRow(pool:Bool,winner:Bool)->Bool {return pool&&winner;}
pub fn validStatus(blocked:Bool,wasBlocked:Bool,canChange:Bool,expected:Bool)->Bool {
    return (wasBlocked||!blocked)&&((canChange&&wasBlocked)||expected);
}

// Round near-integer duration ratios before taking the ceiling.
pub fn duration(seconds:f64,dt:f64)->f64 {
    let steps=seconds/dt;
    let nearest=n.round(steps);
    if m.abs(steps-nearest)<=8.881784197001252e-16f64*m.max(1f64,steps) {return nearest;}
    return 0f64-floor(0f64-steps);
}
pub fn tickBudget(count:f64,maxTick:f64)->Bool {
    return count>=0f64&&count<=maxTick&&count<=9007199254740991f64&&floor(count)==count;
}
pub fn later(a:f64,b:f64)->f64 {return m.max(a,b);}
pub fn readyAt(blocks:List<f64>)->f64 {
    var latest:f64=0f64;
    for tick in blocks {latest=m.max(latest,tick);}
    return latest;
}
pub fn window(axis:String,count:f64)->Bool {
    return (axis=="cast"||axis=="location"||axis=="family"||axis=="situation")&&count>=1f64&&count<=32f64&&floor(count)==count;
}
pub fn prior(at:f64,tick:f64,manual:Bool)->Bool {return at<tick||(at==tick&&manual);}
pub fn priority(a:f64,b:f64,ta:f64,tb:f64)->f64 {return if a==b {ta-tb} else {a-b};}
pub fn possible(weighted:Bool,cooling:Bool,current:Bool,ready:Bool)->Bool {
    return weighted&&!cooling&&(!current||ready);
}
