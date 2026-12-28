module Studio.PixelGpuTests;
import "../src/pixel_gpu.ink" as px;
import "../src/rig.ink" as r;

// K.pixel.gpu, kpx-pixel.js (ee23e527e767bd90a47edc8a817c6774dbfd7a83).
fn pack(pats:List<px.Pattern>)->px.Packed {
    return px.gpu(px.World{pats:pats,ramps:[[2,9,1],[42,61,5,8,51,33,21,35,64],[]],rampOff:[false,true,true]});
}
fn test_default_kinds_and_four_vec4_rows()->Bool {
    let names=["masonry","planks","tiles","lawn","leaves","thatch","turf","water","needles","rock","plain"];
    let q=pack(names.map(fn(k)=>px.Pattern{..px.pattern(k),sun:r.point(-0.25f64,1f64,0.5f64)}));
    let kinds:List<f32>=[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0,9.0,10.0];
    let rows:List<List<f32>>=[
        [9.0,5.0,2.0,0.25,7.0],[5.0,0.0,0.0,0.0,11.0],[5.0,4.0,0.0,0.0,13.0],
        [0.22,6.0,1.6,0.0,17.0],[6.0,0.55,0.6,0.3,29.0,-0.25,1.0,0.5,4.0],
        [5.0,2.0,2.0,0.0,31.0],[6.0,0.7,1.6,0.0,23.0,0.0,0.0,1.0],
        [7.0,0.35,0.6,0.0,19.0],[1.0,0.45,4.0,0.0,37.0],[5.0,0.3,0.0,0.0,41.0]];
    var expected:Buffer<f32>=buffer_fill(512,0.0);
    var k:u32=0;
    for row in rows {
        var i:u32=k*16;
        for value in row {expected=expected.set(i,value);i=i+1;}
        k=k+1;
    }
    return q.kinds==kinds.concat(buffer_fill(22,0.0).freeze()) && q.params==expected.freeze();
}
fn test_flower_widths_explicit_zero_and_fallbacks()->Bool {
    let lawn=px.Pattern{..px.pattern("lawn"),cell:0f64,tufts:0f64,seed:123f64,
        flowers:[[11f64,12f64],[21f64,22f64,23f64],[31f64,32f64],[40f64,41f64]]};
    let turf=px.Pattern{..px.pattern("turf"),wind:0f64,clumps:3f64,base:67f64,
        flowers:[[1f64,2f64,0f64],[3f64,4f64],[5f64,6f64]]};
    let stone=px.Pattern{..px.pattern("masonry"),stone:[0f64,3f64],joint:0f64,vary:0f64};
    let rows:List<f32>=[
        0.0,6.0,1.6,3.0,123.0,11.0,12.0,11.0,21.0,22.0,23.0,31.0,32.0,31.0,0.0,0.0,
        6.0,0.7,1.6,2.0,23.0,3.0,67.0,0.0,1.0,2.0,0.0,3.0,4.0,3.0,0.0,0.0,
        0.0,3.0,0.0,0.0,7.0];
    return pack([lawn,turf,stone]).params.take(37)==rows;
}
fn test_ramp_clipping_and_off_flags()->Bool {
    let q=pack([]);
    let values:List<f32>=[2.0,9.0,1.0,0.0,0.0,0.0,0.0,0.0,42.0,61.0,5.0,8.0,51.0,33.0,21.0,35.0];
    let lens:List<f32>=[3.0,24.0,16.0];
    return q.ramps==values.concat(buffer_fill(496,0.0).freeze()) && q.lens==lens.concat(buffer_fill(61,0.0).freeze());
}
fn test_last_pattern_and_last_ramp()->Bool {
    let plank=px.Pattern{..px.pattern("planks"),along:"y",width:0f64};
    let ids:List<u32>=[11,7];
    let q=px.gpu(px.World{pats:buffer_fill(33,plank).freeze(),ramps:buffer_fill(65,ids).freeze(),rampOff:[]});
    return length(q.params)==512 && length(q.ramps)==512 && length(q.kinds)==32 && length(q.lens)==64 &&
        q.params.at_or(496,0.0)==5.0 && q.params.at_or(497,0.0)==2.0 &&
        q.kinds.at_or(31,0.0)==2.0 && q.lens.at_or(63,0.0)==2.0 && q.ramps.at_or(505,0.0)==7.0;
}

// Pinned Slate app.js e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc,
// sampled after its outline union and before edge-table upload.
fn test_outline_groups_use_shared_ramp_entries_and_preserve_flags()->Bool {
    let ramps:List<List<u32>>=[[1,2],[7,8],[1,2,7,8],[1,2],[10,10],[10],[10,11],[],[4,5,6,17,18,9,20,21,12],[12,4]];
    let q=px.gpu(px.World{pats:[],ramps:ramps,rampOff:[true,false,false,false,false,false,false,true]});
    let lens=px.outlineLens(q);
    let expected:List<f32>=[114.0,98.0,100.0,98.0,194.0,193.0,194.0,240.0,264.0,290.0,320.0];
    return length(lens)==64 && lens.take(11)==expected && lens.at_or(63,0.0)==2016.0 && q.lens.at_or(0,0.0)==18.0;
}
