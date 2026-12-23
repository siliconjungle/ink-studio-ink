module StudioMediaSession;
import "portmedia_sessionmath.ink" as f;
import "portmedia_core.ink" as a;
import "portmedia_spectral.ink" as z;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn u(x:f64)->u32 {return a.idx(x);}
fn real(x:u32)->f64 {return f64_from_u32(x);}
fn fixed(x:f64)->f64 {return a.decimal(x,100000f64);}
fn get(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
pub fn valid_audio(rate:f64,channels:f64,size:f64)->Bool {return a.valid_audio(rate,channels,size);}
pub fn normalized(data:List<f64>)->Bool {return a.normalized(data);}
record Mic {explicit:Bool,asset:u32,offset:f64,polarity:f64,channel:u32,retain:f64,}
record Take {first:f64,end:f64,onset:f64,attack:f64,release:f64,stop:f64,loopStart:f64,loopEnd:f64,key:f64,dynamic:u32,art:u32,}
record Session {rate:f64,assets:List<a.Recording>,mics:List<Mic>,reference:u32,takes:List<Take>,registers:List<f64>,
    velocities:List<f64>,arts:u32,low:f64,high:f64,}
fn mic(s:Session,i:u32)->Mic {return s.mics.at_or(i,Mic{explicit:false,asset:0,offset:0f64,polarity:1f64,channel:0,retain:0f64});}
fn asset(s:Session,x:Mic)->a.Recording {
    return s.assets.at_or(x.asset,a.Recording{rate:s.rate,frames:0f64,channels:1,samples:[]});
}
fn take(s:Session,i:u32)->Take {
    return s.takes.at_or(i,Take{first:0f64,end:0f64,onset:0f64,attack:0f64,release:0f64,stop:0f64,loopStart:0f64,loopEnd:0f64,
        key:0f64,dynamic:0,art:0});
}
fn covers(t:Take,frames:f64,offset:f64)->Bool {return t.first+offset>=0f64 && t.end+offset<=frames;}
pub fn coverage(s:Session,incomplete:Bool)->u32 {
    var bad:u32=0;
    var count:u32=0;
    var work:f64=0f64;
    for t in s.takes {
        count=count+1;
        work=work+t.end-t.first;
        for x in s.mics {
            if !incomplete && bad==0 && !covers(t,asset(s,x).frames,x.offset) {bad=count;}
        }
    }
    return if bad>0 {bad} else {if work>s.rate*190f64 {129} else {0}};
}
record Address {fromSample:f64,toSample:f64,}
fn address(t:Take,x:Mic)->Address {return Address{fromSample:t.first+x.offset,toSample:t.end+x.offset};}
fn slice(s:Session,t:Take,x:Mic)->a.Recording {
    let r=asset(s,x);
    let first=u(t.first+x.offset)*r.channels;
    let frames=t.end-t.first;
    let samples=a.indices(u(frames)*r.channels).map(fn(i)=>get(r.samples,first+i)*x.polarity);
    return a.Recording{rate:s.rate,channels:r.channels,frames:frames,samples:samples};
}
record Cell {key:f64,dynamic:u32,art:u32,velocity:f64,low:f64,high:f64,band:List<f64>,takes:List<u32>,}
fn cell(s:Session,i:u32,j:u32,k:u32)->Cell {
    let notes=s.registers;
    let levels=s.velocities;
    let key=get(notes,i);
    let velocity=get(levels,j);
    let low=if i==0 {s.low} else {floor((get(notes,i-1)+key)/2f64)+1f64};
    let high=if i+1==length(notes) {s.high} else {floor((key+get(notes,i+1))/2f64)};
    let start=if j==0 {0f64} else {a.decimal((get(levels,j-1)+velocity)/2f64,1e8f64)};
    let end=if j+1==length(levels) {1f64} else {a.decimal((get(levels,j+1)+velocity)/2f64,1e8f64)};
    var indices:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for t in s.takes {
        if t.key==key && t.dynamic==j && t.art==k {indices=indices.push(index);}
        index=index+1;
    }
    return Cell{key:key,dynamic:j,art:k,velocity:velocity,low:low,high:high,band:[start,end],takes:indices.freeze()};
}
fn cells(s:Session)->List<Cell> {
    var out:Buffer<Cell>=Buffer.empty();
    for k in a.indices(s.arts) {
        for i in a.indices(length(s.registers)) {
            for j in a.indices(length(s.velocities)) {out=out.push(cell(s,i,j,k));}
        }
    }
    return out.freeze();
}
record Request {take:u32,mic:u32,}
record Print {samples:List<f64>,levels:List<a.Heard>,sources:List<Address>,gap:f64,gain:f64,valid:Bool,}
fn playback(s:Session,request:Request,clip:a.ClipSpan)->a.Playback {
    let r=slice(s,take(s,request.take),mic(s,request.mic));
    return a.playback(r.samples,r.channels,clip.step,0,u(clip.endSample-clip.startSample),0,0f64,0f64);
}
fn mix(sounds:List<a.Playback>,gap:u32,gain:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var lead:Bool=false;
    for sound in sounds {
        if lead {for j in a.indices(gap*2) {out=out.push(0f64);}}
        for x in sound.samples {out=out.push(x*gain);}
        lead=true;
    }
    return out.freeze();
}
pub fn audition(s:Session,requests:List<Request>,rate:f64,gap:f64)->Print {
    let sources=requests.map(fn(x)=>address(take(s,x.take),mic(s,x.mic)));
    let plan=a.reel(sources.map(fn(x)=>a.ClipInput{rate:s.rate,frames:x.toSample-x.fromSample}),rate,gap);
    if !plan.valid {return Print{samples:[],levels:[],sources:[],gap:0f64,gain:0f64,valid:false};}
    let fallback=a.ClipSpan{startSample:0f64,endSample:0f64,step:1f64};
    let sounds=requests.map_indexed(fn(i)=>fn(x)=>playback(s,x,plan.clips.at_or(i,fallback)));
    let levels=sounds.map(fn(x)=>a.ClipLevel{peak:x.peak,power:x.power});
    let result=a.audition_levels(plan.clips,levels,24f64,-23f64,-3f64,true);
    return Print{samples:mix(sounds,u(plan.gap),result.sharedGain),levels:result.clips,sources:sources,
        gap:plan.gap,gain:result.sharedGain,valid:true};
}

record Energy {rms:f64,brightness:f64,peak:f64,}
fn energy(r:a.Recording,first:f64,end:f64)->Energy {
    let weight=f.energy_filter(r.rate);
    var power:f64=0f64;
    var high:f64=0f64;
    var peak:f64=0f64;
    var smooth:Buffer<f64>=buffer_fill(r.channels,0f64);
    for i in a.indices(u(end-first)) {
        for c in a.indices(r.channels) {
            let x=get(r.samples,(u(first)+i)*r.channels+c);
            let old=smooth.at_or(c,0f64);
            let y=old+weight*(x-old);
            smooth=smooth.set(c,y);
            power=power+x*x;
            high=high+(x-y)*(x-y);
            peak=m.max(peak,m.abs(x));
        }
    }
    return Energy{rms:sqrt(power/m.max(1f64,(end-first)*real(r.channels))),
        brightness:sqrt(high/(if power>0f64 {power} else {1f64})),peak:peak};
}
record Block {start:f64,rms:f64,}
fn blocks(r:a.Recording,hop:f64)->List<Block> {
    return a.indices(u(ceil(r.frames/hop))).map(fn(i)=>Block{start:real(i)*hop,
        rms:energy(r,real(i)*hop,m.min(real(i+1)*hop,r.frames)).rms});
}
record Events {onset:f64,attack:f64,release:f64,stop:f64,bound:f64,loud:f64,kind:String,}
fn release_at(rows:List<Block>,r:a.Recording,hop:f64,loud:f64,onset:f64,attack:f64)->f64 {
    var last:f64=0f64;
    var count:f64=0f64;
    var sustained:Bool=false;
    for x in rows {
        if x.start>=attack && x.rms>=m.max(0.002f64,loud*0.30f64) {
            count=count+1f64;
            last=x.start;
            sustained=sustained || x.start>onset+r.rate*0.16f64;
        }
    }
    if !sustained || count*hop<r.rate*0.15f64 {return -1f64;}
    var result:f64= -1f64;
    var found:Bool=false;
    for x in rows {
        if !found && x.start>last && x.rms<=loud*0.24f64 {
            if x.start>attack && x.rms>loud*0.035f64 && x.start+r.rate*0.045f64<r.frames {result=x.start;}
            found=true;
        }
    }
    return result;
}
fn events(r:a.Recording,t:Take)->Events {
    let hop=f.proposal_hop(r.rate);
    let rows=blocks(r,hop);
    let loud=z.peak(rows.map(fn(x)=>x.rms));
    let boundary=m.min(if t.release<0f64 {t.end} else {t.release-1f64},if t.loopStart<0f64 {t.end} else {t.loopStart});
    let eligible=m.min(t.end-2f64,(if t.attack>=0f64 {t.attack} else {boundary})-1f64);
    var start:f64=t.onset;
    for x in rows {
        if start<0f64 && x.rms>=m.max(0.001f64,loud*0.09f64) {start=m.min(eligible,t.first+x.start);}
    }
    let onset=m.max(start,t.first);
    let attack=if t.attack>=0f64 {t.attack} else {m.min(boundary,onset+n.round(r.rate*0.055f64))};
    let inferred=if t.release== -1f64 {release_at(rows,r,hop,loud,onset-t.first,attack-t.first)} else {-1f64};
    let release=if inferred>=0f64 {inferred+t.first} else {t.release};
    let kind=if inferred>=0f64 {"inferred"} else {if t.release== -2f64 {"disabled"} else {if t.release<0f64 {"none"} else {"marked"}}};
    let stop=if release<0f64 {-1f64} else {if t.stop>=0f64 {t.stop} else {m.min(t.end,release+n.round(r.rate*0.48f64))}};
    return Events{onset:onset,attack:attack,release:release,stop:stop,bound:if release<0f64 {t.end} else {release},loud:loud,kind:kind};
}
record Loop {first:f64,end:f64,score:f64,}
fn cost(r:a.Recording,first:f64,end:f64,width:f64)->f64 {
    var delta:f64=0f64;
    var power:f64=0f64;
    for j in a.indices(u(ceil(width/2f64))) {
        for c in a.indices(r.channels) {
            let x=get(r.samples,(u(first)+j*2)*r.channels+c);
            let y=get(r.samples,(u(end-width)+j*2)*r.channels+c);
            delta=delta+(x-y)*(x-y);
            power=power+(x*x+y*y);
        }
    }
    return f.loop_cost(delta,power);
}
fn try_cycle(r:a.Recording,p:f.Shape_loop_search_0,stop:f64,cycles:f64,initial:Loop)->Loop {
    let size=n.round(cycles*p.period)+p.width;
    var best:Loop=initial;
    for fraction in [0f64,0.18f64,0.36f64,0.57f64] {
        let first=f.loop_start(p.first,stop,size,p.width,fraction);
        for offset in [-2f64,0f64,2f64] {
            let end=first+size+offset;
            if end<stop {
                let score=cost(r,first,end,p.width);
                if score<best.score {best=Loop{first:first,end:end,score:score};}
            }
        }
    }
    return best;
}
fn loop_fit(r:a.Recording,t:Take,e:Events,root:a.Root)->Loop {
    let fallback=Loop{first:t.loopStart,end:t.loopEnd,score: -1f64};
    if t.loopStart!= -1f64 || root.confidence<0.37f64 || root.hz==0f64 || e.bound-e.attack<r.rate*0.20f64 {return fallback;}
    let stop=e.bound-t.first;
    let p=f.loop_search(r.rate,root.hz,e.attack-t.first,stop);
    let first=ceil(p.low/p.period);
    var best:Loop=Loop{first:0f64,end:0f64,score:m.infinity()};
    for i in a.indices(u(ceil(p.high/p.period)+1f64)) {
        let cycles=first+real(i);
        if cycles*p.period+p.width<=p.high {best=try_cycle(r,p,stop,cycles,best);}
    }
    return if best.score<0.62f64 {Loop{first:t.first+best.first,end:t.first+best.end,score:fixed(best.score)}} else {fallback};
}
fn flags(peak:f64,e:Events,root:a.Root,key:f64)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    if peak>=0.999f64 {result=result.push("near-full-scale");}
    if e.loud<0.001f64 {result=result.push("inaudible");}
    if root.hz!=0f64 && m.abs(root.midi-key)>1.1f64 {result=result.push("unexpected-pitch");}
    if e.kind=="inferred" {result=result.push("check-inferred-release");}
    return result.freeze();
}
record Note {events:Events,loopFit:Loop,offsets:List<Address>,root:a.Root,peak:f64,bodyRms:f64,brightness:f64,releaseRms:f64,flags:List<String>,}
fn proposal(s:Session,t:Take)->Note {
    let r=slice(s,t,mic(s,s.reference));
    let original=energy(r,0f64,r.frames);
    let e=events(r,t);
    let body=energy(r,e.attack-t.first,e.bound-t.first);
    let release=if e.release<0f64 {0f64} else {energy(r,e.release-t.first,e.stop-t.first).rms};
    let options=a.ProbeSettings{lowHz:35f64,highHz:1500f64,threshold:0.18f64,attackMs:32f64,probeRate:8000f64,windowMs:30f64,hopMs:18f64};
    let analysis=a.instrument_take(r.samples,r.rate,r.channels,options);
    return note(s,t,r,e,original,body,release,analysis);
}
fn note(s:Session,t:Take,r:a.Recording,e:Events,original:Energy,body:Energy,release:f64,analysis:a.Analysis)->Note {
    let root=analysis.root;
    return Note{events:e,loopFit:loop_fit(r,t,e,root),offsets:s.mics.map(fn(x)=>address(t,x)),root:root,peak:fixed(original.peak),
        bodyRms:fixed(body.rms),brightness:fixed(body.brightness),releaseRms:fixed(release),flags:flags(original.peak,e,root,t.key)};
}
record Proposals {notes:List<Note>,cells:List<Cell>,}
pub fn analyze(s:Session)->Proposals {
    return Proposals{notes:s.takes.map(fn(t)=>proposal(s,t)),cells:cells(s)};
}

