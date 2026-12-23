module StudioMediaSpectral;
import "portmedia_raised.ink" as raised;
import "portmedia_core.ink" as a;
import "portmedia_formula.ink" as f;
import "js_math.ink" as m;
import "js_number.ink" as num;

fn u(x:f64)->u32 {return a.idx(x);}
fn real(x:u32)->f64 {return f64_from_u32(x);}
fn half(x:u32)->u32 {return wrapping_shr(x,1);}
fn min(x:u32,y:u32)->u32 {return if x<y {x} else {y};}
fn get(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn clamped(x:f64,lo:f64,hi:f64)->f64 {return m.max(lo,m.min(x,hi));}
fn unit(x:f64)->f64 {return clamped(x,-1f64,1f64);}
fn blank(n:u32)->List<f64> {return buffer_fill(n,0f64).freeze();}
record Complex {re:List<f64>,im:List<f64>,}
record Axis {forward:a.Plan,inverse:a.Plan,}
fn axis(size:u32)->Axis {
    let p=a.plan(size,"hann");
    let inverse=a.Plan{n:size,reverse:p.reverse,cosine:p.cosine,sine:p.sine.map(fn(v)=> -v),weights:p.weights,total:p.total};
    return Axis{forward:p,inverse:inverse};
}
fn reordered(p:a.Plan,data:List<f64>)->Buffer<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in p.reverse {out=out.push(get(data,i));}
    return out;
}
fn transform(p:a.Plan,z:Complex)->Complex {
    let input=a.Signal{re:reordered(p,z.re),im:reordered(p,z.im)};
    let result=repeat_until(16,input,fn(s)=>false,fn(k)=>fn(s)=>a.stage(p,s,k,half(p.n)));
    return Complex{re:result.re.freeze(),im:result.im.freeze()};
}
fn window(data:List<f64>,p:a.Plan)->Complex {
    let input=data.map_indexed(fn(i)=>fn(x)=>x*get(p.weights,i));
    return transform(p,Complex{re:input,im:[]});
}
fn analyze(r:a.Recording,p:a.Plan,start:f64)->List<Complex> {
    return a.indices(r.channels).map(fn(c)=>window(a.recorded(r,start,p.n,c),p));
}
fn energy(rows:List<Complex>,k:u32,single:Bool)->f64 {
    var sum:f64=0f64;
    for z in rows {
        let x=get(z.re,k);
        let y=get(z.im,k);
        let e=x*x+y*y;
        sum=if single {m.fround(sum+e)} else {sum+e};
    }
    return sum;
}
fn mirror(k:u32,n:u32)->u32 {return min(k,n-k);}
fn apply_gain(axis:Axis,z:Complex,gains:List<f64>,zero:Bool)->List<f64> {
    let p=axis.inverse;
    let re=z.re.map_indexed(fn(i)=>fn(x)=>get(z.re,mirror(i,p.n))*get(gains,mirror(i,p.n)));
    let im=z.im.map_indexed(fn(i)=>fn(x)=>if zero && (i==0 || i==half(p.n)) {0f64}
        else {get(z.im,mirror(i,p.n))*get(gains,mirror(i,p.n))*(if i>half(p.n) {-1f64} else {1f64})});
    return transform(p,Complex{re:re,im:im}).re;
}
record Mix {samples:Buffer<f64>,norm:Buffer<f64>,}
fn empty_mix(frames:u32,channels:u32)->Mix {
    return Mix{samples:buffer_fill(frames*channels,0f64),norm:buffer_fill(frames,0f64)};
}
fn add_channel(out:Buffer<f64>,data:List<f64>,p:a.Plan,start:f64,frames:f64,stride:u32,ch:u32,single:Bool)->Buffer<f64> {
    var buffer:Buffer<f64>=out;
    for i in a.indices(p.n) {
        let pos=start+real(i);
        if pos>=0f64 && pos<frames {
            let at=u(pos)*stride+ch;
            let x=buffer.at_or(at,0f64)+get(data,i)*get(p.weights,i)/real(p.n);
            buffer=buffer.set(at,if single {m.fround(x)} else {x});
        }
    }
    return buffer;
}
fn overlap(old:Mix,rows:List<List<f64>>,p:a.Plan,start:f64,frames:f64,single:Bool)->Mix {
    var data:Buffer<f64>=old.samples;
    var norm:Buffer<f64>=old.norm;
    var ch:u32=0;
    for row in rows {
        data=add_channel(data,row,p,start,frames,length(rows),ch,single);
        ch=ch+1;
    }
    for i in a.indices(p.n) {
        let pos=start+real(i);
        if pos>=0f64 && pos<frames {
            let w=get(p.weights,i);
            let x=norm.at_or(u(pos),0f64)+w*w;
            norm=norm.set(u(pos),x);
        }
    }
    return Mix{samples:data,norm:norm};
}
fn divide_mix(mix:Mix,channels:u32)->List<f64> {
    let norm=mix.norm.freeze();
    return mix.samples.freeze().map_indexed(fn(i)=>fn(x)=>x/m.max(1e-12f64,get(norm,u(floor(real(i)/real(channels))))));
}
pub fn default_size(rate:f64)->f64 {return m.max(512f64,f.formant_size(rate));}
pub fn median_size(rate:f64,hop:f64)->f64 {return clamped(2f64*num.round((0.32f64*rate/hop-1f64)/2f64)+1f64,5f64,31f64);}
record Separation {size:u32,hop:u32,timeMedian:u32,frequencyMedian:u32,sharpness:f64,balance:f64,}
pub fn separation_budget(frames:f64,channels:f64,o:Separation)->Bool {
    let g=f.grid(real(o.size),frames,real(o.hop));
    return g.grid<=6e6f64 && g.grid*real(o.timeMedian+o.frequencyMedian)<=180e6f64 &&
        g.columns*channels*real(o.size)*m.log2(real(o.size))*3f64<=600e6f64;
}
fn spectra(r:a.Recording,o:Separation,p:a.Plan,count:u32)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    let bins=a.indices(half(p.n)+1);
    for column in a.indices(count) {
        let rows=analyze(r,p,real(column*o.hop)-real(half(p.n)));
        for k in bins {result=result.push(energy(rows,k,true));}
    }
    return result.freeze();
}
// The spectral grid is nonnegative, so sorting the binary64 words gives
// the same median as selecting on the original binary32 energy values.
fn median(grid:List<f64>,n:u32,center:u32,limit:u32,step:u32,base:u32)->f64 {
    let radius=half(n);
    let samples=a.indices(n).map(fn(i)=>f64_bits(get(grid,base+step*u(clamped(real(center+i)-real(radius),0f64,real(limit-1))))));
    return f64_from_bits(samples.sort().at_or(radius,0));
}
fn mask(grid:List<f64>,o:Separation,column:u32,columns:u32,k:u32)->f64 {
    let bins=half(o.size)+1;
    let tonal=o.balance*median(grid,o.timeMedian,column,columns,bins,k);
    let transient=median(grid,o.frequencyMedian,k,bins,1,column*bins);
    return f.mask(tonal,transient,o.sharpness);
}
fn harmonic(r:a.Recording,o:Separation,ax:Axis)->List<f64> {
    let columns=u(f.grid(real(o.size),r.frames,real(o.hop)).columns);
    let grid=spectra(r,o,ax.forward,columns);
    var mix:Mix=empty_mix(u(r.frames),r.channels);
    for column in a.indices(columns) {
        let start=real(column*o.hop)-real(half(o.size));
        let gains=a.indices(half(o.size)+1).map(fn(k)=>mask(grid,o,column,columns,k));
        let rows=analyze(r,ax.forward,start).map(fn(z)=>apply_gain(ax,z,gains,true));
        mix=overlap(mix,rows,ax.forward,start,r.frames,false);
    }
    return divide_mix(mix,r.channels);
}
record Split {harmonic:List<f64>,percussive:List<f64>,layerGain:f64,harmonicPeak:f64,percussivePeak:f64,}
fn peak(data:List<f64>)->f64 {
    var result:f64=0f64;
    for x in data {result=m.max(result,m.abs(x));}
    return result;
}
fn scaled(data:List<f64>,gain:f64)->List<f64> {
    return if gain<1f64 {data.map(fn(x)=>unit(x*gain))} else {data};
}
pub fn separate(r:a.Recording,o:Separation)->Split {
    let h=harmonic(r,o,axis(o.size));
    let p=a.subtract(r.samples,h);
    let hPeak=peak(h);
    let pPeak=peak(p);
    let gain=1f64/m.max(1f64,m.max(hPeak,pPeak));
    return Split{harmonic:scaled(h,gain),percussive:scaled(p,gain),layerGain:gain,
        harmonicPeak:m.min(1f64,hPeak*gain),percussivePeak:m.min(1f64,pPeak*gain)};
}

