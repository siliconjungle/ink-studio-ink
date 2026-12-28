module Studio.PixelSpritesTests;
import "../src/pixel_sprites.ink" as px;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83, kpz-sprite.js
// K.sprite.art("#+"), K.sprite.art("=*",{hang:true}) and K.pixel.edge.
fn a()->px.Sprite {return px.Sprite{w:2,h:1,ax:0f64,sink:0f64,hang:false,cells:[8,9]};}
fn b()->px.Sprite {return px.Sprite{..a(),hang:true,cells:[6,10]};}
fn patterns()->List<Option<px.Edge>> {
    let p=px.Edge{..px.edge(),up:[a(),b()],side:[a()],down:[b()],share:0f64,every:0f64};
    let q=px.Edge{..px.edge(),up:[b()],side:[a(),b()],every:2.5f64};
    return [Some(p),Some(q),None,Some(px.edge())];
}
fn world()->px.World {
    let xyz:List<f32>=[0.001,0.001,0.001,0.12,0.1,0.13,0.12,0.1,0.13,0.12,0.1,0.13,
        -0.02,-0.249,-0.24,0.07,0.06,0.04];
    let ramp:List<f32>=[1.0,2.0,4.0,7.0,5.0,6.0,4.0,0.0,4.0];
    let pat:List<f32>=[1.0,2.0,1.0,1.0,1.0,4.0,3.0,1.0,33.0];
    var data:Buffer<f32>=buffer_fill(144,0.0);
    var pix:Buffer<f32>=buffer_fill(72,0.0);
    for i in 0..9 {
        for j in 0..3 {data=data.set(i*16+j,xyz.at_or(i*3+j,0.0));}
        pix=pix.set(i*8,ramp.at_or(i,0.0)).set(i*8+1,f32_from_f64(0.5f64+f64_from_u32(i)/32f64));
        pix=pix.set(i*8+2,pat.at_or(i,0.0)).set(i*8+4,1.0);
    }
    pix=pix.set(11,0.6).set(12,0.0).set(13,0.8);
    return px.World{count:9,detail:0f64,data:data.freeze(),pix:Some(pix.freeze()),pats:patterns()};
}
fn test_binary32_projection_order_and_partial_cells()->Bool {
    // Dab 2 displaces 0 without moving its slot, 3 ties and loses.
    // Negative cell falls back to the dab, pattern 4 has an empty edge.
    let output:List<f32>=[
        0.08542686700820923,0.1,0.06896200776100159,2.0,0.0,1.0,0.0,0.9892276525497437,0.0,3.0,0.5625,0.26659882068634033,
        0.12371858954429626,0.08043520152568817,0.1272110491991043,1.0,0.6,0.0,0.8,0.012777888216078281,1.0,1.0,0.53125,0.20143459737300873,
        -0.02,-0.249,-0.24,4.0,0.0,1.0,0.0,0.1331283301115036,0.0,4.0,0.625,0.6216496825218201,
        0.08542686700820923,0.06,0.06896200776100159,5.0,0.0,1.0,0.0,0.46313366293907166,3.0,5.0,0.65625,0.26659882068634033];
    return px.anchors(world()).fold(fn(c)=>c.n==4 && c.data==output,fn(unit)=>false);
}
fn test_absent_and_present_empty_are_distinct()->Bool {
    let w=world();
    return px.anchors(px.World{..w,pix:None})==None && px.anchors(px.World{..w,pats:[Some(px.edge())]})==None &&
        px.anchors(px.World{..w,count:0})==Some(px.Cloud{n:0,data:[]}) && px.anchors(px.World{..w,count:10})==None;
}
fn test_detail_and_distance()->Bool {
    return px.anchorKeep(0f64,0f64)==1f64 && px.anchorKeep(0f64,0.125f64)==0.16666666666666666f64 &&
        px.anchorKeep(12f64,1f64/12f64)==0.25f64 && px.anchorKeep(24f64,1f64/96f64)==1f64;
}
fn test_edge_runs_and_defaults()->Bool {
    let q=px.edgeTable(patterns());
    let rows:List<f32>=[0.0,2.0,2.0,1.0,3.0,1.0,6.0,0.0,3.0,1.0,0.0,2.0,0.0,0.0,2.5,0.7,
        0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,6.0,0.7];
    return q.any && q.per==rows.concat(buffer_fill(224,0.0).freeze()) && q.sprites==[a(),b(),a(),b()];
}
fn test_full_run_reuse_and_pattern_limit()->Bool {
    let many=buffer_fill(63,a()).freeze();
    let one=px.Edge{..px.edge(),up:many,side:[a(),b()],down:[b()]};
    let two=px.Edge{..px.edge(),up:[b()],side:many};
    let q=px.edgeTable([Some(one),Some(two)]);
    let rows:List<f32>=[0.0,63.0,0.0,0.0,63.0,1.0,6.0,0.7,63.0,1.0,0.0,63.0,0.0,0.0,6.0,0.7];
    let missing:Option<px.Edge>=None;
    let skipped:List<Option<px.Edge>>=buffer_fill(32,missing).freeze();
    return q.sprites==many.concat([b()]) && q.per.take(16)==rows && !px.edgeTable(skipped.concat([Some(one)])).any;
}
fn test_numeric_key_alias_uses_the_winners_cell()->Bool {
    // cx=0,cy=0,cz=4096 and cx=0,cy=1,cz=0 share a JS Map key.
    var data:Buffer<f32>=buffer_fill(32,0.0);
    data=data.set(2,1024.0).set(16,0.13).set(17,0.38).set(18,0.09);
    let pix:List<f32>=[1.0,0.0,1.0,0.0,1.0,0.0,0.0,0.0,2.0,1.0,1.0,0.0,1.0,0.0,0.0,0.0];
    let w=px.World{data:data.freeze(),pix:Some(pix),count:2,detail:12f64,pats:patterns()};
    let row:List<f32>=[0.16416721045970917,0.38,0.15773111581802368,1.0,0.0,1.0,0.0,0.6521262526512146,0.0,1.0,1.0,0.3321564793586731];
    return px.anchors(w)==Some(px.Cloud{n:1,data:row});
}
fn test_cloud_across_the_origin_keeps_source_order()->Bool {
    var data:Buffer<f32>=buffer_fill(2048,0.0);
    var pix:Buffer<f32>=buffer_fill(1024,0.0);
    for i in 0..128 {
        data=data.set(16*i,f32_from_f64(f64_from_u32(i)/4f64-16f64)).set(16*i+1,0.1).set(16*i+2,0.11);
        pix=pix.set(8*i,2.0).set(8*i+1,0.25).set(8*i+2,1.0).set(8*i+4,1.0);
    }
    let w=px.World{data:data.freeze(),pix:Some(pix.freeze()),count:128,detail:12f64,pats:patterns()};
    let last:List<f32>=[15.75,0.1,0.11,127.0,0.0,1.0,0.0,0.9461061954498291,0.0,1.0,0.25,0.6863194108009338];
    return px.anchors(w).fold(fn(c)=>c.n==128 && c.data.drop(127*12)==last,fn(unit)=>false);
}

