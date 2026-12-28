module Studio.RenderStageSpace;

import "render_color_stages.ink" as c;
import "portcolor_core.ink" as color;

// color-space.js prepare and wrap. Extended sRGB transfer, D65 P3
// primaries and tolerance at range boundaries come from StudioColor.
record Profile {p3:Bool,linear:Bool,lo:c.RGB,hi:c.RGB,policy:String,}
record Contract {input:Profile,output:Profile,}
pub fn working()->Profile {
    return Profile{p3:false,linear:false,lo:c.rgb(0f64,0f64,0f64),hi:c.rgb(1f64,1f64,1f64),policy:"preserve"};
}
fn valid(p:Profile)->Bool {
    return (p.policy=="preserve" || p.policy=="clamp" || p.policy=="error") &&
        color.increasing(p.lo.r,p.hi.r) && color.increasing(p.lo.g,p.hi.g) && color.increasing(p.lo.b,p.hi.b);
}
fn finite(v:c.RGB)->Bool {return is_finite(v.r) && is_finite(v.g) && is_finite(v.b);}
fn invalid()->c.RGB {
    let n=f64_from_bits(9221120237041090560);
    return c.rgb(n,n,n);
}
fn outside(v:c.RGB,lo:c.RGB,hi:c.RGB)->Bool {
    return color.outside(v.r,lo.r,hi.r) || color.outside(v.g,lo.g,hi.g) || color.outside(v.b,lo.b,hi.b);
}
fn limitValue(p:Profile,v:c.RGB)->c.RGB {
    if !finite(v) {return invalid();}
    if p.policy=="preserve" {return v;}
    if p.policy=="error" && outside(v,p.lo,p.hi) {return invalid();}
    return c.rgb(color.bound(v.r,p.lo.r,p.hi.r),color.bound(v.g,p.lo.g,p.hi.g),color.bound(v.b,p.lo.b,p.hi.b));
}
fn unit(p:Profile,v:c.RGB)->c.RGB {
    return c.rgb((v.r-p.lo.r)/(p.hi.r-p.lo.r),(v.g-p.lo.g)/(p.hi.g-p.lo.g),(v.b-p.lo.b)/(p.hi.b-p.lo.b));
}
fn scale(p:Profile,v:c.RGB)->c.RGB {
    return c.rgb(p.lo.r+(p.hi.r-p.lo.r)*v.r,p.lo.g+(p.hi.g-p.lo.g)*v.g,p.lo.b+(p.hi.b-p.lo.b)*v.b);
}
fn primaries(v:c.RGB,p3:Bool)->c.RGB {
    let row=color.transform(v.r,v.g,v.b,p3);
    return c.rgb(row.at_or(0,0f64),row.at_or(1,0f64),row.at_or(2,0f64));
}
fn transfer(a:Profile,b:Profile,v:c.RGB)->c.RGB {
    let lin=if a.linear {v} else {c.rgb(color.linear(v.r),color.linear(v.g),color.linear(v.b))};
    let rgb=if a.p3==b.p3 {lin} else {primaries(lin,b.p3)};
    return if b.linear {rgb} else {c.rgb(color.encoded(rgb.r),color.encoded(rgb.g),color.encoded(rgb.b))};
}
fn transform(a:Profile,b:Profile,v:c.RGB)->c.RGB {
    let x=limitValue(a,v);
    if !finite(x) {return x;}
    let same=a.linear==b.linear && a.p3==b.p3;
    if same && a.lo==b.lo && a.hi==b.hi {return limitValue(b,x);}
    let normal=unit(a,x);
    let next=if same {normal} else {transfer(a,b,normal)};
    return limitValue(b,scale(b,next));
}
pub fn convert(a:Profile,b:Profile,v:c.RGB)->Result<c.RGB,String> {
    if !valid(a) || !valid(b) {return Err("Expected increasing finite color ranges");}
    let out=transform(a,b,v);
    if !finite(out) {return Err("Color outside its declared range");}
    return Ok(out);
}
// Arithmetic steps operate on normalized values. LUT and curve
// contracts use their declared units, which may be wider than 0..1.
pub fn enter(p:Profile,v:c.RGB,normalized:Bool)->c.RGB {
    let input=transform(working(),p,v);
    return if normalized {unit(p,input)} else {input};
}
pub fn leave(p:Profile,v:c.RGB,normalized:Bool)->c.RGB {
    let result=if normalized {scale(p,v)} else {v};
    return transform(p,working(),result);
}
