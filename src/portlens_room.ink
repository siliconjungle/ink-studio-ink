module StudioLensRoom;
import "js_number.ink" as n;
import "rig.ink" as r;

record Extent {width:f64,height:f64,}
pub fn dimensions(images:List<Extent>,limit:f64)->Extent {
    var best:Extent=Extent {width:0f64,height:0f64};
    for image in images {
        if image.width*image.height>best.width*best.height {best=image;}
    }
    let k=limit/r.max(limit,r.max(best.width,best.height));
    return Extent {width:r.max(1f64,n.round(best.width*k)),height:r.max(1f64,n.round(best.height*k))};
}
pub fn rgba(data:List<f64>,channels:u32,indices:List<u32>,fallback:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for p in indices {
        for c in 0..4 {
            out=out.push(if channels==0 {fallback.at_or(c,255f64)} else {if c>=channels {255f64} else {data.at_or(p*channels+c,0f64)}});
        }
    }
    return out.freeze();
}
pub fn scalar(data:List<f64>,peak:f64)->List<f64> {
    return data.map(fn(v)=>n.round(255f64*r.sat(v/peak)));
}
pub fn finish(rough:List<f64>,metal:List<f64>,indices:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for p in indices {
        out=out.push(rough.at_or(p,100f64));
        out=out.push(metal.at_or(p,0f64));
        out=out.push(255f64);
        out=out.push(255f64);
    }
    return out.freeze();
}
pub fn shade(rgbaBytes:List<f64>,opacity:List<f64>)->List<f64> {
    return rgbaBytes.map_indexed(fn(i)=>fn(v)=>if (i&3)==3 {n.round(v*opacity.at_or(wrapping_shr(i,2),255f64)/255f64)} else {v});
}
pub fn normals(data:List<f64>,channels:u32,indices:List<u32>,premultiplied:Bool)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for p in indices {
        let i=p*channels;
        let gain=if premultiplied {data.at_or(i+3,0f64)} else {1f64};
        for c in 0..3 {
            let v=(data.at_or(i+c,0f64)/gain+1f64)*0.5f64;
            out=out.push(if n.truthy(gain) {n.round(r.sat(v)*255f64)} else {if c==2 {255f64} else {128f64}});
        }
        out=out.push(255f64);
    }
    return out.freeze();
}
pub fn vertices(positions:List<f64>,normal:List<f64>,uv:List<f64>,indices:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for p in indices {
        for c in 0..3 {out=out.push(positions.at_or(p*3+c,0f64));}
        for c in 0..3 {out=out.push(normal.at_or(p*3+c,0f64));}
        for c in 0..2 {out=out.push(uv.at_or(p*2+c,0f64));}
    }
    return out.freeze();
}