// Pinned Slate app.js e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc,
// captured texImage2D arrays after the real KIT.pixel.edgeTable/anchors.
// The final dab has a pattern but an unset (NaN) ramp lane.
fn strip(n:u32)->px.World {
    var data:Buffer<f32>=buffer_fill(16*(n+1),0.0);
    var pix:Buffer<f32>=buffer_fill(8*(n+1),0.0);
    for i in 0..258 {
        if i<=n {
            data=data.set(i*16,f32_from_f64(f64_from_u32(i)/4f64)).set(i*16+1,0.1).set(i*16+2,0.11);
            pix=pix.set(i*8,2.0).set(i*8+1,0.25).set(i*8+2,1.0).set(i*8+4,1.0);
        }
    }
    pix=pix.set(n*8,f32_from_f64(f64_from_bits(9221120237041090560)));
    return px.World{data:data.freeze(),pix:Some(pix.freeze()),count:n+1,detail:12f64,pats:patterns().take(1)};
}
fn atlas(t:px.Texture)->Bool {
    let header:List<f32>=[0.0,2.0,2.0,1.0,3.0,1.0,6.0,0.0];
    let first:List<f32>=[2.0,1.0,0.0,0.0,8.0,9.0];
    let next:List<f32>=[2.0,1.0,0.0,0.0,6.0,10.0];
    return t.width==12 && t.height==96 && length(t.data)==4608 && t.data.take(8)==header &&
        t.data.drop(8).take(1528)==buffer_fill(1528,0.0).freeze() &&
        t.data.drop(1536).take(6)==first && t.data.drop(1584).take(6)==next;
}
fn test_empty_anchor_channel_still_uploads_the_sprite_atlas()->Bool {
    let q=px.upload(strip(0));
    let absent=px.Upload{sprites:None,anchors:None,instances:0};
    return q.instances==0 && q.anchors==None && q.sprites.fold(fn(t)=>atlas(t),fn(unit)=>false) &&
        px.upload(px.World{..world(),pats:[]})==absent && px.upload(px.World{..world(),pix:None})==absent;
}
fn test_anchor_texture_row_boundary_and_padding()->Bool {
    let q=px.upload(strip(257));
    let last:List<f32>=[64.0,0.1,0.11,256.0,0.0,1.0,0.0,0.4663892686367035,0.0,1.0,0.25,0.21229411661624908];
    return q.instances==257 && q.anchors.fold(fn(t)=>t.width==768 && t.height==2 &&
        t.data.drop(3072)==last.concat(buffer_fill(3060,0.0).freeze()),fn(unit)=>false);
}
