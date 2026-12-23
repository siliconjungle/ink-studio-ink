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