record Cut {sample:f64,strength:f64,boundary:f64,}
record Clip {sample:f64,strength:f64,fromSample:f64,toSample:f64,fadeIn:f64,fadeOut:f64,}
record Session {split:Split,clips:List<Clip>,restoreGain:f64,shots:f64,count:u32,}
fn empty_cut()->Cut {return Cut{sample:0f64,strength: -1f64,boundary:0f64};}
fn cut(rows:List<a.Detected>,i:u32,h:a.Detected,lead:f64)->Cut {
    let prev=rows.at_or(if i==0 {0} else {i-1},h);
    let handle=if i==0 {lead} else {m.min(lead,floor((h.sample-prev.sample)/2f64))};
    return Cut{sample:h.sample,strength:h.strength,boundary:m.max(0f64,h.sample-handle)};
}
fn blend(cuts:List<Cut>,i:u32,frames:f64,overlap:f64)->f64 {
    if i==0 || i>=length(cuts) {return 0f64;}
    let row=cuts.at_or(i,empty_cut());
    let prev=cuts.at_or(i-1,empty_cut()).boundary;
    let end=if i+1<length(cuts) {cuts.at_or(i+1,empty_cut()).boundary} else {frames};
    return m.min(m.min(overlap,row.sample-row.boundary),m.min(row.boundary-prev-1f64,end-row.boundary-1f64));
}
fn clip(cuts:List<Cut>,i:u32,row:Cut,frames:f64,overlap:f64)->Clip {
    let fadeIn=blend(cuts,i,frames,overlap);
    let fadeOut=blend(cuts,i+1,frames,overlap);
    let end=if i+1<length(cuts) {cuts.at_or(i+1,empty_cut()).boundary+fadeOut+(if fadeOut>0f64 {1f64} else {0f64})} else {frames};
    return Clip{sample:row.sample,strength:row.strength,fromSample:row.boundary,toSample:end,fadeIn:fadeIn,fadeOut:fadeOut};
}
pub fn session(r:a.Recording,o:Separation,enabled:Bool,d:a.Detection,tail:f64)->Session {
    let split=separate(r,o);
    let source=a.Recording{samples:split.percussive,channels:r.channels,rate:r.rate,frames:r.frames};
    let hits=if enabled {a.transient_track(source,d)} else {[]};
    let t=f.handles(r.rate,f.Shape_handles_0{layerGain:split.layerGain});
    let raw=hits.map_indexed(fn(i)=>fn(h)=>cut(hits,i,h,t.lead));
    let cuts=if length(raw)==0 || raw.at_or(0,empty_cut()).boundary!=0f64 {[empty_cut()].concat(raw)} else {raw};
    let clips=cuts.map_indexed(fn(i)=>fn(row)=>clip(cuts,i,row,r.frames,t.overlap));
    return Session{split:split,clips:clips,restoreGain:t.restoreGain,count:length(hits),
        shots:ceil((r.frames+num.round(tail*r.rate))*30f64/r.rate)};
}

