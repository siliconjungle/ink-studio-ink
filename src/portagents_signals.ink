module StudioPhysicalSignals;
import "portagents_contract.ink" as c;
import "portagents_boundary.ink" as b;
import "portagents_motionmath.ink" as motion;
import "js_math.ink" as m;

pub fn id(name:String)->Bool {return c.identifier(name,false);}
pub fn integer(value:f64,lo:f64,hi:f64)->Bool {return c.integer(value,lo,hi);}
pub fn pointer(units:List<u32>)->b.Pointer {return b.pointer(units);}
pub fn safe(key:String)->Bool {return b.safe(key);}
pub fn arrayKey(key:String)->Bool {
    let size=string_byte_len(key);
    if size==0||(size>1&&string_byte_at(key,0).fold(fn(v)=>v==48,fn(u)=>false)) {return false;}
    return repeat_until(size,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>string_byte_at(key,i).fold(fn(v)=>v>=48&&v<=57,fn(u)=>false));
}
pub fn calibrated(samples:List<f64>,scale:f64)->List<f64> {return samples.map(fn(x)=>x*scale);}
pub fn scale(value:f64,factor:f64)->f64 {return value*factor;}
pub fn cadence(rate:f64,start:f64,frames:f64)->Bool {
    return integer(rate,1f64,192000f64)&&integer(start,0f64,9007199254740991f64)&&
        integer(frames,1f64,2000000f64)&&integer(start+frames,1f64,9007199254740991f64);
}
pub fn pcm(rate:f64,start:f64,samples:f64,channels:f64)->Bool {
    return integer(rate,1f64,192000f64)&&integer(channels,1f64,8f64)&&
        integer(start,0f64,9007199254740991f64)&&samples<=32000000f64&&
        integer(samples/channels,0f64,32000000f64)&&integer(start+samples/channels,0f64,9007199254740991f64);
}
pub fn normalized(samples:List<f64>)->Bool {
    return foldl(samples,true,fn(x)=>fn(ok)=>ok&&x>= -1f64&&x<=1f64);
}
pub fn mapRange(raw:f64,lo:f64,hi:f64,start:f64,end:f64,shape:String,exponent:f64)->f64 {
    return motion.mapRange(raw,lo,hi,start,end,shape,exponent);
}
record Window {first:f64,last:f64,used:f64,count:f64,single:Bool,outside:Bool,valid:Bool,}
pub fn window(start:f64,end:f64,origin:f64,frames:f64,components:f64,stat:String,padded:Bool)->Window {
    let first=m.max(start,origin);
    let last=m.min(end,origin+frames);
    let used=m.max(0f64,last-first);
    let count=if padded {end-start} else {used};
    let single=stat=="first"||stat=="last";
    let at=if stat=="first" {if padded {start} else {first}} else {(if padded {end} else {last})-1f64};
    return Window{first:(if single {at} else {first})-origin,last:(if single {at+1f64} else {last})-origin,
        used:used,count:count,single:single,outside:single&&(at<first||at>=last),valid:count*components<=2000000f64};
}
record Accum {sum:f64,min:f64,max:f64,peak:f64,}
pub fn initial()->Accum {return Accum{sum:0f64,min:f64_from_bits(9218868437227405312),max:f64_from_bits(18442240474082181120),peak:0f64};}
pub fn channel(data:List<f64>,stride:u32,selection:u32)->List<f64> {
    if selection>stride {return data;}
    var out:Buffer<f64>=Buffer.empty();
    var sum:f64=0f64;
    var i:u32=0;
    for value in data {
        if i==selection {out=out.push(value);}
        if selection==stride {sum=sum+value;}
        i=i+1;
        if i==stride {
            if selection==stride {out=out.push(sum/f64_from_u32(stride));}
            i=0;sum=0f64;
        }
    }
    return out.freeze();
}
pub fn accumulate(prior:Accum,data:List<f64>,rms:Bool)->Accum {
    var sum:f64=prior.sum;
    var low:f64=prior.min;
    var high:f64=prior.max;
    var peak:f64=prior.peak;
    for value in data {
        sum=sum+(if rms {value*value} else {value});
        low=m.min(low,value);
        high=m.max(high,value);
        peak=m.max(peak,m.abs(value));
    }
    return Accum{sum:sum,min:low,max:high,peak:peak};
}
pub fn statistic(s:Accum,w:Window,stat:String,components:f64)->f64 {
    if stat=="min" {return if w.used<w.count {m.min(0f64,s.min)} else {s.min};}
    if stat=="max" {return if w.used<w.count {m.max(0f64,s.max)} else {s.max};}
    if stat=="peak" {return s.peak;}
    let mean=s.sum/(w.count*components);
    return if stat=="rms" {sqrt(mean)} else {mean};
}

