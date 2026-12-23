module StudioLensEffects;
import "portlens_effectmath.ink" as f;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

record Layout {w:f64,h:f64,width:f64,height:f64,}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
fn bound(x:f64,size:f64)->f64 {return m.max(0f64,m.min(size-1f64,x));}
pub fn coordinate(i:f64,size:f64,samples:f64)->f64 {return (i+0.5f64)*size/samples;}
pub fn index(x:f64,y:f64,l:Layout)->f64 {return (bound(floor(y),l.h)*l.w+bound(floor(x),l.w))*4f64;}
pub fn inside(x:f64,y:f64,l:Layout)->Bool {return x>=0f64 && y>=0f64 && x<l.w && y<l.h;}
pub fn same(a:f64,b:f64,emission:Bool,threshold:f64)->Bool {
    if emission {return !is_finite(a) || is_finite(b) && b<=a+threshold;}
    return is_finite(a)==is_finite(b) && (!is_finite(a) || m.abs(a-b)<=threshold);
}
pub fn read(bytes:List<f64>)->List<f64> {return bytes.map(fn(v)=>v/255f64);}
pub fn eligible(c:List<f64>,lo:f64,hi:f64)->Bool {
    let value=f.luminance(c);
    return c.at_or(3,0f64)>0f64 && value>=lo && value<=hi;
}
record Glow {color:List<f64>,weight:f64,t:f64,}
fn lit(c:f64,alpha:f64,amount:f64,tint:f64,count:f64)->f64 {
    return f.linear(c/m.max(alpha,1e-9f64))*alpha*amount*tint/255f64/count;
}
fn byte(x:f64)->f64 {return n.round(clamp(x)*255f64);}
fn packet(color:r.Point,alpha:f64)->List<f64> {return [byte(color.x),byte(color.y),byte(color.z),byte(alpha)];}
fn emission(sample:Glow,threshold:f64,tint:r.Point,count:f64,bloom:Bool)->r.Point {
    let c=sample.color;
    let red=c.at_or(0,0f64);
    let green=c.at_or(1,0f64);
    let blue=c.at_or(2,0f64);
    let alpha=c.at_or(3,0f64);
    let bright=m.max(red,m.max(green,blue))/m.max(alpha,1e-9f64);
    let amount=clamp((bright-threshold)/(1f64-threshold))*sample.weight*(if bloom {m.exp(-2f64*sample.t)} else {1f64});
    return r.point(lit(red,alpha,amount,tint.x,count),lit(green,alpha,amount,tint.y,count),lit(blue,alpha,amount,tint.z,count));
}
pub fn glow(samples:List<Glow>,threshold:f64,tint:r.Point,count:f64,bloom:Bool,intensity:f64)->List<f64> {
    var sum:r.Point=r.zero();
    for s in samples {sum=r.add(sum,emission(s,threshold,tint,count,bloom));}
    return packet(r.scale(sum,intensity*(if bloom {2.35f64} else {1f64})),1f64);
}
record Edge {inner:Bool,outer:Bool,}
pub fn edge(z:f64,nz:f64,different:Bool,protect:Bool,threshold:f64,relative:f64,side:String)->Edge {
    let near=z<nz;
    let far=nz<z;
    let barrier=is_finite(z)!=is_finite(nz) || (is_finite(z) && is_finite(nz) && m.abs(z-nz)>m.max(threshold,m.min(z,nz)*relative)) || (protect && different);
    return Edge{inner:barrier && side!="outer" && is_finite(z) && (near || different && !far),
        outer:barrier && side!="inner" && is_finite(nz) && (far || different && !near)};
}
pub fn outline(color:r.Point,weights:List<f64>)->List<f64> {
    var coverage:f64=0f64;
    for w in weights {coverage=m.max(coverage,w);}
    return packet(r.point(color.x/255f64,color.y/255f64,color.z/255f64),coverage);
}
pub fn chromatic(x:f64,size:f64,center:f64,radial:f64,offset:f64,sign:f64)->f64 {
    return x+(offset+(x/size-center)*radial)*sign;
}
pub fn key(x:f64,y:f64,w:f64,h:f64,time:f64,rate:f64,seed:f64)->f64 {
    let a=n.uint32(m.imul(floor(x/w),73856093f64));
    let b=n.uint32(m.imul(floor(y/h),19349663f64));
    let c=n.uint32(m.imul(floor(time*rate),83492791f64));
    return f64_from_u32(a ^ b ^ c ^ n.uint32(seed));
}
pub fn block(key:f64,probability:f64,x:f64,y:f64,dx:f64,dy:f64)->List<f64> {
    let code=n.uint32(key);
    if !(f64_from_u32(wrapping_shr(code,8))/16777216f64<probability) {return [];}
    let sign=if (code&1)!=0 {1f64} else {-1f64};
    return [x+dx*sign,y+dy*sign];
}
pub fn run(site:f64,extent:f64,width:f64,samples:f64)->List<f64> {
    let span=m.min(width,samples);
    let start=floor(site/span)*span;
    return [start,m.min(start+span,extent)];
}
// Stable rank selection avoids allocating a sorted copy of each pixel run.
pub fn ranked(colors:List<List<f64>>,index:u32,descending:Bool)->List<f64> {
    let levels=colors.map(fn(c)=>f.luminance(c));
    var chosen:u32=0;
    var i:u32=0;
    for level in levels {
        var rank:u32=0;
        var j:u32=0;
        for other in levels {
            let earlier=if descending {other>level} else {other<level};
            if earlier || (other==level && j<i) {rank=rank+1;}
            j=j+1;
        }
        if rank==index {chosen=i;}
        i=i+1;
    }
    return colors.at_or(chosen,[]);
}
pub fn delta(base:List<f64>,color:List<f64>,gate:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in 0..3 {out=out.push(n.round(128f64+(color.at_or(i,0f64)-base.at_or(i,0f64))*gate*127f64));}
    return out.push(255f64).freeze();
}
record Tap {x:f64,y:f64,offset:f64,weight:f64,}
pub fn taps(x:f64,y:f64,l:Layout,smooth:Bool)->List<Tap> {
    let u=x*l.width/l.w-0.5f64;
    let v=y*l.height/l.h-0.5f64;
    let ix=floor(u);
    let iy=floor(v);
    var out:Buffer<Tap>=Buffer.empty();
    for k in 0..4 {
        if smooth || k==0 {
            let px=bound(if smooth {ix+f64_from_u32(k&1)} else {floor(u+0.5f64)},l.width);
            let py=bound(if smooth {iy+f64_from_u32(quot_or(k,2,0))} else {floor(v+0.5f64)},l.height);
            let a=if (k&1)!=0 {u-ix} else {1f64-u+ix};
            let b=if k>=2 {v-iy} else {1f64-v+iy};
            out=out.push(Tap{x:coordinate(px,l.w,l.width),y:coordinate(py,l.h,l.height),
                offset:(py*l.width+px)*4f64,weight:if smooth {a*b} else {1f64}});
        }
    }
    return out.freeze();
}
record Sample {bytes:List<f64>,weight:f64,}
fn channel(rows:List<Sample>,i:u32,norm:f64)->f64 {
    var sum:f64=0f64;
    for row in rows {sum=sum+row.bytes.at_or(i,0f64)/255f64*row.weight;}
    return sum/norm;
}
fn resolve(original:f64,sum:f64,alpha:f64,a:f64,amount:f64,kind:String)->f64 {
    if kind=="bloom" || kind=="halation" {return f.display(f.linear(original/m.max(alpha,1e-9f64))+sum*amount)*alpha;}
    if kind=="outline" {return original*(1f64-a*amount)+sum*alpha*a*amount;}
    return original+(sum*255f64-128f64)/127f64*amount;
}
pub fn reconstruct(bytes:List<f64>,rows:List<Sample>,amount:f64,kind:String)->List<f64> {
    var norm:f64=0f64;
    for row in rows {norm=norm+row.weight;}
    if norm<=0f64 {return [];}
    let alpha=bytes.at_or(3,0f64)/255f64;
    let a=channel(rows,3,norm);
    var out:Buffer<f64>=Buffer.empty();
    for i in 0..3 {
        let value=resolve(bytes.at_or(i,0f64)/255f64,channel(rows,i,norm),alpha,a,amount,kind);
        out=out.push(n.round(m.max(0f64,m.min(alpha,value))*255f64));
    }
    return out.freeze();
}