// Frame pin resolution is exact at the BigInt boundary. Sort the numeric
// coordinates stably in Ink and keep indices for optional metadata.
record Pin {sourceSample:f64,targetSample:f64,index:u32,strength:f64,}
record Piece {from:f64,to:f64,start:f64,end:f64,rate:f64,}
record WarpMap {pins:List<Pin>,pieces:List<Piece>,target:f64,neutral:Bool,error:u32,}
fn pin(x:f64,y:f64)->Pin {return Pin{sourceSample:x,targetSample:y,index:0,strength: -1f64};}
fn intervals(pins:List<Pin>)->List<Piece> {
    var rows:Buffer<Piece>=Buffer.empty();
    var prev:Pin=pins.at_or(0,pin(0f64,0f64));
    for i in a.indices(length(pins)-1) {
        let next=pins.at_or(i+1,prev);
        let rate=(next.sourceSample-prev.sourceSample)/(next.targetSample-prev.targetSample);
        rows=rows.push(Piece{from:prev.sourceSample,to:next.sourceSample,start:prev.targetSample,end:next.targetSample,rate:rate});
        prev=next;
    }
    return rows.freeze();
}
fn invalid(code:u32)->WarpMap {return WarpMap{pins:[],pieces:[],target:0f64,neutral:false,error:code};}
pub fn pin_map(raw:List<Pin>,frames:f64,requested:f64,maximum:f64)->WarpMap {
    let order=raw.map_indexed(fn(i)=>fn(row)=>wrapping_shl(word_widen_u32_to_u64(u(row.sourceSample)),32) | word_widen_u32_to_u64(i)).sort();
    let start=pin(0f64,0f64);
    let sorted=order.map(fn(key)=>raw.at_or(word_narrow_u64_to_u32(key),start));
    let first=sorted.at_or(0,pin(-1f64,0f64));
    let last=if length(raw)==0 {start} else {sorted.at_or(length(raw)-1,start)};
    let pinned=last.sourceSample==frames;
    let end=if requested>=0f64 {requested} else {if pinned {last.targetSample} else {frames}};
    if end<1f64 || end>maximum || (pinned && last.targetSample!=end) ||
        (first.sourceSample==0f64 && first.targetSample!=0f64) {return invalid(1);}
    let leading=if first.sourceSample==0f64 {sorted} else {[start].concat(sorted)};
    let pins=if pinned {leading} else {leading.concat([pin(frames,end)])};
    let pieces=intervals(pins);
    var code:u32=0;
    var neutral:Bool=true;
    for p in pieces {
        neutral=neutral && p.to==p.end;
        if code==0 {
            if p.to<=p.from || p.end<=p.start {code=2;} else {
                if p.rate<0.125f64 || p.rate>8f64 {code=3;}
            }
        }
    }
    return WarpMap{pins:pins,pieces:pieces,target:end,neutral:neutral,error:code};
}
pub fn with_hits(r:a.Recording,map:WarpMap,d:a.Detection)->WarpMap {
    let hits=a.transient_track(r,d);
    if length(hits)>4096 {return invalid(4);}
    let guard=num.round(r.rate*0.012f64);
    var result:Buffer<Pin>=Buffer.empty();
    let first=map.pins.at_or(0,pin(0f64,0f64));
    result=result.push(first);
    var j:u32=0;
    var last:f64=0f64;
    for h in hits {
        let next=repeat_until(length(map.pieces),j,fn(v)=>v>=length(map.pieces) || h.sample<map.pins.at_or(v+1,first).sourceSample,
            fn(k)=>fn(v)=>v+1);
        for k in a.indices(next-j) {
            let boundary=map.pins.at_or(j+k+1,first);
            result=result.push(boundary);
            last=boundary.targetSample;
        }
        j=next;
        let p=map.pieces.at_or(j,Piece{from:0f64,to:0f64,start:0f64,end:0f64,rate:1f64});
        let target=p.start+num.round((h.sample-p.from)/p.rate);
        if h.sample-p.from>guard && p.to-h.sample>guard && target>last && target<p.end {
            result=result.push(Pin{sourceSample:h.sample,targetSample:target,index:0,strength:h.strength});
            last=target;
        }
    }
    for k in a.indices(length(map.pieces)-j) {result=result.push(map.pins.at_or(j+k+1,first));}
    let pins=result.freeze();
    return WarpMap{pins:pins,pieces:intervals(pins),target:map.target,neutral:map.neutral,error:0};
}

