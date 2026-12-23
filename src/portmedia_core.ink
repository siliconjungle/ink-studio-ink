module StudioMedia;
import "js_math.ink" as m;
import "js_number.ink" as num;

import "portmedia_raised.ink" as raised;
import "portmedia_models.ink" as models;
import "portmedia_gesture.ink" as gestures;
pub fn clock(time:f64,origin:f64,p:f64,q:f64,index:f64,automatic:Bool)->raised.Shape_bounds_0 {
    let frame=if automatic {raised.snapped((time-origin)*p/q)} else {index};
    return raised.bounds(frame,p,q,origin);
}
pub fn boundary(origin:f64,product:f64,p:f64,integral:Bool)->f64 {
    return if integral {origin+floor(product/p)} else {raised.snapped(origin+product/p)};
}
record Span { firstSample:f64,endSample:f64,sampleCount:f64,available:f64, }
pub fn span(a:f64,b:f64,total:f64)->Span {
    return Span{firstSample:a,endSample:b,sampleCount:b-a,available:m.max(0f64,m.min(b,total)-m.max(a,0f64))};
}
pub fn frames(end:f64,origin:f64,fps:f64,first:f64)->f64 {
    return m.max(0f64,ceil((end-origin)*fps)-first);
}
pub fn valid_audio(rate:f64,channels:f64,length:f64)->Bool {
    return rate>=1f64 && rate<=768000f64 && floor(rate)==rate && channels>=1f64 && channels<=64f64 && floor(channels)==channels && length<=32000000f64;
}

// The host supplies just the interleaved slice that overlaps the frame.
fn read(data:List<f64>,stride:u32,index:u32,channel:u32)->f64 {
    let base=index*stride;
    if channel<stride {return data.at_or(base+channel,0f64);}
    let sum=repeat_until(stride,0f64,fn(s)=>false,fn(j)=>fn(s)=>s+data.at_or(base+j,0f64));
    return sum/f64_from_u32(stride);
}
pub fn extract(data:List<f64>,stride:u32,count:u32,channel:u32)->List<f64> {
    return buffer_fill(count,0f64).freeze().map_indexed(fn(i)=>fn(x)=>read(data,stride,i,channel));
}
record Energy { sum:f64,power:f64,peak:f64, }
fn add(e:Energy,v:f64)->Energy {
    return Energy{sum:e.sum+v,power:e.power+v*v,peak:m.max(e.peak,m.abs(v))};
}
record Stats { power:f64,peak:f64,mean:f64,rms:f64, }
pub fn accumulate(data:List<f64>,stride:u32,count:u32,channel:u32,initial:Energy)->Energy {
    return repeat_until(count,initial,fn(s)=>false,fn(i)=>fn(s)=>add(s,read(data,stride,i,channel)));
}
pub fn stats(e:Energy,n:f64)->Stats {
    let denom=if n==0f64 {1f64} else {n};
    return Stats{power:e.power,peak:e.peak,mean:e.sum/denom,rms:sqrt(e.power/denom)};
}
record Level { rms:f64,peak:f64, }
pub fn level(rows:List<Stats>,n:f64)->Level {
    var power:f64=0f64;
    var peak:f64=0f64;
    for row in rows {
        power=power+row.power;
        peak=m.max(peak,row.peak);
    }
    return Level{rms:sqrt(power/(if n==0f64 {1f64} else {n})),peak:peak};
}

record Filter { cutoff:f64,radius:f64,cost:f64, }
pub fn filter(step:f64)->Filter {
    let cutoff=if step>1f64 {0.94f64/step} else {1f64};
    let radius=m.min(48f64,ceil(8f64/cutoff));
    return Filter{cutoff:cutoff,radius:radius,cost:if step==1f64 {2f64} else {radius*4f64}};
}
pub fn resample(left:List<f64>,right:List<f64>,start:f64,pos:f64,f:Filter)->List<f64> {
    var l:f64=0f64;
    var r:f64=0f64;
    var total:f64=0f64;
    var i:u32=0;
    for v in left {
        let x=start+f64_from_u32(i)-pos;
        let w=raised.sinc(x*f.cutoff)*raised.sinc(x/f.radius);
        l=l+w*v;
        r=r+w*right.at_or(i,0f64);
        total=total+w;
        i=i+1;
    }
    return [l/total,r/total];
}

// A plan is reusable across channels and frames. Reverse the input while
// applying the analysis window, then perform radix-two complex butterflies.
record Plan { n:u32, reverse:List<u32>, cosine:List<f64>, sine:List<f64>, weights:List<f64>, total:f64, }
fn weight(kind:String,t:f64)->f64 {
    if kind=="rect" {return 1f64;}
    if kind=="hann" {return 0.5f64-0.5f64*m.cos(t);}
    if kind=="hamming" {return 0.54f64-0.46f64*m.cos(t);}
    return 0.42f64-0.5f64*m.cos(t)+0.08f64*m.cos(2f64*t);
}
fn indices(n:u32)->List<u32> {
    return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(x)=>i);
}
pub fn plan(n:u32,kind:String)->Plan {
    let half=wrapping_shr(n,1);
    var rev:Buffer<u32>=buffer_fill(n,0);
    var weights:Buffer<f64>=Buffer.empty();
    var cs:Buffer<f64>=Buffer.empty();
    var sn:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    for i in indices(n) {
        let angle=6.283185307179586f64*f64_from_u32(i)/f64_from_u32(n);
        let w=weight(kind,angle);
        weights=weights.push(w);
        total=total+w;
        let j=wrapping_shr(rev.at_or(wrapping_shr(i,1),0),1)+word_and(i,1)*half;
        rev=rev.set(i,j);
        if i<half {
            cs=cs.push(m.cos(angle));
            sn=sn.push(-m.sin(angle));
        }
    }
    return Plan{n:n,reverse:rev.freeze(),cosine:cs.freeze(),sine:sn.freeze(),weights:weights.freeze(),total:total};
}
record Complex { x:f64,y:f64, }
fn rotate(p:Plan,j:u32,x:f64,y:f64)->Complex {
    let c=p.cosine.at_or(j,0f64);
    let s=p.sine.at_or(j,0f64);
    return Complex{x:x*c-y*s,y:x*s+y*c};
}
pub fn spectrum(data:List<f64>,p:Plan,flux:Bool)->List<f64> {
    var real:Buffer<f64>=buffer_fill(p.n,0f64);
    var index:u32=0;
    for dest in p.reverse {
        real=real.set(dest,data.at_or(index,0f64)*p.weights.at_or(index,0f64));
        index=index+1;
    }
    let half=wrapping_shr(p.n,1);
    let state=Signal{re:real,im:buffer_fill(p.n,0f64)};
    let result=repeat_until(16,state,fn(z)=>false,fn(k)=>fn(z)=>stage(p,z,k,half));
    return magnitudes(result,half,p.total,flux);
}
record Signal {re:Buffer<f64>,im:Buffer<f64>,}
fn stage(p:Plan,z:Signal,k:u32,half:u32)->Signal {
    let width:u32=wrapping_shl(1,k);
    if width>=p.n {return z;}
    let spacing=wrapping_shr(half,k);
    return repeat_until(half,z,fn(old)=>false,fn(i)=>fn(old)=>butterfly(p,old,i,width,spacing));
}
fn butterfly(p:Plan,z:Signal,i:u32,width:u32,spacing:u32)->Signal {
    let j=word_and(i,width-1);
    let a=i+i-j;
    let b=a+width;
    let v=rotate(p,j*spacing,z.re.at_or(b,0f64),z.im.at_or(b,0f64));
    let ar=z.re.at_or(a,0f64);
    let ai=z.im.at_or(a,0f64);
    return Signal{re:z.re.set(b,ar-v.x).set(a,ar+v.x),im:z.im.set(b,ai-v.y).set(a,ai+v.y)};
}
fn magnitudes(z:Signal,half:u32,total:f64,flux:Bool)->List<f64> {
    var bins:Buffer<f64>=Buffer.empty();
    for k in indices(half+1) {
        let x=z.re.at_or(k,0f64);
        let y=z.im.at_or(k,0f64);
        let magnitude=if flux {sqrt(x*x+y*y)} else {m.hypot(x,y)};
        let scale=if k>0 && k<half {2f64} else {1f64};
        bins=bins.push(magnitude*scale/total);
    }
    return bins.freeze();
}
pub fn dominant(data:List<f64>,hz:f64)->f64 {
    var best:f64=0f64;
    var index:f64=0f64;
    var i:f64=0f64;
    for v in data {
        if v>best {best=v;index=i;}
        i=i+1f64;
    }
    return index*hz;
}
pub fn band(data:List<f64>)->f64 {
    var peak:f64=0f64;
    for v in data {peak=m.max(peak,v);}
    return peak;
}
pub fn fft_size(count:f64)->f64 {
    return m.min(65536f64,m.pow(2f64,ceil(m.log2(m.max(32f64,count)))));
}
pub fn center(first:f64,count:f64,n:f64)->f64 {return first+floor((count-n)/2f64);}
pub fn limits(low:f64,high:f64,rate:f64,n:f64)->List<f64> {
    let hz=rate/n;
    return [ceil(low/hz),if high>=rate/2f64 {n/2f64+1f64} else {ceil(high/hz)}];
}


