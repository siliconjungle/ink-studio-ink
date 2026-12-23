module StudioMouth;
import "portagents_acousticmath.ink" as f;
import "js_math.ink" as m;

fn uint(value:f64)->u32 {return u32_from_f64(value).fold(fn(n)=>n,fn(u)=>0);}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
fn lesser(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
fn round(x:f64)->u32 {return uint(floor(x+0.5f64));}
fn ceilDiv(n:u32,d:u32)->u32 {return quot_or(n+d-1,d,0);}
record Frame {rms:f64,bright:f64,voiced:f64,energy:f64,}
record Speech {spoken:List<Frame>,origin:f64,hop:f64,level:f64,}
fn silent()->Frame {return Frame{rms:0f64,bright:0f64,voiced:0f64,energy:0f64};}
fn average(samples:List<f64>,frames:u32,channels:u32,channel:u32,stride:u32)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    let offsets=indices(stride);
    for i in indices(ceilDiv(frames,stride)) {
        let start=i*stride;
        let count=lesser(frames-start,stride);
        var total:f64=0f64;
        for j in offsets {
            if j<count {total=total+samples.at_or((start+j)*channels+channel,0f64)/f64_from_u32(count);}
        }
        values=values.push(total);
    }
    return values.freeze();
}
fn voice(data:List<f64>,from:u32,size:u32,frequency:f64)->f64 {
    let low=round(frequency/345f64);
    let high=round(frequency/93f64);
    var best:f64=0f64;
    let offsets=indices(size);
    for j in indices(quot_or(high-low,2,0)+1) {
        let lag=low+2*j;
        var a:f64=0f64;
        var b:f64=0f64;
        var cross:f64=0f64;
        for k in offsets {
            if k>=lag {
                let x=data.at_or(from+k,0f64);
                let y=data.at_or(from+k-lag,0f64);
                cross=cross+x*y;
                a=a+x*x;
                b=b+y*y;
            }
        }
        if a*b>1e-12f64 {best=m.max(best,cross/sqrt(a*b));}
    }
    return best;
}
fn feature(data:List<f64>,center:u32,reach:u32,frequency:f64)->Frame {
    let from=center-lesser(center,reach);
    let size=lesser(length(data),center+reach)-from;
    var sum:f64=0f64;
    var delta:f64=0f64;
    var prev:f64=if from==0 {0f64} else {data.at_or(from-1,0f64)};
    for k in indices(size) {
        let x=data.at_or(from+k,0f64);
        sum=sum+x*x;
        delta=delta+(x-prev)*(x-prev);
        prev=x;
    }
    let voiced=if sum>1e-9f64 {voice(data,from,size,frequency)} else {0f64};
    return Frame{rms:sqrt(sum/m.max(1f64,f64_from_u32(size))),bright:clamp(sqrt(delta/m.max(1e-9f64,sum))/0.9f64),
        voiced:voiced,energy:0f64};
}
pub fn scan(samples:List<f64>,first:f64,frames:u32,channels:u32,channel:u32,rate:f64)->Speech {
    let hop=f.hop(rate);
    let stride=f.stride(rate);
    let data=average(samples,frames,channels,channel,uint(stride));
    let count=ceilDiv(frames,uint(hop));
    let reach=uint(f.reach(rate,stride));
    let features=indices(count).map(fn(k)=>feature(data,uint(f.center(f64_from_u32(k),hop,stride)),reach,rate/stride));
    let energy=features.map(fn(row)=>f64_bits(row.rms)).sort();
    let peak=f64_from_bits(energy.at_or(count-1,0));
    let level=f64_from_bits(energy.at_or(uint(floor(f64_from_u32(count-1)*0.8f64)),0));
    let threshold=f.threshold(peak,level);
    let norm=m.max(level,peak*0.25f64);
    var active:u32=count;
    var end:u32=0;
    for i in indices(count) {
        if features.at_or(i,silent()).rms>=threshold {active=lesser(i,active);end=i+1;}
    }
    let spoken=features.take(end).drop(active).map(fn(row)=>Frame{rms:row.rms,bright:row.bright,voiced:row.voiced,energy:clamp(row.rms/norm)});
    return Speech{spoken:spoken,origin:first+f64_from_u32(active)*hop,hop:hop,level:norm};
}

