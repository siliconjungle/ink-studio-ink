module Studio.TypeBitmapTests;
import "../src/porttype_core.ink" as t;
import "../src/js_math.ink" as m;
import "../src/js_number.ink" as number;

fn emptyFont()->t.Font {return t.Font{provider:t.Provider.Dictionary,metrics:t.metrics(1f64,1f64,0f64),glyphs:[],pairs:[]};}
fn blank()->t.Image {return t.Image{width:0,height:0,rgba:[],bounds:[],pixelsPerEm:0f64};}
fn ring()->t.Font {
    let bits:List<u32>=[1,1,1,1,0,1,1,1,1];
    let spec=t.BitmapOptions{..t.bitmapDefaults(),width:3,height:3,baseline:3f64};
    return t.bitmapFont([t.Bitmap{ch:"O",bits:bits}],spec).fold(fn(f)=>f,fn(e)=>emptyFont());
}
fn test_bitmap_counter()->Bool {
    let f=ring();
    let contours=t.outline(f,"O",None).fold(fn(v)=>v,fn(e)=>[]);
    let config=t.RasterOptions{..t.rasterDefaults(),pixelsPerEm:3f64,padding:0};
    let image=t.raster(f,"O",config).fold(fn(v)=>v,fn(e)=>blank());
    let white:List<u32>=[255,255,255,255];
    let row=white.concat(white).concat(white);
    let middle=white.concat([0,0,0,0]).concat(white);
    return length(contours)==2 && length(contours.at_or(0,[]))==12 &&
        contours.at_or(1,[])==[t.xy(1f64,2f64),t.xy(2f64,2f64),t.xy(2f64,1f64),t.xy(1f64,1f64)] &&
        image.width==3 && image.height==3 && image.bounds==[0f64,0f64,3f64,3f64] &&
        image.rgba==row.concat(middle).concat(row);
}
fn test_diagonal_cells_keep_distinct_loops()->Bool {
    let style=t.BitmapOptions{..t.bitmapDefaults(),width:2,height:2,baseline:2f64};
    let f=t.bitmapFont([t.Bitmap{ch:"D",bits:[1,0,0,1]}],style).fold(fn(v)=>v,fn(e)=>emptyFont());
    let loops=t.outline(f,"D",None).fold(fn(v)=>v,fn(e)=>[]);
    return loops==[[t.xy(0f64,1f64),t.xy(1f64,1f64),t.xy(1f64,2f64),t.xy(0f64,2f64)],
        [t.xy(1f64,0f64),t.xy(2f64,0f64),t.xy(2f64,1f64),t.xy(1f64,1f64)]];
}
fn test_invalid_bitmap()->Bool {
    let o=t.bitmapDefaults();
    let invalid=t.bitmapFont([t.Bitmap{ch:"A",bits:[1,0]}],o).fold(fn(v)=>v,fn(e)=>emptyFont());
    return t.bitmapFont([],t.BitmapOptions{..o,width:0})==Err("invalid bitmap font") &&
        t.bitmapFont([],t.BitmapOptions{..o,height:257})==Err("invalid bitmap font") &&
        t.bitmapFont([],t.BitmapOptions{..o,baseline:8.1f64})==Err("invalid bitmap font") &&
        t.canRead(invalid,"A")==Err("invalid bitmap glyph") && t.glyph(invalid,"A")==Err("invalid bitmap glyph");
}
fn square()->t.Font {
    let commands=[t.move(0f64,0f64),t.line(600f64,0f64),t.line(600f64,700f64),t.line(0f64,700f64),t.close()];
    return t.font(t.metrics(1000f64,800f64,-200f64),[t.letter("A",700f64,commands)],[]).fold(fn(v)=>v,fn(e)=>emptyFont());
}
fn test_pinned_subpixel_rgba()->Bool {
    let options=t.RasterOptions{pixelsPerEm:5.5f64,samples:4,padding:0,color:0x1278a9};
    let image=t.raster(square(),"A",options).fold(fn(v)=>v,fn(e)=>blank());
    let alphas:List<u32>=[191,191,191,48,255,255,255,64,255,255,255,64,255,255,255,64];
    var expected:Buffer<u32>=Buffer.empty();
    for a in alphas {expected=expected.push(18).push(120).push(169).push(a);}
    return image.width==4 && image.height==4 && image.rgba==expected.freeze() &&
        m.abs(image.bounds.at_or(2,0f64)-727.2727272727274f64)<1e-9f64;
}
fn test_unmapped_empty_and_padding()->Bool {
    let image=t.raster(square()," ",t.rasterDefaults()).fold(fn(v)=>v,fn(e)=>blank());
    return image.width==3 && image.height==3 && length(image.rgba)==36 && length(image.rgba.filter(fn(x)=>x!=0))==0 &&
        image.bounds==[-31.25f64,-31.25f64,62.5f64,62.5f64];
}
fn test_invalid_raster_options()->Bool {
    let f=ring();
    let o=t.rasterDefaults();
    return t.raster(f,"O",t.RasterOptions{..o,pixelsPerEm:0f64})==Err("invalid glyph raster options") &&
        t.raster(f,"O",t.RasterOptions{..o,padding:33})==Err("invalid glyph raster options") &&
        t.raster(f,"O",t.RasterOptions{..o,samples:3})==Err("invalid glyph raster options") &&
        t.raster(f,"O",t.RasterOptions{..o,color:0x1000000})==Err("invalid glyph raster options") &&
        t.raster(f,"O",t.RasterOptions{..o,pixelsPerEm:2048f64})==Err("glyph raster budget exceeded") &&
        !t.rasterBudget(1f64,400f64,4f64,40001f64);
}