record Candidate {id:u32,first:f64,end:f64,onset:f64,}
fn candidate(t:Take,index:u32)->Candidate {return Candidate{id:index,first:t.first,end:t.end,onset:t.onset};}
fn ordinal(i:u32,count:u32,total:u32)->u32 {
    return if count==1 {0} else {u(n.round(real(i)*real(total-1)/real(count-1)))};
}
fn candidates(s:Session,p:f.Shape_alignment_0,sync:List<f64>)->List<Candidate> {
    if length(sync)>0 {
        return sync.map_indexed(fn(i)=>fn(x)=>Candidate{id:i,first:m.max(0f64,x-p.lead),end:x+p.width,onset:x});
    }
    let order=s.takes.map_indexed(fn(i)=>fn(t)=>wrapping_shl(word_widen_u32_to_u64(u(t.first)),32) | word_widen_u32_to_u64(i)).sort();
    let ids=order.map(fn(x)=>word_narrow_u64_to_u32(x));
    let count=z.min(12,length(ids));
    let selected=a.indices(count).map(fn(i)=>ids.at_or(ordinal(i,count,length(ids)),0));
    return selected.map(fn(i)=>candidate(take(s,i),i));
}
fn emphasize(r:a.Recording,c:u32,at:f64)->f64 {
    if at<0f64 || at>r.frames {return 0f64;}
    let x=get(r.samples,u(at)*r.channels+c);
    let old=if at<1f64 {0f64} else {get(r.samples,(u(at)-1)*r.channels+c)};
    return x-0.96f64*old;
}
fn strength(r:a.Recording,c:u32,first:f64,end:f64)->f64 {
    var sum:f64=0f64;
    for i in a.indices(u(end-first)) {
        let x=emphasize(r,c,first+real(i));
        sum=sum+x*x;
    }
    return sum/(end-first);
}
fn onset(r:a.Recording,c:u32,first:f64,end:f64)->f64 {
    let step=f.onset_step(r.rate);
    let powers=a.indices(u(ceil((end-first)/step))).map(fn(i)=>strength(r,c,first+real(i)*step,m.min(end,first+real(i)*step+step)));
    let limit=m.max(1e-9f64,z.peak(powers)*0.035f64);
    let index=repeat_until(length(powers),length(powers),fn(v)=>v<length(powers),fn(i)=>fn(v)=>if get(powers,i)>=limit {i} else {v});
    return if index==length(powers) {-1f64} else {first+step*real(index)};
}
record Probe {id:u32,start:f64,span:u32,energy:f64,spectrum:z.Complex,}
fn quiet(id:u32)->Probe {return Probe{id:id,start:0f64,span:0,energy:0f64,spectrum:z.Complex{re:[],im:[]}};}
fn signal(r:a.Recording,channel:u32,start:f64,count:u32)->List<f64> {
    return a.indices(count).map(fn(i)=>emphasize(r,channel,start+real(i)));
}
fn probe(ref:Mic,r:a.Recording,p:f.Shape_alignment_0,x:Candidate,plan:a.Plan)->Probe {
    let start=m.max(0f64,x.first+ref.offset);
    let end=m.min(r.frames,x.end+ref.offset);
    if end-start<p.width/2f64 {return quiet(x.id);}
    let attack=if x.onset<0f64 {onset(r,ref.channel,start,end)} else {x.onset+ref.offset};
    if attack<start || attack>=end {return quiet(x.id);}
    let anchor=m.max(start,attack-p.lead);
    let span=m.min(p.width,end-anchor);
    let data=signal(r,ref.channel,anchor,u(span));
    var energy:f64=0f64;
    for v in data {energy=energy+v*v;}
    if span<p.width/2f64 || energy<1e-8f64 {return quiet(x.id);}
    let spectrum=z.transform(plan,z.Complex{re:data,im:[]});
    return Probe{id:x.id,start:anchor-ref.offset,span:u(span),energy:energy,spectrum:spectrum};
}
fn prefix(data:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    out=out.push(0f64);
    var sum:f64=0f64;
    for v in data {sum=sum+v*v;out=out.push(sum);}
    return out.freeze();
}
fn correlate(axis:z.Axis,ref:z.Complex,data:List<f64>)->List<f64> {
    let other=z.transform(axis.forward,z.Complex{re:data,im:[]});
    let re=other.re.map_indexed(fn(i)=>fn(x)=>get(ref.re,i)*x+get(ref.im,i)*get(other.im,i));
    let im=other.im.map_indexed(fn(i)=>fn(y)=>get(ref.re,i)*y-get(ref.im,i)*get(other.re,i));
    return z.transform(axis.inverse,z.Complex{re:re,im:im}).re;
}
fn scores(ref:Probe,r:a.Recording,x:Mic,axis:z.Axis,radius:f64)->List<f64> {
    let begin=ref.start+x.offset-radius;
    let data=signal(r,x.channel,begin,u(2f64*radius)+ref.span);
    let power=prefix(data);
    let values=correlate(axis,ref.spectrum,data);
    var result:Buffer<f64>=Buffer.empty();
    for i in a.indices(u(2f64*radius)+1) {
        let local=get(power,i+ref.span)-get(power,i);
        let offset=begin+real(i);
        let valid=offset>=0f64 && offset+real(ref.span)<=r.frames && local>=1e-8f64;
        result=result.push(if valid {get(values,i)/(real(length(values))*sqrt(ref.energy*local))} else {0f64});
    }
    return result.freeze();
}
record Evidence {id:u32,status:String,offsetSamples:f64,polarity:f64,correlation:f64,separation:f64,}
fn measure(ref:Probe,r:a.Recording,x:Mic,axis:z.Axis,p:f.Shape_alignment_0,minimum:f64,polarity:f64)->Evidence {
    if ref.span==0 {return Evidence{id:ref.id,status:"quiet-reference",offsetSamples:0f64,polarity:0f64,correlation:0f64,separation:0f64};}
    let values=scores(ref,r,x,axis,p.radius);
    var best:u32=0;
    for i in a.indices(length(values)) {if m.abs(get(values,i))>m.abs(get(values,best)) {best=i;}}
    let signed=get(values,best);
    let strength=m.abs(signed);
    var runner:f64=0f64;
    for i in a.indices(length(values)) {if m.abs(real(i)-real(best))>p.guard {runner=m.max(runner,m.abs(get(values,i)));}}
    let gap=strength-runner;
    let status=if strength<minimum {"weak"} else {if gap<0.035f64 {"ambiguous"} else {"matched"}};
    return Evidence{id:ref.id,status:status,offsetSamples:x.offset+real(best)-p.radius,polarity:if signed<0f64 {-polarity} else {polarity},
        correlation:a.decimal(m.min(1f64,strength),1e6f64),separation:a.decimal(gap,1e6f64)};
}
fn median(values:List<f64>)->f64 {
    let keys=values.map(fn(x)=>u(x+2000000f64)).sort();
    return real(keys.at_or(z.half(length(values)),0))-2000000f64;
}
record Vote {status:String,offset:f64,polarity:f64,measured:f64,count:u32,}
fn vote(rows:List<Evidence>,x:Mic,correct:Bool,tolerance:f64)->Vote {
    var matches:Buffer<f64>=Buffer.empty();
    for row in rows {if row.status=="matched" {matches=matches.push(row.offsetSamples);}}
    let values=matches.freeze();
    let center=if length(values)>0 {median(values)} else {x.offset};
    var selected:Buffer<f64>=Buffer.empty();
    var negative:u32=0;
    for row in rows {
        if row.status=="matched" && m.abs(row.offsetSamples-center)<=tolerance {
            selected=selected.push(row.offsetSamples);
            if row.polarity== -1f64 {negative=negative+1;}
        }
    }
    let coherent=selected.freeze();
    let count=length(coherent);
    let mixed=negative*4<count*3 && (count-negative)*4<count*3;
    let measured=if count>0 {median(coherent)} else {x.offset};
    let offset=if count>0 {measured-x.retain} else {x.offset};
    let polarity=if correct {if negative*2>count {-1f64} else {1f64}} else {x.polarity};
    let uncertain=count*2<length(rows) || count*2<=length(values) || (correct && mixed);
    let status=if length(rows)==0 {"reference"} else {if uncertain {if length(values)==0 {"unresolved"} else {"inconsistent"}} else {"aligned"}};
    return Vote{status:status,offset:offset,polarity:polarity,measured:measured,count:count};
}
record AlignmentRow {update:Bool,writePolarity:Bool,status:String,channel:u32,inputOffsetSamples:f64,measuredOffsetSamples:f64,offsetSamples:f64,polarity:f64,
    retainedDelaySamples:f64,votes:u32,evidence:List<Evidence>,}
