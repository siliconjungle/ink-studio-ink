module Studio.RenderMaskCels;

import "portpixel_stamp.ink" as paint;
import "portpixel_clock.ink" as playback;

// pixel-stamps.js prepare through splat-effects.prepareMask. Slot -1
// is transparent. Other slots, including zero, use the cel's opacity.
// The optional palette size only bounds indices. This mask reads no hue.
record Cel {
    slots:List<i32>,rows:List<String>,strokes:List<paint.Stroke>,
    alpha:List<u32>,duration:Option<f64>,
}
record Art {
    width:u32,height:u32,frames:List<Cel>,fps:f64,once:Bool,phase:f64,paletteSize:Option<u32>,
}
record Frame {slots:List<i32>,alpha:List<u32>,duration:f64,}
record Strip {width:u32,height:u32,frames:List<Frame>,clock:playback.Clock,phase:f64,}
pub fn cel(slots:List<i32>,alpha:List<u32>)->Cel {
    return Cel{slots:slots,rows:[],strokes:[],alpha:alpha,duration:None};
}
pub fn art(width:u32,height:u32,frames:List<Cel>)->Art {
    return Art{width:width,height:height,frames:frames,fps:12f64,once:false,phase:0f64,paletteSize:None};
}
fn symbol(n:u32)->Bool {
    return n==46 || (n>=48 && n<=57) || (n>=65 && n<=90) || (n>=97 && n<=122);
}
fn validRow(row:String,size:u32)->Bool {
    if string_byte_len(row)!=size {return false;}
    return repeat_until(size,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>
        string_byte_at(row,i).fold(fn(b)=>symbol(b),fn(unit)=>false));
}
fn properties(c:Cel,w:u32,h:u32)->Bool {
    let count=w*h;
    if length(c.rows)>0 && (length(c.slots)>0 || length(c.rows)!=h) {return false;}
    if length(c.slots)>0 && length(c.slots)!=count {return false;}
    if length(c.alpha)>0 && length(c.alpha)!=count {return false;}
    if !foldl(c.alpha,true,fn(n)=>fn(ok)=>ok && n<=255) {return false;}
    if !foldl(c.rows,true,fn(row)=>fn(ok)=>ok && validRow(row,w)) {return false;}
    return length(c.strokes)<=4096 && foldl(c.strokes,true,fn(s)=>fn(ok)=>ok && s.slot>= -1 && s.slot<16777214);
}
fn validSlots(slots:List<i32>,size:u32)->Bool {
    return foldl(slots,true,fn(i)=>fn(ok)=>ok && i>= -1 && i<16777214 && f64_from_i32(i)<f64_from_u32(size));
}
fn prepareCel(a:Art,c:Cel)->Result<Frame,String> {
    let dt=c.duration.fold(fn(t)=>t,fn(unit)=>playback.frame_duration(a.fps));
    if !is_finite(dt) || !(dt>0f64) || !properties(c,a.width,a.height) {return Err("Invalid mask cel, duration or opacity");}
    if !validSlots(c.slots,16777214) {return Err("Invalid mask slot");}
    let out=paint.paint(a.width,a.height,c.slots,c.rows,c.strokes);
    if out.issue!="" {return Err(out.issue);}
    let size=a.paletteSize.fold(fn(count)=>count,fn(unit)=>16777214);
    if !validSlots(out.slots,size) {return Err("Mask slot outside its palette");}
    let slots=if length(c.alpha)>0 {paint.visible(out.slots,c.alpha)} else {out.slots};
    return Ok(Frame{slots:slots,alpha:c.alpha,duration:dt});
}
record Acc {frames:Buffer<Frame>,issue:String,}
fn add(state:Acc,a:Art,c:Cel)->Acc {
    if state.issue!="" {return state;}
    return match prepareCel(a,c) {
        Ok(frame)=>Acc{frames:state.frames.push(frame),issue:""},
        Err(issue)=>Acc{frames:state.frames,issue:issue},
    };
}
pub fn prepare(a:Art)->Result<Strip,String> {
    let n=length(a.frames);
    let size=f64_from_u32(a.width)*f64_from_u32(a.height)*f64_from_u32(n);
    if n==0 || n>2048 || size<1f64 || size>1048576f64 {return Err("Invalid mask dimensions or frame count");}
    if !is_finite(a.fps) || !(a.fps>0f64) || !is_finite(a.phase) || a.paletteSize==Some(0) {
        return Err("Expected finite playback settings and a nonempty mask palette");
    }
    var result:Acc=Acc{frames:Buffer.empty(),issue:""};
    for c in a.frames {result=add(result,a,c);}
    if result.issue!="" {return Err(result.issue);}
    let frames=result.frames.freeze();
    let clock=playback.plan(frames.map(fn(f)=>f.duration),0,n-1,"forward",1,!a.once,false);
    if clock.issue!="" {return Err(clock.issue);}
    return Ok(Strip{width:a.width,height:a.height,frames:frames,clock:clock,phase:a.phase});
}
pub fn at(s:Strip,time:f64)->u32 {return playback.at(s.clock,time,s.phase);}
pub fn frame(s:Strip,time:f64)->Frame {
    return s.frames.at_or(at(s,time),Frame{slots:[],alpha:[],duration:0f64});
}
