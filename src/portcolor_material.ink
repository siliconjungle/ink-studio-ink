module StudioMaterial;
import "portcolor_matraised.ink" as raised;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn positive(x:f64)->Bool {return raised.positive(x);}
pub fn integer(x:f64,max:f64)->Bool {return raised.positiveInteger(x,max);}
pub fn dimensions(w:f64,h:f64,lock:Bool)->List<f64> {
    let height=if lock {w} else {h};
    if !integer(w,8192f64)||!integer(h,8192f64)||w*height>16777216f64 {return [];}
    return [w,height];
}
pub fn measure(w:f64,h:f64,pitch:f64,x:f64,y:f64)->raised.Shape_measure_2 {
    return raised.measure(raised.Shape_measure_1{size:raised.Shape_measure_0{width:w,height:h},pixelSizeMm:pitch,pixelRatio:[x,y]});
}
pub fn samples(w:f64,h:f64)->List<List<f64>> {return [[w,0f64,0f64],[0f64,h,0f64]];}
pub fn allowed(key:String,mode:String)->List<String> {
    if mode=="absolute" {return ["mode"];}
    if key=="size" {return ["mode","scale","lock"];}
    if key=="seed" {return ["mode","offset"];}
    if key=="pixelSizeMm"||key=="pixelRatio" {return ["mode","scale"];}
    return ["mode"];
}
fn reduced(x:f64,y:f64)->List<f64> {
    var a:f64=x;var b:f64=y;
    // Products of two 16-bit ratios fit below 2^32. Euclid needs at most 46 steps.
    for i in 0..48 {
        if b!=0f64 {
            let remainder=n.remainder(a,b);
            a=b;b=remainder;
        }
    }
    return [x/a,y/a];
}
record Fraction {denominator:f64,numerator:f64,done:Bool,}
fn trial(i:u32,ratio:f64)->Fraction {
    let d=f64_from_u32(i+1);
    let num=n.round(ratio*d);
    let done=num>65535f64||(num!=0f64&&m.abs(num/d-ratio)<=1e-9f64*ratio);
    return Fraction{denominator:d,numerator:num,done:done};
}
pub fn ratio(x:f64,y:f64)->List<f64> {
    let q=x/y;
    if !is_finite(q)||q<1f64/65535f64||q>65535f64 {return [];}
    let initial=Fraction{denominator:0f64,numerator:0f64,done:false};
    let found=repeat_until(65535,initial,fn(f)=>f.done,fn(i)=>fn(f)=>trial(i,q));
    if !found.done||found.numerator>65535f64 {return [];}
    return reduced(found.numerator,found.denominator);
}
pub fn adjusted_size(w:f64,h:f64,x:f64,y:f64)->List<f64> {
    return [m.max(1f64,n.round(x*w)),m.max(1f64,n.round(y*h))];
}
pub fn adjusted_ratio(a:f64,b:f64,x:f64,y:f64)->List<f64> {return reduced(a*x,b*y);}
pub fn adjust(key:String,value:f64,delta:f64)->f64 {
    return if key=="seed" {value+delta} else {value*delta};
}
record Choice {key:String,mode:String,kind:String,}
pub fn inheritance(modes:List<String>,authored:List<Bool>,seed:Bool,override:Bool)->List<Choice> {
    var rows:Buffer<Choice>=Buffer.empty();
    var i:u32=0;
    for key in ["size","output","pixelSizeMm","pixelRatio","tiling","seed"] {
        let run=key=="seed"&&override;
        let mode=if run {"absolute"} else {modes.at_or(i,"absolute")};
        let fallback=if key=="seed"&&seed {"graph-seed"} else {"default"};
        let local=if authored.at_or(i,false) {"authored"} else {fallback};
        let kind=if run {"run-override"} else {if mode=="absolute" {local} else {mode}};
        rows=rows.push(Choice{key:key,mode:mode,kind:kind});
        i=i+1;
    }
    return rows.freeze();
}
pub fn depth(precision:String)->u32 {
    if precision=="unorm8" {return 8;}
    return if precision=="unorm16" {16} else {0};
}
pub fn fit_actions(seed:Bool,u:Bool,v:Bool,pitch:Bool,old_w:f64,old_h:f64,w:f64,h:f64)->List<Bool> {
    return [!(seed&&u&&v&&pitch),old_w!=w||old_h!=h];
}

// Match the component count of a bare raster or the narrower intent of a
// typed image. The adapter recognizes mask identifiers before crossing the ABI.
pub fn layout(name:String,mask:Bool)->u32 {
    if name=="baseColor"||name=="emission" {return 1;}
    if name=="normal" {return 2;}
    if name=="height" {return 3;}
    if name=="flow" {return 4;}
    if mask||name=="roughness"||name=="metalness"||name=="ao"||name=="opacity" {return 5;}
    return 0;
}
pub fn compatible(layout:u32,count:f64,typed:Bool,intent:String)->Bool {
    if layout==1||layout==2 {
        let kind=if layout==1 {"color"} else {"normal"};
        return (count==3f64||count==4f64)&&(!typed||intent==kind);
    }
    if layout==4 {return count==2f64&&(!typed||intent=="data");}
    if count!=1f64 {return false;}
    if layout==3 {return !typed||intent=="height";}
    return layout==5&&(!typed||intent=="mask"||intent=="data");
}
pub fn raster(w:f64,h:f64,channels:f64,size:f64)->f64 {
    if !integer(w,9007199254740991f64)||!integer(h,9007199254740991f64)||w*h>9007199254740991f64 {return 0f64;}
    let count=if channels==0f64 {size/(w*h)} else {channels};
    return if integer(count,4f64)&&size==w*h*count {count} else {0f64};
}
pub fn lookup(keys:List<String>,key:String)->u32 {
    var position:u32=0;var i:u32=0;
    for name in keys {i=i+1;if name==key {position=i;}}
    return position;
}
pub fn merge_plan(current:List<String>,maps:List<String>,details:List<Bool>)->List<u32> {
    var count:u32=length(current);
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for name in maps {
        let old=lookup(current,name);
        if old==0 {count=count+1;}
        result=result.push(if details.at_or(i,false) {2} else {if old!=0 {1} else {0}});
        i=i+1;
    }
    if count==0||count>64 {return [3];}
    return result.freeze();
}
