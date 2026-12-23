module StudioMedia;
import "js_math.ink" as m;
import "js_number.ink" as num;

import "portmedia_raised.ink" as raised;
record Clock { frame:f64, fps:f64, start:f64, end:f64, }
pub fn clock(time:f64,origin:f64,p:f64,q:f64,index:f64,automatic:Bool)->Clock {
    let frame=if automatic {raised.snapped((time-origin)*p/q)} else {index};
    return Clock{frame:frame,fps:p/q,start:origin+frame*q/p,end:origin+(frame+1f64)*q/p};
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
    let mag=m.abs(raw);
    let v=if mag<=dead {0f64} else {m.sign(raw)*(mag-dead)/(1f64-dead)*scale};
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