record Phone {duration:f64,acoustic:String,pause:Bool,}
record Step {costs:List<f64>,edge:List<u32>,}
record Alignment {start:u32,end:u32,rmsDbFS:f64,relativeDb:f64,stretch:f64,}
fn unreachableCost()->f64 {return f64_from_bits(9218868437227405312);}
fn penalty(unit:Phone,row:Frame)->f64 {
    if unit.pause {return f.pause(row.energy,row.bright,row.voiced);}
    if unit.acoustic=="vowel" {return f.vowel(row.energy,row.bright,row.voiced);}
    if unit.acoustic=="fricative" {return f.fricative(row.energy,row.bright,row.voiced);}
    if unit.acoustic=="stop" {return f.stop(row.energy,row.bright,row.voiced);}
    return f.sonorant(row.energy,row.bright,row.voiced);
}
fn durationLimit(n:u32,x:f64)->u32 {return lesser(n,uint(7f64-floor(0f64-x*3.65f64)));}
fn prefix(unit:Phone,spoken:List<Frame>)->List<f64> {
    var sums:Buffer<f64>=buffer([0f64]);
    var acc:f64=0f64;
    for row in spoken {
        acc=acc+penalty(unit,row);
        sums=sums.push(acc);
    }
    return sums.freeze();
}
fn alignStep(unit:Phone,spoken:List<Frame>,expected:f64,previous:List<f64>)->Step {
    let n=length(spoken);
    let smallest:u32=if unit.pause {0} else {1};
    let largest=durationLimit(n,expected);
    let running=prefix(unit,spoken);
    var costs:Buffer<f64>=buffer_fill(n+1,unreachableCost());
    var edge:Buffer<u32>=buffer_fill(n+1,0);
    let times=indices(largest+1);
    for start in indices(n+1) {
        let prior=previous.at_or(start,unreachableCost());
        if prior<unreachableCost() {
            let begin=running.at_or(start,0f64);
            for size in times {
                let end=start+size;
                if size>=smallest&&end<=n {
                    let deviation=f.deviation(f64_from_u32(size),expected);
                    let cost=f.cost(prior,running.at_or(end,0f64),begin,deviation);
                    if cost<costs.at_or(end,unreachableCost()) {
                        costs=costs.set(end,cost);
                        edge=edge.set(end,start);
                    }
                }
            }
        }
    }
    return Step{costs:costs.freeze(),edge:edge.freeze()};
}
pub fn align(units:List<Phone>,spoken:List<Frame>,level:f64)->List<Alignment> {
    let n=length(spoken);
    if length(units.filter(fn(u)=>!u.pause))>n {return [];}
    let weights=foldl(units,0f64,fn(u)=>fn(total)=>total+u.duration);
    let expected=units.map(fn(u)=>f64_from_u32(n)*u.duration/weights);
    var previous:List<f64>=buffer_fill(n+1,unreachableCost()).set(0,0f64).freeze();
    var edges:Buffer<List<u32>>=Buffer.empty();
    var i:u32=0;
    for unit in units {
        let result=alignStep(unit,spoken,expected.at_or(i,0f64),previous);
        edges=edges.push(result.edge);
        previous=result.costs;
        i=i+1;
    }
    if previous.at_or(n,unreachableCost())==unreachableCost() {return [];}
    return backtrack(spoken,level,expected,edges.freeze());
}
fn backtrack(spoken:List<Frame>,level:f64,expected:List<f64>,path:List<List<u32>>)->List<Alignment> {
    let n=length(spoken);
    var end:u32=n;
    var results:Buffer<Alignment>=buffer_fill(length(expected),Alignment{start:0,end:0,rmsDbFS:0f64,relativeDb:0f64,stretch:0f64});
    for j in indices(length(expected)) {
        let index=length(expected)-1-j;
        let start=path.at_or(index,[]).at_or(end,0);
        var power:f64=0f64;
        for k in indices(end-start) {
            let rms=spoken.at_or(start+k,silent()).rms;
            power=power+rms*rms;
        }
        let size=f64_from_u32(end-start);
        let db=f.db(sqrt(power/m.max(1f64,size)));
        results=results.set(index,Alignment{start:start,end:end,rmsDbFS:db,relativeDb:db-f.db(level),stretch:size/expected.at_or(index,0f64)});
        end=start;
    }
    return results.freeze();
}

