module StudioMediaFit;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;
fn size(xs:List<f64>)->f64 {return f64_from_u32(length(xs));}
fn value(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
fn mean(xs:List<f64>)->f64 {
    var sum:f64=0f64;
    for x in xs {sum=sum+x;}
    return sum/size(xs);
}
fn select(samples:List<f64>,channels:u32)->u32 {
    var power:f64=0f64;
    var other:f64=0f64;
    var i:u32=0;
    for x in samples {
        if channels==1 || word_and(i,1)==0 {power=power+x*x;} else {other=other+x*x;}
        i=i+1;
    }
    return if other>power {1} else {0};
}
fn rms(xs:List<f64>,first:u32,end:u32)->f64 {
    var energy:f64=0f64;
    for i in core.indices(end-first) {
        let x=value(xs,i+first);
        energy=energy+x*x;
    }
    return sqrt(energy/f64_from_u32(end-first));
}
record Bounds {first:u32,last:u32,audible:Bool,}
fn bounds(xs:List<f64>,stride:f64)->Bounds {
    let count=core.idx(ceil(size(xs)/stride));
    let blocks=core.indices(count).map(fn(i)=>rms(xs,i*core.idx(stride),core.idx(m.min(f64_from_u32(i+1)*stride,size(xs)))));
    let top=core.band(blocks);
    var first:f64=size(xs);
    var last:f64=0f64;
    var index:f64=0f64;
    for level in blocks {
        if level>=top*0.045f64 {
            first=m.min(first,m.max(0f64,(index-1f64)*stride));
            last=m.min(size(xs),(index+2f64)*stride);
        }
        index=index+1f64;
    }
    return Bounds{first:core.idx(first),last:core.idx(last),audible:top>=1e-7f64};
}
record Signal {signal:List<f64>,channel:u32,firstSample:u32,endSample:u32,sourcePeak:f64,audible:Bool,}
pub fn isolate(samples:List<f64>,channels:u32,rate:f64)->Signal {
    let channel=select(samples,channels);
    let raw=core.indices(core.idx(size(samples)/f64_from_u32(channels))).map(fn(i)=>value(samples,i*channels+channel));
    let dc=mean(raw);
    let xs=raw.map(fn(x)=>x-dc);
    let span=bounds(xs,m.max(1f64,n.round(rate*0.005f64)));
    let body=core.indices(span.last-span.first).map(fn(i)=>value(xs,i+span.first));
    let peak=core.band(body.map(fn(x)=>m.abs(x)));
    let signal=if span.audible {body.map(fn(x)=>x*0.85f64/peak)} else {[]};
    return Signal{signal:signal,channel:channel,firstSample:span.first,endSample:span.last,sourcePeak:peak,audible:span.audible};
}
record Scan {phase:f64,at:f64,spectrum:List<f64>,amplitude:f64,}
record Analysis {step:f64,rows:List<Scan>,}
fn scan(signal:List<f64>,plan:core.Plan,phase:f64,bins:u32,half:f64)->Scan {
    let at=n.round(phase*(size(signal)-1f64));
    let start=at-f64_from_u32(plan.n)*0.5f64;
    let data=core.indices(plan.n).map(fn(i)=>if f64_from_u32(i)+start<0f64 {0f64} else {value(signal,core.idx(f64_from_u32(i)+start))});
    let spectrum=core.spectrum(data,plan,false);
    let amplitude=rms(signal,core.idx(m.max(0f64,at-half)),core.idx(m.min(size(signal),at+half+1f64)));
    return Scan{phase:phase,at:at,spectrum:core.indices(bins).map(fn(i)=>value(spectrum,i)),amplitude:amplitude};
}
pub fn scans(signal:List<f64>,rate:f64)->Analysis {
    let width=core.fft_size(rate*0.058f64);
    let plan=core.plan(core.idx(width),"hann");
    let step=rate/width;
    let bins=core.idx(m.min(width/2f64+1f64,floor(16000f64/step)+1f64));
    let half=m.max(1f64,n.round(size(signal)/rate*rate/32f64));
    return Analysis{step:step,rows:core.indices(17).map(fn(i)=>scan(signal,plan,f64_from_u32(i)/16f64,bins,half))};
}
record Peak {bin:f64,level:f64,}
pub fn local_peak(xs:List<f64>,at:u32)->Peak {
    let a=m.log(value(xs,at-1)+1e-12f64);
    let b=m.log(value(xs,at)+1e-12f64);
    let c=m.log(value(xs,at+1)+1e-12f64);
    let curve=a-2f64*b+c;
    let offset=if curve<0f64 {m.max(-0.5f64,m.min(0.5f64,0.5f64*(a-c)/curve))} else {0f64};
    return Peak{bin:f64_from_u32(at)+offset,level:m.exp(b-0.25f64*(a-c)*offset)};
}
record Band {power:f64,weighted:f64,}
pub fn band(xs:List<f64>,step:f64,low:f64,high:f64,peaks:List<f64>)->Band {
    var power:f64=0f64;
    var weighted:f64=0f64;
    var bin:f64=0f64;
    for x in xs {
        if bin>=ceil(low/step) && bin<ceil(high/step) {
            var skip:Bool=false;
            for peak in peaks {if m.abs(bin-peak)<=2f64 {skip=true;}}
            if !skip {
                let energy=x*x/3f64;
                power=power+energy;
                weighted=weighted+energy*m.log(bin*step);
            }
        }
        bin=bin+1f64;
    }
    return Band{power:power,weighted:weighted};
}
record Attack {frames:f64,time:f64,samples:List<f64>,}
pub fn attack(signal:List<f64>,rate:f64,ms:f64)->Attack {
    let frames=m.min(size(signal),m.max(2f64,n.round(rate*ms/1000f64)));
    let fade=m.min(frames/2f64,rate*0.014f64);
    let samples=core.indices(core.idx(frames)).map(fn(i)=>value(signal,i)*m.min(1f64,m.max(0f64,(frames-f64_from_u32(i)-1f64)/fade)));
    return Attack{frames:frames,time:frames/rate,samples:samples};
}

fn t60(xs:List<f64>,ys:List<f64>)->f64 {
    if length(xs)<3 || value(ys,length(ys)-1)> -0.54f64 {return 0f64;}
    let cx=mean(xs);
    let cy=mean(ys);
    var xx:f64=0f64;
    var yy:f64=0f64;
    var xy:f64=0f64;
    for i in core.indices(length(xs)) {
        let dx=value(xs,i)-cx;
        let dy=value(ys,i)-cy;
        xx=xx+dx*dx;
        yy=yy+dy*dy;
        xy=xy+dx*dy;
    }
    if xy<0f64 && xx>0f64 && yy>0f64 && xy*xy/(xx*yy)>0.62f64 {
        return m.max(0.035f64,m.min(3f64,-m.log(1000f64)*xx/xy));
    }
    return 0f64;
}
pub fn decay(levels:List<f64>,duration:f64)->f64 {
    let highest=core.band(levels);
    var xs:Buffer<f64>=Buffer.empty();
    var ys:Buffer<f64>=Buffer.empty();
    var first:Bool=true;
    var active:Bool=true;
    var step:f64=0f64;
    for level in levels {
        if level==highest {first=false;}
        if !first && level<highest*0.06f64 {active=false;}
        if !first && active {
            xs=xs.push(step*duration/(size(levels)-1f64));
            ys=ys.push(m.log(level/highest));
            step=step+1f64;
        }
    }
    return t60(xs.freeze(),ys.freeze());
}
pub fn average(rows:List<Scan>,bins:u32)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for index in core.indices(bins) {
        var power:f64=0f64;
        for row in rows {
            let x=value(row.spectrum,index);
            power=power+x*x;
        }
        out=out.push(sqrt(power/f64_from_u32(length(rows))));
    }
    return out.freeze();
}
fn nearby(xs:List<f64>,bin:u32)->f64 {
    return m.max(value(xs,bin-1),m.max(value(xs,bin),value(xs,bin+1)));
}
record Harmonic {index:f64,bins:List<f64>,levels:List<f64>,strength:f64,}
pub fn harmonic(rows:List<Scan>,trajectory:List<f64>,step:f64,index:f64,evidence:List<Bool>)->Harmonic {
    let bins=trajectory.map(fn(hz)=>n.round(hz*index/step));
    var levels:Buffer<f64>=Buffer.empty();
    var sum:f64=0f64;
    var i:u32=0;
    for row in rows {
        let bin=value(bins,i);
        let x=if bin<2f64 || bin>=size(row.spectrum)-3f64 || !evidence.at_or(i,true) {0f64} else {nearby(row.spectrum,core.idx(bin))};
        levels=levels.push(x);
        sum=sum+x*x;
        i=i+1;
    }
    return Harmonic{index:index,bins:bins,levels:levels.freeze(),strength:sqrt(sum/f64_from_u32(i))};
}
