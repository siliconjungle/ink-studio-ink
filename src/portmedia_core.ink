module StudioMedia;
import "js_math.ink" as m;
import "js_number.ink" as num;

import "portmedia_raised.ink" as raised;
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
    var total:f64=0f64;
    var result:Buffer<f64>=Buffer.empty();
    result=result.push(1f64);
    for index in indices(count) {
        let lag=index+1;
        let error=repeat_until(width,0f64,fn(x)=>false,fn(i)=>fn(x)=>x+error_at(data,i,lag));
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
