module StudioLensTargets;
import "js_number.ink" as n;
import "js_math.ink" as m;

// Field names and values are interned per call by the host. Repeated keys
// represent target membership (tags and prefab chains).
record Entry {key:f64,value:f64,}
record Selector {entries:List<Entry>,}
pub fn glass(flags:f64)->Bool {return (n.uint32(n.round(flags)) & 256)!=0;}
fn matches(selector:Selector,row:List<Entry>)->Bool {
    var valid:Bool=true;
    for rule in selector.entries {
        var found:Bool=false;
        for field in row {
            if rule.key==field.key && rule.value==field.value {found=true;}
        }
        if !found {valid=false;}
    }
    return valid;
}
pub fn matchMask(selectors:List<Selector>,row:List<Entry>)->f64 {
    var result:u32=0;
    var bit:u32=1;
    for selector in selectors {
        if matches(selector,row) {result=result | bit;}
        bit=wrapping_shl(bit,1);
    }
    return f64_from_u32(result);
}
pub fn first(selectors:List<Selector>,row:List<Entry>)->f64 {
    var index:f64=1f64;
    var found:f64=0f64;
    for selector in selectors {
        if found==0f64 && matches(selector,row) {found=index;}
        index=index+1f64;
    }
    return found;
}
record Bounds {pixels:f64,left:f64,top:f64,right:f64,bottom:f64,}
fn include(b:Bounds,index:f64,width:f64)->Bounds {
    let y=floor(index/width);
    let x=index-y*width;
    return Bounds{pixels:b.pixels+1f64,left:m.min(b.left,x),top:m.min(b.top,y),
        right:m.max(b.right,x+1f64),bottom:m.max(b.bottom,y+1f64)};
}
fn accumulate(batch:List<f64>,start:f64,width:f64,box:Bounds,bit:u32)->Bounds {
    var state:Bounds=box;
    var index:f64=start;
    for mask in batch {
        if (n.uint32(mask) & bit)!=0 {state=include(state,index,width);}
        index=index+1f64;
    }
    return state;
}
pub fn inspect(batch:List<f64>,start:f64,width:f64,prior:List<Bounds>)->List<Bounds> {
    var out:Buffer<Bounds>=Buffer.empty();
    var bit:u32=1;
    for box in prior {
        out=out.push(accumulate(batch,start,width,box,bit));
        bit=wrapping_shl(bit,1);
    }
    return out.freeze();
}
pub fn issues(b:Bounds,w:f64,h:f64,sx:f64,sy:f64,pixels:f64,width:f64,height:f64)->List<String> {
    if b.pixels==0f64 {return ["not-visible"];}
    var out:Buffer<String>=Buffer.empty();
    if b.left==0f64 || b.top==0f64 || b.right==w || b.bottom==h {out=out.push("touches-crop");}
    if b.left<sx || b.top<sy || b.right>w-sx || b.bottom>h-sy {out=out.push("outside-safe-area");}
    if b.pixels<pixels || b.right-b.left<width || b.bottom-b.top<height {out=out.push("undersized");}
    return out.freeze();
}
