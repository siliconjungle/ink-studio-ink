module StudioTraceMeasurements;
import "js_math.ink" as math;

pub fn finite(x:f64)->Bool {return is_finite(x);}
pub fn integer(n:f64,lo:f64,hi:f64)->Bool {
    return is_finite(n)&&math.abs(n)<=9007199254740991f64&&trunc(n)==n&&n>=lo&&n<=hi;
}
record Window {start:f64,end:f64,count:f64,}
pub fn window(origin:f64,a:f64,b:f64)->Window {
    return Window{start:a-origin,end:b-origin,count:b-a};
}
// A negative result distinguishes overflow from a missing crossing.
pub fn crossing(samples:List<f64>,base:f64,direction:String,threshold:f64,hold:f64)->f64 {
    var streak:f64=0f64;
    var i:f64=0f64;
    var hit:f64= -1f64;
    for raw in samples {
        if hit== -1f64 {
            let x=raw-base;
            let projected=if direction=="absolute" {math.abs(x)} else {if direction=="falling" {-x} else {x}};
            if !is_finite(x) {hit= -2f64;}
            else {
                streak=if projected<threshold {0f64} else {streak+1f64};
                if streak==hold {hit=i;}
            }
            i=i+1f64;
        }
    }
    return hit;
}
record Hit {sample:f64,confirmedAtSample:f64,crossing:f64,seconds:f64,}
pub fn arrival(start:f64,origin:f64,hit:f64,hold:f64,reference:f64,hz:f64)->Hit {
    let i=start+hit;
    let index=i-hold+1f64;
    let sample=origin+index-start;
    return Hit{sample:sample,confirmedAtSample:origin+i-start,crossing:index,seconds:(sample-reference)/hz};
}
record Centered {signal:List<f64>,scale:f64,rms:f64,}
pub fn centered(samples:List<f64>,output:List<f64>,count:f64)->Centered {
    var scale:f64=0f64;
    for x in samples {scale=math.max(scale,math.abs(x));}
    if scale==0f64||is_nan(scale) {return Centered{signal:[],scale:scale,rms:0f64};}
    var sum:f64=0f64;
    for x in samples {sum=sum+x/scale;}
    let mean=sum/count;
    var power:f64=0f64;
    var signal:Buffer<f64>=Buffer.empty();
    for x in output {
        let v=x/scale-mean;
        power=power+v*v;
        signal=signal.push(v);
    }
    return Centered{signal:signal.freeze(),scale:scale,rms:scale*sqrt(power/count)};
}
pub fn peakOffset(left:f64,center:f64,right:f64)->f64 {
    let a=math.log(left);
    let b=math.log(center);
    let c=math.log(right);
    let curve=a-2f64*b+c;
    let vertex=0.5f64*(a-c)/curve;
    if is_finite(vertex)&&curve<0f64 {return math.max(-0.5f64,math.min(0.5f64,vertex));}
    return 0f64;
}
record Band {size:f64,width:f64,lo:f64,hi:f64,}
pub fn band(n:f64,hz:f64,a:f64,b:f64)->Band {
    let size=math.pow(2f64,ceil(math.log2(n)));
    let width=hz/size;
    return Band{size:size,width:width,lo:math.max(1f64,ceil(a/width)),hi:floor(b/width)};
}
pub fn strongest(bins:List<f64>,lo:f64,hi:f64)->f64 {
    var index:f64=lo;
    var peak:f64= -1f64;
    var i:f64=0f64;
    for v in bins {
        if i>=lo&&i<=hi&&(i==lo||v>peak) {index=i;peak=v;}
        i=i+1f64;
    }
    return index;
}
pub fn frequency(index:f64,offset:f64,width:f64)->f64 {return (index+offset)*width;}

