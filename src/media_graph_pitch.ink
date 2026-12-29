module Studio.MediaGraphPitch;
import "portmedia_core.ink" as core;
import "media_graph_fft.ink" as fft;
import "js_number.ink" as num;

record Estimate {value:Option<core.Pitch>,diff:List<f64>,}

// The original caller supplies a Float64Array with room for the extra right
// neighbor. Return its contents alongside the answer, including any unused tail.
// Once the comparison crosses the signal boundary the cumulative sum becomes
// NaN, so that and all subsequent normalized differences default to one.
fn normalize(signal:List<f64>,first:u32,width:u32,high:u32,scratch:List<f64>)->List<f64> {
    let samples=fft.scratch(signal);
    let remaining=if first<length(signal) {length(signal)-first} else {0};
    let count=if width>0 && width<remaining {remaining-width} else {0};
    let offsets=core.indices(if count>0 {width} else {0});
    var diff:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    var lag:u32=0;
    for original in scratch {
        let unused=lag>0 && lag-1>high;
        var value:f64=if unused {original} else {1f64};
        if !unused && lag>0 && lag<=count {
            var error:f64=0f64;
            for i in offsets {
                let pos=first+i;
                let delta=samples.at_or(pos,0f64)-samples.at_or(pos+lag,0f64);
                error=error+delta*delta;
            }
            total=total+error;
            if total>1e-20f64 {value=error*f64_from_u32(lag)/total;}
        }
        diff=diff.push(value);
        lag=lag+1;
    }
    return diff.freeze();
}
pub fn yinPitchLag(signal:List<f64>,first:u32,width:u32,low:u32,high:u32,threshold:f64,scratch:List<f64>)->Estimate {
    let diff=normalize(signal,first,width,high,scratch);
    let end=if high<length(diff) {high} else {length(diff)};
    let guess=core.pitch(diff,low,end,threshold);
    return Estimate{value:if num.truthy(guess.period) {Some(guess)} else {None},diff:diff};
}