record Render {data:List<f64>,gain:f64,error:u32,}
fn fail(code:u32)->Render {return Render{data:[],gain:1f64,error:code};}
fn rendered(data:List<f64>)->Render {return Render{data:data,gain:1f64,error:0};}
fn normalize(row:Render)->Render {
    if row.error!=0 {return row;}
    let top=m.max(1f64,peak(row.data));
    if !is_finite(top) {return fail(8);}
    return Render{data:if top>1f64 {row.data.map(fn(v)=>v/top)} else {row.data},gain:1f64/top,error:0};
}
fn index(frame:f64,ch:u32,channels:u32)->u32 {return u(frame)*channels+ch;}
fn sample(r:a.Recording,pos:f64,c:u32)->f64 {return get(r.samples,index(pos,c,r.channels));}
fn copy(r:a.Recording,data:Buffer<f64>,src:f64,dest:f64,n:f64)->Buffer<f64> {
    var out:Buffer<f64>=data;
    for i in a.indices(u(n)*r.channels) {
        out=out.set(u(dest)*r.channels+i,get(r.samples,u(src)*r.channels+i));
    }
    return out;
}
fn beats(r:a.Recording,data:Buffer<f64>,p:Piece)->Buffer<f64> {
    let count=m.min(p.to-p.from,p.end-p.start);
    var out:Buffer<f64>=copy(r,data,p.from,p.start,count);
    let fade=if p.rate==1f64 {0f64} else {f.beat_fade(r.rate,count)};
    for i in a.indices(u(fade)) {
        for c in a.indices(r.channels) {
            let j=index(p.start+count-fade+real(i),c,r.channels);
            let x=out.at_or(j,0f64)*((fade-real(i)-1f64)/fade);
            out=out.set(j,x);
        }
    }
    return out;
}
fn repitch(r:a.Recording,data:Buffer<f64>,p:Piece)->Buffer<f64> {
    if p.rate==1f64 {return copy(r,data,p.from,p.start,p.end-p.start);}
    let filter=f.resampling(p.rate);
    let cutoff=filter.cutoff;
    let radius=filter.radius;
    var out:Buffer<f64>=data;
    for i in a.indices(u(p.end-p.start)) {
        let frame=p.start+real(i);
        let pos=p.from+real(i)*p.rate;
        let base=floor(pos);
        if cutoff==1f64 && pos==base {out=copy(r,out,base,frame,1f64);} else {
            out=resample(r,out,frame,pos,base,cutoff,radius);
        }
    }
    return out;
}
record Search {previous:f64,ideal:f64,step:f64,radius:f64,count:u32,}
fn score(r:a.Recording,s:Search,at:f64)->f64 {
    var p:f64=0f64;
    var q:f64=0f64;
    var dot:f64=0f64;
    for i in a.indices(s.count) {
        for c in a.indices(min(2,r.channels)) {
            let x=sample(r,s.previous+real(i)*s.step,c);
            let y=sample(r,at+real(i)*s.step,c);
            p=p+x*x;
            q=q+y*y;
            dot=dot+x*y;
        }
    }
    return (if p*q>1e-14f64 {dot/sqrt(p*q)} else {0f64})-0.028f64*m.abs(at-s.ideal)/s.radius;
}
record Match {at:f64,work:f64,}
fn search(r:a.Recording,p:Piece,previous:f64,offset:f64,hop:f64,count:f64,work:f64)->Match {
    let hi=p.to-count;
    if count<=hop {return Match{at:hi,work:work};}
    let params=f.search_params(r.rate);
    let step=params.coarse;
    let radius=params.search;
    let ideal=f.speech_ideal(p.from,offset,p.rate,hi);
    let low=m.max(p.from,ideal-radius);
    let high=m.min(hi,ideal+radius);
    let s=Search{previous:previous+hop,ideal:ideal,step:step,radius:radius,count:u(ceil(hop/step))};
    let coarse=floor((high-low)/step)+1f64;
    var best:f64=ideal;
    var highScore:f64= -m.infinity();
    for i in a.indices(u(coarse)) {
        let at=low+real(i)*step;
        let value=score(r,s,at);
        if value>highScore {best=at;highScore=value;}
    }
    let start=m.max(low,best-step);
    let n=m.min(high,best+step)-start+1f64;
    best=ideal;
    highScore=score(r,s,ideal);
    for i in a.indices(u(n)) {
        let at=start+real(i);
        let value=score(r,s,at);
        if value>highScore {best=at;highScore=value;}
    }
    return Match{at:best,work:work+(coarse+n+1f64)*real(s.count)*real(min(2,r.channels))};
}
record Wave {out:Buffer<f64>,work:f64,}
fn speech(r:a.Recording,state:Wave,p:Piece)->Wave {
    let size=p.end-p.start;
    let hop=f.speech_hop(r.rate,p.to,p.from,size);
    if p.rate==1f64 || hop<2f64 {return Wave{out:beats(r,state.out,p),work:state.work};}
    var out:Buffer<f64>=copy(r,state.out,p.from,p.start,2f64*hop);
    var prev:f64=p.from;
    var work:f64=state.work;
    for k in a.indices(u(ceil(size/hop)-1f64)) {
        if work<=1.8e8f64 {
            let offset=real(k+1)*hop;
            let count=m.min(2f64*hop,size-offset);
            let width=m.min(hop,count);
            let choice=search(r,p,prev,offset,hop,count,work);
            work=choice.work;
            out=join(r,out,choice.at,p.start+offset,width,count);
            prev=choice.at;
        }
    }
    return Wave{out:out,work:work};
}
fn resample(r:a.Recording,data:Buffer<f64>,frame:f64,pos:f64,base:f64,cutoff:f64,radius:f64)->Buffer<f64> {
    let channels=a.indices(r.channels);
    var out:Buffer<f64>=data;
    let first=m.max(0f64,base-radius+1f64);
    let end=m.min(r.frames,base+radius+1f64);
    var total:f64=0f64;
    for j in a.indices(u(end-first)) {
        let at=first+real(j);
        let x=at-pos;
        let w=raised.sinc(x*cutoff)*raised.sinc(x/radius)*cutoff;
        total=total+w;
        for c in channels {
            let k=index(frame,c,r.channels);
            let v=out.at_or(k,0f64)+sample(r,at,c)*w;
            out=out.set(k,v);
        }
    }
    for c in channels {
        let k=index(frame,c,r.channels);
        let v=out.at_or(k,0f64)/total;
        out=out.set(k,v);
    }
    return out;
}
fn join(r:a.Recording,data:Buffer<f64>,at:f64,start:f64,width:f64,count:f64)->Buffer<f64> {
    var out:Buffer<f64>=data;
    for i in a.indices(u(width)) {
        let w=f.speech_window(real(i),width);
        for c in a.indices(r.channels) {
            let j=index(start+real(i),c,r.channels);
            let x=out.at_or(j,0f64)*(1f64-w)+sample(r,at+real(i),c)*w;
            out=out.set(j,x);
        }
    }
    out=copy(r,out,at+width,start+width,count-width);
    return out;
}