// YIN uses the caller's scratch precision when choosing the first clear dip.
fn error_at(data:List<f64>,i:u32,lag:u32)->f64 {
    let d=data.at_or(i,m.nan())-data.at_or(i+lag,m.nan());
    return d*d;
}
pub fn differences(data:List<f64>,width:u32,count:u32)->List<f64> {
    return window_diff(data,0,width,count);
}
fn window_diff(data:List<f64>,first:u32,width:u32,count:u32)->List<f64> {
    var total:f64=0f64;
    var result:Buffer<f64>=Buffer.empty();
    result=result.push(1f64);
    for index in indices(count) {
        let lag=index+1;
        let error=repeat_until(width,0f64,fn(x)=>false,fn(i)=>fn(x)=>x+error_at(data,first+i,lag));
        total=total+error;
        result=result.push(if total>1e-20f64 {error*f64_from_u32(lag)/total} else {1f64});
    }
    return result.freeze();
}
record Pitch {period:f64,confidence:f64,}
pub fn pitch(diff:List<f64>,low:u32,high:u32,threshold:f64)->Pitch {
    var period:f64=0f64;
    var error:f64=1f64;
    var limit:f64=f64_from_u32(high);
    for i in indices(high+1) {
        let lag=f64_from_u32(i);
        if i>=low && i>0 && lag<=limit {
            let a=diff.at_or(i-1,m.nan());
            let b=diff.at_or(i,m.nan());
            let c=diff.at_or(i+1,m.nan());
            let curve=a-2f64*b+c;
            if !(b>=threshold || b>a || b>c || curve<=0f64) {
                let fraction=m.max(-0.5f64,m.min(0.5f64,0.5f64*(a-c)/curve));
                let residual=m.max(0f64,b+0.5f64*(c-a)*fraction+0.5f64*curve*fraction*fraction);
                if !num.truthy(period) {limit=m.min(limit,floor(lag*1.8f64));}
                if !num.truthy(period) || (residual+0.028f64<error && residual<error*0.68f64) {
                    period=lag+fraction;
                    error=residual;
                }
            }
        }
    }
    return Pitch{period:period,confidence:1f64-error};
}

record Flux {levels:List<f64>,strength:f64,}
pub fn flux(bins:List<f64>,previous:List<f64>)->Flux {
    var levels:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var rise:f64=0f64;
    for v in bins {
        let level=m.log1p(8f64*v);
        let delta=m.max(0f64,level-previous.at_or(i,0f64));
        if i>0 {rise=rise+delta*delta;}
        levels=levels.push(level);
        i=i+1;
    }
    return Flux{levels:levels.freeze(),strength:sqrt(rise)};
}
pub fn attacks(values:List<f64>,history:u32,minimum:f64,sensitivity:f64)->List<u32> {
    var sum:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    var prev:f64=0f64;
    var i:u32=0;
    var hits:Buffer<u32>=Buffer.empty();
    for v in values {
        sum=sum.push(total);
        total=total+v;
        let a=if i>history {i-history} else {0};
        let b=if i>a+2 {i-2} else {a};
        let mean=(sum.at_or(b,0f64)-sum.at_or(a,0f64))/m.max(1f64,f64_from_u32(b-a));
        if v>prev && v>=values.at_or(i+1,0f64) && v>=minimum+sensitivity*mean {
            hits=hits.push(i);
        }
        prev=v;
        i=i+1;
    }
    return hits.freeze();
}
// The analysis slice includes one preceding sample plus half a window of
// pre-roll. Return -1 for padded tails with no measured increase.
fn accent(samples:List<f64>,i:u32)->f64 {
    return m.abs(samples.at_or(i+1,0f64)-0.75f64*samples.at_or(i,0f64));
}
fn energy(samples:List<f64>,first:u32,count:u32)->f64 {
    var power:f64=0f64;
    for i in indices(count) {
        let v=accent(samples,first+i);
        power=power+v*v;
    }
    return sqrt(power/m.max(1f64,f64_from_u32(count)));
}
fn crossing(data:List<f64>,start:u32,count:u32,threshold:f64)->u32 {
    return repeat_until(count,count,fn(found)=>found<count,fn(i)=>fn(found)=>
        if accent(data,start+i)>=threshold {i} else {count});
}
pub fn onset(data:List<f64>,half:u32,count:u32,step:u32,fallback:f64,tail:Bool,first:f64)->f64 {
    let baseline=energy(data,0,half);
    var peak:f64=baseline;
    var levels:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for j in indices(count) {
        if j==i {
            let level=energy(data,half+i,if count-i<step {count-i} else {step});
            levels=levels.push(level);
            peak=m.max(peak,level);
            i=i+step;
        }
    }
    if peak<baseline*1.45f64+0.001f64 {return if tail {-1f64} else {fallback};}
    let threshold=m.max(0.001f64,m.max(baseline*1.65f64,peak*0.045f64));
    var start:u32=0;
    var result:f64=fallback;
    var found:Bool=false;
    for level in levels.freeze() {
        if !found && level>=baseline+(peak-baseline)*0.16f64 {
            let n=if count-start<step {count-start} else {step};
            let offset=crossing(data,half+start,n,threshold);
            result=first+f64_from_u32(start)+f64_from_u32(if offset<n {offset} else {0});
            found=true;
        }
        start=start+step;
    }
    return result;
}


pub fn action(raw:f64,dead:f64,scale:f64,prior:f64)->f64 {
    let v=raised.level(raw,raised.Shape_level_0{deadZone:dead,scale:scale});
    return if m.abs(v)>m.abs(prior) {v} else {prior};
}
pub fn before(t:f64,at:f64,aligned:Bool,inclusive:Bool)->Bool {
    let equal=t==at || (aligned && m.abs(t-at)<=1.7763568394002505e-15f64*m.max(1f64,m.abs(at)));
    return if equal {inclusive} else {t<at};
}
pub fn valid_event(seconds:f64,exact:Bool,same:Bool,agrees:Bool,kind:String)->Bool {
    return seconds>=0f64 && seconds<=1e9f64 && (kind=="set" || kind=="pulse") && (same || (exact && agrees));
}
pub fn within(count:f64,added:f64,channels:f64,extra:f64)->Bool {
    return count+added<=100000f64 && channels+extra<=1024f64;
}
pub fn valid_cue(seconds:f64,agrees:Bool,length:u32)->Bool {
    return seconds>=0f64 && seconds<=1e9f64 && agrees && length>0 && length<=128;
}
pub fn detected(sample:f64,rate:f64,strength:f64,channel:f64)->Bool {
    return sample>=0f64 && sample<=32000000f64 && floor(sample)==sample &&
        rate>=1f64 && rate<=768000f64 && floor(rate)==rate && is_finite(strength) && strength>=0f64 &&
        channel>=0f64 && channel<=63f64 && floor(channel)==channel;
}
// Both edit APIs keep original row identities until the batch is complete.
// Bits denote time, timecode, name, value, event and any unknown field.
pub fn edit(op:String,present:Bool,fields:u32,music:Bool)->u32 {
    if op=="add" && !present && (if music {fields<8} else {fields==16}) {return 1;}
    if !present {return 0;}
    if op=="move" && fields<4 {return 2;}
    if music && op=="rename" && (fields==0 || fields==4) {return 3;}
    if !music && op=="set" && fields==8 {return 3;}
    if op=="delete" && fields==0 {return 4;}
    return 0;
}
pub fn transient_size(rate:f64)->f64 {
    return m.max(64f64,m.min(8192f64,m.pow(2f64,num.round(m.log2(rate*0.023f64)))));
}
pub fn select_hit(delta:f64,gap:f64,previous:f64,current:f64)->u32 {
    if delta>=gap {return 1;}
    return if current>previous {2} else {0};
}