pub fn blockRms(samples:List<f64>,base:f64)->f64 {
    var scale:f64=0f64;
    for x in samples {scale=math.max(scale,math.abs(x-base));}
    if !is_finite(scale)||scale==0f64 {return scale;}
    var squares:f64=0f64;
    for x in samples {
        let normalized=(x-base)/scale;
        squares=squares+normalized*normalized;
    }
    return scale*sqrt(squares/f64_from_u32(length(samples)));
}
record Fit {count:f64,meanT:f64,meanY:f64,tt:f64,yy:f64,ty:f64,}
pub fn observe(f:Fit,offset:f64,size:f64,hz:f64,rms:f64)->Fit {
    let t=(offset+(size-1f64)/2f64)/hz;
    let y=math.log(rms);
    let dt=t-f.meanT;
    let dy=y-f.meanY;
    let count=f.count+1f64;
    let meanT=f.meanT+dt/count;
    let meanY=f.meanY+dy/count;
    return Fit{count:count,meanT:meanT,meanY:meanY,tt:f.tt+dt*(t-meanT),yy:f.yy+dy*(y-meanY),ty:f.ty+dt*(y-meanY)};
}
record Decay {rate:f64,rSquared:f64,t60:f64,}
pub fn decay(f:Fit)->Decay {
    let rate= -f.ty/f.tt;
    return Decay{rate:rate,rSquared:math.min(1f64,f.ty*f.ty/(f.tt*f.yy)),t60:math.log(1000f64)/rate};
}

// Radix-two FFT. Reorder input samples once, then update disjoint butterfly
// pairs in place. The public spectrum includes the Nyquist bin.
record Complex {re:f64,im:f64,}
fn zero()->Complex {return Complex{re:0f64,im:0f64};}
fn phase(i:u32,n:u32)->Complex {
    let angle=2f64*3.141592653589793f64*f64_from_u32(i)/f64_from_u32(n);
    return Complex{re:math.cos(angle),im: -math.sin(angle)};
}
fn butterfly(data:Buffer<Complex>,phases:List<Complex>,i:u32,half:u32,spacing:u32)->Buffer<Complex> {
    let j=i&(half-1);
    let a=i+i-j;
    let b=a+half;
    let w=phases.at_or(j*spacing,zero());
    let left=data.at_or(a,zero());
    let right=data.at_or(b,zero());
    let r=right.re*w.re-right.im*w.im;
    let im=right.re*w.im+right.im*w.re;
    let low=Complex{re:left.re+r,im:left.im+im};
    let high=Complex{re:left.re-r,im:left.im-im};
    return data.set(b,high).set(a,low);
}
record Transform {data:Buffer<Complex>,half:u32,spacing:u32,}
fn stage(t:Transform,phases:List<Complex>)->Transform {
    let half=t.half;
    let spacing=t.spacing;
    let next=repeat_until(length(phases),t.data,fn(old)=>false,fn(i)=>fn(old)=>butterfly(old,phases,i,half,spacing));
    return Transform{data:next,half:half*2,spacing:wrapping_shr(spacing,1)};
}
fn reverse(rev:Buffer<u32>,i:u32,half:u32)->Buffer<u32> {
    let next=wrapping_shr(rev.at_or(wrapping_shr(i,1),0),1)+(i&1)*half;
    return rev.push(next);
}
fn input(samples:List<f64>,i:u32,taper:Bool)->Complex {
    if i>=length(samples) {return zero();}
    let w=if taper {0.5f64-0.5f64*math.cos(f64_from_u32(i)*2f64*3.141592653589793f64/(f64_from_u32(length(samples))-1f64))} else {1f64};
    return Complex{re:samples.at_or(i,0f64)*w,im:0f64};
}
fn magnitude(z:Complex)->f64 {return math.hypot(z.re,z.im);}
pub fn spectrum(samples:List<f64>,n:u32,taper:Bool)->List<f64> {
    let half=wrapping_shr(n,1);
    let rev:Buffer<u32>=Buffer.empty();
    let order=repeat_until(n,rev,fn(v)=>false,fn(i)=>fn(v)=>reverse(v,i,half)).freeze();
    let start:Buffer<Complex>=Buffer.empty();
    let data=repeat_until(n,start,fn(v)=>false,fn(i)=>fn(v)=>v.push(input(samples,order.at_or(i,0),taper)));
    let twiddle:Buffer<Complex>=Buffer.empty();
    let phases=repeat_until(half,twiddle,fn(v)=>false,fn(i)=>fn(v)=>v.push(phase(i,n))).freeze();
    let first=Transform{data:data,half:1,spacing:half};
    let bins=repeat_until(20,first,fn(t)=>t.spacing==0,fn(i)=>fn(t)=>stage(t,phases)).data.freeze();
    let out:Buffer<f64>=Buffer.empty();
    return repeat_until(half+1,out,fn(v)=>false,fn(i)=>fn(v)=>v.push(magnitude(bins.at_or(i,zero())))).freeze();
}

