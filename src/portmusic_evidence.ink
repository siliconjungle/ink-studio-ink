module StudioMusicEvidence;
import "portmusic_measurements.ink" as r;
import "portmusic_clock.ink" as clock;
import "js_math.ink" as m;
import "js_number.ink" as number;

pub fn valid_ratio(n:f64,d:f64)->Bool {return clock.valid_ratio(n,d);}
pub fn seconds(first:f64,end:f64,rate:f64)->r.Shape_seconds_0 {return r.seconds(first,end,rate);}
pub fn indices(first:f64,end:f64,channels:f64)->r.Shape_indices_0 {return r.indices(first,end,channels);}
fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
fn sinc(x:f64)->f64 {
    let a=3.141592653589793f64*x;
    return if x==0f64 {1f64} else {m.sin(a)/a};
}
fn coefficient(phase:f64,i:u32)->f64 {
    let x=(phase+1f64)/8f64+16f64-1f64-f64_from_u32(i);
    let w=3.141592653589793f64*x/16f64;
    return sinc(x)*(0.42f64+0.5f64*m.cos(w)+0.08f64*m.cos(2f64*w));
}
fn kernel(phase:f64)->List<f64> {
    let buf:Buffer<f64>=Buffer.empty();
    let taps=repeat_until(32,buf,fn(s)=>false,fn(i)=>fn(s)=>s.push(coefficient(phase,i))).freeze();
    let sum=foldl(taps,0f64,fn(x)=>fn(s)=>s+x);
    return taps.map(fn(x)=>x/sum);
}
pub fn phases()->List<List<f64>> {
    let ids:List<f64>=[0f64,1f64,2f64,3f64,4f64,5f64,6f64];
    return ids.map(fn(i)=>kernel(i));
}
// Evaluate all seven intersample phases over the padded frame interval.
fn interval(values:List<f64>,stride:u32,at:u32,weights:List<List<f64>>,prior:f64)->f64 {
    var best:f64=m.max(prior,m.abs(values.at_or(at+15*stride,0f64)));
    for phase in weights {
        var y:f64=0f64;
        var i:u32=at;
        for w in phase {y=y+w*values.at_or(i,0f64);i=i+stride;}
        best=m.max(best,m.abs(y));
    }
    return best;
}
pub fn peak(values:List<f64>,stride:u32,count:u32,weights:List<List<f64>>,prior:f64)->f64 {
    return repeat_until(count,prior,fn(x)=>false,fn(i)=>fn(x)=>interval(values,stride,i,weights,x));
}
record Energy {left:f64,right:f64,cross:f64,peak:f64,clipped:u32,offset:u32,}
fn add_frame(values:List<f64>,channels:u32,base:u32,i:u32,e:Energy)->Energy {
    let l=values.at_or(i*channels,0f64);
    let right=if channels==2 {values.at_or(i*channels+1,0f64)} else {l};
    let magnitude=m.max(m.abs(l),m.abs(right));
    return Energy{left:e.left+l*l,right:e.right+right*right,cross:e.cross+l*right,
        peak:if magnitude>e.peak {magnitude} else {e.peak},
        offset:if magnitude>e.peak {base+i} else {e.offset},clipped:if magnitude>1f64 {e.clipped+1} else {e.clipped}};
}
pub fn accumulate(values:List<f64>,channels:u32,base:u32,prior:Energy)->Energy {
    return repeat_until(quot_or(length(values),channels,0),prior,fn(s)=>false,
        fn(i)=>fn(s)=>add_frame(values,channels,base,i,s));
}
fn db(x:f64)->f64 {return if x>0f64 {10f64*m.log10(x)} else {f64_from_bits(18442240474082181120)};}
record Summary {samplePeakDbFS:f64,truePeakDbTP:f64,clippedFrames:u32,peakOffset:u32,hasPeak:Bool,
    rmsDbFS:f64,correlation:f64,correlated:Bool,monoLossDb:f64,monoNull:Bool,}
pub fn summary(e:Energy,true_peak:f64,frames:f64)->Summary {
    let levels=r.levels(e.left,e.right,e.cross,frames);
    return Summary{samplePeakDbFS:db(e.peak*e.peak),truePeakDbTP:db(true_peak*true_peak),clippedFrames:e.clipped,
        peakOffset:e.offset,hasPeak:e.peak>0f64,rmsDbFS:db(levels.power),correlation:levels.correlation,
        correlated:e.left!=0f64 && e.right!=0f64,monoLossDb:db(levels.mono/levels.stereo),monoNull:levels.monoNull};
}