// Stem energy is accumulated in channel-major order, without rounding
// intermediate channel RMS values.
pub fn stem_energy(values:List<f64>,initial:f64,peak:Bool)->f64 {
    var result:f64=initial;
    for v in values {
        result=if peak {m.max(result,m.abs(v))} else {result+v*v};
    }
    return result;
}
pub fn envelope(level:f64,count:f64,peak:Bool)->f64 {
    return if peak {level} else {sqrt(level/count)};
}
record Follower {attack:f64,release:f64,threshold:f64,reset:f64,enabled:Bool,}
record Gate {level:f64,open:Bool,}
pub fn follow(f:Follower,previous:f64,target:f64,was:Bool,rate:f64,dt:f64,last:Bool)->Gate {
    let response=if target>previous {f.attack} else {f.release};
    let blend=if response==0f64 {1f64} else {
        if last {-m.expm1(-dt/response)} else {-m.expm1(-1f64/(rate*response))}
    };
    let level=if blend==1f64 {target} else {previous+(target-previous)*blend};
    return Gate{level:level,open:f.enabled && level>=(if was {f.reset} else {f.threshold})};
}
pub fn release(f:Follower,recorded:f64,was:Bool,tail:f64)->Gate {
    let level=if tail==0f64 {recorded} else {
        if f.release==0f64 {0f64} else {recorded*m.exp(-tail/f.release)}
    };
    return Gate{level:level,open:was && level>=f.reset};
}
record Step {index:f64,check:Bool,}
pub fn step(time:f64,start:f64,rate:f64)->Step {
    let elapsed=(time-start)*rate;
    let nearest=num.round(elapsed);
    let precision=8.881784197001252e-16f64*m.max(1f64,m.max(m.abs(time)*rate,m.abs(start)*rate));
    let check=m.abs(elapsed-nearest)<=precision;
    return Step{index:if check {nearest} else {floor(elapsed)},check:check};
}
pub fn cue_budget(scanned:f64,imported:f64,limit:f64,time:f64)->Bool {
    return scanned<=100000f64 && !(imported>limit) && time<=1e9f64;
}


pub fn valid_ratio(n:f64,d:f64)->Bool {
    return m.abs(n)<=9007199254740991f64 && n==floor(n) && d>=1f64 && d<=9007199254740991f64 && d==floor(d);
}
pub fn normalized(samples:List<f64>)->Bool {
    var valid:Bool=true;
    for x in samples {valid=valid && x>=-1f64 && x<=1f64;}
    return valid;
}
pub fn valid_clock(time:f64,origin:f64,p:f64,q:f64,rational:Bool)->Bool {
    return m.abs(time)<=1e9f64 && m.abs(origin)<=1e9f64 && p>=0.001f64 && p<=1e9f64 &&
        q>=1f64 && q<=1e9f64 && floor(q)==q && (!rational || (p>=1f64 && floor(p)==p)) &&
        p/q>=0.001f64 && p/q<=1000f64;
}
pub fn binding(dead:f64,scale:f64)->Bool {
    return dead>=0f64 && dead<1f64 && m.abs(scale)<=1f64;
}


// Offline mixer meters. Host slices include 31 frames of overlap so each
// polyphase reconstruction sees exactly the same taps across chunk edges.
pub fn phases()->List<List<f64>> {
    return indices(7).map(fn(p)=>phase_weights(p));
}
fn phase_weights(p:u32)->List<f64> {
    let taps=indices(32).map(fn(i)=>raised.tap(f64_from_u32(p),f64_from_u32(i)));
    var sum:f64=0f64;
    for v in taps {sum=sum+v;}
    let denominator=sum;
    return taps.map(fn(v)=>v/denominator);
}
fn interpolate(samples:List<f64>,stride:u32,start:u32,taps:List<f64>)->f64 {
    var sum:f64=0f64;
    var pos:u32=start;
    for v in taps {
        sum=sum+v*samples.at_or(pos,0f64);
        pos=pos+stride;
    }
    return m.abs(sum);
}
pub fn reconstructed(samples:List<f64>,channels:u32,count:u32,kernels:List<List<f64>>,prior:f64)->f64 {
    var best:f64=prior;
    for i in indices(count) {
        for taps in kernels {
            best=m.max(best,interpolate(samples,channels,i,taps));
        }
    }
    return best;
}
record SamplePeak {maximum:f64,overs:u32,valid:Bool,}
pub fn sample_peak(samples:List<f64>,prev:SamplePeak)->SamplePeak {
    var peak:f64=prev.maximum;
    var overs:u32=prev.overs;
    for sample in samples {
        let x=m.abs(sample);
        if x>1f64 {overs=overs+1;}
        peak=m.max(peak,x);
    }
    return SamplePeak{maximum:peak,overs:overs,valid:peak<=3.4028234663852886e38f64};
}
pub fn decibels(value:f64)->f64 {return 20f64*m.log10(value);}
pub fn gain(value:f64)->f64 {return m.pow(10f64,value/20f64);}
record Powers {left:f64,right:f64,product:f64,mono:f64,peak:f64,}
fn balance(p:Powers,l:f64,r:f64)->Powers {
    let mix=(l+r)*0.5f64;
    return Powers{left:p.left+l*l,right:p.right+r*r,product:p.product+l*r,mono:p.mono+mix*mix,
        peak:m.max(p.peak,m.max(m.abs(l),m.abs(r)))};
}
pub fn powers(samples:List<f64>,stride:u32,count:u32,initial:Powers)->Powers {
    let offset=stride-1;
    return repeat_until(count,initial,fn(p)=>false,fn(i)=>fn(p)=>
        balance(p,samples.at_or(stride*i,0f64),samples.at_or(stride*i+offset,0f64)));
}
record StereoLevels {peak:f64,rms:f64,folded:f64,correlation:f64,}
pub fn stereo(p:Powers,frames:f64)->StereoLevels {
    let n=m.max(1f64,frames);
    return StereoLevels{peak:p.peak,rms:sqrt((p.left+p.right)/(2f64*n)),folded:sqrt(p.mono/n),
        correlation:m.max(-1f64,m.min(1f64,p.product/sqrt(p.left*p.right)))};
}

// Each channel owns a cascade of two delay pairs. Carry them across hops.
record Delay {a:f64,b:f64,}
record Filtered {value:f64,state:Delay,}
fn biquad(x:f64,c:List<f64>,s:Delay)->Filtered {
    let y=x*c.at_or(0,0f64)+s.a;
    let a=x*c.at_or(1,0f64)+s.b-c.at_or(3,0f64)*y;
    let b=x*c.at_or(2,0f64)-c.at_or(4,0f64)*y;
    return Filtered{value:y,state:Delay{a:a,b:b}};
}
record Cascade {shelf:Delay,high:Delay,}
record Weighted {value:f64,state:Cascade,}
fn weighted(x:f64,c:List<List<f64>>,s:Cascade)->Weighted {
    let mid=biquad(x,c.at_or(0,[]),s.shelf);
    let out=biquad(mid.value,c.at_or(1,[]),s.high);
    return Weighted{value:out.value,state:Cascade{shelf:mid.state,high:out.state}};
}
record Hop {left:Cascade,right:Cascade,energy:f64,}
pub fn start_hop()->Hop {
    let delay=Delay{a:0f64,b:0f64};
    let stage=Cascade{shelf:delay,high:delay};
    return Hop{left:stage,right:stage,energy:0f64};
}
pub fn hop_energy(samples:List<f64>,stereo_input:Bool,rate:f64,prev:Hop)->Hop {
    let c=raised.kfilters(rate);
    var left:Cascade=prev.left;
    var right:Cascade=prev.right;
    var second:Bool=false;
    var energy:f64=0f64;
    for x in samples {
        let out=weighted(x,c,if second {right} else {left});
        if second {right=out.state;} else {left=out.state;}
        energy=energy+out.value*out.value;
        second=stereo_input && !second;
    }
    return Hop{left:left,right:right,energy:energy};
}
fn block_energy(hops:List<f64>,i:u32)->f64 {
    return (hops.at_or(i,0f64)+hops.at_or(i+1,0f64)+hops.at_or(i+2,0f64)+hops.at_or(i+3,0f64))/4f64;
}
fn blocks(energies:List<f64>,tail:f64,frames:f64,hop:f64)->List<f64> {
    if length(energies)<4 {
        var whole:f64=0f64;
        for e in energies {whole=whole+e;}
        return [(whole+tail)/m.max(1f64,frames)];
    }
    let hops=energies.map(fn(v)=>v/hop);
    return indices(length(hops)-3).map(fn(i)=>block_energy(hops,i));
}
fn lufs(x:f64)->f64 {return -0.691f64+10f64*m.log10(x);}
pub fn loudness(energies:List<f64>,tail:f64,frames:f64,hop:f64)->f64 {
    let values=blocks(energies,tail,frames,hop);
    var sum:f64=0f64;
    var count:f64=0f64;
    for x in values {
        if lufs(x)>= -70f64 {sum=sum+x;count=count+1f64;}
    }
    if count==0f64 {return m.nan();}
    let relative=sum/count/10f64;
    var power:f64=0f64;
    var gated:f64=0f64;
    for x in values {
        if lufs(x)>= -70f64 && x>=relative {power=power+x;gated=gated+1f64;}
    }
    return lufs(power/gated);
}

