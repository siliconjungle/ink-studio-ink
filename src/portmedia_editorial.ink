module StudioMediaEditorial;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
record Placement {track:u32,missing:Bool,sample:f64,frame:f64,start:f64,end:f64,}
record Delta {status:String,shift:f64,valid:Bool,}
record Collision {a:u32,b:u32,start:f64,end:f64,}
record Comparison {changes:List<Delta>,collisions:List<Collision>,}
fn change(a:Placement,b:Placement)->Delta {
    let valid=!(a.missing || b.missing);
    let shift=b.sample-a.sample;
    let status=if b.missing {"unresolved"} else {if a.missing {"resolved"} else {
        if shift!=0f64 || a.frame!=b.frame {"moved"} else {
            if a.start!=b.start || a.end!=b.end {"trimmed"} else {"unchanged"}}}};
    return Delta{status:status,shift:shift,valid:valid};
}
fn overlaps(a:Placement,b:Placement)->Bool {
    return a.track==b.track && !a.missing && !b.missing && m.max(a.start,b.start)<m.min(a.end,b.end);
}
fn placement(rows:List<Placement>,i:u32)->Placement {
    return rows.at_or(i,Placement{track:0,missing:true,sample:0f64,frame:0f64,start:0f64,end:0f64});
}
pub fn compare(before:List<Placement>,after:List<Placement>)->Comparison {
    var added:Buffer<Collision>=Buffer.empty();
    for i in core.indices(length(after)) {
        let b=placement(after,i);
        let prior=placement(before,i);
        for k in core.indices(i) {
            let a=placement(after,k);
            if overlaps(a,b) && !overlaps(placement(before,k),prior) {
                added=added.push(Collision{a:k,b:i,start:m.max(a.start,b.start),end:m.min(a.end,b.end)});
            }
        }
    }
    return Comparison{changes:after.map_indexed(fn(i)=>fn(x)=>change(placement(before,i),x)),collisions:added.freeze()};
}
record Edit {action:String,field:String,source:String,take:Bool,erase:Bool,}
fn edit(field:String,source:String,take:Bool,erase:Bool)->Edit {
    return Edit{action:"set",field:field,source:source,take:take,erase:erase};
}
pub fn command(op:String,zero:Bool,empty:Bool)->Edit {
    if op=="spot" {return edit("spot","spot",false,false);}
    if op=="nudge" {return edit("offsetSamples","offsetSamples",false,zero);}
    if op=="take" {return edit("take","take",false,false);}
    if op=="fades" {return edit("fades","fades",false,false);}
    if op=="comp" {return edit("comp","ranges",false,false);}
    if op=="handles" {return edit("handles","handles",true,false);}
    if op=="slip-head" {return edit("slip","slip",true,empty);}
    if op=="stretch-tail" {return edit("tail","tail",true,empty);}
    if op=="transpose" {return edit("transpose","semitones",true,zero);}
    let action=if op=="add-clip" || op=="remove-clip" || op=="put-take" || op=="trim" {op} else {"unknown"};
    return Edit{action:action,field:"",source:"",take:op=="trim",erase:false};
}
record Read {rate:f64,slip:Bool,frames:f64,}
fn cost(row:Read,rate:f64)->f64 {
    let step=row.rate/rate;
    let taps=if step==1f64 {2f64} else {core.filter(step).radius*4f64};
    return row.frames*taps*(if row.slip {2f64} else {1f64});
}
pub fn stream_ok(rows:List<Read>,rate:f64)->Bool {
    var total:f64=0f64;
    for row in rows {total=total+cost(row,rate);}
    return total<=240000000f64;
}
pub fn pair_frames(before:f64,after:f64)->f64 {
    let frames=m.max(before,after);
    return if frames*4f64<=16000000f64 {frames} else {0f64};
}
pub fn pcm(frames:f64,tracks:f64)->f64 {
    return if frames*2f64*(1f64+tracks)<=16000000f64 {frames*2f64} else {0f64};
}
pub fn peak(samples:List<f64>,start:f64)->f64 {
    var level:f64=start;
    for s in samples {level=m.max(level,m.abs(s));}
    return level;
}
pub fn headroom(peak:f64)->f64 {return 1f64/m.max(1f64,peak);}
pub fn normalize(samples:List<f64>,factor:f64)->List<f64> {
    return samples.map(fn(x)=>x*factor);
}