fn resolve(s:Session,x:Mic,rows:List<Evidence>,correct:Bool,tolerance:f64)->AlignmentRow {
    let v=vote(rows,x,correct,tolerance);
    let frames=asset(s,x).frames;
    var valid:Bool=m.abs(v.offset)<=s.rate*10f64;
    for t in s.takes {valid=valid && covers(t,frames,v.offset);}
    let status=if (v.status=="aligned" || v.status=="reference") && !valid {"incomplete"} else {v.status};
    let apply=status=="aligned";
    return AlignmentRow{update:apply,writePolarity:apply && (v.polarity!=1f64 || x.explicit),status:status,channel:x.channel,inputOffsetSamples:x.offset,measuredOffsetSamples:v.measured,
        offsetSamples:if apply {v.offset} else {x.offset},polarity:if apply {v.polarity} else {x.polarity},
        retainedDelaySamples:if apply {x.retain} else {0f64},votes:v.count,evidence:rows};
}
record Alignment {searchSamples:f64,toleranceSamples:f64,rows:List<AlignmentRow>,}
pub fn align(s:Session,sync:List<f64>,shift:f64,width:f64,minimum:f64,correct:Bool)->Alignment {
    let p=f.alignment(s.rate,shift,width);
    let axis=z.axis(u(p.fftSize));
    let ref=mic(s,s.reference);
    let input=asset(s,ref);
    let probes=candidates(s,p,sync).map(fn(x)=>probe(ref,input,p,x,axis.forward));
    var rows:Buffer<AlignmentRow>=Buffer.empty();
    for i in a.indices(length(s.mics)) {
        let x=mic(s,i);
        let r=asset(s,x);
        let evidence:List<Evidence>=if i==s.reference {[]} else {probes.map(fn(y)=>measure(y,r,x,axis,p,minimum,ref.polarity))};
        rows=rows.push(resolve(s,x,evidence,correct,p.tolerance));
    }
    return Alignment{searchSamples:p.radius,toleranceSamples:p.tolerance,rows:rows.freeze()};
}