record Band {a1:f64,a2:f64,a3:f64,k:f64,}
fn tuning(hz:f64,rate:f64)->Band {
    let g=m.tan(3.141592653589793f64*hz/rate);
    let k=1f64/0.7071067811865476f64;
    let a1=1f64/(1f64+g*(g+k));
    let a2=g*a1;
    return Band{a1:a1,a2:a2,a3:g*a2,k:k};
}
fn speaker_band(x:f64,c:Band,s:Delay,high:Bool)->Filtered {
    let v3=x-s.b;
    let v1=c.a1*s.a+c.a2*v3;
    let v2=s.b+c.a2*s.a+c.a3*v3;
    let y=if high {x-c.k*v1-v2} else {0f64*x+0f64*v1+v2};
    return Filtered{value:y,state:Delay{a:2f64*v1-s.a,b:2f64*v2-s.b}};
}
record Speaker {high:Delay,low:Delay,data:List<f64>,}
pub fn speaker(samples:List<f64>,rate:f64,lowHz:f64,highHz:f64,hi:Delay,lo:Delay)->Speaker {
    let high=tuning(lowHz,rate);
    let low=tuning(highHz,rate);
    var a:Delay=hi;
    var b:Delay=lo;
    var data:Buffer<f64>=Buffer.empty();
    for x in samples {
        let mid=speaker_band(x,high,a,true);
        let out=speaker_band(mid.value,low,b,false);
        a=mid.state;
        b=out.state;
        data=data.push(out.value);
    }
    return Speaker{high:a,low:b,data:data.freeze()};
}
pub fn adjust(samples:List<f64>,gain:f64,divide:Bool)->List<f64> {
    return samples.map(fn(x)=>if divide {x/gain} else {x*gain});
}
pub fn subtract(a:List<f64>,b:List<f64>)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x-b.at_or(i,0f64));
}
pub fn match_floor(target:f64,ceiling:f64,values:List<f64>,peaks:List<f64>)->f64 {
    var limit:f64=target;
    var i:u32=0;
    for value in values {
        limit=m.min(limit,value+ceiling-peaks.at_or(i,0f64));
        i=i+1;
    }
    return limit;
}
pub fn gain_db(matched:Bool,limit:f64,value:f64,ceiling:f64,peak:f64)->f64 {
    return if matched {limit-value} else {m.min(0f64,ceiling-peak)};
}
pub fn trim(ceiling:f64,peak:f64)->f64 {return ceiling/m.max(ceiling,peak);}



// Live capture converts MIDI bytes, pointer coordinates and microphone
// spectra to independent channels on the same exact recorder timeline.
record Midi {command:u32,channel:u32,value:f64,pulse:Bool,}
pub fn decode(status:u32,param:u32,data:u32)->Midi {
    let command=wrapping_shr(status,4);
    let bend=f64_from_u32(param)+f64_from_u32(data)*128f64-8192f64;
    var value:f64=f64_from_u32(data)/127f64;
    if command==8 {value=0f64;}
    if command==13 {value=f64_from_u32(param)/127f64;}
    if command==14 {value=bend/(if bend<0f64 {8192f64} else {8191f64});}
    return Midi{command:command,channel:word_and(status,15)+1,value:value,pulse:command==9 && value>0f64};
}
pub fn coordinate(x:f64,origin:f64,width:f64)->f64 {
    return m.max(0f64,m.min(1f64,(x-origin)/width));
}
record Gesture {pressure:f64,active:Bool,emit:Bool,}
pub fn gesture(phase:String,pressure:f64)->Gesture {
    let terminal=phase=="cancel" || phase=="end";
    return Gesture{pressure:if terminal {0f64} else {pressure},active:!terminal,emit:phase!="move"};
}
pub fn microphone(spectrum:List<f64>,rate:f64,size:f64,low:f64,high:f64)->f64 {
    let bin=rate/size;
    let first=ceil(low/bin);
    let end=ceil(high/bin);
    var highest:f64= -m.infinity();
    var i:f64=0f64;
    for v in spectrum {
        if i>=first && i<end {highest=m.max(highest,v);}
        i=i+1f64;
    }
    return m.pow(10f64,highest/20f64);
}


// One-shot bank geometry, resampling and shared/individual matching.
fn idx(v:f64)->u32 {return u32_from_f64(v).fold(fn(x)=>x,fn(unit)=>0);}
pub fn synthesize(model:String,units:List<f64>,key:f64,p:gestures.Settings,room:f64)->gestures.Sound {
    return gestures.synth(model,units,key,p,room);
}
pub fn frames_for(rate:f64,duration:f64)->f64 {return num.round(duration*rate);}
pub fn instrument_input(rate:f64,channels:f64,samples:f64)->Bool {
    return channels<=2f64 && rate>=8000f64 && rate<=96000f64 && samples>0f64 && samples/channels<=rate*15f64;
}
record ClipInput {rate:f64,frames:f64,}
record ClipSpan {startSample:f64,endSample:f64,step:f64,}
record Reel {clips:List<ClipSpan>,frames:f64,gap:f64,valid:Bool,}
pub fn reel(rows:List<ClipInput>,rate:f64,gapSeconds:f64)->Reel {
    let gap=num.round(gapSeconds*rate);
    var count:f64=0f64;
    var work:f64=0f64;
    var clips:Buffer<ClipSpan>=Buffer.empty();
    for row in rows {
        let step=row.rate/rate;
        let size=m.max(1f64,num.round(row.frames/step));
        clips=clips.push(ClipSpan{startSample:count,endSample:count+size,step:step});
        count=count+size+gap;
        work=work+size*filter(step).cost;
    }
    return Reel{clips:clips.freeze(),frames:count-gap,gap:gap,valid:count<=90f64*rate+gap && work<=1e8f64};
}
record Pair {l:f64,r:f64,}
fn stereo_read(data:List<f64>,channels:u32,i:u32)->Pair {
    let x=data.at_or(i*channels,0f64);
    return Pair{l:x,r:if channels==1 {x} else {data.at_or(i*channels+1,0f64)}};
}
fn stereo_sinc(data:List<f64>,channels:u32,pos:f64,f:Filter)->Pair {
    let base=floor(pos);
    if f.cutoff==1f64 && base==pos {return stereo_read(data,channels,idx(base));}
    let first=m.max(0f64,base-f.radius+1f64);
    let end=m.min(f64_from_u32(length(data))/f64_from_u32(channels),base+f.radius+1f64);
    var left:f64=0f64;
    var right:f64=0f64;
    var total:f64=0f64;
    for j in indices(idx(end-first)) {
        let x=first+f64_from_u32(j)-pos;
        let w=raised.sinc(x*f.cutoff)*raised.sinc(x/f.radius);
        let pair=stereo_read(data,channels,idx(first)+j);
        left=left+w*pair.l;
        right=right+w*pair.r;
        total=total+w;
    }
    return Pair{l:left/total,r:right/total};
}
record Playback {samples:List<f64>,power:f64,peak:f64,}
pub fn playback(data:List<f64>,channels:u32,step:f64,start:u32,count:u32,offset:u32,initial:f64,prior:f64)->Playback {
    let f=filter(step);
    var samples:Buffer<f64>=Buffer.empty();
    var power:f64=initial;
    var peak:f64=prior;
    for j in indices(count) {
        let pair=stereo_sinc(data,channels,f64_from_u32(start+j)*step-f64_from_u32(offset),f);
        samples=samples.push(pair.l).push(pair.r);
        power=power+pair.l*pair.l+pair.r*pair.r;
        peak=m.max(peak,m.max(m.abs(pair.l),m.abs(pair.r)));
    }
    return Playback{samples:samples.freeze(),power:power,peak:peak};
}
record ClipLevel {power:f64,peak:f64,}
record Heard {startSample:f64,endSample:f64,gain:f64,peak:f64,rms:f64,}
record MixLevels {clips:List<Heard>,sharedGain:f64,}
fn audition_level(clip:ClipSpan,x:ClipLevel,maxDb:f64,target:f64,limit:f64)->Heard {
    let rms=sqrt(x.power/((clip.endSample-clip.startSample)*2f64));
    return Heard{startSample:clip.startSample,endSample:clip.endSample,
        gain:models.audition_gain(maxDb,target,limit,rms,x.peak),peak:x.peak,rms:rms};
}
fn heard(row:Heard,amount:f64)->Heard {
    return Heard{startSample:row.startSample,endSample:row.endSample,gain:amount,peak:row.peak*amount,rms:row.rms*amount};
}
pub fn audition_levels(clips:List<ClipSpan>,levels:List<ClipLevel>,maxDb:f64,target:f64,limit:f64,shared:Bool)->MixLevels {
    let rows=clips.map_indexed(fn(i)=>fn(c)=>audition_level(c,levels.at_or(i,ClipLevel{peak:0f64,power:0f64}),maxDb,target,limit));
    var common:f64=m.infinity();
    for row in rows {if row.rms>0f64 {common=m.min(common,row.gain);}}
    let scale=if is_finite(common) {common} else {1f64};
    return MixLevels{clips:rows.map(fn(r)=>heard(r,if shared {scale} else {r.gain})),sharedGain:scale};
}

