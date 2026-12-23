module StudioImageBytes;
import "portimages_core.ink" as core;
import "portcolor_raised.ink" as transfer;
import "rig.ink" as r;
import "js_math.ink" as m;

// The straight unorm8 path uses the same reciprocal multiplication as
// convertColor. Alpha is decoded by division, independent of the RGB curve.
pub fn byteTable(linearize:Bool)->List<f64> {
    let k=1f64/255f64;
    return core.seq(256).map(fn(i)=>if linearize { transfer.decode(f64_from_u32(i)*k) } else { f64_from_u32(i)*k });
}
fn byteComponent(table:List<f64>,data:List<u32>,i:u32)->f64 {
    return table.at_or(data.at_or(i,0),0f64);
}
fn byteAlpha(data:List<u32>,i:u32,stride:u32)->f64 {
    return if stride==4 { f64_from_u32(data.at_or(i+3,0))/255f64 } else { 1f64 };
}
pub fn bytePlane(data:List<u32>,stride:u32,table:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for p in core.seq(quot_or(length(data),stride,0)) {
        out=out.push(byteComponent(table,data,i)).push(byteComponent(table,data,i+1))
            .push(byteComponent(table,data,i+2)).push(byteAlpha(data,i,stride));
        i=i+stride;
    }
    return out.freeze();
}
pub fn byteThreshold(data:List<u32>,stride:u32,table:List<f64>,plan:core.SelectPlan,maxValue:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for pixel in core.seq(quot_or(length(data),stride,0)) {
        let alpha=byteAlpha(data,i,stride);
        let rgb=r.point(byteComponent(table,data,i),byteComponent(table,data,i+1),byteComponent(table,data,i+2));
        let weight=core.selected(core.ScanPoint{i:i,a:alpha,visible:alpha!=0f64},rgb,plan);
        let value=core.unit(weight);
        out=out.push(if maxValue==0f64 { value } else { core.quantize(value,maxValue) });
        i=i+stride;
    }
    return out.freeze();
}
// Quantizing an encoded byte only needs the 255 half-step boundaries.
// Close to a boundary, evaluate the original forward transfer to preserve
// its exact binary64 rounding, including ties.
pub fn cuts()->List<f64> {
    return core.seq(255).map(fn(i)=>transfer.decode((f64_from_u32(i)+0.5f64)/255f64));
}
pub fn displayByte(x:f64,edges:List<f64>)->f64 {
    if x<=0f64 { return 0f64; }
    if x>=1f64 { return 255f64; }
    if length(edges)==0 { return core.quantize(x,255f64); }
    var lo:u32=0;
    var step:u32=128;
    for i in 0..8 {
        let middle=lo+step;
        let boundary=edges.at_or(middle-1,1f64);
        if x>=boundary { lo=middle; }
        step=quot_or(step,2,0);
    }
    if (lo>0 && x-edges.at_or(lo-1, -1f64)<1e-10f64) || edges.at_or(lo,2f64)-x<1e-10f64 {
        return core.quantize(core.unit(transfer.encode(x)),255f64);
    }
    return f64_from_u32(lo);
}
record PackedLayer { values:List<f64>,error:u32, }
pub fn byteLayer(stack:core.MaterialStack,rule:core.MaterialRule,start:u32,original:List<f64>,stride:u32,edges:List<f64>)->PackedLayer {
    let grid=if core.present(stack.back) {stack.back.grid} else {stack.front.grid};
    var out:Buffer<f64>=Buffer.empty();
    var error:u32=0;
    for i in core.seq(quot_or(length(original),stride,0)) {
        let p=core.materialPixel(stack,rule,grid,start+i);
        if error==0 { error=p.error; }
        if p.bounds== -1f64 {
            let j=i*stride;
            out=out.push(original.at_or(j,0f64)).push(original.at_or(j+1,0f64)).push(original.at_or(j+2,0f64));
            if stride==4 { out=out.push(original.at_or(j+3,0f64)); }
        } else {
            if error==0 && !(is_finite(p.x) && is_finite(p.y) && is_finite(p.z)) { error=5; }
            out=out.push(displayByte(p.x,edges)).push(displayByte(p.y,edges)).push(displayByte(p.z,edges));
            if stride==4 { out=out.push(core.quantize(core.unit(p.a),255f64)); }
        }
    }
    return PackedLayer{values:out.freeze(),error:error};
}

// A floating-point height plane needs one value per texel. Keep the
// material records internal and return the first conversion failure.
pub fn heightLayer(stack:core.MaterialStack,rule:core.MaterialRule,start:u32,original:List<f64>,single:Bool)->PackedLayer {
    let grid=if core.present(stack.back) {stack.back.grid} else {stack.front.grid};
    var out:Buffer<f64>=Buffer.empty();
    var error:u32=0;
    for i in core.seq(length(original)) {
        let p=core.materialPixel(stack,rule,grid,start+i);
        let x=if p.bounds== -1f64 { original.at_or(i,0f64) } else { p.x };
        if error==0 {
            error=p.error;
            if error==0 && !is_finite(x) {error=5;}
            if error==0 && single && !is_finite(m.fround(x)) {error=6;}
        }
        out=out.push(x);
    }
    return PackedLayer{values:out.freeze(),error:error};
}
