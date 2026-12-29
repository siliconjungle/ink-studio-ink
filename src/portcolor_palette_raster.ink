module Studio.PaletteRaster;
import "portcolor_palette.ink" as k;
import "portcolor_palette_colors.ink" as c;
import "pixel_palette_extract.ink" as cut;

// Source samples and opacity stay at their native precision until after
// alpha filtering. bitDepth is optional metadata, independent of sample max.
record Indexed {table:List<u32>,counts:List<u32>,transparency:List<u32>,}
record Image {
    width:u32,height:u32,bitDepth:Option<u32>,depth:u32,maximum:u32,
    data:List<u32>,alpha:Option<List<u32>>,indexed:Option<Indexed>,
}
pub fn raster(width:u32,height:u32,data:List<u32>)->Image {
    return Image{width:width,height:height,bitDepth:None,depth:8,maximum:255,
        data:data,alpha:None,indexed:None};
}
pub fn indexed(width:u32,height:u32,table:List<u32>,counts:List<u32>,opacity:List<u32>)->Image {
    return Image{..raster(width,height,[]),indexed:Some(Indexed{table:table,counts:counts,transparency:opacity})};
}
record Alpha {mode:String,transparent:u32,partial:u32,opaque:u32,included:u32,excluded:u32,}
record Swatch {index:u32,color:String,pixels:u32,alpha:Option<u32>,includedPixels:Option<u32>,}
record Histogram {alpha:Alpha,counts:List<u32>,colors:List<u32>,slots:List<Swatch>,}
record Report {
    width:u32,height:u32,bitDepth:Option<u32>,source:String,alpha:Alpha,requestedSize:Option<u32>,
    sourceSwatches:u32,reduced:Bool,method:String,palette:List<String>,swatches:List<Swatch>,
}
pub fn mode(value:String)->Bool {return value=="visible" || value=="opaque" || value=="all";}
fn stats(name:String,total:u32,clear:u32,partial:u32,kept:u32)->Alpha {
    return Alpha{mode:name,transparent:clear,partial:partial,opaque:total-clear-partial,
        included:kept,excluded:total-kept};
}
record Accum {
    clear:u32,partial:u32,kept:u32,counts:Map<u32,u32>,colors:Buffer<u32>,slots:Buffer<Swatch>,
}
fn empty()->Accum {
    return Accum{clear:0,partial:0,kept:0,counts:Map.empty(),colors:Buffer.empty(),slots:Buffer.empty()};
}
fn finish(state:Accum,name:String,total:u32)->Histogram {
    let words=state.colors.freeze();
    let totals=words.map(fn(word)=>state.counts.get_or(word,0));
    return Histogram{alpha:stats(name,total,state.clear,state.partial,state.kept),counts:totals,
        colors:words,slots:state.slots.freeze()};
}
fn add(state:Accum,word:u32,pixels:u32,a:u32,maximum:u32,include:u32)->Accum {
    let clear=state.clear+if a==0 {pixels} else {0};
    let partial=state.partial+if a>0 && a<maximum {pixels} else {0};
    if include==0 {return Accum{..state,clear:clear,partial:partial};}
    let prior=state.counts.get_or(word,0);
    return Accum{clear:clear,partial:partial,kept:state.kept+include,counts:state.counts.set(word,prior+include),
        colors:if prior==0 {state.colors.push(word)} else {state.colors},slots:state.slots};
}
fn slot(source:Indexed,name:String,i:u32,state:Accum)->Accum {
    let pixels=source.counts.at_or(i,0);
    let word=source.table.at_or(i*3,0)*65536+source.table.at_or(i*3+1,0)*256+source.table.at_or(i*3+2,0);
    let a=source.transparency.at_or(i,255);
    let include=if k.include_sample(name,f64_from_u32(a),255f64) {pixels} else {0};
    // Extraction preserves all slots. Analysis coalesces included pixels by RGB.
    let swatch=Swatch{index:i,color:c.hex(word),alpha:Some(a),pixels:pixels,includedPixels:Some(include)};
    let next=add(state,word,pixels,a,255,include);
    return Accum{..next,slots:next.slots.push(swatch)};
}
fn table(source:Indexed,total:u32,name:String)->Result<Histogram,String> {
    let count=length(source.counts);
    let issue="Indexed reference needs RGB bytes, optional alpha bytes and a count per source slot";
    if count<1 || count>256 || length(source.table)!=count*3 || length(source.transparency)>count {return Err(issue);}
    let zero:u64=0;
    let sum=foldl(source.counts,zero,fn(n)=>fn(v)=>v+word_widen_u32_to_u64(n));
    if sum!=word_widen_u32_to_u64(total) || !foldl(source.table,true,fn(n)=>fn(ok)=>ok && n<=255) ||
        !foldl(source.transparency,true,fn(n)=>fn(ok)=>ok && n<=255) {return Err(issue);}
    let state=repeat_until(count,empty(),fn(out)=>false,fn(i)=>fn(out)=>slot(source,name,i,out));
    return Ok(finish(state,name,total));
}
fn pixel(state:Accum,name:String,r:u32,g:u32,b:u32,a:u32,maximum:u32)->Accum {
    if !k.include_sample(name,f64_from_u32(a),f64_from_u32(maximum)) {return add(state,0,1,a,maximum,0);}
    let word=if maximum==255 {r*65536+g*256+b} else {
        c.index(k.quantize(f64_from_u32(r),f64_from_u32(g),f64_from_u32(b),f64_from_u32(maximum)))
    };
    return add(state,word,1,a,maximum,1);
}
fn samples(image:Image,total:u32,name:String)->Result<Histogram,String> {
    let maximum=image.maximum;
    let rgba=length(image.data)==4*total;
    if (image.depth!=8 && image.depth!=16) || maximum<1 || maximum>65535 ||
        (image.depth==8 && maximum>255) || (!rgba && length(image.data)!=total*3) {
        return Err("Reference raster needs RGB or RGBA integer samples and a valid sample maximum");
    }
    if image.alpha.fold(fn(values)=>rgba || length(values)!=total,fn(n)=>false) {
        return Err("Reference alpha needs one integer sample per RGB pixel");
    }
    let opacity=image.alpha.fold(fn(values)=>values,fn(n)=>[]);
    if !foldl(image.data,true,fn(x)=>fn(ok)=>ok && x<=maximum) ||
        !foldl(opacity,true,fn(x)=>fn(ok)=>ok && x<=maximum) {return Err("Reference sample exceeds its maximum");}
    // Capture the input planes once. Passing the whole image record to
    // each pixel call costs quadratic fuel in the interpreter.
    let data=image.data;
    let stride:u32=if rgba {4} else {3};
    let state=repeat_until(total,empty(),fn(out)=>false,fn(i)=>fn(out)=>pixel(out,name,
        data.at_or(i*stride,0),data.at_or(i*stride+1,0),data.at_or(i*stride+2,0),
        if rgba {data.at_or(i*stride+3,0)} else {opacity.at_or(i,maximum)},maximum));
    return Ok(finish(state,name,total));
}
pub fn histogram(image:Image,name:String)->Result<Histogram,String> {
    if !mode(name) {return Err("Reference alpha mode must be visible, opaque or all");}
    if image.width<1 || image.height<1 || image.width>quot_or(16777216,image.height,0) {
        return Err("Reference raster needs positive dimensions and up to 16,777,216 pixels");
    }
    let total=image.width*image.height;
    return image.indexed.fold(fn(source)=>table(source,total,name),fn(n)=>samples(image,total,name));
}
fn row(i:u32,key:u64)->Swatch {
    let pixels=16777216-word_narrow_u64_to_u32(wrapping_shr(key,24));
    let color=word_narrow_u64_to_u32(key&16777215);
    return Swatch{index:i,color:c.hex(color),pixels:pixels,alpha:None,includedPixels:None};
}
fn grouped(source:Histogram,size:u32)->List<Swatch> {
    // Share the pixel editor's count-weighted median cut, including its
    // stable channel tie breaks and population / packed-color sort key.
    let counts=source.counts;
    let keys=if length(source.colors)<=size {
        source.colors.map_indexed(fn(i)=>fn(color)=>cut.sorted_key(color,counts.at_or(i,0)))
    } else {
        cut.reduce(buffer(source.colors.map_indexed(fn(i)=>fn(color)=>cut.pigment(color,counts.at_or(i,0)))),size)
    };
    return keys.sort().map_indexed(fn(i)=>fn(key)=>row(i,key));
}
pub fn extract(image:Image,size:u32,alpha:String)->Result<Report,String> {
    if size<1 || size>256 {return Err("Reference palette size must be an integer from 1 to 256");}
    let source=histogram(image,alpha)?;
    let indexedSource=length(source.slots)>0;
    let rows=if indexedSource {source.slots} else {grouped(source,size)};
    let reduced=!indexedSource && length(source.colors)>size;
    return Ok(Report{width:image.width,height:image.height,bitDepth:image.bitDepth,
        source:if indexedSource {"indexed"} else {"rgb"},alpha:source.alpha,
        requestedSize:if indexedSource {None} else {Some(size)},
        sourceSwatches:if indexedSource {length(rows)} else {length(source.colors)},
        reduced:reduced,method:if indexedSource {"indexed"} else {if reduced {"weighted-median-cut"} else {"exact"}},
        palette:rows.map(fn(item)=>item.color),swatches:rows});
}