// p91-typography.js uses the native design grid for Latin capitals and
// scales a 6x8 bitmap cell by 100 (advance by 110) for missing shapes.
fn test_builtin_bitmap()->Bool {
    let f=t.bitmap();
    let omega=t.glyph(f,"Ω").fold(fn(v)=>v,fn(e)=>t.letter("",0f64,[]));
    let loops=t.outline(f,"Ω",None).fold(fn(v)=>v,fn(e)=>[]);
    return t.has(f,"Ω") && !t.has(f,"😀") && t.glyph(f,"😀")==t.glyph(f,"?") &&
        omega.advance==6f64 && length(omega.commands)==58 && length(loops)==7 &&
        f.metrics.ascender==7f64 && f.metrics.descender== -1f64;
}
fn test_ink_sans()->Bool {
    let f=t.sans();
    let a=t.glyph(f,"A").fold(fn(g)=>g,fn(e)=>t.letter("",0f64,[]));
    let lower=t.glyph(f,"a").fold(fn(g)=>g,fn(e)=>t.letter("",0f64,[]));
    let omega=t.glyph(f,"Ω").fold(fn(g)=>g,fn(e)=>t.letter("",0f64,[]));
    let fallback=t.outline(f,"😀",None).fold(fn(v)=>v,fn(e)=>[]);
    let glyph=t.outline(f,"Q",None).fold(fn(v)=>v,fn(e)=>[]);
    return f.metrics.name=="Ink Sans" && a.advance==680f64 && length(a.commands)==13 &&
        lower.commands==a.commands && lower.id=="a" && t.kerning(f,"A","V")==Ok(-95f64) && t.kerning(f,"a","v")==Ok(0f64) &&
        omega.advance==660f64 && length(omega.commands)==58 && fallback.map(fn(v)=>length(v))==[8,4,6,8,4] &&
        glyph.map(fn(v)=>length(v))==[68,36,4] && glyph.at_or(2,[]).at_or(2,t.xy(0f64,0f64))==t.xy(635f64,-100f64);
}
fn test_ink_sans_raster()->Bool {
    let o=t.RasterOptions{..t.rasterDefaults(),pixelsPerEm:60f64};
    let image=t.raster(t.sans(),"O",o).fold(fn(v)=>v,fn(e)=>blank());
    let center=(quot_or(image.height,2,0)*image.width+quot_or(image.width,2,0))*4;
    return image.width==37 && image.height==44 && image.rgba.at_or(center+3,255)==0 &&
        length(image.rgba.filter(fn(x)=>x==255))==762*4;
}
fn test_default_and_selected_faces()->Bool {
    let width=t.kitLayout("FORM",None,t.layoutDefaults()).fold(fn(v)=>v.width,fn(e)=>0f64);
    let bitmap=t.kitLayout("FORM",Some(t.bitmap()),t.layoutDefaults()).fold(fn(v)=>v.width,fn(e)=>0f64);
    return m.abs(width-2.76f64)<1e-10f64 && bitmap==3f64;
}

// Raster bounds crop empty edges. Put the mask back in its original
// three-by-three cell to check position, holes and diagonal corner touches.
fn restore(image:t.Image)->u32 {
    if image.width==0 || image.height==0 || image.width>3 || image.height>3 {return 512;}
    let x=number.uint32(image.bounds.at_or(0,0f64));
    let y=number.uint32(3f64-image.bounds.at_or(3,0f64));
    if x+image.width>3 || y+image.height>3 {return 512;}
    var mask:u32=0;
    var i:u32=0;
    for unused in buffer_fill(image.width*image.height,0).freeze() {
        let alpha=image.rgba.at_or(i*4+3,256);
        let at=x+rem_or(i,image.width,0)+3*(y+quot_or(i,image.width,0));
        if alpha==255 {mask=word_or(mask,wrapping_shl(1,at));}
        else {if alpha!=0 {mask=512;}}
        i=i+1;
    }
    return mask;
}
fn roundTrip(mask:u32)->Bool {
    var cells:Buffer<u32>=Buffer.empty();
    for i in 0..9 {cells=cells.push(word_and(wrapping_shr(mask,i),1));}
    let spec=t.BitmapOptions{..t.bitmapDefaults(),width:3,height:3,baseline:3f64};
    let f=t.bitmapFont([t.Bitmap{ch:"X",bits:cells.freeze()}],spec).fold(fn(v)=>v,fn(e)=>emptyFont());
    let config=t.RasterOptions{..t.rasterDefaults(),pixelsPerEm:3f64,padding:0};
    let image=t.raster(f,"X",config).fold(fn(v)=>v,fn(e)=>blank());
    return restore(image)==mask;
}
fn test_all_three_by_three_masks()->Bool {
    var matches:u32=0;
    for mask in 0..512 {if roundTrip(mask) {matches=matches+1;}}
    return matches==512;
}
