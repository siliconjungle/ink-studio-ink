module StudioLookBatch;
import "portlook_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Image {w:u32,h:u32,rgba:List<f64>,}
record Pixels {width:u32,height:u32,data:List<List<f64>>,indices:List<u32>,}
pub fn colors()->List<f64> {return core.sequence(256).map(fn(i)=>core.linearPixel(f64_from_u32(i)));}
pub fn expand(indices:List<u32>,palette:List<f64>,coverage:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for index in indices {
        let c=palette.at_or(index,0f64);
        out=out.push(core.pixelRed(c)).push(core.pixelGreen(c)).push(core.pixelBlue(c)).push(coverage.at_or(i,255f64));
        i=i+1;
    }
    return out.freeze();
}
fn decode(src:core.SourceRow,i:u32,rule:core.MipRule,lut:List<f64>)->List<f64> {
    let p=i*4;
    let coverage=m.fround(core.byteScale(src.pigment.at_or(p+3,0f64)));
    if coverage==0f64 {return [];}
    let n=core.sourceNormal(src.normal,p);
    let rough=if length(src.roughness)>0 {core.roughnessByte(src.roughness.at_or(i,0f64))} else {rule.rough*rule.rough};
    let metal=if length(src.metal)>0 {core.byteScale(src.metal.at_or(i,0f64))} else {rule.metal};
    let a=src.appearance.at_or(p+3,0f64);
    var v:Buffer<f64>=buffer_fill(16,0f64);
    v=v.set(0,coverage).set(7,m.fround(rough)).set(14,m.fround(core.byteScale(a))).set(15,metal);
    for c in 0..3 {
        let base=lut.at_or(js.uint32(src.pigment.at_or(p+c,0f64)),0f64);
        let emission=lut.at_or(js.uint32(src.emission.at_or(i*rule.perPixel+c,0f64)),0f64);
        let captured=lut.at_or(js.uint32(src.appearance.at_or(p+c,0f64)),0f64);
        v=v.set(1+c,base).set(4+c,emission).set(8+c,n.at_or(c,0f64)).set(11+c,m.fround(core.premultiply(captured,a)));
    }
    return v.freeze();
}
fn add(sums:Buffer<f64>,values:List<f64>,weight:f64,vote:u32)->Buffer<f64> {
    var sum:Buffer<f64>=sums;
    let area=sum.at_or(0,0f64)+weight;
    sum=sum.set(0,area);
    for i in 0..15 {
        let x=sum.at_or(i+1,0f64)+values.at_or(i+1,0f64)*weight;
        sum=sum.set(i+1,x);
    }
    if vote>=16 {
        let v=sum.at_or(vote,0f64)+weight;
        sum=sum.set(vote,v);
    }
    return sum;
}
fn accumulate(data:Pixels,w:core.Window,span:core.Span)->List<f64> {
    var sums:Buffer<f64>=buffer_fill(span.size,0f64);
    let columns=core.sequence(w.count);
    for y in core.sequence(span.end-span.first) {
        let row=y+span.first;
        for x in columns {
            let j=row*data.width+w.sx+x;
            let values=data.data.at_or(j,[]);
            let weight=core.texelWeight(w.right,f64_from_u32(w.sx+x),w.left,w.bottom,f64_from_u32(row),w.top,values.at_or(0,0f64));
            if weight>0f64 && w.sx+x<data.width && row<data.height {
                let vote=if span.size>16 {16+data.indices.at_or(j,0)} else {0};
                sums=add(sums,values,weight,vote);
            }
        }
    }
    return sums.freeze();
}
fn paint(data:Pixels,rule:core.MipRule,span:core.Span,i:u32)->List<f64> {
    let sums=accumulate(data,core.window(span,i),span);
    return core.outputPixel(sums,0,span,rule);
}
fn emit(out:Buffer<f64>,pixel:List<f64>,offset:u32,stride:u32,scan:Bool)->Buffer<f64> {
    var result:Buffer<f64>=out;
    for k in 0..4 {
        if k<3 || scan {
            for i in 0..4 {
                result=result.set(offset+stride*k+i,pixel.at_or(4*k+i,0f64));
            }
        }
    }
    return result;
}
fn image(data:Pixels,rule:core.MipRule,level:core.Level)->Image {
    var out:Buffer<f64>=buffer_fill(level.bytes,0f64);
    for y in core.sequence(level.h) {
        for span in core.spans(level,y) {
            for i in core.sequence(span.count) {
                let p=paint(data,rule,span,i);
                out=emit(out,p,span.offset+i*4,level.stride,rule.scan);
            }
        }
    }
    return Image{w:level.w,h:level.h,rgba:out.freeze()};
}
pub fn chain(width:u32,height:u32,rule:core.MipRule,src:core.SourceRow,lut:List<f64>)->List<Image> {
    let rows=core.sequence(width*height).map(fn(i)=>decode(src,i,rule,lut));
    let data=Pixels{width:width,height:height,data:rows,indices:src.indices};
    return core.levels(width,height,rule.scan,length(rule.palette)).map(fn(l)=>image(data,rule,l));
}

// One small-image cache entry is validated by content rather than identity.
// Optimized callers can compare aligned maps in machine words.
fn same(a:List<u32>,b:List<u32>)->Bool {
    if length(a)!=length(b) {return false;}
    var i:u32=0;
    var ok:Bool=true;
    for v in a {
        ok=ok && v==b.at_or(i,0);
        i=i+1;
    }
    return ok;
}
pub fn unchanged(a:List<List<u32>>,b:List<List<u32>>)->Bool {
    var ok:Bool=length(a)==length(b);
    var i:u32=0;
    for values in a {
        ok=ok && same(values,b.at_or(i,[]));
        i=i+1;
    }
    return ok;
}
