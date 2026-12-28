module Studio.PixelGpu;

import "portpixel_material.ink" as material;
import "js_number.ink" as number;
import "rig.ink" as r;

// W.pats[].o in kpx-pixel.js. Construct with pattern(kind), then override
// only the desired fields. Keep omitted values distinct from explicit zero
// where a material permits disabling a feature.
record Pattern {
    kind:String,seed:f64,stone:List<f64>,joint:f64,vary:f64,width:f64,along:String,tile:List<f64>,
    flowers:List<List<f64>>,tufts:f64,cell:f64,patch:f64,clump:f64,clumps:f64,base:f64,wind:f64,
    ripple:f64,ripples:f64,twinkle:f64,tier:f64,marks:f64,mark:f64,
    course:f64,bundle:f64,droop:f64,cluster:f64,mix:f64,sunK:f64,sun:r.Point,
}
pub fn pattern(kind:String)->Pattern {
    return Pattern{kind:kind,seed:0f64,stone:[],joint:2f64,vary:0.25f64,width:5f64,along:"x",tile:[],
        flowers:[],tufts:if kind=="turf" {0.7f64} else {0.22f64},cell:6f64,patch:1.6f64,clump:6f64,
        clumps:0f64,base:0f64,wind:1f64,ripple:7f64,ripples:0.35f64,twinkle:0.6f64,tier:0f64,
        marks:if kind=="needles" {0.45f64} else {0.3f64},mark:0f64,course:5f64,bundle:2f64,droop:2f64,
        cluster:6f64,mix:0.55f64,sunK:0.6f64,sun:r.zero()};
}
record World {pats:List<Pattern>,ramps:List<List<u32>>,rampOff:List<Bool>,}
record Packed {kinds:List<f32>,params:List<f32>,ramps:List<f32>,lens:List<f32>,}
fn fallback(x:f64,otherwise:f64)->f64 {return if number.truthy(x) {x} else {otherwise};}
fn flowers(o:Pattern,turf:Bool)->List<f64> {
    let fl=o.flowers.take(if turf {2} else {3});
    let n=f64_from_u32(length(fl));
    let scale=fallback(o.patch,1.6f64);
    var row:List<f64>=[];
    if turf {
        row=[fallback(o.clump,6f64),o.tufts,scale,n,fallback(o.seed,23f64),o.clumps,o.base,o.wind];
    } else {
        row=[o.tufts,fallback(o.cell,6f64),scale,n,fallback(o.seed,17f64)];
    }
    for f in fl {
        let a=f.at_or(0,0f64);
        row=row.concat([a,f.at_or(1,0f64),f.at_or(2,a)]);
    }
    return row;
}
fn params(o:Pattern)->List<f64> {
    if o.kind=="masonry" {return [o.stone.at_or(0,9f64),o.stone.at_or(1,5f64),o.joint,o.vary,fallback(o.seed,7f64)];}
    if o.kind=="planks" {
        let axis=if o.along=="z" {1f64} else {if o.along=="y" {2f64} else {0f64}};
        return [fallback(o.width,5f64),axis,0f64,0f64,fallback(o.seed,11f64)];
    }
    if o.kind=="tiles" {return [o.tile.at_or(0,5f64),o.tile.at_or(1,4f64),0f64,0f64,fallback(o.seed,13f64)];}
    if o.kind=="turf" || o.kind=="lawn" {return flowers(o,o.kind=="turf");}
    if o.kind=="leaves" {
        return [fallback(o.cluster,6f64),o.mix,o.sunK,o.marks,fallback(o.seed,29f64),
            o.sun.x,o.sun.y,o.sun.z,fallback(o.mark,4f64)];
    }
    if o.kind=="thatch" {return [fallback(o.course,5f64),fallback(o.bundle,2f64),o.droop,0f64,fallback(o.seed,31f64)];}
    if o.kind=="water" {return [fallback(o.ripple,7f64),o.ripples,fallback(o.twinkle,0.6f64),0f64,fallback(o.seed,19f64)];}
    if o.kind=="needles" {return [o.tier+1f64,o.marks,fallback(o.mark,4f64),0f64,fallback(o.seed,37f64)];}
    if o.kind=="rock" {return [fallback(o.mark,5f64),o.marks,0f64,0f64,fallback(o.seed,41f64)];}
    return [];
}
// Four vec4s per material. The high bit at 16 records rampOff even
// for a present but empty ramp. Missing rows stay entirely zeroed.
pub fn gpu(w:World)->Packed {
    var kinds:Buffer<f32>=buffer_fill(32,0.0);
    var rows:Buffer<f32>=buffer_fill(512,0.0);
    var ramps:Buffer<f32>=buffer_fill(512,0.0);
    var lens:Buffer<f32>=buffer_fill(64,0.0);
    var k:u32=0;
    for o in w.pats.take(32) {
        kinds=kinds.set(k,f32_from_f64(material.code(o.kind)));
        var j:u32=16*k;
        for v in params(o) {rows=rows.set(j,f32_from_f64(v));j=j+1;}
        k=k+1;
    }
    k=0;
    for ramp in w.ramps.take(64) {
        let size=material.ramp_length(f64_from_u32(length(ramp)),w.rampOff.at_or(k,false));
        lens=lens.set(k,f32_from_f64(size));
        var j:u32=8*k;
        for id in ramp.take(8) {ramps=ramps.set(j,f32_from_f64(f64_from_u32(id)));j=j+1;}
        k=k+1;
    }
    return Packed{kinds:kinds.freeze(),params:rows.freeze(),ramps:ramps.freeze(),lens:lens.freeze()};
}

// Slate app.js groups ramps for the outline pass after KIT.pixel.gpu.
// Compare the clipped Float32 rows. Repeated colours in the left ramp
// count separately, while each right-hand colour is a membership test.
fn overlap(a:List<f32>,b:List<f32>)->Bool {
    var count:u32=0;
    for x in a {
        var found:Bool=false;
        for y in b {found=found || x==y;}
        if found {count=count+1;}
    }
    return count>=2;
}
fn flags(value:f32)->u32 {return number.uint32(number.round(f64_from_f32(value))) & 31;}
pub fn outlineLens(p:Packed)->List<f32> {
    var labels:Buffer<u32>=buffer_fill(64,0);
    var rows:Buffer<List<f32>>=Buffer.empty();
    for i in 0..64 {
        labels=labels.set(i,i);
        let size=flags(p.lens.at_or(i,0.0)) & 15;
        rows=rows.push(p.ramps.drop(8*i).take(size));
    }
    let colors=rows.freeze();
    for i in 0..64 {
        let a=colors.at_or(i,[]);
        if length(a)>=2 {
            for j in 0..64 {
                if j>i && labels.at_or(i,0)!=labels.at_or(j,0) && overlap(a,colors.at_or(j,[])) {
                    // Match the ordered union f(i) -> f(j), even when
                    // a later pair joins two previously merged groups.
                    let from=labels.at_or(i,0);
                    let into=labels.at_or(j,0);
                    for k in 0..64 {
                        if labels.at_or(k,0)==from {labels=labels.set(k,into);}
                    }
                }
            }
        }
    }
    var lens:Buffer<f32>=Buffer.empty();
    for i in 0..64 {
        let value=flags(p.lens.at_or(i,0.0))+32*labels.at_or(i,0);
        lens=lens.push(f32_from_f64(f64_from_u32(value)));
    }
    return lens.freeze();
}
