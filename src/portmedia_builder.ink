module StudioMediaBuilder;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Extent {start:f64,stop:f64,}
pub fn extent(first:f64,last:f64,offset:f64,channels:f64)->Extent {
    return Extent{start:(first+offset)*channels,stop:(last+offset)*channels};
}
pub fn scale(data:List<f64>,gain:f64)->List<f64> {return data.map(fn(x)=>x*gain);}
pub fn peak(data:List<f64>,previous:f64)->f64 {
    var level:f64=previous;
    for x in data {level=m.max(level,m.abs(x));}
    return level;
}
pub fn shared(peak:f64)->f64 {return 0.82f64/m.max(0.82f64,peak);}
pub fn bake(data:List<f64>,channels:f64,start:f64,frames:f64,rise:f64,fall:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var index:f64=start;
    for x in data {
        let at=floor(index/channels);
        out=out.push(x*m.min(1f64,m.min(at/m.max(1f64,rise),(frames-1f64-at)/m.max(1f64,fall))));
        index=index+1f64;
    }
    return out.freeze();
}
pub fn median(values:List<f64>)->f64 {
    return f64_from_bits(values.map(fn(x)=>f64_bits(x)).sort().at_or(wrapping_shr(length(values),1),0));
}
pub fn order(a:f64,b:f64,x:f64,y:f64,center:f64,brightness:f64)->f64 {
    return m.abs(a-center)+0.15f64*m.abs(x-brightness)-m.abs(b-center)-0.15f64*m.abs(y-brightness);
}
pub fn distance(key:f64,velocity:f64,other:f64,level:f64)->f64 {
    return m.abs(key-other)/12f64+m.abs(velocity-level)*1.6f64;
}
pub fn position(index:f64,count:f64)->f64 {return index/(count-1f64);}
pub fn start(first:f64,onset:f64,rate:f64)->f64 {return m.max(first,onset-n.round(rate*0.006f64));}
record Body {first:f64,last:f64,start:f64,end:f64,rise:f64,fall:f64,fade:f64,quarter:f64,onset:f64,}
pub fn body(first:f64,last:f64,onset:f64,attack:f64,held:f64,loop_start:f64,widths:List<f64>,rate:f64)->Body {
    let minimum=ceil(rate*0.02f64);
    let stop=if held-first>=minimum {held} else {last};
    let a=m.max(first,m.min(attack,stop-minimum));
    let b=m.min(stop,a+floor(rate*5.9f64));
    let end=m.max(onset+1f64,stop);
    let start=m.min(attack-1f64,m.min(end-1f64,loop_start));
    let fade=core.decimal(median(widths)/rate,1e6f64);
    return Body{first:a,last:b,start:start,end:end,rise:n.round(rate*0.003f64),fall:n.round(rate*0.01f64),
        fade:fade,quarter:core.decimal(fade*0.25f64,1e8f64),onset:core.decimal((attack-onset)/rate,1e6f64)};
}
pub fn marker(loop_points:List<f64>,start:f64,rate:f64)->List<f64> {
    return loop_points.map(fn(x)=>core.decimal((x-start)/rate,1e6f64));
}
pub fn loop_fade(loop_points:List<f64>)->f64 {
    return m.min(0.008f64,(loop_points.at_or(1,0f64)-loop_points.at_or(0,0f64))*0.2f64);
}
pub fn key(suggested:f64,midi:f64,key:f64)->f64 {
    return if suggested>=0f64 && suggested<=127f64 && m.abs(midi-key)<1.5f64 {suggested} else {key};
}
pub fn edges(rate:f64,width:f64,release:Bool)->List<f64> {
    if release {return [n.round(rate*0.0015f64),n.round(rate*0.013f64)];}
    return [n.round(rate*0.001f64),n.round(m.min(rate*0.02f64,width*0.55f64))];
}
pub fn tail(frames:List<f64>,rate:f64)->f64 {
    var time:f64=0.04f64;
    for x in frames {time=m.max(time,x/rate);}
    return core.decimal(time,1e6f64);
}
pub fn breath(value:f64)->f64 {return m.max(0.12f64,m.min(0.8f64,value*1.15f64));}
