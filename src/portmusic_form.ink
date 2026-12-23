module StudioMusicForm;
import "portmusic_forms.ink" as data;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
pub fn draw(hash:u32)->f64 {return f64_from_u32(hash)/4294967296f64;}
// At a half-integer, inspect the product residual before rounding away from zero.
pub fn decimal(x:f64,factor:f64)->f64 {
    let a=m.abs(x);
    let product=a*factor;
    let whole=floor(product);
    let part=product-whole;
    let up=part>0.5f64 || (part==0.5f64 && m.fused(a,factor,-product)>=0f64);
    let rounded=(if up {whole+1f64} else {whole})/factor;
    return if x<0f64 {-rounded} else {rounded};
}
pub fn root(pc:f64)->f64 {return 60f64+pc;}
pub fn valid(duration:f64,tempo:f64)->Bool {
    return duration>=90f64 && duration<=120f64 && tempo>=80f64 && tempo<=136f64;
}
pub fn catalog()->List<data.Form> {return data.forms();}
record Event {beat:f64,duration:f64,midi:f64,velocity:f64,}
pub fn hook(root:f64,steps:List<f64>,seed:u32,accents:List<u32>)->List<Event> {
    let ideas=data.ideas();
    let chosen=index(floor(draw(seed)*f64_from_u32(length(ideas))));
    let empty:List<data.Tone>=[];
    return ideas.at_or(chosen,empty).map_indexed(fn(i)=>fn(t)=>Event{beat:t.beat,duration:t.duration,
        midi:root+steps.at_or(t.degree,0f64),velocity:decimal(t.velocity+(draw(accents.at_or(i,0))-0.5f64)*0.09f64,1000000f64)});
}
record Pitch {midi:f64,degree:f64,absolute:Bool,}
fn resolve(p:Pitch,root:f64,steps:List<f64>)->f64 {
    if p.absolute {return p.midi;}
    let degree=p.degree-1f64;
    return root+steps.at_or(index(n.remainder(degree+70f64,7f64)),0f64)+12f64*floor(degree/7f64);
}
pub fn pitches(rows:List<Pitch>,root:f64,steps:List<f64>)->List<f64> {
    let values=rows.map(fn(p)=>resolve(p,root,steps));
    var lo:f64=127f64;
    var hi:f64=0f64;
    var ok:Bool=true;
    for x in values {
        lo=m.min(lo,x);
        hi=m.max(hi,x);
        ok=ok && x>=0f64 && x<=127f64 && x==floor(x);
    }
    return if ok && hi-lo<=36f64 {values} else {[]};
}
record Part {base:f64,fraction:f64,index:u32,}
fn share(i:u32,x:f64)->Part {return Part{base:floor(x),fraction:x-floor(x),index:i};}
fn award(row:Part,rows:List<Part>,extra:f64)->f64 {
    let rank=foldl(rows,0f64,fn(r)=>fn(count)=>if r.fraction>row.fraction ||
        (r.fraction==row.fraction && r.index<row.index) {count+1f64} else {count});
    return if rank<extra {row.base+1f64} else {row.base};
}
record Span {bars:f64,from:f64,to:f64,bpm:f64,swing:f64,}
record Change {beat:f64,tempo:f64,swing:f64,}
record TempoMap {tempo:f64,swing:f64,changes:List<Change>,}
record Layout {bars:f64,sections:List<Span>,map:TempoMap,}
record Section {minimum:f64,weight:f64,pace:f64,pulse:String,}
fn allocate(rows:List<Section>,bars:f64,minimum:f64,seeds:List<u32>)->List<f64> {
    let weights=rows.map_indexed(fn(i)=>fn(r)=>r.weight*(0.82f64+0.36f64*draw(seeds.at_or(i,0))));
    let available=bars-minimum;
    let weight=foldl(weights,0f64,fn(w)=>fn(sum)=>sum+w);
    let parts=weights.map_indexed(fn(i)=>fn(w)=>share(i,available*w/weight));
    let extra=available-foldl(parts,0f64,fn(r)=>fn(sum)=>sum+r.base);
    let allocation=parts.map(fn(p)=>award(p,parts,extra));
    return rows.map_indexed(fn(i)=>fn(r)=>r.minimum+allocation.at_or(i,0f64));
}
pub fn arrange(rows:List<Section>,duration:f64,tempo:f64,seeds:List<u32>)->Layout {
    let minimum=foldl(rows,0f64,fn(r)=>fn(sum)=>sum+r.minimum);
    let bars=m.max(minimum,n.round(tempo*duration/240f64));
    let spans=allocate(rows,bars,minimum,seeds);
    let pace=rows.map_indexed(fn(i)=>fn(r)=>spans.at_or(i,0f64)/r.pace);
    let base=240f64*foldl(pace,0f64,fn(x)=>fn(sum)=>sum+x)/duration;
    return timeline(rows,spans,bars,base);
}
fn timeline(rows:List<Section>,spans:List<f64>,bars:f64,base:f64)->Layout {
    var beat:f64=0f64;
    var i:u32=0;
    var sections:Buffer<Span>=Buffer.empty();
    var changes:Buffer<Change>=Buffer.empty();
    for r in rows {
        let size=spans.at_or(i,0f64);
        let end=beat+size*4f64;
        let bpm=decimal(base*r.pace,1000000f64);
        let swing=if r.pulse=="broken" {0.548f64} else {0.5f64};
        sections=sections.push(Span{bars:size,from:beat,to:end,bpm:bpm,swing:swing});
        if i>0 {changes=changes.push(Change{beat:beat,tempo:bpm,swing:swing});}
        beat=end;
        i=i+1;
    }
    let result=sections.freeze();
    let first=result.at_or(0,Span{bars:0f64,from:0f64,to:0f64,bpm:0f64,swing:0f64});
    return Layout{bars:bars,sections:result,map:TempoMap{tempo:first.bpm,swing:first.swing,changes:changes.freeze()}};
}
