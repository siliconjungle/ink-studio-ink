module StudioPortPixelEffects;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

// Tile seeds contain only ASCII digits, punctuation and the operation name.
pub fn seed(codes:List<u32>)->u32 {
    var h:u32=2166136261;
    for code in codes {
        h=word_narrow_u64_to_u32(word_widen_u32_to_u64(h ^ code)*16777619);
    }
    return h;
}
pub fn tick(t:f64,rate:f64)->f64 { return floor(t*rate); }
pub fn pick(i:f64,size:f64,random:f64)->f64 { return i+floor(random*(size-i)); }
pub fn tile_count(size:f64,amount:f64,mode:String)->f64 {
    let k=n.round(size*amount);
    if mode=="swap" { return k-n.remainder(k,2f64); }
    if mode=="repeat" && k==size && size>0f64 { return k-1f64; }
    return k;
}
pub fn layout(w:f64,h:f64)->r.Point { return r.point(ceil(w/h),floor(w/h),0f64); }
pub fn stride(address:f64,columns:f64,full:f64,offset:f64,step:f64,limit:f64,boundary:String)->f64 {
    let row=floor(address/columns);
    let col=n.remainder(address,columns);
    var source:f64=offset+row*step+col;
    if source<0f64 || source>=limit {
        if boundary=="keep" { return address; }
        if boundary=="omit" { return -1f64; }
        source=n.remainder(n.remainder(source,limit)+limit,limit);
    }
    return floor(source/full)*columns+n.remainder(source,full);
}
pub fn magnitude(x:f64,y:f64)->f64 { return m.hypot(x,y); }
pub fn seconds(i:f64,fps:f64)->f64 { return i/fps; }
pub fn clip_times(start:f64,end:f64,fps:f64,w:f64,h:f64,budget:f64)->List<f64> {
    let count=end-start;
    if w*h*count>budget { return []; }
    let ticks:Buffer<u32>=buffer_fill(n.uint32(count),0);
    return ticks.freeze().map_indexed(fn(i)=>fn(tick)=>seconds(f64_from_u32(i),fps));
}
pub fn duration(last:f64,fps:f64)->f64 { return last+1f64/fps; }
pub fn present(time:f64,origin:f64)->f64 { return time-origin; }
pub fn target(present:f64,offset:Bool,bias:f64,value:f64,scale:f64,mask:f64,valid:Bool)->f64 {
    let weight=if valid { mask/255f64 } else { 0f64 };
    let base=if offset { present } else { 0f64 };
    let t=if weight!=0f64 { base+bias+value*scale } else { present };
    return if weight==1f64 { t } else { present+(t-present)*weight };
}
fn wrap(x:f64,span:f64)->f64 {
    let phase=n.remainder(x,span);
    return if phase<0f64 { phase+span } else { phase };
}
pub fn playback(t:f64,mode:String,last:f64,duration:f64)->f64 {
    if mode=="loop" { return wrap(t,duration); }
    if mode=="pingpong" {
        let mirrored=wrap(t,2f64*last);
        return m.min(mirrored,2f64*last-mirrored);
    }
    return m.max(0f64,m.min(last,t));
}
pub fn fraction(t:f64,left:f64,right:f64)->f64 { return (t-left)/(right-left); }
pub fn mix(a:f64,b:f64,t:f64)->f64 { return a*(1f64-t)+b*t; }
