module StudioLensScan;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn inRange(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x) && lo<=x && x<=hi;}
pub fn interval(near:f64,far:f64)->Bool {return near<far;}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn depthWeight(z:f64,near:f64,far:f64,feather:f64,invert:Bool,background:f64)->f64 {
    if !is_finite(z) {return background;}
    let edge=m.min(z-near,far-z);
    let w=if n.truthy(feather) {clamp(edge/feather)} else {if edge>=0f64 {1f64} else {0f64}};
    return if invert {1f64-w} else {w};
}
pub fn integers(a:f64,b:f64)->Bool {return a==floor(a) && b==floor(b);}
pub fn pixels(effect:Bool)->f64 {return if effect {65536f64} else {8388608f64};}
pub fn filter(name:String)->Bool {return name=="linear" || name=="nearest";}
record Defaults {glow:Bool,outline:Bool,chromatic:Bool,blocks:Bool,sort:Bool,pixels:f64,filter:String,mode:String,protect:Bool,radius:f64,green:f64,blue:f64,}
pub fn defaults(name:String)->Defaults {
    let halation=name=="halation";
    let glow=name=="bloom" || halation;
    let shape=name=="outline";
    return Defaults{glow:glow,outline:shape,chromatic:name=="chromatic",blocks:name=="blocks",sort:name=="pixelSort",pixels:if shape || name=="chromatic" {1048576f64} else {65536f64},
        filter:if name=="blocks" || name=="pixelSort" {"nearest"} else {"linear"},
        mode:if glow || shape {"source"} else {"both"},protect:!glow,
        radius:if halation {9f64} else {16f64},green:if halation {88f64} else {255f64},blue:if halation {35f64} else {255f64}};
}
pub fn select(values:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    out=out.push(0f64);
    for value in values {out=out.push(if value==0f64 {0f64} else {255f64});}
    return out.freeze();
}
record Edit {mode:String,start:f64,count:f64,source:f64,}
pub fn repeatSource(start:f64)->f64 {return m.max(0f64,start-1f64);}
fn indices(size:u32)->List<u32> {return buffer_fill(size,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn index(x:f64,height:f64)->u32 {
    let value=if is_nan(x) {0f64} else {if x<0f64 {height+ceil(x)} else {floor(x)}};
    return n.uint32(m.min(height,m.max(0f64,value)));
}
fn fill(input:Buffer<f64>,edit:Edit,height:f64,value:f64)->Buffer<f64> {
    let start=index(edit.start,height);
    let end=index(edit.start+edit.count,height);
    var out:Buffer<f64>=input;
    if end>start {
        for i in indices(end-start) {out=out.set(i+start,value);}
    }
    return out;
}
pub fn scanlines(edits:List<Edit>,height:u32)->List<f64> {
    let h=f64_from_u32(height);
    var skipped:Buffer<f64>=buffer_fill(height,0f64);
    for edit in edits {
        if edit.mode=="skip" {skipped=fill(skipped,edit,h,1f64);}
    }
    var addresses:Buffer<f64>=buffer_fill(height,-1f64);
    var next:u32=0;
    for i in indices(height) {
        if skipped.at_or(i,0f64)==0f64 {
            addresses=addresses.set(next,f64_from_u32(i));
            next=next+1;
        }
    }
    for edit in edits {
        if edit.mode!="skip" {
            let src=if edit.mode=="repeat" && edit.source<h {edit.source} else {-1f64};
            addresses=fill(addresses,edit,h,src);
        }
    }
    return addresses.freeze();
}
pub fn address(row:f64,index:f64)->f64 {
    if row==index {return 0f64;}
    return if index<0f64 {-1f64} else {index+1f64};
}
pub fn relative(y:f64,height:f64)->f64 {return if height==1f64 {0f64} else {y/(height-1f64)};}
pub fn table(positions:List<f64>,values:List<f64>,count:u32,height:f64,addresses:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var left:u32=0;
    var y:f64=0f64;
    for index in addresses {
        let v=relative(y,height);
        left=repeat_until(count,left,fn(i)=>i+1>=count || v<positions.at_or(i+1,0f64),fn(step)=>fn(i)=>i+1);
        let right=if left+1<count {left+1} else {left};
        let a=positions.at_or(left,0f64);
        let b=positions.at_or(right,0f64);
        let t=if left==right {0f64} else {clamp((v-a)/(b-a))};
        for k in 0..7 {
            let x=values.at_or(left*7+k,0f64);
            let z=values.at_or(right*7+k,0f64);
            out=out.push(x*(1f64-t)+z*t);
        }
        out=out.push(address(y,index));
        y=y+1f64;
    }
    return out.freeze();
}

pub fn validSort(span:f64,axis:String,lo:f64,hi:f64)->Bool {
    return span==floor(span) && (axis=="x" || axis=="y") && lo<=hi;
}
pub fn validMode(name:String)->Bool {return name=="source" || name=="output" || name=="both";}
pub fn validSide(name:String)->Bool {return name=="inner" || name=="outer" || name=="both";}