record Event {kind:String,time:f64,end:f64,symbol:List<String>,stress:String,long:Bool,}
record Reading {index:u32,shape:String,acoustic:String,duration:f64,stress:String,}
fn member(group:List<String>,x:String)->Bool {return foldl(group,false,fn(y)=>fn(ok)=>ok||x==y);}
fn shape(phone:List<String>,vowel:Bool)->String {
    let x=phone.at_or(0,"");
    let y=phone.at_or(1,"");
    let last=if y=="͡"||y=="͜" {phone.at_or(2,"")} else {y};
    if (x=="t"||x=="d")&&(last=="ʃ"||last=="ʒ") {return "hiss";}
    if member(["p","b","m"],x) {return "seal";}
    if member(["f","v","ɱ"],x) {return "teeth";}
    if member(["θ","ð","t","d","n","ɾ","ɹ","r","l","ɫ","ɬ"],x) {return "tongue";}
    if member(["s","z","ʃ","ʒ","ɕ","ʑ","ç","x","ɣ","h"],x) {return "hiss";}
    if member(["w","u","o","ɔ","ʊ","ɒ","ø","œ","ʉ","ɵ"],x) {return "round";}
    if member(["i","j","ɪ","e","ɛ","y","ɨ","ʏ"],x) {return "spread";}
    return if vowel {"open"} else {"narrow"};
}
fn isVowel(x:String)->Bool {return member(["a", "e", "i", "o", "u", "y", "æ", "ɑ", "ɒ"],x)||
        member(["ɔ", "ə", "ɛ", "ɚ", "ɝ", "ɜ", "ɐ", "ɪ", "ʊ"],x)||
        member(["ʌ", "œ", "ø", "ɨ", "ʉ", "ɯ", "ɤ", "ɵ", "ɞ"],x)||
        member(["ɘ", "ɶ", "ɿ", "ʅ", "ɩ", "ʏ"],x);}
fn describe(event:Event,i:u32,pending:String)->Reading {
    let x=event.symbol.at_or(0,"");
    let vowel=isVowel(x);
    let pose=shape(event.symbol,vowel);
    let diphthong=member(["a","e","o","u","ɑ","ɔ","ə"],x)&&member(["ɪ","ʊ","i","u"],event.symbol.at_or(1,""));
    let stop=member(["p","b","t","d","k","ɡ","g","ʔ"],x)&&pose!="hiss";
    let fricative=pose=="hiss"||pose=="teeth"||x=="θ"||x=="ð";
    let kind=if vowel {"vowel"} else {if stop {"stop"} else {if fricative {"fricative"} else {"sonorant"}}};
    let size=if vowel {if diphthong||event.long {1.85f64} else {1.38f64}} else {if stop {0.63f64} else {if fricative {1.04f64} else {0.86f64}}};
    let emphasis=if vowel {pending} else {""};
    return Reading{index:i,shape:pose,acoustic:kind,duration:size*(if emphasis=="primary" {1.23f64} else {1f64}),stress:emphasis};
}
fn pause(duration:f64)->Reading {return Reading{index:0,shape:"",acoustic:"rest",duration:duration,stress:""};}

fn trim(rows:List<Reading>)->List<Reading> {
    var end:u32=0;
    var i:u32=0;
    for row in rows {
        i=i+1;
        if row.acoustic!="rest" {end=i;}
    }
    return rows.take(end);
}

record Voice {pending:String,seen:Bool,prior:f64,index:u32,}
pub fn pronounce(events:List<Event>)->List<Reading> {
    var result:Buffer<Reading>=Buffer.empty();
    var s:Voice=Voice{pending:"",seen:false,prior:0f64,index:0};
    for event in events {
        if event.kind=="pause" {
            if s.seen {result=result.push(pause(1.1f64));}
            s=Voice{pending:"",seen:s.seen,prior:event.end,index:s.index+1};
        } else {
            if event.kind=="phoneme" {
                let gap=s.seen&&event.time-s.prior>0.005f64;
                if gap {result=result.push(pause(0.35f64));}
                let pending=if gap||event.stress!="" {event.stress} else {s.pending};
                let phone=describe(event,s.index,pending);
                result=result.push(phone);
                s=Voice{pending:if phone.acoustic=="vowel" {""} else {pending},seen:true,prior:event.end,index:s.index+1};
            } else {s=Voice{pending:s.pending,seen:s.seen,prior:s.prior,index:s.index+1};}
        }
    }
    return trim(result.freeze());
}
