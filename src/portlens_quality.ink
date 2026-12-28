module StudioLensQuality;
import "portlens_lightmath.ink" as light;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn reduced(bg:f64,particles:f64)->Bool {return bg<1f64 || particles<1f64;}
pub fn limit(scale:f64,count:f64)->Bool {return scale<1f64 || is_finite(count);}
record Priority {rows:Bool,particleRate:f64,enabled:Bool,}
pub fn prioritize(rows:Bool,current:f64,retain:f64,captures:Bool)->Priority {
    let rate=m.min(current,retain);
    let active=rows || rate<1f64;
    return Priority {rows:active,particleRate:rate,enabled:active || captures};
}
pub fn reflections(primary:List<Bool>,maxSecondary:f64,scale:f64)->List<f64> {
    var count:f64=0f64;
    var out:Buffer<f64>=Buffer.empty();
    for hero in primary {
        if hero {out=out.push(1f64);} else {
            out=out.push(if count<maxSecondary {scale} else {0f64});
            count=count+1f64;
        }
    }
    return out.freeze();
}
record Row {alpha:f64,code:f64,preserve:Bool,background:Bool,particle:Bool,optical:Bool,group:u32,}
record Plan {keep:List<u32>,backgroundSkipped:u32,particlesSkipped:u32,submitted:u32,}
fn classify(row:Row,index:f64,start:f64,particleRate:f64)->u32 {
    if row.preserve {return 0;}
    let code=n.uint32(n.round(row.code));
    let kind=code&15;
    if index>=start || row.particle || kind==2 || kind==3 || kind==6 {
        return if particleRate<1f64 && light.rank(index)>=particleRate {1} else {0};
    }
    return if row.background && (code&35631)==0 && row.alpha>=1f64 && !row.optical {2} else {0};
}
pub fn plan(rows:List<Row>,groups:u32,start:f64,bg:f64,particles:f64)->Plan {
    var seen:Buffer<u32>=buffer_fill(groups,0);
    var keep:Buffer<u32>=Buffer.empty();
    var back:u32=0;
    var effects:u32=0;
    var index:f64=0f64;
    for row in rows {
        let kind=classify(row,index,start,particles);
        var submit:u32=1;
        if kind==1 {effects=effects+1;submit=0;}
        if kind==2 {
            if seen.at_or(row.group,0)==0 {seen=seen.set(row.group,1);} else {
                if light.rank(index)>=bg {back=back+1;submit=0;}
            }
        }
        keep=keep.push(submit);
        index=index+1f64;
    }
    return Plan {keep:keep.freeze(),backgroundSkipped:back,particlesSkipped:effects,submitted:length(rows)-back-effects};
}
pub fn ramp(values:List<f64>)->Bool {
    var last:f64=0f64;
    var valid:Bool=true;
    for value in values {
        valid=valid && value>=last && value<=1f64;
        last=value;
    }
    return valid && last==1f64;
}
pub fn small(footprint:f64,reference:f64,pixels:f64)->Bool {return footprint>reference/pixels;}
pub fn transfer(steps:List<f64>,visibility:f64,coarse:Bool,strength:f64)->f64 {
    let i=n.round(r.sat(visibility)*(f64_from_u32(length(steps))-1f64));
    let gain=if length(steps)>0 {steps.at_or(n.uint32(i),visibility)} else {visibility};
    return if coarse {1f64-(1f64-gain)*strength} else {gain};
}
pub fn allows(include:Bool,yes:Bool,no:Bool)->Bool {return (!include || yes) && !no;}
record Patch {data:u32,color:f64,pix:u32,light:f64,shadow:f64,fine:u32,surface:u32,gain:f64,}
// A retained paint edit takes precedence over the baked small-size row.
pub fn substitute(footprint:f64,threshold:f64,current:f64,original:f64)->Bool {
    return n.truthy(threshold) && footprint>threshold && current==original;
}
fn value(data:List<f64>,i:u32)->f64 {return data.at_or(i,f64_from_bits(9221120237041090560));}
pub fn patches(lod:List<f64>,data:List<f64>,pix:List<f64>,fine:List<f64>,surface:List<f64>,footprint:f64)->List<Patch> {
    var out:Buffer<Patch>=Buffer.empty();
    var i:u32=0;
    for tick in buffer_fill(quot_or(length(lod)+5,6,0),0).freeze() {
        let q=i*6;
        let threshold=value(lod,q);
        let at=i*16+7;
        if substitute(footprint,threshold,value(data,at),value(lod,q+1)) {
            out=out.push(Patch {data:at,color:value(lod,q+2),pix:if n.truthy(value(pix,i*8)) {i*8+1} else {0},
                light:value(lod,q+3),shadow:value(lod,q+4),fine:if n.truthy(value(fine,i*12+11)) {i*12+11} else {0},
                surface:if n.truthy(value(surface,i*8)) {i*8+4} else {0},gain:value(lod,q+5)});
        }
        i=i+1;
    }
    return out.freeze();
}
