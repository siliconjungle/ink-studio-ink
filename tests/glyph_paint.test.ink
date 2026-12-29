module Studio.GlyphPaintTests;
import "../src/glyph_grid.ink" as g;
import "../src/glyph_paint.ink" as p;
import "../src/rig.ink" as r;
import "../src/porttype_ascii.ink" as ascii;

// Original atlas and inspection glyph fixture, tests/glyph-grid.test.js
// at ee23e527. FNV-1a checks include every transparent pixel and byte.
fn ok(v:Result<Bool,String>)->Bool {return v.fold(fn(b)=>b,fn(e)=>false);}
fn frame(w:u32,h:u32,states:u32,cells:List<u32>)->Result<g.Frame,String> {
    let grid=g.create(g.Options{..g.options(w,h),states:Some(states),initial:g.Initial.Cells(cells)})?;
    return Ok(g.snapshot(grid));
}
fn tiles()->List<Option<p.Tile>> {
    let red=p.Tile{..p.glyph("A","#ff0000"),background:Some("#000030")};
    return [None,Some(red),Some(p.glyph("◇","#00ff00"))];
}
fn diamond()->List<p.Glyph> {
    return [p.Glyph{key:"◇",rows:["..##..",".#..#.","#....#",".#..#.","..##.."]}];
}
fn digest(values:List<u32>)->u32 {
    var h:u32=2166136261;
    for word in values {h=(h ^ word)*16777619;}
    return h;
}
fn sample(data:p.Raster,x:u32,y:u32)->List<u32> {
    return data.rgba.drop((y*data.w+x)*4).take(4);
}
fn original(paper:p.Paper,scale:u32)->Result<p.Raster,String> {
    let f=frame(3,1,3,[1,2,0])?;
    return p.raster(paper,f,scale);
}
fn basic(data:p.Raster)->Bool {
    return data.w==18 && data.h==8 && digest(data.rgba)==3949578557 &&
        sample(data,0,0)==[0,0,48,255] && sample(data,8,0)==[0,255,0,255] &&
        sample(data,8,1)==[0,0,0,0] && sample(data,12,0)==[0,0,0,0];
}
fn test_original_atlas_and_custom()->Bool {
    let paper=p.paint("glyph",tiles(),diamond());
    let data=paper.fold(fn(t)=>original(t,1),fn(e)=>Err(e));
    let twice=paper.fold(fn(t)=>original(t,2),fn(e)=>Err(e));
    let green=twice.fold(fn(v)=>sample(v,17,1),fn(e)=>[]);
    return green==[0,255,0,255] && data.fold(fn(v)=>basic(v),fn(e)=>false) &&
        twice.fold(fn(v)=>v.w==36 && v.h==16 && digest(v.rgba)==3110632069,fn(e)=>false);
}
fn test_eightfold_replication()->Bool {
    let paper=p.paint("glyph",tiles(),diamond());
    let out=paper.fold(fn(t)=>original(t,8),fn(e)=>Err(e));
    return out.fold(fn(v)=>v.w==144 && v.h==64 && digest(v.rgba)==2535841221,fn(e)=>false);
}
fn world()->p.Options {
    return p.Options{..p.options(),origin:r.point(2f64,3f64,4f64),
        across:r.point(0.1f64,0f64,0f64),down:r.point(0f64,-0.1f64,0f64)};
}
fn defaults()->p.Splat {
    return p.Splat{position:r.zero(),width:0f64,rgb:r.zero(),density:0f64,emissive:false,depth:false};
}
fn firstGreen(s:p.Splat)->Bool {
    return s.rgb==r.point(0f64,1f64,0f64) && s.position==r.point(2.85f64,2.95f64,4f64);
}
fn limited(t:p.Paper,f:g.Frame)->Result<Bool,String> {
    let out=p.emit(t,f,p.Options{..world(),maxSplats:1})?;
    let s=out.points.at_or(0,defaults());
    return Ok(out.emitted==1 && out.truncated && length(out.points)==1 &&
        s.position==r.point(2.25f64,2.95f64,4f64) && s.rgb==r.point(1f64,0f64,0f64) &&
        s.width==0.43f64*0.1f64 && s.density==1f64 && s.emissive && s.depth);
}
fn full(t:p.Paper,f:g.Frame)->Result<Bool,String> {
    let out=p.emit(t,f,p.Options{..world(),maxSplats:26})?;
    let bg=p.emit(t,f,p.Options{..world(),background:true})?;
    let first=bg.points.at_or(0,defaults());
    let last=out.points.at_or(25,defaults());
    return Ok(out.emitted==26 && !out.truncated && length(out.points)==26 &&
        firstGreen(out.points.at_or(16,defaults())) && last.position==r.point(2.95f64,2.55f64,4f64) &&
        last.rgb==r.point(0f64,1f64,0f64) && bg.emitted==58 && !bg.truncated &&
        first.position==r.point(2.05f64,2.95f64,4f64) && first.rgb==r.point(0f64,0f64,48f64/255f64));
}
fn untilGreen(t:p.Paper,f:g.Frame)->Result<p.Emission,String> {
    return p.emitWith(t,f,world(),fn(i,s)=>s.rgb.y==0f64);
}
fn reject(t:p.Paper,f:g.Frame)->Result<p.Emission,String> {
    return p.emitWith(t,f,p.options(),fn(i,s)=>false);
}
fn stopping(t:p.Paper,f:g.Frame)->Result<Bool,String> {
    let none=reject(t,f)?;
    let prefix=untilGreen(t,f)?;
    let zero=p.emit(t,f,p.Options{..world(),density:0f64,maxSplats:1})?;
    return Ok(none.truncated && none.emitted==0 && none.points==[] &&
        prefix.truncated && prefix.emitted==16 && length(prefix.points)==16 &&
        !zero.truncated && zero.emitted==0 && zero.points==[]);
}
fn drawPaper(t:p.Paper)->Result<Bool,String> {
    let f=frame(3,1,3,[1,2,0])?;
    return Ok(ok(limited(t,f)) && ok(full(t,f)) && ok(stopping(t,f)));
}
fn test_world_splats_background_limits_and_callback()->Bool {
    let paper=p.paint("glyph",tiles(),diamond());
    return paper.fold(fn(t)=>ok(drawPaper(t)),fn(e)=>false);
}

