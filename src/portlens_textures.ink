module StudioLensTextures;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Rect {x:f64,y:f64,width:f64,height:f64,offset:f64,}
fn rect(start:f64,width:f64,height:f64,stride:f64)->Rect {
    return Rect{x:n.remainder(start,stride)*4f64,y:floor(start/stride),width:width*4f64,height:height,offset:start*16f64};
}
pub fn upload(first:f64,last:f64,stride:f64)->List<Rect> {
    var out:Buffer<Rect>=Buffer.empty();
    var start:f64=first;
    let column=n.remainder(first,stride);
    if last>first && column!=0f64 {
        let edge=m.min(last,first+stride-column);
        out=out.push(rect(first,edge-first,1f64,stride));
        start=edge;
    }
    let rows=floor((last-start)/stride);
    if rows!=0f64 {out=out.push(rect(start,stride,rows,stride));}
    start=start+rows*stride;
    if last>start {out=out.push(rect(start,last-start,1f64,stride));}
    return out.freeze();
}

pub fn pin(dx:f64,dz:f64,long:f64,wide:f64)->List<f64> {
    let mag=m.hypot_all([dx,dz]);
    let x=if mag<1e-5f64 {0f64} else {dx/mag};
    let z=if mag<1e-5f64 {1f64} else {dz/mag};
    return [x/long,z/long,-z/wide,x/wide];
}
fn coverage(x:f64,radius:f64)->u32 {
    let left=floor((x-radius)*0.5f64);
    let width=floor((x+radius)*0.5f64)-left+1f64;
    var bits:u32=0;
    for j in 0..16 {
        if f64_from_u32(j)<width {
            bits=bits | wrapping_shl(1,n.uint32(left+f64_from_u32(j)) & 15);
        }
    }
    return bits;
}
record Stamp {x:u32,z:u32,bit:u32,}
fn stamp(data:List<f64>,k:u32,radius:f64,bit:u32)->Stamp {
    return Stamp{x:coverage(data.at_or(k,0f64),radius),z:coverage(data.at_or(k+2,0f64),radius),bit:wrapping_shl(1,bit)};
}
pub fn finish(rows:List<f64>,strength:List<f64>,pins:List<f64>,loads:List<f64>,count:u32,pinCount:u32,players:u32,custom:f64)->List<f64> {
    var stamps:Buffer<Stamp>=Buffer.empty();
    for i in 0..12 {
        let k=i*4;
        if i<count && strength.at_or(i,0f64)>0f64 {
            stamps=stamps.push(stamp(rows,k,rows.at_or(k+3,0f64)+0.001f64,i));
        }
        if i<pinCount {
            let opacity=pins.at_or(k+3,0f64);
            var radius:f64=custom;
            if !(custom>0f64 && opacity< -1f64) {
                let a=1f64/m.hypot_all([pins.at_or(k+48,0f64),pins.at_or(k+49,0f64)]);
                let b=1f64/m.hypot_all([pins.at_or(k+50,0f64),pins.at_or(k+51,0f64)]);
                radius=(if opacity<0f64 {m.hypot_all([a,b])} else {m.max(a,b)})+0.001f64;
            }
            stamps=stamps.push(stamp(pins,k,radius,12+i));
        }
    }
    let all=stamps.freeze();
    var out:Buffer<f64>=Buffer.empty();
    for i in 0..16 {
        let mask:u32=wrapping_shl(1,i);
        var x:u32=0;
        var z:u32=0;
        for s in all {
            if (s.x & mask)!=0 {x=x | s.bit;}
            if (s.z & mask)!=0 {z=z | s.bit;}
        }
        let live=i<count && strength.at_or(i,0f64)>0f64;
        let value=if live {strength.at_or(i,0f64)} else {
            if i>=12 && i<12+players && strength.at_or(i-12,0f64)>0f64 {loads.at_or(i-12,0f64)} else {0f64}
        };
        out=out.push(value).push(f64_from_u32(x)).push(f64_from_u32(z)).push(if live && i<players {1f64} else {0f64});
    }
    return out.freeze();
}

record Field {x:f64,z:f64,width:f64,height:f64,}
record Bounds {x:f64,z:f64,width:f64,height:f64,starts:List<f64>,}
pub fn bounds(fields:List<Field>,step:f64)->Bounds {
    let inf=f64_from_bits(9218868437227405312);
    var x:f64=inf;
    var z:f64=inf;
    var right:f64= -inf;
    var bottom:f64= -inf;
    for b in fields {
        x=m.min(x,b.x);
        z=m.min(z,b.z);
        right=m.max(right,b.x+b.width);
        bottom=m.max(bottom,b.z+b.height);
    }
    var starts:Buffer<f64>=Buffer.empty();
    for b in fields {starts=starts.push(b.x-x+(b.z-z)*(right-x));}
    return Bounds{x:x*step,z:z*step,width:right-x,height:bottom-z,starts:starts.freeze()};
}
fn channel(prior:f64,e:f64,colour:f64)->f64 {return m.min(255f64,prior+n.round(e*colour));}
pub fn mix(light:List<f64>,pixels:List<f64>,red:f64,green:f64,blue:f64,y:f64)->List<f64> {
    let level=m.max(0f64,m.min(255f64,n.round((y+10f64)*7f64)));
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for e in light {
        let r=pixels.at_or(i,0f64);
        let g=pixels.at_or(i+1,0f64);
        let b=pixels.at_or(i+2,0f64);
        let alpha=if e>=m.max(r,m.max(g,b)) {level} else {pixels.at_or(i+3,0f64)};
        out=out.push(channel(r,e,red)).push(channel(g,e,green)).push(channel(b,e,blue)).push(alpha);
        i=i+4;
    }
    return out.freeze();
}

// Shared allocation plan for render targets and versioned light-map uploads.
record Target {create:Bool,allocate:Bool,refresh:Bool,}
pub fn target(exists:Bool,width:f64,height:f64,w:f64,h:f64,dirty:Bool)->Target {
    let resize=width!=w || height!=h;
    return Target{create:!exists,allocate:dirty && resize,refresh:dirty && !resize};
}
