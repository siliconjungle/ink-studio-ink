module Studio.GlyphPaintValidationTests;
import "../src/glyph_grid.ink" as g;
import "../src/glyph_paint.ink" as p;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;

fn failed(result:Result<p.Paper,String>)->Bool {return result.fold(fn(v)=>false,fn(e)=>true);}
fn checked(result:Result<Bool,String>)->Bool {return result.fold(fn(v)=>v,fn(e)=>false);}
fn rejects(mode:String,tile:p.Tile)->Bool {return failed(p.paint(mode,[None,Some(tile)],[]));}
fn test_tile_shape_alphabet_and_hex_color()->Bool {
    let tile=p.glyph("A","#ffffff");
    let empty:Option<p.Tile>=None;
    let modes=rejects("image",tile) && rejects("pixel",tile) && rejects("glyph",p.white()) &&
        rejects("glyph",p.glyph("😎","#ffffff")) && rejects("glyph",p.glyph("","#ffffff"));
    let colors=rejects("pixel",p.pixel("1234567")) && rejects("glyph",p.glyph("A","transparent")) &&
        rejects("pixel",p.pixel("#0000000G")) && rejects("pixel",p.pixel("#x01122")) &&
        rejects("glyph",p.Tile{..tile,background:Some("#fff")}) &&
        rejects("pixel",p.Tile{..p.white(),background:Some("#0011223")});
    return modes && colors && failed(p.paint("glyph",[empty],[])) &&
        failed(p.paint("pixel",buffer_fill(257,empty).freeze(),[])) &&
        !failed(p.paint("glyph",buffer_fill(256,empty).freeze(),[]));
}
fn badCustom(ch:String,rows:List<String>)->Bool {
    let overrides=[p.Glyph{key:ch,rows:rows}];
    return p.paint("glyph",[None,None],overrides)==Err("Custom inspection glyphs need up to eight rows of six pixels");
}
fn test_custom_size_and_utf16_limits()->Bool {
    let wide=p.Glyph{key:"x2",rows:["1234567"]};
    let pixel:List<Option<p.Tile>>=[None,Some(p.white())];
    return badCustom("",[]) && badCustom("😀😀",[]) && badCustom("A",["🍃#####"]) &&
        badCustom("A",["1234567"]) && badCustom("A",buffer_fill(9,"").freeze()) &&
        !badCustom("😀",["🍃####"]) && !badCustom("A",buffer_fill(8,"######").freeze()) &&
        !failed(p.paint("pixel",pixel,[wide])) && failed(p.paint("pixel",pixel,buffer_fill(257,wide).freeze()));
}
fn overrideFixture()->Result<Bool,String> {
    let grid=g.create(g.Options{..g.options(1,1),initial:g.Initial.Fill(1)})?;
    let t=p.Tile{..p.glyph("A","#ff330000"),background:Some("#01020304")};
    let paper=p.paint("glyph",[None,Some(t)],[p.Glyph{key:"A",rows:["#....."]}])?;
    let f=g.snapshot(grid);
    let data=p.raster(paper,f,1)?;
    let clear=p.emit(paper,f,p.options())?;
    let bg=p.emit(paper,f,p.Options{..p.options(),background:true})?;
    return Ok(data.rgba.take(8)==[0,0,0,0,1,2,3,4] && clear.emitted==0 && !clear.truncated &&
        bg.emitted==47 && !bg.truncated);
}
fn test_custom_override_and_no_background_under_clear_foreground()->Bool {
    return checked(overrideFixture());
}
fn rasterFails(t:p.Paper,f:g.Frame,scale:u32)->Bool {return p.raster(t,f,scale).fold(fn(v)=>false,fn(e)=>true);}
fn sizes(t:p.Paper)->Result<Bool,String> {
    let grid=g.create(g.options(3,1))?;
    let f=g.snapshot(grid);
    let large=g.create(g.options(64,32))?;
    let volume=g.create(g.Options{..g.options(3,1),depth:2})?;
    let bad=g.Frame{..f,cells:[2,1,0]};
    return Ok(rasterFails(t,f,0) && rasterFails(t,f,9) && rasterFails(t,g.snapshot(volume),1) &&
        rasterFails(t,g.Frame{..f,states:3},1) && rasterFails(t,g.Frame{..f,width:0},1) &&
        rasterFails(t,g.Frame{..f,cells:[0,1]},1) && rasterFails(t,bad,1) &&
        p.emit(t,bad,p.options())==Err("Glyph grid: frame and tile alphabet must match") &&
        p.raster(t,g.snapshot(large),8)==Err("Glyph grid: raster exceeds its pixel budget"));
}
fn test_frame_shape_alphabet_and_raster_budget()->Bool {
    let paper=p.paint("glyph",[None,Some(p.glyph("A","#ffffff"))],[]);
    return paper.fold(fn(t)=>checked(sizes(t)),fn(e)=>false);
}
fn invalid(t:p.Paper,f:g.Frame,o:p.Options)->Bool {
    return p.emit(t,f,o)==Err("Glyph grid: invalid splat draw settings");
}
fn options(t:p.Paper,f:g.Frame)->Bool {
    let o=p.options();
    let vectors=invalid(t,f,p.Options{..o,density:0f64,down:o.across}) &&
        invalid(t,f,p.Options{..o,origin:r.point(0f64,m.nan(),0f64)}) &&
        invalid(t,f,p.Options{..o,across:r.point(1e308f64,0f64,0f64)}) &&
        invalid(t,f,p.Options{..o,across:r.point(1e-6f64,0f64,0f64),down:r.point(0f64,1e-6f64,0f64)});
    let values=invalid(t,f,p.Options{..o,width:Some(0f64)}) && invalid(t,f,p.Options{..o,width:Some(m.infinity())}) &&
        invalid(t,f,p.Options{..o,density:-1f64}) && invalid(t,f,p.Options{..o,density:m.nan()});
    let upper=p.emit(t,f,p.Options{..o,maxSplats:100000});
    return vectors && values && invalid(t,f,p.Options{..o,maxSplats:0}) &&
        invalid(t,f,p.Options{..o,maxSplats:100001}) && upper.fold(fn(v)=>v.emitted==48 && !v.truncated,fn(e)=>false);
}
fn settings()->Result<Bool,String> {
    let grid=g.create(g.Options{..g.options(3,1),initial:g.Initial.Fill(1)})?;
    let paper=p.paint("glyph",[None,Some(p.glyph("A","#ffffff"))],[])?;
    return Ok(options(paper,g.snapshot(grid)));
}
fn test_splat_limits_values_and_degenerate_basis()->Bool {return checked(settings());}