// One slice of the original voxel grid in tests/cellular-lattices.test.js.
fn oddLayers(grid:g.Grid)->Result<g.Grid,String> {
    return g.stepWith(grid,1,fn(c)=>rem_or(c.z,2,0));
}
fn sliceFixture(grid:g.Grid)->Result<g.Frame,String> {
    let saved=g.snapshot(grid);
    let slice=g.slice(grid,3)?;
    let restored=g.restore(g.reset(grid),saved)?;
    let value=g.get(restored,2,2,3)?;
    let out=g.edit(grid,[g.Edit{..g.change(2,2),z:Some(5),state:Some(1)}]);
    let valid=saved.cells.at_or(43,1)==0 && slice.locked.at_or(7,0)==1 &&
        slice.cells.at_or(7,1)==0 && slice.cells.at_or(8,0)==1 && value==1;
    if !valid || g.snapshot(restored)!=saved {return Err("invalid packed slice");}
    if g.restore(grid,slice).fold(fn(v)=>true,fn(e)=>false) {return Err("accepted 2D slice");}
    if out.fold(fn(v)=>true,fn(e)=>false) {return Err("accepted invalid depth");}
    return Ok(slice);
}
fn sliceFrame()->Result<g.Frame,String> {
    let q=g.create(g.Options{..g.options(3,4),depth:5})?;
    let locked=g.edit(q,[g.Edit{..g.change(1,2),z:Some(3),state:Some(0),locked:Some(true)}])?;
    let grid=oddLayers(locked)?;
    return sliceFixture(grid);
}
fn test_original_voxel_slice_pixel_height()->Bool {
    let palette=p.paint("pixel",[None,Some(p.white())],[]);
    let slice=sliceFrame();
    let data=palette.fold(fn(t)=>slice.fold(fn(f)=>p.raster(t,f,1),fn(e)=>Err(e)),fn(e)=>Err(e));
    let height=data.fold(fn(v)=>v.h,fn(e)=>0);
    return height==4 && data.fold(fn(v)=>v.w==3 && sample(v,1,2)==[0,0,0,0] &&
        sample(v,2,2)==[255,255,255,255],fn(e)=>false);
}
fn unicode()->Result<Bool,String> {
    let f=frame(2,1,2,[0,1])?;
    let special=p.Tile{..p.glyph("😀","#ff00227f"),background:Some("#12345600")};
    let paper=p.paint("glyph",[None,Some(special)],[p.Glyph{key:"😀",rows:["🍃#..","..#"]}])?;
    let out=p.emit(paper,f,p.options())?;
    let a=out.points.at_or(0,defaults());
    let b=out.points.at_or(1,defaults());
    return Ok(out.emitted==2 && !out.truncated && a.rgb==r.point(1f64,0f64,34f64/255f64) &&
        a.position==r.point(0.375f64,-0.025f64,0f64) && a.width==0.43f64*0.05f64 &&
        b.position==r.point(8.5f64*0.05f64,-1.5f64*0.05f64,0f64) && b.density==127f64/255f64);
}
fn test_custom_supplementary_key_and_row_column()->Bool {return ok(unicode());}
fn pixels()->Result<Bool,String> {
    let f=frame(2,2,4,[2,1,3,0])?;
    let clear=p.Tile{..p.pixel("#33333300"),background:Some("#ffffff")};
    let tiles:List<Option<p.Tile>>=[None,Some(p.pixel("#12345678")),Some(p.pixel("#FEee00")),Some(clear)];
    let paper=p.paint("pixel",tiles,[])?;
    let out=p.raster(paper,f,1)?;
    let o=p.Options{..p.options(),origin:r.point(1f64,2f64,3f64),across:r.point(0.1f64,0f64,0.3f64),
        down:r.point(0.2f64,0.3f64,0f64),width:Some(0.035f64),density:0.7f64,background:true,emissive:false,depth:false};
    let points=p.emit(paper,f,o)?;
    let a=points.points.at_or(0,defaults());
    let b=points.points.at_or(1,defaults());
    let bytes=out.rgba==[254,238,0,255,18,52,86,120,0,0,0,0,0,0,0,0];
    let first=a.position==r.point(1.1500000000000001f64,2.15f64,3.15f64) && a.density==0.7f64 &&
        a.rgb==r.point(254f64/255f64,238f64/255f64,0f64) && !a.emissive && !a.depth;
    return Ok(bytes && first && points.emitted==2 && !points.truncated && b.width==0.035f64 &&
        b.position==r.point(1.25f64,2.15f64,3.45f64) && b.density==0.7f64*(120f64/255f64));
}
fn test_pixel_alpha_depth_width_and_oblique_axes()->Bool {return ok(pixels());}