// Partitioned, stereo overlap-add convolution. Each input spectrum lives in
// the circular history only as long as the corresponding impulse partitions.
record Impulse {step:f64,frames:u32,size:u32,hop:u32,partitions:u32,cost:f64,tail:u32,valid:Bool,}
pub fn prepare(total:f64,sampleRate:f64,rate:f64)->Impulse {
    let step=sampleRate/rate;
    let p=f.impulse(0f64,total,step);
    let valid=p.frames>=1f64 && p.frames<=m.min(rate*8f64,262144f64);
    return Impulse{step:step,frames:u(p.frames),size:u(p.size),hop:u(p.hop),partitions:u(p.partitions),
        cost:f.convolution_cost(p.size,p.partitions),tail:if valid {u(p.frames)-1} else {0},valid:valid};
}
fn spectrum(data:List<f64>,axis:z.Axis,block:u32,channel:u32)->z.Complex {
    let hop=z.half(axis.forward.n);
    let start=hop*block;
    let input=a.indices(hop).map(fn(i)=>get(data,2*(start+i)+channel));
    return z.transform(axis.forward,z.Complex{re:input,im:[]});
}
fn product(sum:z.Complex,x:z.Complex,y:z.Complex)->z.Complex {
    let re=sum.re.map_indexed(fn(i)=>fn(v)=>v+(get(x.re,i)*get(y.re,i)-get(x.im,i)*get(y.im,i)));
    let im=sum.im.map_indexed(fn(i)=>fn(v)=>v+(get(x.re,i)*get(y.im,i)+get(x.im,i)*get(y.re,i)));
    return z.Complex{re:re,im:im};
}
fn zero()->z.Complex {return z.Complex{re:[],im:[]};}
fn block_response(history:List<z.Complex>,kernels:List<z.Complex>,axis:z.Axis)->List<f64> {
    let blank=z.blank(axis.forward.n);
    var total:z.Complex=z.Complex{re:blank,im:blank};
    for i in a.indices(length(history)) {
        total=product(total,history.at_or(i,zero()),kernels.at_or(i,zero()));
    }
    return z.transform(axis.inverse,total).re;
}
fn prepend(x:z.Complex,prior:List<z.Complex>,max:u32)->List<z.Complex> {
    return [x].concat(a.indices(z.min(max-1,length(prior))).map(fn(i)=>prior.at_or(i,zero())));
}
fn add_block(out:Buffer<f64>,data:List<f64>,end:u32,at:u32,channel:u32,single:Bool)->Buffer<f64> {
    var dest:Buffer<f64>=out;
    for i in a.indices(z.min(length(data),end-at)) {
        let index=(i+at)*2+channel;
        let x=dest.at_or(index,0f64)+get(data,i)/real(length(data));
        dest=dest.set(index,if single {m.fround(x)} else {x});
    }
    return dest;
}
fn convolve_channel(p:Impulse,axis:z.Axis,source:List<f64>,impulse:List<f64>,initial:Buffer<f64>,end:u32,c:u32,single:Bool)->Buffer<f64> {
    let kernels=a.indices(p.partitions).map(fn(i)=>spectrum(impulse,axis,i,c));
    var history:List<z.Complex>=[];
    var out:Buffer<f64>=initial;
    for i in a.indices(u(ceil(real(end)/real(p.hop)))) {
        history=prepend(spectrum(source,axis,i,c),history,p.partitions);
        let signal=block_response(history,kernels,axis);
        out=add_block(out,signal,end,i*p.hop,c,single);
    }
    return out;
}
pub fn convolve(p:Impulse,r:a.Recording,source:List<f64>,initial:List<f64>,single:Bool)->List<f64> {
    let axis=z.axis(p.size);
    let impulse=a.playback(r.samples,r.channels,p.step,0,p.frames,0,0f64,0f64).samples;
    let end=z.min(z.half(length(initial)),z.half(length(source))+p.tail);
    let left=convolve_channel(p,axis,source,impulse,z.into_buffer(initial),end,0,single);
    return convolve_channel(p,axis,source,impulse,left,end,1,single).freeze();
}
