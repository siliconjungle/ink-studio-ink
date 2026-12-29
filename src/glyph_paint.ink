module Studio.GlyphPaint;
import "glyph_grid.ink" as g;
import "porttype_grid.ink" as k;
import "porttype_ascii.ink" as ascii;
import "porttype_assets.ink" as font;
import "pixel_bitmap_text.ink" as text;
import "pixel_raster.ink" as pixels;
import "rig.ink" as r;

// KIT.glyphGrid.paint. Compile ordered marks once per state. A clear lit
// pixel stays clear even if its tile has an opaque background.
record Tile {glyph:Option<String>,color:String,background:Option<String>,}
record Glyph {key:String,rows:List<String>,}
record Mask {code:u32,bits:List<f64>,}
record Mark {x:u32,y:u32,rgba:Vec4<u32>,background:Bool,}
record Paper {cellW:u32,cellH:u32,tiles:List<List<Mark>>,}
record Raster {w:u32,h:u32,rgba:List<u32>,}
record Options {
    origin:r.Point,across:r.Point,down:r.Point,width:Option<f64>,density:f64,
    emissive:Bool,depth:Bool,background:Bool,maxSplats:u32,
}
record Splat {position:r.Point,width:f64,rgb:r.Point,density:f64,emissive:Bool,depth:Bool,}
record Emission {points:List<Splat>,emitted:u32,truncated:Bool,}

