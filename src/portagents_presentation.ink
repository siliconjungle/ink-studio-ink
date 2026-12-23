module StudioPresentation;
import "portagents_observations.ink" as rules;
import "animation_timecode.ink" as clock;

pub fn id(name:String)->Bool {return rules.id(name);}
pub fn seconds(value:f64)->Bool {return is_finite(value)&&value>=0f64;}
pub fn tick(value:f64,max:f64)->Bool {return rules.tick(value,max);}
pub fn header(dt:f64,from:f64,to:f64,max:f64,coverage:String,dropped:f64)->Bool {
    return dt>0f64&&dt<=1f64&&tick(from,max)&&tick(to,max)&&from<=to&&tick(dropped,9007199254740991f64)&&
        (coverage=="retained"||(coverage=="complete"&&dropped==0f64));
}
pub fn within(value:f64,from:f64,to:f64,sameWorld:Bool)->Bool {return sameWorld&&value>=from&&value<=to;}
pub fn order(keys:List<List<u32>>)->List<u32> {return rules.order(keys);}
fn sortKey(time:f64)->List<u32> {
    let bits=f64_bits(if time==0f64 {0f64} else {time});
    return [word_narrow_u64_to_u32(wrapping_shr(bits,32)),word_narrow_u64_to_u32(bits&4294967295)];
}
pub fn sorted(times:List<f64>)->List<u32> {return rules.order(times.map(fn(time)=>sortKey(time)));}
fn prefix(a:List<String>,b:List<String>)->Bool {
    if length(a)>length(b) {return false;}
    return repeat_until(length(a),true,fn(ok)=> !ok,fn(i)=>fn(ok)=>a.at_or(i,"")==b.at_or(i,""));
}
pub fn distinct(paths:List<List<String>>)->Bool {
    var prior:u32=0;
    var valid:Bool=true;
    for a in paths {
        for b in paths.take(prior) {
            if prefix(a,b)||prefix(b,a) {valid=false;}
        }
        prior=prior+1;
    }
    return valid;
}
record Filter {system:String,branch:String,story:String,stage:String,}
fn accepts(filter:String,value:String)->Bool {return filter==""||filter==value;}
pub fn matches(filter:Filter,event:Filter)->Bool {
    return accepts(filter.system,event.system)&&accepts(filter.branch,event.branch)&&
        accepts(filter.story,event.story)&&accepts(filter.stage,event.stage);
}
record Timing {commit:clock.Ratio,at:clock.Ratio,}
pub fn schedule(tick:clock.Ratio,period:clock.Ratio,delay:clock.Ratio)->Timing {
    let commit=clock.mul(tick,period);
    return Timing{commit:commit,at:clock.add(commit,delay)};
}