// Number(toFixed(d)) on bounded descriptor ranges. Resolve a product
// rounded to exactly .5 using the sign of its full-precision residual.
fn decimal(x:f64,factor:f64)->f64 {
    let mag=m.abs(x);
    let scaled=mag*factor;
    let base=floor(scaled);
    let fraction=scaled-base;
    let up=fraction>0.5f64 || (fraction==0.5f64 && m.fused(mag,factor,-scaled)>=0f64);
    let value=(if up {base+1f64} else {base})/factor;
    return if x<0f64 {-value} else {value};
}
record ProbeSettings {lowHz:f64,highHz:f64,threshold:f64,attackMs:f64,probeRate:f64,windowMs:f64,hopMs:f64,}
record Probe {mono:List<f64>,power:List<f64>,peak:f64,rate:f64,stride:f64,frames:f64,}
fn probe_sample(data:List<f64>,from:u32,stride:u32,channels:u32)->f64 {
    return repeat_until(stride,0f64,fn(x)=>false,fn(j)=>fn(x)=>
        x+data.at_or(from+j*channels,0f64)/f64_from_u32(stride));
}
fn downsample(data:List<f64>,channels:u32,frames:f64,clock:models.Shape_probe_0)->Probe {
    let energies=powers(data,channels,idx(frames),Powers{left:0f64,right:0f64,product:0f64,mono:0f64,peak:0f64});
    let channel:u32=if channels==2 && energies.right>energies.left {1} else {0};
    let stride=idx(clock.stride);
    let mono=indices(idx(clock.probeLength)).map(fn(i)=>probe_sample(data,i*stride*channels+channel,stride,channels));
    let peak=repeat_until(idx(frames),0f64,fn(x)=>false,fn(i)=>fn(x)=>m.max(x,m.abs(data.at_or(i*channels+channel,0f64))));
    var sum:f64=0f64;
    var power:Buffer<f64>=Buffer.empty();
    power=power.push(0f64);
    for x in mono {sum=sum+x*x;power=power.push(sum);}
    return Probe{mono:mono,power:power.freeze(),peak:peak,rate:clock.rate,stride:clock.stride,frames:frames};
}
record Voice {sample:f64,hz:f64,midi:f64,confidence:f64,weight:f64,}
record Region {fromSample:f64,toSample:f64,}
record Scan {noisy:Buffer<Region>,voiced:Buffer<Voice>,level:f64,active:f64,first:f64,last:Region,}
fn noisy(s:Scan,from:f64,to:f64)->Scan {
    let connected=s.last.toSample==from;
    let flush=s.last.toSample>0f64 && !connected;
    return Scan{noisy:if flush {s.noisy.push(s.last)} else {s.noisy},voiced:s.voiced,level:s.level,active:s.active,
        first:s.first,last:Region{fromSample:if connected {s.last.fromSample} else {from},toSample:to}};
}
fn probe_pitch(p:Probe,at:f64,l:models.Shape_lags_0,threshold:f64)->Pitch {
    let start=m.min(m.max(0f64,num.round(at+l.hop/2f64-l.width/2f64-l.max/3f64)),
        f64_from_u32(length(p.mono))-l.width-l.max-1f64);
    if start<0f64 {return Pitch{period:0f64,confidence:0f64};}
    let diff=window_diff(p.mono,idx(start),idx(l.width),idx(l.max)+1);
    return pitch(diff,idx(l.min),idx(l.max),threshold);
}
fn probe_step(p:Probe,l:models.Shape_lags_0,o:ProbeSettings,at:f64,s:Scan)->Scan {
    let n=f64_from_u32(length(p.mono));
    let end=m.min(n,at+l.hop);
    let rms=sqrt(m.max(0f64,p.power.at_or(idx(end),0f64)-p.power.at_or(idx(at),0f64))/(end-at));
    let level=m.max(s.level,rms);
    if rms<m.max(0.0015f64,p.peak*0.075f64) {
        return Scan{noisy:s.noisy,voiced:s.voiced,level:level,active:s.active,first:s.first,last:s.last};
    }
    let sample=at*p.stride;
    let first=if s.active==0f64 {sample} else {s.first};
    let result=probe_pitch(p,at,l,o.threshold);
    let hz=p.rate/result.period;
    if result.period>0f64 && hz>=o.lowHz && hz<=o.highHz {
        let center=m.min(p.frames-1f64,sample+floor((end-at)*p.stride/2f64));
        let row=Voice{sample:center,hz:hz,midi:models.midi(hz),confidence:result.confidence,weight:rms*result.confidence};
        return Scan{noisy:s.noisy,voiced:s.voiced.push(row),level:level,active:s.active+1f64,first:first,last:s.last};
    }
    return noisy(Scan{noisy:s.noisy,voiced:s.voiced,level:level,active:s.active+1f64,first:first,last:s.last},
        sample,if end==n {p.frames} else {end*p.stride});
}


fn empty_voice()->Voice {return Voice{sample:0f64,hz:0f64,midi:0f64,confidence:0f64,weight:0f64};}
fn voice_rank(rows:List<Voice>,row:Voice)->u32 {
    var rank:u32=0;
    for v in rows {
        if v.midi<row.midi || (v.midi==row.midi && v.sample<row.sample) {rank=rank+1;}
    }
    return rank;
}
record Root {hz:f64,midi:f64,suggestedNote:f64,confidence:f64,spreadCents:f64,}
fn root_estimate(rows:List<Voice>,fraction:f64)->Root {
    var sorted:Buffer<Voice>=buffer_fill(length(rows),empty_voice());
    var total:f64=0f64;
    for v in rows {
        sorted=sorted.set(voice_rank(rows,v),v);
        total=total+v.weight;
    }
    let order=sorted.freeze();
    let span=order.at_or(length(rows)-1,empty_voice()).midi-order.at_or(0,empty_voice()).midi;
    var middle:f64=0f64;
    var candidate:Voice=empty_voice();
    for v in order {
        if middle<total/2f64 {candidate=v;}
        middle=middle+v.weight;
    }
    var agreeing:f64=0f64;
    var periodic:f64=0f64;
    for v in order {
        if m.abs(v.midi-candidate.midi)<=0.65f64 {agreeing=agreeing+v.weight;}
        periodic=periodic+v.confidence*v.weight;
    }
    return Root{hz:decimal(candidate.hz,1000f64),midi:decimal(candidate.midi,1000f64),suggestedNote:num.round(candidate.midi),
        confidence:decimal(periodic/total*sqrt(agreeing/total*fraction),1000f64),spreadCents:decimal(100f64*span,10f64)};
}
record Track {sample:f64,hz:f64,confidence:f64,}
record Analysis {root:Root,voicedFraction:f64,peak:f64,peakRms:f64,protectedFrames:f64,pitchTrack:List<Track>,noisy:List<Region>,}
fn analyzed(p:Probe,s:Scan,attack:f64)->Analysis {
    let rows=s.voiced.freeze();
    let fraction=f64_from_u32(length(rows))/m.max(1f64,s.active);
    let empty=Root{hz:0f64,midi:0f64,suggestedNote:0f64,confidence:0f64,spreadCents:0f64};
    let root=if fraction>=0.2f64 {root_estimate(rows,fraction)} else {empty};
    let spans=if s.last.toSample>0f64 {s.noisy.push(s.last)} else {s.noisy};
    let protected=if p.peak>0f64 {m.min(p.frames,s.first+attack)} else {0f64};
    return Analysis{root:root,voicedFraction:decimal(fraction,1000f64),peak:p.peak,peakRms:s.level,
        protectedFrames:protected,pitchTrack:rows.map(fn(v)=>Track{sample:v.sample,hz:decimal(v.hz,1000f64),
        confidence:decimal(v.confidence,1000f64)}),noisy:spans.freeze()};
}
pub fn pitch_bounds(rate:f64,probeRate:f64,high:f64,low:f64)->Bool {
    return high>low && high<=models.probe(rate,probeRate,0f64).rate*0.4f64;
}
pub fn instrument_take(data:List<f64>,rate:f64,channels:u32,o:ProbeSettings)->Analysis {
    let frames=f64_from_u32(length(data))/f64_from_u32(channels);
    let c=models.probe(rate,o.probeRate,frames);
    let p=downsample(data,channels,frames,c);
    let l=models.lags(c.rate,o.highHz,o.lowHz,o.windowMs,o.hopMs,c.probeLength);
    let initial=Scan{noisy:Buffer.empty(),voiced:Buffer.empty(),level:0f64,active:0f64,first:0f64,last:Region{fromSample:0f64,toSample:0f64}};
    let scan=repeat_until(idx(ceil(c.probeLength/l.hop)),initial,fn(s)=>false,
        fn(i)=>fn(s)=>probe_step(p,l,o,f64_from_u32(i)*l.hop,s));
    return analyzed(p,scan,num.round(rate*o.attackMs/1000f64));
}