fn reference(r:a.Recording)->u32 {
    let stride=m.max(1f64,floor(r.frames/2048f64));
    var best:f64= -1f64;
    var channel:u32=0;
    for ch in a.indices(r.channels) {
        var power:f64=0f64;
        for i in a.indices(u(ceil(r.frames/stride))) {
            let x=sample(r,real(i)*stride,ch);
            power=power+x*x;
        }
        if power>best {channel=ch;best=power;}
    }
    return channel;
}
fn wrap(x:f64)->f64 {return x-6.283185307179586f64*num.round(x/6.283185307179586f64);}
record Polar {mag:List<f64>,angles:List<f64>,}
fn polar(r:a.Recording,c:u32,center:f64,p:a.Plan)->Polar {
    let data=a.recorded(r,floor(center)-real(half(p.n)),p.n+1,c);
    let t=center-floor(center);
    let signal=a.indices(p.n).map(fn(i)=>get(data,i)*(1f64-t)+get(data,i+1)*t);
    let z=window(signal,p);
    let bins=a.indices(half(p.n)+1);
    return Polar{mag:bins.map(fn(k)=>m.hypot(get(z.re,k),get(z.im,k))),
        angles:bins.map(fn(k)=>m.atan2(get(z.im,k),get(z.re,k)))};
}
fn peaks(mag:List<f64>)->List<u32> {
    let threshold=peak(mag)*0.0003f64;
    var result:Buffer<u32>=Buffer.empty();
    for i in a.indices(length(mag)-2) {
        let x=get(mag,i+1);
        if x>=threshold && x>0f64 && x>get(mag,i) && x>=get(mag,i+2) {result=result.push(i+1);}
    }
    return result.freeze();
}
fn lock(row:Polar,phase:List<f64>)->List<f64> {
    let bins=peaks(row.mag);
    var cursor:u32=0;
    var result:Buffer<f64>=Buffer.empty();
    for k in a.indices(length(phase)) {
        cursor=repeat_until(length(bins),cursor,fn(i)=>i+1>=length(bins) || k*2<=bins.at_or(i,k)+bins.at_or(i+1,k),fn(j)=>fn(i)=>i+1);
        let bin=if k==0 || k+1==length(phase) {k} else {bins.at_or(cursor,k)};
        result=result.push(get(phase,bin)+get(row.angles,k)-get(row.angles,bin));
    }
    return result.freeze();
}
fn reconstruct(ax:Axis,row:Polar,locked:List<f64>,refAngles:List<f64>)->List<f64> {
    let n=ax.forward.n;
    let angles=locked.map_indexed(fn(i)=>fn(x)=>x+get(row.angles,i)-get(refAngles,i));
    let re=angles.map_indexed(fn(i)=>fn(x)=>get(row.mag,i)*m.cos(x));
    let im=angles.map_indexed(fn(i)=>fn(x)=>if i==0 || i==half(n) {0f64} else {get(row.mag,i)*m.sin(x)});
    let bins=a.indices(n);
    return transform(ax.inverse,Complex{re:bins.map(fn(k)=>get(re,mirror(k,n))),
        im:bins.map(fn(k)=>if k>half(n) {-get(im,n-k)} else {get(im,k)})}).re;
}
record Vocoder {mix:Mix,phase:List<f64>,previous:List<f64>,last:f64,cursor:u32,}
fn advance(phase:List<f64>,previous:List<f64>,angles:List<f64>,delta:f64,n:u32)->List<f64> {
    let step=6.283185307179586f64/real(n);
    return angles.map_indexed(fn(i)=>fn(x)=>wrap(get(phase,i)+(real(i)*step+
        wrap(x-get(previous,i)-real(i)*step*delta)/delta)*real(half(half(n)))));
}
fn empty_piece()->Piece {return Piece{from:0f64,to:0f64,start:0f64,end:0f64,rate:1f64};}
fn vocode(r:a.Recording,ax:Axis,ref:u32,frames:f64,pieces:List<Piece>,old:Vocoder,at:f64,single:Bool)->Vocoder {
    let cursor=repeat_until(length(pieces),old.cursor,fn(i)=>i+1>=length(pieces) || at<pieces.at_or(i,empty_piece()).end,fn(j)=>fn(i)=>i+1);
    let piece=pieces.at_or(cursor,empty_piece());
    let center=piece.from+(at-piece.start)*piece.rate;
    let p=ax.forward;
    let rows=a.indices(r.channels).map(fn(c)=>polar(r,c,center,p));
    let row=rows.at_or(ref,Polar{mag:[],angles:[]});
    let phase=if at==0f64 {row.angles} else {advance(old.phase,old.previous,row.angles,center-old.last,p.n)};
    let locked=lock(row,phase);
    let signals=rows.map(fn(z)=>reconstruct(ax,z,locked,row.angles));
    let mix=overlap(old.mix,signals,p,at-real(half(p.n)),frames,single);
    return Vocoder{mix:mix,phase:phase,previous:row.angles,last:center,cursor:cursor};
}
fn normalized_tone(value:f64,norm:f64)->f64 {return if norm>1e-8f64 {value/norm} else {0f64};}
fn into_buffer(data:List<f64>)->Buffer<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for v in data {out=out.push(v);}
    return out;
}
pub fn tones(r:a.Recording,frames:f64,pieces:List<Piece>,initial:List<f64>,single:Bool)->Render {
    let size=f.tonal_size(r.rate);
    let count=ceil((frames+size/2f64)/(size/4f64));
    if count*real(r.channels)*size*m.log2(size)*2f64>5e8f64 {return fail(7);}
    let ax=axis(u(size));
    let ref=reference(r);
    let mix=if length(initial)==0 {empty_mix(u(frames),r.channels)} else {Mix{samples:into_buffer(initial),norm:buffer_fill(u(frames),0f64)}};
    var v:Vocoder=Vocoder{mix:mix,phase:[],previous:[],last:0f64,cursor:0};
    for i in a.indices(u(count)) {v=vocode(r,ax,ref,frames,pieces,v,real(i)*size/4f64,single);}
    let norm=v.mix.norm.freeze();
    return rendered(v.mix.samples.freeze().map_indexed(fn(i)=>fn(x)=>normalized_tone(x,get(norm,u(floor(real(i)/real(r.channels)))))));
}
fn cost(p:Piece,channels:f64)->f64 {
    return (p.end-p.start)*(if p.rate==1f64 {channels} else {m.min(160f64,20f64*m.max(1f64,p.rate))*(channels+2f64)});
}
fn process(r:a.Recording,plan:WarpMap,mode:String)->Render {
    if plan.error!=0 {return fail(plan.error);}
    if plan.neutral {return rendered(r.samples);}
    if mode=="tones" {return tones(r,plan.target,plan.pieces,[],false);}
    if mode=="repitch" {
        var work:f64=0f64;
        for p in plan.pieces {work=work+cost(p,real(r.channels));}
        if work>2.8e8f64 {return fail(5);}
    }
    var w:Wave=Wave{work:0f64,out:buffer_fill(u(plan.target)*r.channels,0f64)};
    for p in plan.pieces {
        if mode=="speech" {w=speech(r,w,p);} else {
            w=Wave{work:0f64,out:if mode=="repitch" {repitch(r,w.out,p)} else {beats(r,w.out,p)}};
        }
    }
    if w.work>1.8e8f64 {return fail(6);}
    return rendered(w.out.freeze());
}
pub fn warp(r:a.Recording,plan:WarpMap,mode:String)->Render {return normalize(process(r,plan,mode));}

