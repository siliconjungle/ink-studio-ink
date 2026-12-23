module StudioPixelEmission;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "noise.ink" as noise;
import "portpixel_rows.ink" as row;
record Style { pitch:f64,front:f64,body:f64,gap:f64,direction:f64,start:f64,end:f64, }
record Wave { crest:List<u32>,body:List<List<u32>>, }
record Radial { origin:List<f64>,scale:List<f64>,teeth:List<f64>,twist:f64,amount:f64, }
pub fn style(crest:f64,body:f64,gap:f64,speed:f64,start:f64,end:f64)->Style {
    return Style{pitch:crest+body+gap,front:gap+body,body:body,gap:gap,
        direction:if speed<0f64 { -1f64 } else { 1f64 },start:start,end:end};
}
pub fn period(pitch:f64,count:f64,speed:f64)->f64 { return pitch*count/m.abs(speed); }
pub fn travel(phase:f64,speed:f64,time:f64)->f64 { return phase+speed*time; }
pub fn teeth(count:u32,seed:f64)->List<f64> {
    var h:u32=n.uint32(seed);
    for code in [101,109,105,115,115,105,111,110,32,98,97,110,100,115] {
        h=word_narrow_u64_to_u32(word_widen_u32_to_u64(h ^ word_narrow_u64_to_u32(code))*16777619);
    }
    let origin=if h==0 { 1 } else { h };
    let ticks:Buffer<u32>=buffer_fill(count,0);
    return ticks.freeze().map_indexed(fn(i)=>fn(v)=>noise.fraction(noise.random_word(origin,i))*2f64-1f64);
}
fn wrap(v:f64,size:f64)->f64 {
    let rem=n.remainder(v,size);
    return if rem<0f64 { rem+size } else { rem };
}
fn tooth(teeth:List<f64>,u:f64)->f64 {
    let count=length(teeth);
    let point=wrap(u,f64_from_u32(count));
    let i=n.uint32(point);
    let a=teeth.at_or(i,m.nan());
    return a+(teeth.at_or(rem_or(i+1,count,0),m.nan())-a)*(point-floor(point));
}
pub fn distance(a:Radial,x:f64,y:f64,w:f64,h:f64)->f64 {
    let dx=(x-a.origin.at_or(0,w/2f64))/a.scale.at_or(0,1f64);
    let dy=(y-a.origin.at_or(1,h/2f64))/a.scale.at_or(1,1f64);
    let d=m.hypot(dx,dy);
    if length(a.teeth)==0 { return d; }
    let angle=m.atan2(dy,dx)*f64_from_u32(length(a.teeth))/6.283185307179586f64;
    let t=0.77f64*tooth(a.teeth,angle+a.twist*d)+0.23f64*tooth(a.teeth,2f64*angle-0.023f64*d);
    return d+a.amount*t*m.min(1f64,d/m.max(12f64,a.amount*1.65f64));
}
record Sample { color:List<u32>,alpha:u32,crest:Bool,error:u32, }
pub fn active(s:Style,d:f64)->Bool { return d>=s.start && d<s.end; }
pub fn sample(s:Style,waves:List<Wave>,shift:f64,d:f64,opacity:f64)->Sample {
    let clear=Sample{color:[],alpha:0,crest:false,error:0};
    if !is_finite(d) { return Sample{..clear,error:1}; }
    if !active(s,d) { return clear; }
    if !is_finite(opacity) || opacity<0f64 || opacity>1f64 { return Sample{..clear,error:2}; }
    let alpha=row.byte(opacity*255f64);
    if alpha==0 { return clear; }
    let position=s.direction*(d-shift);
    let index=floor(position/s.pitch);
    if !(m.abs(index)<=9007199254740991f64) { return Sample{..clear,error:3}; }
    let within=wrap(position,s.pitch);
    if within<s.gap { return Sample{..clear,alpha:alpha}; }
    let crest=within>=s.front;
    let wave=waves.at_or(n.uint32(wrap(index,f64_from_u32(length(waves)))),Wave{crest:[],body:[]});
    let count=f64_from_u32(length(wave.body));
    let slot=n.uint32(m.min(count-1f64,floor((s.front-within)*count/s.body)));
    return Sample{color:if crest { wave.crest } else { wave.body.at_or(slot,[]) },alpha:alpha,crest:crest,error:0};
}
record Scan { w:u32,h:u32,y:u32,shift:f64, }
pub fn scan(a:Radial,s:Style,waves:List<Wave>,line:Scan,field:List<f64>,mask:List<f64>)->List<Sample> {
    let ticks:Buffer<u32>=buffer_fill(line.w,0);
    var out:Buffer<Sample>=Buffer.empty();
    var i:u32=0;
    for tick in ticks.freeze() {
        let d=if length(field)>0 { field.at_or(i,m.nan()) } else {
            distance(a,f64_from_u32(i)+0.5f64,f64_from_u32(line.y)+0.5f64,f64_from_u32(line.w),f64_from_u32(line.h)) };
        out=out.push(sample(s,waves,line.shift,d,mask.at_or(i,255f64)/255f64));
        i=i+1;
    }
    return out.freeze();
}
pub fn halo(data:List<u32>,gate:List<u32>,strength:f64)->List<u32> {
    var out:Buffer<u32>=buffer(data);
    var i:u32=0;
    for coverage in gate {
        let alpha=row.byte(m.max(0f64,m.min(1f64,f64_from_u32(data.at_or(i+3,0))*strength/255f64))*f64_from_u32(coverage));
        out=out.set(i+3,alpha);
        if alpha==0 { out=out.fill_range(i,3,0); }
        i=i+4;
    }
    return out.freeze();
}