record ToneLevel {rms:f64,peak:f64,brightness:f64,}
fn tone_level(data:List<f64>,channels:u32,rate:f64,start:u32)->ToneLevel {
    let weight=1f64-m.exp(-6.283185307179586f64*1600f64/rate);
    var low:Buffer<f64>=buffer_fill(channels,0f64);
    var power:f64=0f64;
    var high:f64=0f64;
    var peak:f64=0f64;
    var c:u32=0;
    for i in indices(length(data)-start) {
        let x=data.at_or(start+i,0f64);
        let prior=low.at_or(c,0f64);
        let y=prior+weight*(x-prior);
        low=low.set(c,y);
        power=power+x*x;
        high=high+(x-y)*(x-y);
        peak=m.max(peak,m.abs(x));
        c=if c+1==channels {0} else {c+1};
    }
    return ToneLevel{rms:sqrt(power/f64_from_u32(length(data)-start)),peak:peak,
        brightness:m.min(1f64,sqrt(high/(if power==0f64 {1f64} else {power})))};
}
record Slice {full:ToneLevel,tail:ToneLevel,tailAt:f64,frames:f64,}
pub fn slice_levels(data:List<f64>,channels:u32,rate:f64)->Slice {
    let frames=f64_from_u32(length(data))/f64_from_u32(channels);
    let tail=floor(frames*2f64/3f64);
    return Slice{full:tone_level(data,channels,rate,0),tail:tone_level(data,channels,rate,idx(tail)*channels),tailAt:tail,frames:frames};
}
fn median_track(rows:List<Track>,start:u32,count:u32)->f64 {
    let empty=Track{sample:0f64,hz:0f64,confidence:0f64};
    let order=indices(count).map(fn(i)=>f64_bits(rows.at_or(start+i,empty).hz)).sort();
    return f64_from_bits(order.at_or(wrapping_shr(count,1),0));
}
fn motion(rows:List<Track>,rate:f64,frames:f64)->f64 {
    let count=length(rows);
    if count<4 {return m.nan();}
    let empty=Track{sample:0f64,hz:0f64,confidence:0f64};
    if rows.at_or(count-1,empty).sample-rows.at_or(0,empty).sample<m.min(rate*0.12f64,frames*0.35f64) {return m.nan();}
    let third=idx(floor(f64_from_u32(count)/3f64));
    let delta=12f64*m.log2(median_track(rows,count-third,third)/median_track(rows,0,third));
    return decimal(m.max(-48f64,m.min(48f64,delta)),100000f64);
}
record Descriptor {duration:f64,pitchMotion:f64,tailRoughness:f64,brightness:f64,tailLevel:f64,attackRate:f64,}
pub fn descriptor(s:Slice,rate:f64,track:List<Track>,ranges:List<Region>,attacks:f64)->Descriptor {
    var noisy_tail:f64=0f64;
    for row in ranges {noisy_tail=noisy_tail+m.max(0f64,row.toSample-m.max(s.tailAt,row.fromSample));}
    let rough=0.8f64*noisy_tail/(s.frames-s.tailAt)+0.2f64*s.tail.brightness;
    let relative=s.tail.rms/(if s.full.rms==0f64 {1f64} else {s.full.rms});
    return Descriptor{duration:s.frames/rate,pitchMotion:motion(track,rate,s.frames),
        tailRoughness:decimal(m.min(1f64,m.max(0f64,rough)),100000f64),brightness:decimal(s.full.brightness,100000f64),
        tailLevel:decimal(m.max(-120f64,m.min(24f64,decibels(relative))),100000f64),
        attackRate:decimal(m.min(1000f64,attacks*rate/s.frames),100000f64)};
}


// Rank the corpus in Ink. IDs are compared as UTF-16 units to preserve
// JavaScript's ordering even for non-BMP text. Indexed output lets the ABI
// retain additional caller-owned fields and the identity of nested records.
record Target {value:f64,weight:f64,tolerance:f64,}
record Entry {id:List<u32>,values:List<f64>,fields:List<List<String>>,}
record Score {index:u32,distance:f64,distances:List<f64>,}
fn matches(entry:Entry,filters:List<String>)->Bool {
    var found:Bool=true;
    var i:u32=0;
    for filter_value in filters {
        let choices=entry.fields.at_or(i,[]);
        var hit:Bool=false;
        for v in choices {hit=hit || v==filter_value;}
        found=found && hit;
        i=i+1;
    }
    return found;
}
fn distances(entry:Entry,targets:List<Target>,index:u32)->Score {
    var parts:Buffer<f64>=Buffer.empty();
    var weight:f64=0f64;
    var sum:f64=0f64;
    var i:u32=0;
    for t in targets {
        let x=entry.values.at_or(i,m.nan());
        let delta=if is_nan(x) {1f64} else {m.min(1f64,m.abs(x-t.value)/t.tolerance)};
        let part=decimal(t.weight*delta,100000f64);
        sum=sum+part;
        parts=parts.push(part);
        weight=weight+t.weight;
        i=i+1;
    }
    return Score{index:index,distance:if weight>0f64 {decimal(sum/weight,100000f64)} else {0f64},distances:parts.freeze()};
}
fn earlier(a:List<u32>,b:List<u32>)->Bool {
    let count=if length(a)<length(b) {length(a)} else {length(b)};
    let pos=repeat_until(count,count,fn(v)=>v<count,fn(i)=>fn(v)=>if a.at_or(i,0)!=b.at_or(i,0) {i} else {count});
    return if pos<count {a.at_or(pos,0)<b.at_or(pos,0)} else {length(a)<length(b)};
}
fn id_at(entries:List<Entry>,i:u32)->List<u32> {
    return entries.at_or(i,Entry{id:[],values:[],fields:[]}).id;
}
fn first_score(entries:List<Entry>,a:Score,b:Score)->Bool {
    if a.distance!=b.distance {return a.distance<b.distance;}
    return earlier(id_at(entries,a.index),id_at(entries,b.index));
}
fn merge_scores(rows:List<Score>,entries:List<Entry>,width:u32)->List<Score> {
    var out:Buffer<Score>=Buffer.empty();
    var left:u32=0;
    var right:u32=width;
    var split:u32=width;
    let empty=Score{index:0,distance:0f64,distances:[]};
    for i in indices(length(rows)) {
        if i==split+width {
            left=i;
            right=i+width;
            split=right;
        }
        let a=rows.at_or(left,empty);
        let b=rows.at_or(right,empty);
        if left<split && (right>=length(rows) || right>=split+width || first_score(entries,a,b)) {
            out=out.push(a);
            left=left+1;
        } else {
            out=out.push(b);
            right=right+1;
        }
    }
    return out.freeze();
}
record Search {total:u32,items:List<Score>,}
pub fn search_bank(entries:List<Entry>,filters:List<String>,targets:List<Target>,offset:u32,limit:u32)->Search {
    var hits:Buffer<Score>=Buffer.empty();
    var i:u32=0;
    for entry in entries {
        if matches(entry,filters) {hits=hits.push(distances(entry,targets,i));}
        i=i+1;
    }
    let rows=hits.freeze();
    let total=length(rows);
    let one:u32=1;
    let sorted=repeat_until(14,rows,fn(v)=>false,fn(k)=>fn(v)=>
        if wrapping_shl(one,k)<total {merge_scores(v,entries,wrapping_shl(1,k))} else {v});
    let end=if offset+limit<total {offset+limit} else {total};
    let count=if end>offset {end-offset} else {0};
    return Search{total:total,items:indices(count).map(fn(j)=>sorted.at_or(offset+j,Score{index:0,distance:0f64,distances:[]}))};
}


pub fn gesture_hint(word:String)->models.Hint {return models.hint(word);}
// Bound each ABI transfer to just the required PCM interval plus filter taps.
record ReadRange {first:u32,end:u32,}
pub fn read_range(step:f64,start:u32,count:u32,frames:u32)->ReadRange {
    let radius=filter(step).radius;
    let first=m.max(0f64,floor(f64_from_u32(start)*step)-radius+1f64);
    let end=m.min(f64_from_u32(frames),floor(f64_from_u32(start+count-1)*step)+radius+1f64);
    return ReadRange{first:idx(first),end:idx(end)};
}