pub fn frames(first:f64,last:f64,rate:f64,ms:f64)->f64 {
    return r.frame_count(r.Shape_frame_count_0{first:first,last:last},rate,ms);
}
pub fn block_size(rate:f64)->f64 {return r.block_size(rate);}
pub fn energy(values:List<f64>)->f64 {
    return sqrt(foldl(values,0f64,fn(x)=>fn(s)=>s+x*x)/f64_from_u32(length(values)));
}
record Onset {found:Bool,sample:f64,peak:f64,}
pub fn onset(values:List<f64>,first:f64,block:f64)->Onset {
    let peak=foldl(values,0f64,fn(x)=>fn(s)=>m.max(s,x));
    let threshold=m.max(0.00001f64,peak*0.1f64);
    var found:Bool=false;
    var i:u32=0;
    var sample:f64=0f64;
    for x in values {
        if !found && x>=threshold && values.at_or(i+1,x)>=threshold {
            sample=first+f64_from_u32(i)*block;
            found=true;
        }
        i=i+1;
    }
    return Onset{found:found && peak>=1e-5f64,sample:sample,peak:peak};
}
record Timing {trigger:f64,grid:f64,delay:f64,latency:f64,}
pub fn timing(start:f64,beat_time:f64,rate:f64,hit:f64)->Timing {
    let trigger=number.negate(floor(number.negate(start*rate-1e-7f64)));
    let grid=r.grid_sample(beat_time,rate);
    return Timing{trigger:trigger,grid:grid,delay:r.milliseconds(trigger,grid,rate),latency:r.milliseconds(hit,trigger,rate)};
}
pub fn offsets(base:f64,latency:f64,keep:f64)->List<f64> {
    if latency<keep+3f64 {return [];}
    return r.candidate_offsets(base,latency,keep);
}
record Trial {take:Bool,done:Bool,}
pub fn trial(peak:f64,original:f64,latency:f64,initial:f64,best:f64,keep:f64)->Trial {
    if peak<original*0.72f64 || latency>=initial-3f64 {return Trial{take:false,done:false};}
    let distance=m.abs(latency-keep);
    return Trial{take:distance<m.abs(best-keep),done:distance<=2f64};
}

record Focus {start:f64,end:f64,overlap:f64,}
pub fn hot(rows:List<Focus>,start:f64,end:f64)->u32 {
    var level:f64=0f64;
    var hit:u32=0;
    var i:u32=0;
    for row in rows {
        i=i+1;
        if row.start>=start && row.end<=end && row.overlap>level {
            hit=i;
            level=row.overlap;
        }
    }
    return if level>=0.25f64 {hit} else {0};
}
pub fn gain(peaks:List<f64>)->f64 {
    let peak=foldl(peaks,1e-10f64,fn(x)=>fn(s)=>m.max(s,x));
    return m.min(1f64,0.89125f64/peak);
}
pub fn scale(values:List<f64>,gain:f64)->List<f64> {return values.map(fn(x)=>x*gain);}
pub fn mono(values:List<f64>)->List<f64> {
    let start:Buffer<f64>=Buffer.empty();
    return repeat_until(quot_or(length(values),2,0),start,fn(s)=>false,
        fn(i)=>fn(s)=>s.push((values.at_or(2*i,0f64)+values.at_or(2*i+1,0f64))*0.5f64)).freeze();
}

