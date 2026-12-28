module Studio.RenderGridTests;

import "../src/render_grid.ink" as grid;
import "../src/js_math.ink" as math;

// src/render-grid.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83,
// using the signed viewport and source palette from tests/render-grid.test.js.
fn close(a:f64,b:f64)->Bool {return math.abs(a-b)<0.00000001f64;}
fn pair(a:List<f64>,x:f64,y:f64)->Bool {
    return length(a)==2 && close(a.at_or(0,0f64),x) && close(a.at_or(1,0f64),y);
}
fn signedPlan(mode:String)->Result<grid.Plan,String> {
    let d=grid.defaults(mode);
    return grid.prepare(grid.Definition{..d,size:11f64,origin:[3f64,-2f64],angle:-0.27f64});
}
fn rejected(d:grid.Definition)->Bool {return grid.prepare(d).fold(fn(p)=>false,fn(e)=>true);}
fn test_prepare_bounds_color_origin_and_finite_angle()->Bool {
    let d=grid.defaults("hex");
    return rejected(grid.defaults("circle")) && rejected(grid.Definition{..d,size:1f64}) &&
        rejected(grid.Definition{..d,gap:0.50001f64}) && rejected(grid.Definition{..d,aspect:0.24f64}) &&
        rejected(grid.Definition{..d,angle:f64_from_bits(9218868437227405312)}) &&
        rejected(grid.Definition{..d,origin:[0f64]}) && rejected(grid.Definition{..d,origin:[0f64,32769f64]}) &&
        rejected(grid.Definition{..d,gapColor:[0,0,256]}) && rejected(grid.Definition{..d,maxPixels:67108865});
}
fn checkBudget()->Result<Bool,String> {
    let d=grid.defaults("hex");
    let plan=grid.prepare(grid.Definition{..d,maxPixels:12})?;
    let size=grid.dimensions(plan,4,3)?;
    let huge=grid.Bounds{x:0f64,y:0f64,w:10000000f64,h:10000000f64};
    return Ok(size.pixels==12f64 && size.colorBytes==48f64 && size.textureReadsPerPixel==1f64 &&
        grid.dimensions(plan,4,4).fold(fn(v)=>false,fn(e)=>true) &&
        grid.cells(plan,huge,1000000).fold(fn(v)=>false,fn(e)=>true) &&
        grid.cellAt(plan,f64_from_bits(9221120237041090560),0f64).fold(fn(v)=>false,fn(e)=>true));
}
fn test_bounds_reject_before_allocating()->Bool {return checkBudget().fold(fn(ok)=>ok,fn(e)=>false);}

fn shape(mode:String,label:String,n:u32,center:List<f64>,edge:f64,corner:List<f64>)->Bool {
    return signedPlan(mode).fold(fn(p)=>grid.cellAt(p,-17.35f64,7.9f64).fold(fn(c)=>
        c.id==label && length(c.vertices)==n && pair(c.center,center.at_or(0,0f64),center.at_or(1,0f64)) &&
        close(c.edge.fold(fn(v)=>v,fn(unit)=> -1f64),edge) &&
        pair(c.vertices.at_or(0,[]),corner.at_or(0,0f64),corner.at_or(1,0f64)),fn(e)=>false),fn(e)=>false);
}
fn test_signed_cell_ids_and_rotated_polygon_corners()->Bool {
    let a=[-18.20295972004959f64,3.8680916071542857f64];
    return shape("hex","hex:-2:0:0",6,a,0.32928134587108415f64,[-12.055233722782216f64,5.461452330862571f64]) &&
        shape("triangle","triangle:-3:0:1",3,[-16.508987585539636f64,9.988858858147998f64],0.5785808489415332f64,a) &&
        shape("diamond","diamond:-2:2:0",4,[-17.469448269155308f64,6.518461572160485f64],0.458168501986453f64,a);
}
fn query(p:grid.Plan,x:f64,y:f64)->String {return grid.cellAt(p,x,y).fold(fn(c)=>c.id,fn(e)=>"");}
fn test_triangle_shared_edges_and_zero_signs()->Bool {
    return grid.prepare(grid.defaults("triangle")).fold(fn(p)=>
        query(p,0f64,0f64)=="triangle:0:0:0" && query(p,8f64,0f64)=="triangle:1:0:0" &&
        query(p,4f64,sqrt(3f64)*4f64)=="triangle:0:1:0" && query(p,6f64,3f64)=="triangle:0:0:0" &&
        query(p,7f64,4f64)=="triangle:0:0:1" && query(p,0f64,4f64)=="triangle:-1:0:1",fn(e)=>false);
}
fn viewport(mode:String,budget:u32,count:u32,first:String,last:String,x:f64,y:f64)->Result<Bool,String> {
    let p=signedPlan(mode)?;
    let box=grid.Bounds{x:-20f64,y:-20f64,w:40f64,h:40f64};
    let clipped=grid.cells(p,box,budget-1).fold(fn(v)=>false,fn(e)=>true);
    let rows=grid.cells(p,box,budget)?;
    let zero=grid.Cell{id:"",address:[],center:[],vertices:[],edge:None};
    let end=rows.at_or(count-1,zero);
    return Ok(clipped && length(rows)==count && rows.at_or(0,zero).id==first && end.id==last &&
        pair(end.center,x,y) && end.edge.fold(fn(v)=>false,fn(unit)=>true));
}
fn test_candidate_limit_counts_outside_polygons_and_both_halves()->Bool {
    return viewport("hex",132,26,"hex:-4:2:0","hex:2:0:0",24.20295972004959f64,-7.868091607154285f64).fold(fn(ok)=>ok,fn(e)=>false) &&
        viewport("triangle",264,48,"triangle:-4:1:1","triangle:3:-2:0",25.2687693137871f64,-24.637032636427136f64).fold(fn(ok)=>ok,fn(e)=>false) &&
        viewport("diamond",272,77,"diamond:-7:-3:0","diamond:5:3:0",20.203082918073367f64,18.91928388147865f64).fold(fn(ok)=>ok,fn(e)=>false);
}

