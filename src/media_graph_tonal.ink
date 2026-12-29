module Studio.MediaGraphTonal;
import "portmedia_core.ink" as core;
import "portmedia_spectral.ink" as dsp;
import "portmedia_formula.ink" as formula;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;
import "media_graph_fft.ink" as fft;
import "js_math.ink" as m;

// Reuse the phase tracker, peak locking and overlap-add kernels with the
// indexed graph FFT. Crop a single padded neighborhood for each channel.
fn analyze(source:audio.Audio,channel:u32,center:f64,p:core.Plan)->dsp.Polar {
    let start=floor(center)-f64_from_u32(dsp.half(p.n));
    let data=fft.scratch(audio.select(source,start,p.n+1,audio.channel(channel)));
    let fraction=center-floor(center);
    var signal:Buffer<f64>=Buffer.empty();
    for i in core.indices(p.n) {
        let x=data.at_or(i,0f64)*(1f64-fraction)+data.at_or(i+1,0f64)*fraction;
        signal=signal.push(x);
    }
    let transformed=fft.transform(p,signal.freeze(),[],true);
    var mag:Buffer<f64>=Buffer.empty();
    var angles:Buffer<f64>=Buffer.empty();
    for k in core.indices(dsp.half(p.n)+1) {
        let x=transformed.re.at_or(k,0f64);
        let y=transformed.im.at_or(k,0f64);
        mag=mag.push(m.hypot(x,y));
        angles=angles.push(m.atan2(y,x));
    }
    return dsp.Polar{mag:mag.freeze(),angles:angles.freeze()};
}
fn synthesize(p:core.Plan,row:dsp.Polar,locked:List<f64>,ref:List<f64>)->List<f64> {
    let half=dsp.half(p.n);
    let phases=fft.scratch(locked);
    let reference=fft.scratch(ref);
    let angles=fft.scratch(row.angles);
    var real:Buffer<f64>=buffer_fill(p.n,0f64);
    var imag:Buffer<f64>=buffer_fill(p.n,0f64);
    var k:u32=0;
    for magnitude in row.mag {
        let a=phases.at_or(k,0f64)+angles.at_or(k,0f64)-reference.at_or(k,0f64);
        let x=magnitude*m.cos(a);
        real=real.set(k,x);
        if k!=0 && k!=half {
            let y=magnitude*m.sin(a);
            real=real.set(p.n-k,x);
            imag=imag.set(k,y).set(p.n-k,-y);
        }
        k=k+1;
    }
    let result=fft.transform(p,real.freeze(),imag.freeze(),false);
    return result.re.freeze();
}
record Plan {source:audio.Audio,axes:dsp.Axis,ref:u32,frames:f64,pieces:List<dsp.Piece>,single:Bool,}
fn step(plan:Plan,old:dsp.Vocoder,at:f64)->dsp.Vocoder {
    let pieces=plan.pieces;
    let cursor=repeat_until(length(pieces),old.cursor,fn(i)=>i+1>=length(pieces) || at<pieces.at_or(i,dsp.empty_piece()).end,fn(j)=>fn(i)=>i+1);
    let piece=pieces.at_or(cursor,dsp.empty_piece());
    let center=piece.from+(at-piece.start)*piece.rate;
    let p=plan.axes.forward;
    let rows=core.indices(plan.source.channels).map(fn(c)=>analyze(plan.source,c,center,p));
    let ref=rows.at_or(plan.ref,dsp.Polar{mag:[],angles:[]});
    let phase=if at==0f64 {ref.angles} else {dsp.advance(old.phase,old.previous,ref.angles,center-old.last,p.n)};
    let locked=dsp.lock(ref,phase);
    let data=rows.map(fn(row)=>synthesize(plan.axes.inverse,row,locked,ref.angles));
    let mixed=dsp.overlap(old.mix,data,p,at-f64_from_u32(dsp.half(p.n)),plan.frames,plan.single);
    return dsp.Vocoder{mix:mixed,phase:phase,previous:ref.angles,last:center,cursor:cursor};
}
fn finish(mix:dsp.Mix,channels:u32)->dsp.Render {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for sample in mix.samples.freeze() {
        let weight=mix.norm.at_or(quot_or(i,channels,0),0f64);
        out=out.push(dsp.normalized_tone(sample,weight));
        i=i+1;
    }
    return dsp.rendered(out.freeze());
}
pub fn tones(s:audio.Audio,frames:f64,pieces:List<dsp.Piece>,initial:List<f64>,single:Bool)->dsp.Render {
    let rate=f64_from_u32(s.sampleRate);
    let size=formula.tonal_size(rate);
    let count=ceil((frames+size/2f64)/(size/4f64));
    if count*f64_from_u32(s.channels)*size*m.log2(size)*2f64>5e8f64 {return dsp.fail(7);}
    let recording=core.Recording{samples:s.samples,rate:rate,frames:f64_from_u32(audio.frames(s)),channels:s.channels};
    let ref=if s.channels==1 {0} else {dsp.reference(recording)};
    let plan=Plan{source:s,axes:dsp.axis(v.natural(size)),ref:ref,frames:frames,pieces:pieces,single:single};
    let data=if length(initial)==0 {buffer_fill(v.natural(frames)*s.channels,0f64)} else {fft.scratch(initial)};
    let start=dsp.Mix{samples:data,norm:buffer_fill(v.natural(frames),0f64)};
    var state:dsp.Vocoder=dsp.Vocoder{mix:start,phase:[],previous:[],last:0f64,cursor:0};
    for i in core.indices(v.natural(count)) {state=step(plan,state,f64_from_u32(i)*size/4f64);}
    return finish(state.mix,s.channels);
}