fn lifter(i:u32,n:u32,limit:f64)->f64 {
    let q=real(mirror(i,n));
    return if q<limit {(0.5f64+0.5f64*m.cos(3.141592653589793f64*q/limit))/real(n)} else {0f64};
}
fn adjust(env:List<f64>,k:u32,scale:f64)->f64 {
    let pos=m.min(real(half(length(env))),real(k)/scale);
    let i=u(floor(pos));
    let left=get(env,i);
    let level=left+(pos-real(i))*(get(env,i+1)-left);
    return f.formant_gain(level,get(env,k));
}
fn formant_gains(ax:Axis,rows:List<Complex>,limit:f64,scale:f64)->List<f64> {
    let size=ax.forward.n;
    let bins=a.indices(half(size)+1);
    let levels=bins.map(fn(k)=>sqrt(energy(rows,k,false)/real(length(rows))));
    let low=m.max(1e-9f64,peak(levels)*0.0008f64);
    let logged=a.indices(size).map(fn(i)=>m.log(m.max(low,get(levels,mirror(i,size)))));
    let z=transform(ax.inverse,Complex{re:logged,im:[]});
    let re=z.re.map_indexed(fn(i)=>fn(x)=>x*lifter(i,size,limit));
    let im=z.im.map_indexed(fn(i)=>fn(x)=>x*lifter(i,size,limit));
    let env=transform(ax.forward,Complex{re:re,im:im}).re;
    return bins.map(fn(k)=>adjust(env,k,scale));
}
fn formants(r:a.Recording,scale:f64,fundamental:f64)->Render {
    if scale==1f64 {return rendered(r.samples);}
    let size=f.formant_size(r.rate);
    let hop=size/4f64;
    let count=ceil(r.frames/hop)+3f64;
    if (count+1f64)*size*m.log2(size)*real(r.channels)*4f64>5e8f64 {return fail(9);}
    let ax=axis(u(size));
    let limit=f.cutoff(r.rate,size/2f64,fundamental);
    var mix:Mix=empty_mix(u(r.frames),r.channels);
    for i in a.indices(u(count)) {
        let start=(real(i)-3f64)*hop;
        let rows=analyze(r,ax.forward,start);
        let gains=formant_gains(ax,rows,limit,scale);
        let data=rows.map(fn(z)=>apply_gain(ax,z,gains,false));
        mix=overlap(mix,data,ax.forward,start,r.frames,false);
    }
    return rendered(divide_mix(mix,r.channels));
}
record Shape {target:f64,attack:f64,join:f64,maximum:f64,neutral:Bool,tail:f64,body:f64,}
pub fn shape_plan(r:a.Recording,duration:f64,attack:f64,cents:f64,formant:f64)->Shape {
    let plan=f.target(r.frames,duration,attack);
    let target=plan.target;
    let tail=plan.tailFrames;
    let body=plan.outFrames;
    let maximum=m.min(tail,m.max(0f64,body));
    return Shape{target:target,attack:attack,tail:tail,body:body,maximum:maximum,join:m.min(maximum,num.round(0.013f64*r.rate)),
        neutral:target==r.frames && cents==0f64 && formant==0f64};
}
fn resized(r:a.Recording,data:List<f64>)->a.Recording {
    return a.Recording{rate:r.rate,channels:r.channels,frames:real(length(data))/real(r.channels),samples:data};
}
fn stretch(r:a.Recording,target:f64,mode:String)->Render {
    if target==r.frames {return rendered(r.samples);}
    if target*real(r.channels)>16e6f64 {return fail(10);}
    return warp(r,pin_map([],r.frames,target,16e6f64),mode);
}
fn shape_body(r:a.Recording,s:Shape,cents:f64,formant:f64,hz:f64,mode:String)->Render {
    let t=f.transpose(cents,s.body);
    let stretched=stretch(r,t.intermediate,mode);
    if stretched.error!=0 {return stretched;}
    let shifted=stretch(resized(r,stretched.data),s.body,"repitch");
    if shifted.error!=0 {return shifted;}
    return formants(resized(r,shifted.data),f.envelope(formant,cents),hz*t.pitch);
}
fn crossfade(r:a.Recording,body:List<f64>,gain:f64,joinFrames:f64,i:u32)->f64 {
    let blend=f.blend(floor(real(i)/real(r.channels)),joinFrames);
    let old=if blend==1f64 {0f64} else {get(r.samples,i)};
    return old*(1f64-blend)+get(body,i)*gain*blend;
}
pub fn shape(r:a.Recording,s:Shape,joinFrames:f64,cents:f64,formant:f64,hz:f64,mode:String)->Render {
    if s.neutral {return rendered(r.samples);}
    let offset=u(s.attack)*r.channels;
    let head=a.indices(offset).map(fn(i)=>get(r.samples,i));
    let before=resized(r,a.indices(length(r.samples)-offset).map(fn(i)=>get(r.samples,offset+i)));
    let body=shape_body(before,s,cents,formant,hz,mode);
    if body.error!=0 {return body;}
    let top=m.max(1f64,peak(body.data));
    if !is_finite(top) {return fail(11);}
    let gain=1f64/top;
    let tail=a.indices(length(body.data)).map(fn(i)=>crossfade(before,body.data,gain,joinFrames,i));
    return Render{data:head.concat(tail),error:0,gain:gain};
}
record Key {take:u32,offset:f64,attack:f64,hz:f64,mode:String,pitch:f64,note:f64,}
record Take {frames:f64,protectedFrames:f64,hz:f64,note:f64,}
pub fn keys(takes:List<Take>,offsets:List<f64>,pitch:f64)->List<Key> {
    var result:Buffer<Key>=Buffer.empty();
    var index:u32=0;
    for row in takes {
        for x in offsets {
            result=result.push(Key{take:index,offset:x,attack:m.min(row.protectedFrames,row.frames-1f64),
                hz:if row.hz==0f64 {180f64} else {row.hz},mode:if row.hz==0f64 {"speech"} else {"tones"},
                pitch:100f64*x+pitch,note:row.note+x});
        }
        index=index+1;
    }
    return result.freeze();
}
record Sound {data:List<f64>,end:f64,next:f64,gain:f64,error:u32,}
pub fn sound(r:a.Recording,rate:f64,gap:f64,cursor:f64)->Sound {
    let step=r.rate/rate;
    let frames=ceil(r.frames/step);
    let end=cursor+frames;
    if end*2f64>8e6f64 {return Sound{data:[],end:end,next:end,gain:0f64,error:12};}
    let top=peak(r.samples);
    let gain=f.audition_gain(top);
    let filter=a.filter(step);
    var out:Buffer<f64>=Buffer.empty();
    for i in a.indices(u(frames)) {
        let pair=a.stereo_sinc(r.samples,r.channels,real(i)*step,filter);
        let edge=f.audition_edge(real(i),rate,frames);
        out=out.push(pair.l*gain*edge);
        out=out.push(pair.r*gain*edge);
    }
    return Sound{data:out.freeze(),end:end,next:end+num.round(rate*gap),gain:gain,error:0};
}
pub fn audition(sounds:List<Sound>)->Render {
    var data:Buffer<f64>=Buffer.empty();
    var cursor:u32=0;
    for row in sounds {
        for i in a.indices(cursor) {data=data.push(0f64);}
        for x in row.data {data=data.push(x);}
        cursor=2*u(row.next-row.end);
    }
    return normalize(rendered(data.freeze()));
}

// Share the same validation and take-analysis entry points when the spectral
// unit is compiled independently of the full Studio registry.
pub fn valid_audio(rate:f64,channels:f64,n:f64)->Bool {return a.valid_audio(rate,channels,n);}
pub fn normalized(data:List<f64>)->Bool {return a.normalized(data);}
pub fn valid_ratio(n:f64,d:f64)->Bool {return a.valid_ratio(n,d);}
pub fn transient_size(rate:f64)->f64 {return a.transient_size(rate);}
pub fn instrument_input(rate:f64,channels:f64,n:f64)->Bool {return a.instrument_input(rate,channels,n);}
pub fn pitch_bounds(rate:f64,probe:f64,hi:f64,lo:f64)->Bool {return a.pitch_bounds(rate,probe,hi,lo);}
pub fn analyze_take(data:List<f64>,rate:f64,channels:u32,o:a.ProbeSettings,d:a.Detection)->a.TakeResult {
    return a.analyze_take(data,rate,channels,o,d);
}