// Capture each original RGB triplet and alpha in little-endian order, then
// fold every output word using Math.imul(hash ^ word, 16777619) >>> 0.
fn palette(i:u32)->u32 {
    let r=i*93;
    return (r&255)|wrapping_shl((r+31)&255,8)|wrapping_shl((r+62)&255,16)|wrapping_shl(i&255,24);
}
fn checksum(f:grid.Frame)->u32 {
    var h:u32=2166136261;
    for word in f.pixels {h=(h ^ word)*16777619;}
    return h;
}
fn image(mode:String,gap:f64,input:grid.Frame)->Result<grid.Frame,String> {
    let d=grid.defaults(mode);
    let p=grid.prepare(grid.Definition{..d,size:9.3f64,origin:[-2.7f64,3.1f64],angle:0.29f64,
        aspect:0.8f64,gap:gap,gapColor:[7,9,11]})?;
    return grid.apply(input,Some(p));
}
fn frames(mode:String,filled:u32,lined:u32,top:u32,bottom:u32)->Result<Bool,String> {
    let blank:Buffer<u32>=buffer_fill(1961,0);
    let words=blank.freeze().map_indexed(fn(i)=>fn(q)=>palette(i));
    let f=grid.Frame{w:53,h:37,pixels:words,alpha:true};
    let a=image(mode,0f64,f)?;
    let b=image(mode,0.13f64,f)?;
    return Ok(a.alpha && b.alpha && a.pixels.at_or(0,0)==top && b.pixels.at_or(1960,0)==bottom &&
        checksum(a)==filled && checksum(b)==lined && f.pixels.at_or(0,0)==4071168);
}
fn test_original_hex_pixels_alpha_and_clipping()->Bool {
    return frames("hex",3921305491,1387413144,55916055,4278913287).fold(fn(ok)=>ok,fn(e)=>false);
}
fn test_original_triangle_pixels_alpha_and_opaque_gaps()->Bool {
    return frames("triangle",2136724444,1094695057,4071168,4278913287).fold(fn(ok)=>ok,fn(e)=>false);
}
fn test_original_diamond_pixels_and_gaps()->Bool {
    return frames("diamond",2194977207,3956393801,49863098,2823169800).fold(fn(ok)=>ok,fn(e)=>false);
}
fn rgbOnly()->Result<Bool,String> {
    let d=grid.defaults("diamond");
    let p=grid.prepare(grid.Definition{..d,size:2f64,gap:0.5f64})?;
    let a=grid.Frame{w:3,h:2,pixels:[197121,394500,591879,789258,986637,1184016],alpha:false};
    let b=grid.apply(a,Some(p))?;
    let bad=grid.Frame{..a,h:3};
    let pass=grid.apply(bad,None)?;
    return Ok(!b.alpha && b.pixels==[197121,591879,591879,789258,1184016,1184016] &&
        pass==bad && grid.apply(bad,Some(p)).fold(fn(v)=>false,fn(e)=>true));
}
fn test_rgb_only_exact_gap_tie_and_disabled_passthrough()->Bool {
    return rgbOnly().fold(fn(ok)=>ok,fn(e)=>false);
}