// The state alphabet holds at most 256 tiles. Two adjacent sheets cover
// the complete 505-character repertoire, including the braille tail.
record Page {rgba:List<u32>,count:u32,}
fn page(letters:List<String>)->Result<Page,String> {
    let count=length(letters);
    let palette:List<Option<p.Tile>>=letters.map(fn(key)=>Some(p.Tile{..p.glyph(key,"#147b91d2"),background:Some("#26065f98")}));
    let paper=p.paint("glyph",palette,[])?;
    let cells=buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(v)=>i);
    let f=frame(count,1,count,cells)?;
    let data=p.raster(paper,f,1)?;
    let points=p.emit(paper,f,p.options())?;
    if points.truncated {return Err("unexpected point limit");}
    return Ok(Page{rgba:data.rgba,count:points.emitted});
}
fn test_full_atlas_paint_and_foreground_totals()->Bool {
    let letters=ascii.characters(ascii.atlas(ascii.circles()));
    let first=page(letters.take(256));
    let last=page(letters.drop(256));
    return length(letters)==505 &&
        first.fold(fn(v)=>length(v.rgba)==49152 && digest(v.rgba)==731055573 && v.count==3412,fn(e)=>false) &&
        last.fold(fn(v)=>length(v.rgba)==47808 && digest(v.rgba)==143532765 && v.count==2030,fn(e)=>false);
}

fn scaledWidth(t:p.Paper,f:g.Frame,a:r.Point,b:r.Point)->f64 {
    let q=p.emit(t,f,p.Options{..p.options(),across:a,down:b});
    return q.fold(fn(v)=>v.points.at_or(0,defaults()).width,fn(e)=>0f64);
}
fn widths()->Result<Bool,String> {
    let f=frame(1,1,2,[1])?;
    let t=p.paint("pixel",[None,Some(p.white())],[])?;
    let tiny=scaledWidth(t,f,r.point(1e-200f64,0f64,0f64),r.point(0f64,1e190f64,0f64));
    let large=scaledWidth(t,f,r.point(1e155f64,1e155f64,0f64),r.point(0f64,1e155f64,1e155f64));
    let tilted=scaledWidth(t,f,r.point(0.17f64,0.43f64,0.07f64),r.point(0.51f64,0.11f64,0.99f64));
    return Ok(tiny==4.3e-201f64 && large==6.08111831820431e154f64 && tilted==0.20109109875874664f64);
}
fn test_default_width_uses_scaled_vector_lengths()->Bool {return ok(widths());}
