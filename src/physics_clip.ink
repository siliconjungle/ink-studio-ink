module StudioPhysicsClip;
import "physics_deflate.ink" as transport;
import "physics_review.ink" as review;
import "physics_xpbd.ink" as xp;
import "physics_cloth.ink" as cloth;
import "splats_codec.ink" as codec;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// phf-cloth-review.js ink-cloth-delta-v1 payload immediately before
// CompressionStream / after DecompressionStream. Byte planes restart every
// 30 frames. Only free coordinates may use rounded signed offsets.
record Payload {header:review.Header,count:u32,step:f64,bytes:List<u32>,}
fn flatten(points:List<r.Point>)->List<f64> {
    var data:Buffer<f64>=Buffer.empty();
    for p in points {data=data.push(p.x).push(p.y).push(p.z);}
    return data.freeze();
}
fn lanes(c:review.Clip,rest:List<f64>,step:f64)->List<u32> {
    let free=c.header.regions.map(fn(v)=>v=="free");
    let zeros:Buffer<u32>=buffer_fill(length(rest),0);
    var widths:List<u32>=zeros.freeze();
    for frame in c.frames.drop(1) {widths=xp.review_lanes(flatten(frame),rest,free,widths,step);}
    return widths;
}
fn word(value:f64,rest:f64,step:f64,width:u32)->u32 {
    if width==4 {return f32_bits(f32_from_f64(value));}
    return g.unsigned(65536f64+xp.review_quantize(value,rest,step))&65535;
}
fn block(frames:List<List<r.Point>>,rest:List<f64>,widths:List<u32>,step:f64,bytes:Buffer<u32>)->Buffer<u32> {
    let values=frames.map(fn(v)=>flatten(v));
    var out:Buffer<u32>=bytes;
    var i:u32=0;
    for width in widths {
        if width!=0 {
            var prior:u32=0;
            var words:Buffer<u32>=Buffer.empty();
            for pose in values {
                let w=word(pose.at_or(i,0f64),rest.at_or(i,0f64),step,width);
                let residual=if width==2 {(65536+w-prior)&65535} else {w^prior};
                words=words.push(residual);
                prior=w;
            }
            out=codec.putPlanes(out,words.freeze(),width);
        }
        i=i+1;
    }
    return out;
}
pub fn pack(c:review.Clip,step:f64)->Result<Payload,String> {
    if !is_finite(step) || step<=0f64 {return Err("Invalid cloth quantization step");}
    let take=review.clip(c.header,c.frames)?;
    let rest=flatten(take.frames.at_or(0,[]));
    let widths=lanes(take,rest,step);
    var out:Buffer<u32>=buffer(widths);
    for v in rest {out=codec.putWord(out,f32_bits(f32_from_f64(v)));}
    let count=length(take.frames);
    var key:u32=1;
    while key<count limit 22223 {
        out=block(take.frames.drop(key).take(30),rest,widths,step,out);
        key=key+30;
    }
    return Ok(Payload{header:c.header,count:count,step:step,bytes:out.freeze()});
}
fn decoded(w:u32,rest:f64,step:f64,width:u32)->f64 {
    if width==4 {return f64_from_f32(f32_from_bits(w));}
    let q=if w>=32768 {f64_from_u32(w)-65536f64} else {f64_from_u32(w)};
    return xp.review_restore(rest,q,step);
}
record Layout {widths:List<u32>,stride:u32,rest:List<f64>,}
fn layout(p:Payload)->Result<Layout,String> {
    if !review.shape(p.header,p.count) || !is_finite(p.step) || p.step<=0f64 {return Err("Invalid cloth clip");}
    let n=p.header.nu*p.header.nv*3;
    let prefix=n*5;
    if length(p.bytes)<prefix || length(p.bytes)>prefix+(p.count-1)*n*4 {return Err("Invalid byte count");}
    let widths=p.bytes.take(n);
    var i:u32=0;
    var stride:u32=0;
    var valid:Bool=true;
    for w in widths {
        if w!=0 && w!=4 && !(w==2 && p.header.regions.at_or(quot_or(i,3,0),"")=="free") {valid=false;}
        stride=stride+w;
        i=i+1;
    }
    if !valid || prefix+stride*(p.count-1)!=length(p.bytes) ||
        !foldl(p.bytes,true,fn(b)=>fn(ok)=>ok && b<=255) {return Err("Invalid cloth clip lanes");}
    let rest=cloth.index(n).map(fn(k)=>codec.bound(p.bytes,n+k*4));
    return Ok(Layout{widths:widths,stride:stride,rest:rest});
}
fn points(x:List<f64>)->List<r.Point> {
    return cloth.index(quot_or(length(x),3,0)).map(fn(i)=>xp.triple(x,3*i));
}
record Decoding {frames:Buffer<List<r.Point>>,previous:List<u32>,}
fn frame(p:Payload,q:Layout,d:Decoding,index:u32)->Decoding {
    let row=rem_or(index-1,30,0);
    let key=index-row;
    let pitch=if p.count-key>=30 {30} else {p.count-key};
    var offset:u32=length(q.widths)*5+(key-1)*q.stride;
    var x:Buffer<f64>=buffer(q.rest);
    var prev:Buffer<u32>=buffer(d.previous);
    var i:u32=0;
    for width in q.widths {
        if width!=0 {
            let residual=codec.planes(p.bytes,offset,pitch,row,width);
            let old=if row==0 {0} else {prev.at_or(i,0)};
            let w=if width==2 {(old+residual)&65535} else {old^residual};
            prev=prev.set(i,w);
            x=x.set(i,decoded(w,q.rest.at_or(i,0f64),p.step,width));
            offset=offset+width*pitch;
        }
        i=i+1;
    }
    return Decoding{frames:d.frames.push(points(x.freeze())),previous:prev.freeze()};
}
pub fn open(p:Payload)->Result<review.Clip,String> {
    let q=layout(p)?;
    let zeros:Buffer<u32>=buffer_fill(length(q.widths),0);
    let start=Decoding{frames:buffer([points(q.rest)]),previous:zeros.freeze()};
    let done=repeat_until(p.count-1,start,fn(d)=>false,fn(i)=>fn(d)=>frame(p,q,d,i+1));
    return review.clip(p.header,done.frames.freeze());
}

record Compact {format:String,header:review.Header,frameCount:u32,step:f64,byteLength:u32,data:String,}
pub fn openCompact(p:Compact)->Result<review.Clip,String> {
    if p.format!="ink-cloth-delta-v1" || !review.shape(p.header,p.frameCount) || !is_finite(p.step) || p.step<=0f64 {return Err("Invalid compact cloth clip");}
    let n=p.header.nu*p.header.nv*3;
    if p.byteLength<n*5 || p.byteLength>n*5+(p.frameCount-1)*n*4 {return Err("Invalid compact cloth size");}
    let raw=transport.read(p.data,p.byteLength)?;
    return open(Payload{header:p.header,count:p.frameCount,step:p.step,bytes:raw});
}
pub fn packCompact(c:review.Clip,step:f64)->Result<Compact,String> {
    let payload=pack(c,step)?;
    return Ok(Compact{format:"ink-cloth-delta-v1",header:payload.header,frameCount:payload.count,step:step,
        byteLength:length(payload.bytes),data:transport.write(payload.bytes)});
}