// Bounded instrument takes are already resident in Ink. Keep their transient
// scan, refinement and gap selection in the same program as the YIN track.
record Detection {size:u32,hop:u32,count:u32,minGap:f64,minStrength:f64,sensitivity:f64,take:List<u32>,}
record Recording {samples:List<f64>,channels:u32,frames:f64,rate:f64,}
fn recorded(r:Recording,first:f64,count:u32,c:u32)->List<f64> {
    return indices(count).map(fn(i)=>if first+f64_from_u32(i)<0f64 {0f64}
        else {read(r.samples,r.channels,idx(first+f64_from_u32(i)),c)});
}
record Rise {strength:List<f64>,channel:List<u32>,}
fn channel_flux(r:Recording,d:Detection,p:Plan,c:u32,prior:Rise)->Rise {
    var state:List<f64>=[];
    var strength:Buffer<f64>=Buffer.empty();
    var channel:Buffer<u32>=Buffer.empty();
    for i in indices(d.count) {
        let first=f64_from_u32(i*d.hop)-f64_from_u32(d.size)/2f64;
        let bins=spectrum(recorded(r,first,d.size,c),p,true);
        let frame=flux(bins,state);
        state=frame.levels;
        let before=prior.strength.at_or(i,0f64);
        strength=strength.push(m.max(frame.strength,before));
        channel=channel.push(if frame.strength>before {c} else {prior.channel.at_or(i,c)});
    }
    return Rise{strength:strength.freeze(),channel:channel.freeze()};
}
record Detected {sample:f64,strength:f64,}
fn refine_hit(r:Recording,d:Detection,v:Rise,i:u32)->Detected {
    let center=f64_from_u32(i*d.hop);
    let half=f64_from_u32(d.size)/2f64;
    let first=m.max(0f64,center-2f64*f64_from_u32(d.hop));
    let end=m.min(r.frames,center+half+1f64);
    let step=idx(m.max(1f64,num.round(r.rate*0.0015f64)));
    let data=recorded(r,first-half-1f64,idx(end-first+half+1f64),v.channel.at_or(i,0));
    let fallback=m.max(0f64,m.min(r.frames-1f64,center));
    let sample=onset(data,idx(half),idx(end-first),step,fallback,center+half>r.frames,first);
    return Detected{sample:sample,strength:v.strength.at_or(i,0f64)};
}
fn select_attacks(hits:List<Detected>,gap:f64)->List<Detected> {
    let order=hits.map_indexed(fn(i)=>fn(h)=>wrapping_shl(word_widen_u32_to_u64(idx(h.sample)),32) | word_widen_u32_to_u64(i)).sort();
    let empty=Detected{sample: -1f64,strength:0f64};
    var selected:Buffer<Detected>=Buffer.empty();
    var last:Detected=empty;
    for key in order {
        let row=hits.at_or(word_narrow_u64_to_u32(key),empty);
        if row.sample>=0f64 {
            if last.sample<0f64 {last=row;} else {
                let choice=select_hit(row.sample-last.sample,gap,last.strength,row.strength);
                if choice==1 {selected=selected.push(last);}
                if choice>0 {last=row;}
            }
        }
    }
    return if last.sample<0f64 {[]} else {selected.push(last).freeze()};
}
fn transient_track(r:Recording,d:Detection)->List<Detected> {
    let p=plan(d.size,"hann");
    var fluxes:Rise=Rise{strength:[],channel:[]};
    for c in d.take {fluxes=channel_flux(r,d,p,c,fluxes);}
    let history=idx(m.max(4f64,num.round(0.24f64*r.rate/f64_from_u32(d.hop))));
    let frames=attacks(fluxes.strength,history,d.minStrength,d.sensitivity);
    let all=fluxes;
    let hits=frames.map(fn(i)=>refine_hit(r,d,all,i));
    return select_attacks(hits,m.max(1f64,ceil(d.minGap*r.rate)));
}
record TakeResult {analysis:Analysis,attacks:List<Detected>,}
pub fn analyze_take(data:List<f64>,rate:f64,channels:u32,o:ProbeSettings,d:Detection)->TakeResult {
    let recording=Recording{samples:data,channels:channels,frames:f64_from_u32(length(data))/f64_from_u32(channels),rate:rate};
    return TakeResult{analysis:instrument_take(data,rate,channels,o),attacks:transient_track(recording,d)};
}
record Description {full:ToneLevel,analysis:Analysis,attacks:u32,features:Descriptor,}
pub fn describe_take(data:List<f64>,rate:f64,channels:u32,o:ProbeSettings,d:Detection)->Description {
    let s=slice_levels(data,channels,rate);
    let pcm=if s.full.peak>0f64 && s.full.peak!=1f64 {adjust(data,s.full.peak,true)} else {data};
    let result=analyze_take(pcm,rate,channels,o,d);
    let a=result.analysis;
    let count=length(result.attacks);
    return Description{full:s.full,analysis:a,attacks:count,features:descriptor(s,rate,a.pitchTrack,a.noisy,f64_from_u32(count))};
}

// Shared spectral flatness along the active interval, suppressed near
// confident pitch estimates. Accumulate channel powers before taking logs.
record Periodicity {sample:f64,confidence:f64,}
record Texture {sample:f64,roughness:f64,}
fn texture_at(r:Recording,p:Plan,sample:f64,lo:u32,width:u32,track:List<Periodicity>)->Texture {
    var powers:Buffer<f64>=buffer_fill(width,0f64);
    for c in indices(r.channels) {
        let data=recorded(r,sample-f64_from_u32(p.n)/2f64,p.n,c);
        let bins=spectrum(data,p,false);
        for i in indices(width) {
            let b=bins.at_or(i+lo,0f64);
            let previous=powers.at_or(i,0f64);
            powers=powers.set(i,previous+b*b/f64_from_u32(r.channels));
        }
    }
    var energy:f64=0f64;
    var logarithm:f64=0f64;
    for power in powers.freeze() {
        energy=energy+power;
        logarithm=logarithm+m.log(power+0.000000000001f64);
    }
    let average=energy/f64_from_u32(width);
    let flatness=if average>0.00000000001f64 {m.exp(logarithm/f64_from_u32(width))/(average+0.000000000001f64)} else {0f64};
    var periodicity:f64=0f64;
    for row in track {
        let proximity=m.max(0f64,1f64-m.abs(row.sample-sample)/(r.rate*0.043f64));
        periodicity=m.max(periodicity,proximity*row.confidence);
    }
    let rough=m.min(1f64,sqrt(flatness*1.65f64)*(1f64-0.68f64*periodicity));
    return Texture{sample:sample,roughness:decimal(rough,1000000f64)};
}
pub fn texture(r:Recording,start:f64,end:f64,track:List<Periodicity>)->List<Texture> {
    let span=end-start;
    if span<r.rate*0.015f64 {return [];}
    let size=m.pow(2f64,num.round(m.log2(r.rate*0.034f64)));
    let p=plan(idx(size),"hann");
    let step=r.rate/size;
    let lo=ceil(330f64/step);
    let hi=m.min(size/2f64,floor(10500f64/step));
    let count=m.max(2f64,m.min(65f64,m.min(span,1f64+ceil(span/(r.rate*0.018f64)))));
    var rows:Buffer<Texture>=Buffer.empty();
    for i in indices(idx(count)) {
        let sample=start+num.round(f64_from_u32(i)*(span-1f64)/(count-1f64));
        rows=rows.push(texture_at(r,p,sample,idx(lo),idx(hi-lo+1f64),track));
    }
    return rows.freeze();
}