record Pitch {reason:String,fftSize:f64,binHz:f64,rms:f64,bin:f64,binOffset:f64,value:f64,}
fn silent(reason:String)->Pitch {
    return Pitch{reason:reason,fftSize:0f64,binHz:0f64,rms:0f64,bin:0f64,binOffset:0f64,value:0f64};
}
fn emptyBand(reason:String,b:Band,rms:f64)->Pitch {
    return Pitch{reason:reason,fftSize:b.size,binHz:b.width,rms:rms,bin:0f64,binOffset:0f64,value:0f64};
}
fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(n)=>n,fn(unit)=>0);}
pub fn pitch(samples:List<f64>,hz:f64,low:f64,high:f64,minRms:f64)->Pitch {
    if length(samples)<16 {return silent("frequency-window-too-short");}
    let count=f64_from_u32(length(samples));
    let level=centered(samples,samples,count);
    if level.scale==0f64||is_nan(level.scale) {return silent("no-ac-signal");}
    if !is_finite(level.rms) {return silent("measurement-overflow");}
    let b=band(count,hz,low,high);
    if level.rms<=minRms {return emptyBand("no-ac-signal",b,level.rms);}
    if b.lo>b.hi {return emptyBand("no-fft-bin-in-band",b,level.rms);}
    let bins=spectrum(level.signal,index(b.size),true);
    let bin=strongest(bins,b.lo,b.hi);
    let i=index(bin);
    let peak=bins.at_or(i,0f64);
    if peak==0f64 {return emptyBand("no-spectral-peak",b,level.rms);}
    let delta=if bin>b.lo&&bin<b.hi {peakOffset(bins.at_or(i-1,0f64),peak,bins.at_or(i+1,0f64))} else {0f64};
    return Pitch{reason:"",fftSize:b.size,binHz:b.width,rms:level.rms,bin:bin,binOffset:delta,value:frequency(bin,delta,b.width)};
}

record Block {firstSample:f64,rms:f64,}
record Envelope {fit:Fit,first:Block,last:Block,overflow:Bool,}
record Range {size:u32,base:f64,start:f64,from:f64,hz:f64,minRms:f64,}
fn collect(samples:List<f64>,r:Range,i:u32,s:Envelope)->Envelope {
    let offset=i*r.size;
    let block:Buffer<f64>=Buffer.empty();
    let values=repeat_until(r.size,block,fn(v)=>false,fn(j)=>fn(v)=>v.push(samples.at_or(offset+j,0f64))).freeze();
    let rms=blockRms(values,r.base);
    if !is_finite(rms) {return Envelope{fit:s.fit,first:s.first,last:s.last,overflow:true};}
    if rms<=r.minRms {return s;}
    let point=Block{firstSample:r.from+(r.start+f64_from_u32(offset))-r.start,rms:rms};
    let fit=observe(s.fit,f64_from_u32(offset),f64_from_u32(r.size),r.hz,rms);
    return Envelope{fit:fit,first:if s.fit.count==0f64 {point} else {s.first},last:point,overflow:false};
}
record Estimate {reason:String,blocks:f64,first:Block,last:Block,rate:f64,rSquared:f64,value:f64,}
pub fn envelope(samples:List<f64>,r:Range,minFit:f64,rateOutput:Bool)->Estimate {
    let empty=Block{firstSample:0f64,rms:0f64};
    let fit=Fit{count:0f64,meanT:0f64,meanY:0f64,tt:0f64,yy:0f64,ty:0f64};
    let start=Envelope{fit:fit,first:empty,last:empty,overflow:false};
    let count=index(floor(f64_from_u32(length(samples))/f64_from_u32(r.size)));
    let result=repeat_until(count,start,fn(v)=>v.overflow,fn(i)=>fn(v)=>collect(samples,r,i,v));
    let f=result.fit;
    if result.overflow||f.count<3f64||f.tt<=0f64||f.yy<=0f64 {
        return Estimate{reason:if result.overflow {"measurement-overflow"} else {"insufficient-decay-evidence"},
            blocks:f.count,first:empty,last:empty,rate:0f64,rSquared:0f64,value:0f64};
    }
    let d=decay(f);
    let reason=if !(d.rate>0f64) {"envelope-does-not-decay"} else {if d.rSquared<minFit {"decay-fit-below-minimum"} else {""}};
    return Estimate{reason:reason,blocks:f.count,first:result.first,last:result.last,rate:d.rate,rSquared:d.rSquared,
        value:if rateOutput {d.rate} else {d.t60}};
}