// Cue analysis uses five constant-Q bands, sampled in eighths of a beat.
pub fn centers(rate:f64)->List<f64> {
    return [95f64,260f64,700f64,1800f64,m.min(4600f64,number.round(rate*0.39f64))];
}
pub fn divisions(start:f64,end:f64)->List<f64> {
    var points:Buffer<f64>=Buffer.empty();
    for i in 0..8 {points=points.push(start+(end-start)*f64_from_u32(i)/8f64);}
    return points.push(end).freeze();
}
record Coeff {a:f64,b:f64,c:f64,k:f64,}
pub fn tune(hz:f64,rate:f64)->Coeff {
    let g=m.tan(3.141592653589793f64*hz/rate);
    let k=1f64/0.88f64;
    let a=1f64/(1f64+g*(g+k));
    let b=g*a;
    return Coeff{a:a,b:b,c:g*b,k:k};
}
record Channel {one:f64,two:f64,output:f64,}
fn advance(input:f64,previous:Channel,f:Coeff)->Channel {
    let v3=input-previous.two;
    let v1=f.a*previous.one+f.b*v3;
    let v2=previous.two+f.b*previous.one+f.c*v3;
    return Channel{one:2f64*v1-previous.one,two:2f64*v2-previous.two,output:f.k*v1};
}
record Filter {left:Channel,right:Channel,power:f64,}
pub fn initial()->Filter {
    let blank=Channel{one:0f64,two:0f64,output:0f64};
    return Filter{left:blank,right:blank,power:0f64};
}
fn tick(values:List<f64>,channels:u32,i:u32,f:Coeff,s:Filter)->Filter {
    let x=values.at_or(i*channels,0f64);
    let y=if channels==2 {values.at_or(i*channels+1,0f64)} else {x};
    let l=advance(x,s.left,f);
    let right=advance(y,s.right,f);
    return Filter{left:l,right:right,power:s.power+(l.output*l.output+right.output*right.output)*0.5f64};
}
pub fn filter(values:List<f64>,channels:u32,f:Coeff,s:Filter)->Filter {
    return repeat_until(quot_or(length(values),channels,0),s,fn(old)=>false,fn(i)=>fn(old)=>tick(values,channels,i,f,old));
}
pub fn mean(power:f64,frames:f64)->f64 {return power/m.max(1f64,frames);}
record Band {centerHz:f64,leadDbFS:f64,otherDbFS:f64,otherOverLeadDb:f64,}
record Overlap {target:f64,rival:f64,covered:f64,shared:f64,}
fn mask_band(left:List<f64>,right:List<f64>,power:f64,covered:f64,shared:f64)->Overlap {
    let threshold=m.max(1e-7f64,power/f64_from_u32(length(left))*0.09f64);
    var i:u32=0;
    var target:f64=0f64;
    var rival:f64=0f64;
    var total:f64=covered;
    var overlap:f64=shared;
    for l in left {
        if l>=threshold {
            let other=right.at_or(i,0f64);
            target=target+l;
            rival=rival+other;
            if other>=l*0.25f64 {total=total+l;}
            overlap=overlap+m.min(l,other);
        }
        i=i+1;
    }
    return Overlap{target:target,rival:rival,covered:total,shared:overlap};
}
record Mask {coverage:f64,overlap:f64,bands:List<Band>,}
record Analysis {active:f64,covered:f64,overlap:f64,bands:Buffer<Band>,}
fn analyze_band(s:Analysis,center:f64,power:f64,left:List<f64>,right:List<f64>)->Analysis {
    let mask=mask_band(left,right,power,s.covered,s.overlap);
    let n=f64_from_u32(length(left));
    let band=Band{centerHz:center,leadDbFS:db(mask.target/n),otherDbFS:db(mask.rival/n),otherOverLeadDb:db(mask.rival/mask.target)};
    return Analysis{active:s.active+mask.target,covered:mask.covered,overlap:mask.shared,
        bands:if mask.target>0f64 {s.bands.push(band)} else {s.bands}};
}
pub fn masking(lead:List<List<f64>>,other:List<List<f64>>,hz:List<f64>)->Mask {
    let powers=lead.map(fn(row)=>foldl(row,0f64,fn(x)=>fn(s)=>s+x));
    let total=foldl(powers,0f64,fn(x)=>fn(s)=>s+x);
    let strongest=foldl(powers,0f64,fn(x)=>fn(s)=>m.max(s,x));
    var state:Analysis=Analysis{active:0f64,covered:0f64,overlap:0f64,bands:Buffer.empty()};
    var i:u32=0;
    for power in powers {
        if total>=1e-7f64 && power>=0.045f64*strongest {
            state=analyze_band(state,hz.at_or(i,0f64),power,lead.at_or(i,[]),other.at_or(i,[]));
        }
        i=i+1;
    }
    return Mask{coverage:state.covered/state.active,overlap:state.overlap/state.active,bands:state.bands.freeze()};
}
pub fn signature(bands:List<List<f64>>)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    for band in bands {for x in band {values=values.push(sqrt(x));}}
    return values.freeze();
}
pub fn similarity(left:List<f64>,right:List<f64>)->f64 {
    var a:f64=0f64;
    var b:f64=0f64;
    var dot:f64=0f64;
    var i:u32=0;
    for x in left {
        let y=right.at_or(i,0f64);
        a=a+x*x;
        b=b+y*y;
        dot=dot+x*y;
        i=i+1;
    }
    let smaller=m.min(a,b);
    if smaller<0.0004f64 || smaller<0.12f64*m.max(a,b) {return 0f64;}
    let value=dot/sqrt(a*b);
    return if value>=0.91f64 {value} else {0f64};
}

record Window {start:f64,end:f64,values:List<f64>,}
fn group(rows:List<Window>,i:u32,width:u32)->List<f64> {
    let empty=Window{start:0f64,end:0f64,values:[]};
    var full:Bool=true;
    var values:List<f64>=[];
    for k in 0..4 {
        if k<width {
            let row=rows.at_or(i+k,empty);
            full=full && row.end-row.start>=0.99999f64;
            values=values.concat(row.values);
        }
    }
    return if full {values} else {[]};
}
record Pair {a:u32,b:u32,similarity:f64,}
fn compare(groups:List<List<f64>>,a:u32,b:u32,out:Buffer<Pair>)->Buffer<Pair> {
    let left=groups.at_or(a,[]);
    let right=groups.at_or(b,[]);
    if length(left)==0 || length(right)==0 {return out;}
    let score=similarity(left,right);
    return if score>0f64 {out.push(Pair{a:a,b:b,similarity:score})} else {out};
}
fn candidates(groups:List<List<f64>>,a:u32,width:u32,out:Buffer<Pair>)->Buffer<Pair> {
    if a+2*width>length(groups) {return out;}
    let start=a+width;
    return repeat_until(length(groups)-start-width+1,out,fn(s)=>false,fn(i)=>fn(s)=>compare(groups,a,start+i,s));
}
pub fn pairs(rows:List<Window>,width:u32)->List<Pair> {
    let groups=rows.map_indexed(fn(i)=>fn(row)=>group(rows,i,width));
    let start:Buffer<Pair>=Buffer.empty();
    return repeat_until(length(rows),start,fn(s)=>false,fn(i)=>fn(s)=>candidates(groups,i,width,s)).freeze();
}