pub fn pixel(color:String)->Tile {return Tile{glyph:None,color:color,background:None};}
pub fn glyph(ch:String,color:String)->Tile {return Tile{..pixel(color),glyph:Some(ch)};}
pub fn white()->Tile {return pixel("#ffffff");}
pub fn options()->Options {
    return Options{origin:r.zero(),across:r.point(0.05f64,0f64,0f64),down:r.point(0f64,-0.05f64,0f64),
        width:None,density:1f64,emissive:true,depth:true,background:false,maxSplats:16384};
}
fn color(value:String)->Result<Vec4<u32>,String> {
    let n=string_byte_len(value);
    let rgb=pixels.parse_color(value,6);
    let a=if n==9 {pixels.color_alpha(value)} else {255};
    if (n!=7 && n!=9) || string_byte_at(value,0)!=Some(35) || rgb>0xffffff || a>255 {
        return Err("Drawing color must be #rrggbb or #rrggbbaa");
    }
    return Ok(vec4(wrapping_shr(rgb,16),word_and(wrapping_shr(rgb,8),255),word_and(rgb,255),a));
}
fn symbol(ch:String)->u32 {
    let first=text.scalar(ch,0);
    return choose(first.bytes==string_byte_len(ch),first.code,0xffffffff);
}
// The JS guard counts UTF-16 units, then iteration takes one column
// per code point. Bit 6 is reserved for invalid rows.
fn rowMask(row:String)->u32 {
    var offset:u32=0;
    var units:u32=0;
    var x:u32=0;
    var bits:u32=0;
    while units<=6 && offset<string_byte_len(row) limit 7 {
        let c=text.scalar(row,offset);
        units=units+c.units;
        if c.code==35 {bits=bits | wrapping_shl(1,x);}
        offset=offset+c.bytes;
        x=x+1;
    }
    return choose(units>6,64,bits);
}
fn mask(entry:Glyph)->Result<Mask,String> {
    let code=symbol(entry.key);
    let error="Custom inspection glyphs need up to eight rows of six pixels";
    if code==0xffffffff || length(entry.rows)>8 {return Err(error);}
    var bits:Buffer<f64>=buffer_fill(48,0f64);
    var y:u32=0;
    var valid:Bool=true;
    for row in entry.rows {
        let value=rowMask(row);
        if value==64 {valid=false;}
        for x in 0..6 {
            if word_and(value,wrapping_shl(1,x))!=0 {bits=bits.set(y*6+x,1f64);}
        }
        y=y+1;
    }
    if !valid {return Err(error);}
    return Ok(Mask{code:code,bits:bits.freeze()});
}
fn custom(glyphs:List<Glyph>)->Result<List<Mask>,String> {
    var masks:Buffer<Mask>=Buffer.empty();
    var issue:String="";
    for entry in glyphs {
        if issue=="" {
            let parsed=mask(entry);
            issue=parsed.fold(fn(v)=>"",fn(e)=>e);
            if issue=="" {masks=masks.push(parsed.fold(fn(v)=>v,fn(e)=>Mask{code:0,bits:[]}));}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(masks.freeze());
}
fn bitmap(code:u32,overrides:List<Mask>)->List<f64> {
    var overrideBits:List<f64>=[];
    for entry in overrides {if entry.code==code {overrideBits=entry.bits;}}
    if length(overrideBits)>0 {return overrideBits;}
    // The first occurrence in the shared ASCII atlas owns the bitmap.
    let ids=font.codes();
    let index:u32=fold_until(ids,0,fn(id)=>fn(i)=>id==code,fn(id)=>fn(i)=>if id==code {i} else {i+1});
    if index>=length(ids) {return [];}
    let ch=ascii.Glyph{lo:font.lo().at_or(index,0),hi:font.hi().at_or(index,0)};
    var bits:Buffer<f64>=Buffer.empty();
    for i in 0..48 {bits=bits.push(f64_from_u32(ascii.bit(ch,i)));}
    return bits.freeze();
}
fn compileTile(tile:Tile,cellW:u32,overrides:List<Mask>)->Result<List<Mark>,String> {
    let ch=tile.glyph.fold(fn(key)=>key,fn(u)=>"");
    let bits=if cellW==6 {bitmap(symbol(ch),overrides)} else {[1f64]};
    if length(bits)==0 || (cellW==1 && tile.glyph!=None) {
        return Err("Glyph grid: each tile needs a known glyph in glyph mode and a valid color");
    }
    let fg=color(tile.color)?;
    let bg=color(tile.background.fold(fn(value)=>value,fn(u)=>"#00000000"))?;
    let codes=k.palettePixels(bits,true,fg.w!=0,bg.w!=0);
    return Ok(codes.map(fn(code)=>Mark{x:rem_or(code,cellW,0),y:quot_or(rem_or(code,48,0),cellW,0),
        rgba:if code>=48 {bg} else {fg},background:code>=48}));
}
pub fn paint(mode:String,tiles:List<Option<Tile>>,glyphs:List<Glyph>)->Result<Paper,String> {
    if (mode!="glyph" && mode!="pixel") || length(tiles)<2 || length(tiles)>256 || length(glyphs)>256 {
        return Err("Glyph grid: paint needs a glyph or pixel mode and a tile for each state");
    }
    let cellW:u32=choose(mode=="glyph",6,1);
    let overrides=custom(if mode=="glyph" {glyphs} else {[]})?;
    var parsed:Buffer<List<Mark>>=Buffer.empty();
    var issue:String="";
    for tile in tiles {
        if issue=="" {
            let marks=tile.fold(fn(t)=>compileTile(t,cellW,overrides),fn(u)=>Ok([]));
            issue=marks.fold(fn(v)=>"",fn(e)=>e);
            parsed=parsed.push(marks.fold(fn(v)=>v,fn(e)=>[]));
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(Paper{cellW:cellW,cellH:choose(cellW==6,8,1),tiles:parsed.freeze()});
}
fn layout(p:Paper,f:g.Frame)->Result<Vec2<u32>,String> {
    if !g.dimensions(f.width,f.height,1,f.states) {
        return Err("Glyph grid: expected bounded dimensions and 2–256 states");
    }
    if f.states!=length(p.tiles) || !g.packed(f.cells,f.width*f.height,f.states) {
        return Err("Glyph grid: frame and tile alphabet must match");
    }
    return Ok(vec2(f.width*p.cellW,f.height*p.cellH));
}

// Offsets within a replicated texel are shared across the whole frame.
fn offsets(w:u32,scale:u32)->List<u32> {
    return buffer_fill(scale*scale,0).freeze().map_indexed(fn(i)=>fn(v)=>
        4*(quot_or(i,scale,0)*w+rem_or(i,scale,0)));
}
fn stamp(bytes:Buffer<u32>,base:u32,deltas:List<u32>,c:Vec4<u32>)->Buffer<u32> {
    var data:Buffer<u32>=bytes;
    for delta in deltas {
        let i=base+delta;
        data=data.set(i,c.x).set(i+1,c.y).set(i+2,c.z).set(i+3,c.w);
    }
    return data;
}
fn render(p:Paper,f:g.Frame,w:u32,h:u32,scale:u32)->Raster {
    let deltas=offsets(w,scale);
    let tiles=buffer(p.tiles);
    // Project scalar dimensions before the loop. A paper can hold
    // 256 full masks and the interpreter copies whole record values.
    let cellW=p.cellW;
    let cellH=p.cellH;
    let cols=f.width;
    var data:Buffer<u32>=buffer_fill(w*h*4,0);
    var cell:u32=0;
    for state in f.cells {
        let x=rem_or(cell,cols,0)*cellW;
        let y=quot_or(cell,cols,0)*cellH;
        for m in tiles.at_or(state,[]) {
            let base=((y+m.y)*w+x+m.x)*scale*4;
            data=stamp(data,base,deltas,m.rgba);
        }
        cell=cell+1;
    }
    return Raster{w:w,h:h,rgba:data.freeze()};
}
pub fn raster(p:Paper,f:g.Frame,scale:u32)->Result<Raster,String> {
    let size=layout(p,f)?;
    if scale<1 || scale>8 || size.x*size.y*scale*scale>4194304 {
        return Err("Glyph grid: raster exceeds its pixel budget");
    }
    return Ok(render(p,f,size.x*scale,size.y*scale,scale));
}

fn finite(v:r.Point)->Bool {return is_finite(v.x) && is_finite(v.y) && is_finite(v.z);}
fn settings(p:Paper,f:g.Frame,o:Options)->Result<f64,String> {
    let size=layout(p,f)?;
    let corner=r.add(r.add(o.origin,r.scale(o.across,f64_from_u32(size.x))),r.scale(o.down,f64_from_u32(size.y)));
    let vectors=finite(o.origin) && finite(o.across) && finite(o.down) &&
        k.area(o.across,o.down)>1e-12f64 && finite(corner);
    let width=o.width.fold(fn(v)=>is_finite(v) && v>0f64,fn(u)=>true);
    if !vectors || !width || !is_finite(o.density) || o.density<0f64 || o.maxSplats<1 || o.maxSplats>100000 {
        return Err("Glyph grid: invalid splat draw settings");
    }
    return Ok(o.width.fold(fn(v)=>v,fn(u)=>k.width(o.across,o.down)));
}
fn point(o:Options,width:f64,x:u32,y:u32,c:Vec4<u32>)->Splat {
    let rgb=k.color(f64_from_u32(c.x),f64_from_u32(c.y),f64_from_u32(c.z));
    let pos=k.paintPosition(o.origin,o.across,o.down,f64_from_u32(x),f64_from_u32(y));
    return Splat{position:pos,width:width,rgb:rgb,density:k.opacity(o.density,f64_from_u32(c.w)),
        emissive:o.emissive,depth:o.depth};
}

// Keep a cursor into prefiltered marks. Looking ahead by one eligible
// mark distinguishes an exact fit from a genuinely truncated draw.
record Stream {
    cells:Buffer<u32>,ranges:Buffer<Vec2<u32>>,marks:Buffer<Mark>,count:u32,cols:u32,
    cellW:u32,cellH:u32,o:Options,width:f64,cell:u32,index:u32,end:u32,
    pending:Option<Splat>,points:Buffer<Splat>,stopped:Bool,
}
fn seek(q:Stream)->Stream {
    var cell:u32=q.cell;
    var index:u32=q.index;
    var end:u32=q.end;
    while index==end && cell<q.count limit 65536 {
        let span=q.ranges.at_or(q.cells.at_or(cell,0),vec2(0,0));
        cell=cell+1;
        index=span.x;
        end=span.y;
    }
    if index==end {return Stream{..q,pending:None};}
    let m=q.marks.at_or(index,Mark{x:0,y:0,rgba:vec4(0,0,0,0),background:false});
    let x=rem_or(cell-1,q.cols,0)*q.cellW+m.x;
    let y=quot_or(cell-1,q.cols,0)*q.cellH+m.y;
    let pending=point(q.o,q.width,x,y,m.rgba);
    return Stream{..q,cell:cell,index:index+1,end:end,pending:Some(pending)};
}
fn first(p:Paper,f:g.Frame,o:Options,width:f64)->Stream {
    var ranges:Buffer<Vec2<u32>>=Buffer.empty();
    var marks:Buffer<Mark>=Buffer.empty();
    for tile in p.tiles {
        let start=marks.len();
        for m in tile {
            if o.background || !m.background {marks=marks.push(m);}
        }
        ranges=ranges.push(vec2(start,marks.len()));
    }
    return seek(Stream{cells:buffer(f.cells),ranges:ranges,marks:marks,count:choose(o.density==0f64,0,length(f.cells)),
        cols:f.width,cellW:p.cellW,cellH:p.cellH,o:o,width:width,cell:0,index:0,end:0,
        pending:None,points:Buffer.empty(),stopped:false});
}
fn advance(accepted:Bool,q:Stream)->Stream {
    if !accepted {return Stream{..q,stopped:true};}
    let points=match q.pending {Some(s)=>q.points.push(s),None=>q.points,};
    return seek(Stream{..q,points:points});
}
fn finish(q:Stream)->Emission {
    let count=q.points.len();
    return Emission{points:q.points.freeze(),emitted:count,truncated:q.stopped || q.pending!=None};
}
pub fn emitWith(p:Paper,f:g.Frame,o:Options,accept:fn(u32,Splat)->Bool)->Result<Emission,String> {
    let width=settings(p,f,o)?;
    let start=first(p,f,o,width);
    let out=repeat_until(o.maxSplats,start,fn(q)=>q.stopped || q.pending==None,
        fn(i)=>fn(q)=>advance(q.pending.fold(fn(s)=>accept(i,s),fn(u)=>false),q));
    return Ok(finish(out));
}
pub fn emit(p:Paper,f:g.Frame,o:Options)->Result<Emission,String> {
    return emitWith(p,f,o,fn(i,s)=>true);
}