record Pickup {step:f64,cost:f64,order:u32,}
pub fn pickup(kind:String,mode:String,inputRate:f64,rate:f64)->Pickup {
    let step=inputRate/rate;
    let width=8f64/(if step>1f64 {0.94f64/step} else {1f64});
    let cost=if inputRate==rate {2f64} else {4f64*m.min(48f64,ceil(width))};
    let order:u32=if mode=="direct"||kind==mode {0} else {if kind=="displacement"&&mode=="acceleration" {2} else {1}};
    return Pickup{step:step,cost:cost,order:order};
}
record Propagation {gain:f64,delaySamples:f64,}
pub fn path(gain:f64,acoustic:f64,samples:f64,seconds:f64,travel:f64,rate:f64)->Propagation {
    let delay=if samples<0f64 {seconds*rate} else {samples};
    return Propagation{gain:gain*acoustic,delaySamples:delay+travel*rate};
}
pub fn velocity(value:f64,previous:f64,rate:f64)->f64 {return (value-previous)*rate;}
record Samples {value:f64,velocity:f64,pcm:List<f64>,valid:Bool,}
pub fn convert(data:List<f64>,prior:f64,initialVelocity:f64,rate:f64,order:u32,scale:f64)->Samples {
    var value:f64=prior;
    var speed:f64=initialVelocity;
    var out:Buffer<f64>=Buffer.empty();
    var valid:Bool=true;
    for next in data {
        let current=velocity(next,value,rate);
        let sample=if order==0 {next} else {if order==1 {current} else {(current-speed)*rate}};
        let result=sample*scale;
        valid=valid&&is_finite(result);
        out=out.push(result);
        value=next;
        speed=current;
    }
    return Samples{value:value,velocity:speed,pcm:out.freeze(),valid:valid};
}
record Phase {index:f64,phase:f64,positions:List<f64>,}
pub fn positions(index:f64,phase:f64,rate:f64,step:f64,size:f64,frames:u32)->Phase {
    var pos:f64=index;
    var rem:f64=phase;
    var result:Buffer<f64>=Buffer.empty();
    for unused in buffer_fill(frames,0).freeze() {
        result=result.push(if pos>=0f64&&pos<size {pos+rem/rate} else {-1f64});
        let next=rem+step;
        let carry=floor(next/rate);
        pos=pos+carry;
        rem=next-carry*rate;
    }
    return Phase{index:pos,phase:rem,positions:result.freeze()};
}
record Pan {whole:f64,prior:f64,fraction:f64,left:f64,right:f64,stereo:Bool,}
pub fn pan(delay:f64,gain:f64,pan:f64,channels:u32)->Pan {
    let whole=floor(delay);
    let left=if channels==1 {gain} else {gain*(1f64-m.max(0f64,pan))};
    return Pan{whole:whole,prior:whole+1f64,fraction:delay-whole,left:left,right:gain*(1f64+m.min(0f64,pan)),stereo:channels==2};
}
record Stem {bus:List<f64>,samples:List<f64>,}
pub fn stem(data:List<f64>,prior:List<f64>,bus:List<f64>,p:Pan)->Stem {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for value in data {
        let x=value*(1f64-p.fraction)+(if p.fraction==0f64 {0f64} else {prior.at_or(i,0f64)*p.fraction});
        out=out.push(x*p.left);
        if p.stereo {out=out.push(x*p.right);}
        i=i+1;
    }
    let samples=out.freeze();
    return Stem{samples:samples,bus:bus.map_indexed(fn(j)=>fn(x)=>x+samples.at_or(j,0f64))};
}
pub fn mix(source:List<f64>,paths:List<f64>,dry:f64,wet:f64)->List<f64> {
    return source.map_indexed(fn(i)=>fn(x)=>dry*x+wet*paths.at_or(i,0f64));
}
record Audio {samples:List<f64>,peak:f64,valid:Bool,}
pub fn monitor(data:List<f64>,prior:f64,gain:f64)->Audio {
    let samples=calibrated(data,gain);
    let peak=foldl(samples,prior,fn(x)=>fn(prev)=>m.max(prev,m.abs(x)));
    return Audio{samples:samples,peak:peak,valid:peak<=1f64};
}