// Gesture envelopes retain the measured sample grid through projection and
// ranking. All published measurements follow the six-place decimal ABI.
record Measure {fromSample:f64,toSample:f64,rms:f64,brightness:f64,}
record Envelope {timeline:List<Measure>,hop:f64,peak:f64,start:f64,end:f64,}
fn six(x:f64)->f64 {return decimal(x,1000000f64);}
pub fn pitch_ceiling(rate:f64,probe_rate:f64)->f64 {
    return m.min(4800f64,m.min(rate*0.4f64,probe_rate*0.4f64));
}
record EnvelopeBand {left:f64,right:f64,power:f64,high:f64,}
fn envelope_band(r:Recording,first:u32,count:u32,weight:f64,prior:EnvelopeBand)->EnvelopeBand {
    var left:f64=prior.left;
    var right:f64=prior.right;
    var power:f64=0f64;
    var high:f64=0f64;
    for i in indices(count) {
        let x=r.samples.at_or(first+i,0f64);
        let second=r.channels==2 && i!=wrapping_shr(i,1)*2;
        let last=if second {right} else {left};
        let next=last+(x-last)*weight;
        if second {right=next;} else {left=next;}
        power=power+x*x;
        high=high+(x-next)*(x-next);
    }
    return EnvelopeBand{left:left,right:right,power:power,high:high};
}
pub fn measured_envelope(r:Recording,db:f64)->Envelope {
    let hop=m.max(1f64,m.max(num.round(r.rate*0.006f64),ceil(r.frames/256f64)));
    let weight=1f64-m.exp(-2f64*3.141592653589793f64*1500f64/r.rate);
    var state:EnvelopeBand=EnvelopeBand{left:0f64,right:0f64,power:0f64,high:0f64};
    var timeline:Buffer<Measure>=Buffer.empty();
    var peak:f64=0f64;
    for k in indices(idx(ceil(r.frames/hop))) {
        let start=f64_from_u32(k)*hop;
        let end=m.min(r.frames,start+hop);
        let count=(end-start)*f64_from_u32(r.channels);
        state=envelope_band(r,idx(start)*r.channels,idx(count),weight,state);
        let rms=sqrt(state.power/count);
        peak=m.max(peak,rms);
        let brightness=if state.power==0f64 {0f64} else {m.min(1f64,sqrt(state.high/state.power))};
        timeline=timeline.push(Measure{fromSample:start,toSample:end,rms:six(rms),brightness:six(brightness)});
    }
    let rows=timeline.freeze();
    let threshold=peak*gain(db);
    var first:f64=r.frames;
    var last:f64=0f64;
    for row in rows {
        if row.rms>=threshold {first=m.min(first,row.fromSample);last=row.toSample;}
    }
    return Envelope{timeline:rows,hop:hop,peak:if peak>0.000001f64 {six(peak)} else {0f64},start:first,end:last};
}
record Contour {sample:f64,midi:f64,confidence:f64,}
fn miditone(hz:f64)->f64 {return 69f64+12f64*m.log2(hz/440f64);}
fn middle_hz(x:f64,before:f64,after:f64,a:Bool,b:Bool)->f64 {
    if a && b {return m.min(m.max(before,after),m.max(m.min(before,after),x));}
    if a {return m.max(x,before);}
    return if b {m.max(x,after)} else {x};
}
fn smooth_track(rows:List<Track>,rate:f64)->List<Contour> {
    var out:Buffer<Contour>=Buffer.empty();
    var index:u32=0;
    for x in rows {
        let before=rows.at_or(if index>0 {index-1} else {index},x);
        let after=rows.at_or(index+1,x);
        let left=x.sample-before.sample;
        let right=after.sample-x.sample;
        if (index>0 && left<=rate*0.13f64) || (index+1<length(rows) && right<=rate*0.13f64) {
            let actual=middle_hz(x.hz,before.hz,after.hz,index>0 && left<=rate*0.11f64,index+1<length(rows) && right<=rate*0.11f64);
            out=out.push(Contour{sample:x.sample,midi:six(miditone(actual)),confidence:x.confidence});
        }
        index=index+1;
    }
    return out.freeze();
}
fn timbre_order(values:List<f64>,keys:List<u32>)->List<u32> {
    let entries=keys.map(fn(i)=>Entry{id:[i],values:[],fields:[]});
    let rows=values.map_indexed(fn(i)=>fn(x)=>Score{index:i,distance:x,distances:[]});
    let one:u32=1;
    let sorted=repeat_until(13,rows,fn(v)=>false,fn(k)=>fn(v)=>if wrapping_shl(one,k)<length(rows) {
        merge_scores(v,entries,wrapping_shl(one,k))} else {v});
    return sorted.map(fn(x)=>x.index);
}
record Interval {fromSample:f64,toSample:f64,}
record Accent {sample:f64,strength:f64,range:Interval,}
record Features {pitchTrack:List<Contour>,attacks:List<Accent>,tail:f64,midi:f64,}
pub fn features(e:Envelope,rate:f64,confidence:f64,track:List<Track>,hits:List<Detected>,override_tail:Bool,tail:f64)->Features {
    var adjacent:Buffer<Track>=Buffer.empty();
    for x in track {
        if x.sample>=e.start && x.sample<e.end && x.confidence>=confidence {adjacent=adjacent.push(x);}
    }
    let pitches=smooth_track(adjacent.freeze(),rate);
    let attacks=accents(e,rate,hits);
    let start=if override_tail {tail} else {decay_start(e,attacks)};
    var sum:f64=0f64;
    var n:f64=0f64;
    for x in pitches {if x.sample>=start {sum=sum+x.midi;n=n+1f64;}}
    return Features{pitchTrack:pitches,attacks:attacks,tail:start,midi:if n>=2f64 {six(sum/n)} else {-1f64}};
}
fn accents(e:Envelope,rate:f64,hits:List<Detected>)->List<Accent> {
    var window:Buffer<Detected>=Buffer.empty();
    for x in hits {
        if x.sample>=m.max(0f64,e.start-e.hop) && x.sample<e.end-1f64 {window=window.push(x);}
    }
    let eligible=window.freeze();
    let empty=Detected{sample:e.start,strength:0f64};
    let by_power=timbre_order(eligible.map(fn(x)=>-x.strength),eligible.map(fn(x)=>idx(x.sample)));
    let count=if length(eligible)<24 {length(eligible)} else {24};
    let strongest=indices(count).map(fn(i)=>eligible.at_or(by_power.at_or(i,0),empty));
    let chronological=timbre_order(strongest.map(fn(x)=>x.sample),indices(count));
    let first=strongest.at_or(chronological.at_or(0,0),empty);
    var selected:Buffer<Detected>=Buffer.empty();
    if count==0 || first.sample-e.start>num.round(0.035f64*rate) {selected=selected.push(empty);}
    for i in chronological {selected=selected.push(strongest.at_or(i,empty));}
    let chosen=selected.freeze();
    let peak=m.max(0.000001f64,strongest.at_or(0,empty).strength);
    return accent_rows(chosen,peak,rate,e.end);
}
fn accent_rows(chosen:List<Detected>,peak:f64,rate:f64,end:f64)->List<Accent> {
    let attacks=chosen.map_indexed(fn(i)=>fn(x)=>Accent{sample:x.sample,strength:six(x.strength/peak),
        range:Interval{fromSample:x.sample,toSample:m.max(x.sample+1f64,m.min(end,m.min(x.sample+num.round(rate*0.063f64),
            chosen.at_or(i+1,Detected{sample:end,strength:0f64}).sample)))}});
    return attacks;
}
fn decay_start(e:Envelope,attacks:List<Accent>)->f64 {
    let empty=Accent{sample:e.start,strength:0f64,range:Interval{fromSample:e.start,toSample:e.end}};
    let earliest=m.max(e.start,attacks.at_or(length(attacks)-1,empty).sample);
    let target=earliest+num.round((e.end-earliest)*0.51f64);
    var rms:f64=-1f64;
    var at:f64=target;
    for x in e.timeline {
        if x.toSample>earliest && x.fromSample<e.end && x.rms>rms {rms=x.rms;at=x.fromSample;}
    }
    var faded:f64=e.end;
    for x in e.timeline {
        if x.fromSample>=m.max(target,at) && x.fromSample<e.end-e.hop && x.rms<0.68f64*rms {
            faded=m.min(faded,x.fromSample);
        }
    }
    return m.min(e.end-1f64,m.max(e.start,if faded<e.end {faded} else {target}));
}

record Signature {timeline:List<Measure>,start:f64,end:f64,attack:f64,tail:f64,peak:f64,}
record Mark {level:f64,tone:f64,}
fn measure_at(rows:List<Measure>,sample:f64)->Measure {
    let last=length(rows)-1;
    let blank=Measure{fromSample:0f64,toSample:0f64,rms:0f64,brightness:0f64};
    let i=repeat_until(last,last,fn(pos)=>pos<last,fn(j)=>fn(pos)=>if rows.at_or(j,blank).toSample>sample {j} else {last});
    return rows.at_or(i,blank);
}
fn marks(p:Signature)->List<Mark> {
    let edge=m.min(p.tail,m.min(p.attack,p.start+(p.end-p.start)*0.28f64));
    let points=[p.start,edge,p.tail,p.end];
    var result:Buffer<Mark>=Buffer.empty();
    for i in indices(3) {
        let start=points.at_or(i,0f64);
        let span=points.at_or(i+1,0f64)-start;
        for t in [0f64,0.25f64,0.5f64,0.75f64,1f64] {
            let x=measure_at(p.timeline,start+span*t);
            result=result.push(Mark{level:m.min(1f64,x.rms/p.peak),tone:x.brightness});
        }
    }
    return result.freeze();
}
record Match {index:u32,distance:f64,attack:f64,body:f64,tail:f64,}
fn match_phase(actual:List<Mark>,b:List<Mark>,start:u32,gain_weight:f64,tone_weight:f64)->f64 {
    var sum:f64=0f64;
    let empty=Mark{level:0f64,tone:0f64};
    for j in indices(5) {
        let x=actual.at_or(start+j,empty);
        let y=b.at_or(start+j,empty);
        let delta=x.level-y.level;
        let tone=x.tone-y.tone;
        sum=sum+sqrt((gain_weight*(delta*delta)+tone_weight*(tone*tone))/(gain_weight+tone_weight));
    }
    return six(sum/5f64);
}
pub fn match_gestures(target:Signature,others:List<Signature>,keys:List<u32>,loud:f64,tone:f64)->List<Match> {
    let wanted=marks(target);
    var rows:Buffer<Match>=Buffer.empty();
    var i:u32=0;
    for p in others {
        let actual=marks(p);
        let attack=match_phase(actual,wanted,0,loud,tone);
        let body=match_phase(actual,wanted,5,loud,tone);
        let tail=match_phase(actual,wanted,10,loud,tone);
        rows=rows.push(Match{index:i,distance:six((attack+body+tail)/3f64),attack:attack,body:body,tail:tail});
        i=i+1;
    }
    let scores=rows.freeze();
    let order=timbre_order(scores.map(fn(x)=>x.distance),keys);
    return order.map(fn(k)=>scores.at_or(k,Match{index:0,distance:0f64,attack:0f64,body:0f64,tail:0f64}));
}
