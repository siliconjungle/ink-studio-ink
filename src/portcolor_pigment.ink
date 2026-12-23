module StudioPaintTables;
import "portcolor_texraised.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn v(a:List<f64>,k:u32)->f64 {return a.at_or(k,0f64);}
pub fn coordinates(weights:List<f64>)->List<f64> {
    var peak:f64=0f64;
    for x in weights {peak=m.max(peak,x);}
    if !(peak>0f64) {return [];}
    var total:f64=0f64;
    for x in weights {total=total+x/peak;}
    var remaining:f64=1f64;var i:u32=0;
    var out:Buffer<f64>=Buffer.empty();
    for x in weights {
        i=i+1;
        let w=x/peak/total;
        if i<length(weights) {out=out.push(if remaining>1e-12f64 {r.clamp(w/remaining)} else {0f64});}
        remaining=m.max(0f64,remaining-w);
    }
    return out.freeze();
}
pub fn ramp_at(t:f64,steps:f64)->List<f64> {
    let x=r.clamp(t)*(steps-1f64);
    let a=floor(x);
    return [a,m.min(steps-1f64,a+1f64),x-a];
}
pub fn blend(a:List<f64>,b:List<f64>,t:f64)->List<f64> {
    return [r.L(v(a,0),v(b,0),t),r.L(v(a,1),v(b,1),t),r.L(v(a,2),v(b,2),t)];
}
pub fn parameter(i:f64,steps:f64)->f64 {return i/(steps-1f64);}
pub fn grid(index:f64,size:f64,dimensions:u32)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();var q:f64=index;
    for k in 0..3 {
        if k<dimensions {
            result=result.push(parameter(n.remainder(q,size),size));
            q=floor(q/size);
        }
    }
    return result.freeze();
}
pub fn weights(index:f64,size:f64,dimensions:u32)->List<f64> {
    var rest:f64=1f64;
    var out:Buffer<f64>=Buffer.empty();
    for x in grid(index,size,dimensions) {
        out=out.push(rest*x);rest=rest*(1f64-x);
    }
    out=out.push(rest);
    return out.freeze();
}
record Corner {offset:f64,weight:f64,}
fn corner(size:f64,coords:List<f64>,mask:u32)->Corner {
    var index:f64=0f64;var stride:f64=1f64;var weight:f64=1f64;var k:u32=0;
    for x in coords {
        let p=r.clamp(x)*(size-1f64);let a=floor(p);let f=p-a;
        let up=wrapping_shr(mask,k)&1;
        index=index+m.min(size-1f64,a+f64_from_u32(up))*stride;
        stride=stride*size;
        weight=weight*(if up==1 {f} else {1f64-f});
        k=k+1;
    }
    return Corner{offset:index*3f64,weight:weight};
}
pub fn corners(size:f64,coords:List<f64>)->List<Corner> {
    var out:Buffer<Corner>=Buffer.empty();
    for i in 0..8 {
        if i<wrapping_shl(1,length(coords)) {out=out.push(corner(size,coords,i));}
    }
    return out.freeze();
}
pub fn accumulate(previous:f64,value:f64,weight:f64)->f64 {return previous+value*weight;}
pub fn texel(a:f64,b:f64,c:f64)->List<f64> {
    return [n.round(a*255f64),n.round(b*255f64),n.round(c*255f64),255f64];
}
pub fn shape(size:f64,dimensions:u32)->List<f64> {
    let h=if dimensions>1 {size} else {1f64};let d=if dimensions>2 {size} else {1f64};
    return [size,h,d,size*h*d,size*size*size];
}
