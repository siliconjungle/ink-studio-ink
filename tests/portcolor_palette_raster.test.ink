module Studio.PaletteRasterTests;
import "../src/portcolor_palette_raster.ink" as p;
import "../src/portcolor_palette_colors.ink" as c;

fn reference()->p.Image {
    return p.raster(9,1,[255,0,0,255,255,0,0,255,255,0,0,255,224,0,0,128,
        0,0,255,255,0,0,255,255,0,0,223,255,0,0,223,255,0,255,0,0]);
}
fn test_weighted_median_cut()->Bool {
    let expected=p.Alpha{mode:"visible",transparent:1,partial:1,opaque:7,included:8,excluded:1};
    let exact=p.extract(reference(),4,"visible");
    let reduced=p.extract(reference(),2,"visible");
    let backwards=p.raster(9,1,[0,255,0,0,0,0,223,255,0,0,223,255,0,0,255,255,0,0,255,255,
        224,0,0,128,255,0,0,255,255,0,0,255,255,0,0,255]);
    return exact.map(fn(r)=>r.palette)==Ok(["#ff0000","#0000df","#0000ff","#e00000"]) &&
        exact.map(fn(r)=>r.swatches.map(fn(row)=>row.pixels))==Ok([3,2,2,1]) &&
        exact.map(fn(r)=>r.alpha)==Ok(expected) &&
        reduced.map(fn(r)=>r.palette)==Ok(["#0000ef","#f70000"]) &&
        reduced.map(fn(r)=>r.method)==Ok("weighted-median-cut") &&
        reduced.map(fn(r)=>r.sourceSwatches)==Ok(4) &&
        reduced.map(fn(r)=>r.swatches.map(fn(row)=>row.pixels))==Ok([4,4]) &&
        reduced==p.extract(backwards,2,"visible");
}
fn test_indexed_slots_stay_in_table_order()->Bool {
    let image=p.indexed(6,1,[210,44,33,210,44,33,49,81,166,162,141,82,0,0,0],[2,1,0,1,2],[255,255,255,255,0]);
    let report=p.extract(image,1,"visible");
    let all=p.extract(image,1,"all");
    return report.map(fn(r)=>r.palette)==Ok(["#d22c21","#d22c21","#3151a6","#a28d52","#000000"]) &&
        report.map(fn(r)=>r.swatches.map(fn(row)=>row.pixels))==Ok([2,1,0,1,2]) &&
        report.map(fn(r)=>r.swatches.map(fn(row)=>row.includedPixels))==Ok([Some(2),Some(1),Some(0),Some(1),Some(0)]) &&
        report.map(fn(r)=>r.alpha)==Ok(p.Alpha{mode:"visible",transparent:2,partial:0,opaque:4,included:4,excluded:2}) &&
        report.map(fn(r)=>r.requestedSize)==Ok(None) && report.map(fn(r)=>r.source)==Ok("indexed") &&
        report.map(fn(r)=>r.reduced)==Ok(false) && all.map(fn(r)=>r.alpha.included)==Ok(6);
}
fn test_indexed_partial_and_implicit_opacity()->Bool {
    let input=p.indexed(9,7,[166,40,63,166,40,63,67,177,175,67,139,193],[18,14,17,14],[255,80,0]);
    let report=p.extract(p.Image{..input,bitDepth:Some(2)},32,"opaque");
    return report.map(fn(r)=>r.bitDepth)==Ok(Some(2)) &&
        report.map(fn(r)=>r.swatches.map(fn(row)=>row.alpha))==Ok([Some(255),Some(80),Some(0),Some(255)]) &&
        report.map(fn(r)=>r.swatches.map(fn(row)=>row.includedPixels))==Ok([Some(18),Some(0),Some(0),Some(14)]) &&
        report.map(fn(r)=>r.alpha)==Ok(p.Alpha{mode:"opaque",transparent:17,partial:14,opaque:32,included:32,excluded:31});
}
fn test_native_alpha_before_rgb8_quantization()->Bool {
    let input=p.raster(3,1,[65535,0,0,1,65490,0,0,65535,0,0,65535,0]);
    let image=p.Image{..input,depth:16,maximum:65535,bitDepth:Some(16)};
    let report=p.extract(image,32,"visible");
    let red=p.Swatch{index:0,color:"#ff0000",pixels:2,alpha:None,includedPixels:None};
    return report.map(fn(r)=>r.swatches)==Ok([red]) && report.map(fn(r)=>r.bitDepth)==Ok(Some(16)) &&
        report.map(fn(r)=>r.method)==Ok("exact") &&
        report.map(fn(r)=>r.alpha)==Ok(p.Alpha{mode:"visible",transparent:1,partial:1,opaque:1,included:2,excluded:1}) &&
        p.extract(image,32,"opaque").map(fn(r)=>r.alpha.included)==Ok(1);
}
fn test_visible_opaque_all_and_custom_maximum()->Bool {
    let input=p.Image{..p.raster(1,1,[1,2,3]),maximum:6,alpha:Some([1])};
    return p.extract(reference(),32,"opaque").map(fn(r)=>r.palette)==Ok(["#ff0000","#0000df","#0000ff"]) &&
        p.extract(reference(),32,"all").map(fn(r)=>r.palette)==Ok(["#ff0000","#0000df","#0000ff","#00ff00","#e00000"]) &&
        p.extract(p.raster(1,1,[81,2,32,0]),32,"visible").map(fn(r)=>r.palette)==Ok([]) &&
        p.extract(input,256,"visible").map(fn(r)=>r.palette)==Ok(["#2b5580"]) &&
        p.extract(input,1,"opaque").map(fn(r)=>r.palette)==Ok([]);
}
fn test_size_and_alpha_guards()->Bool {
    let size="Reference palette size must be an integer from 1 to 256";
    let dims="Reference raster needs positive dimensions and up to 16,777,216 pixels";
    let edge=p.indexed(4096,4096,[1,2,3],[16777216],[]);
    return p.extract(reference(),0,"visible")==Err(size) && p.extract(reference(),257,"visible")==Err(size) &&
        p.extract(reference(),32,"none")==Err("Reference alpha mode must be visible, opaque or all") &&
        p.extract(p.raster(0,1,[]),1,"all")==Err(dims) &&
        p.extract(p.raster(65536,65536,[]),1,"all")==Err(dims) &&
        p.extract(edge,256,"all").map(fn(r)=>r.alpha.included)==Ok(16777216) &&
        p.extract(p.Image{..edge,width:4097},1,"all")==Err(dims);
}
fn test_reject_malformed_samples_and_slots()->Bool {
    let samples="Reference raster needs RGB or RGBA integer samples and a valid sample maximum";
    let separate="Reference alpha needs one integer sample per RGB pixel";
    let slots="Indexed reference needs RGB bytes, optional alpha bytes and a count per source slot";
    return p.extract(p.raster(1,1,[1,2]),1,"visible")==Err(samples) &&
        p.extract(p.Image{..reference(),maximum:256},1,"all")==Err(samples) &&
        p.extract(p.Image{..reference(),alpha:Some([])},1,"all")==Err(separate) &&
        p.extract(p.raster(1,1,[256,1,0,0]),1,"visible")==Err("Reference sample exceeds its maximum") &&
        p.extract(p.indexed(1,1,[0,1,2],[1],[1,2]),1,"visible")==Err(slots) &&
        p.extract(p.indexed(1,1,[256,0,0],[1],[]),1,"visible")==Err(slots) &&
        p.extract(p.indexed(1,1,[0,1,2,3,4,5],[4294967295,2],[]),1,"visible")==Err(slots);
}
fn test_extract_to_normalized_swatch_roundtrip()->Bool {
    let words=p.extract(reference(),2,"visible").map(fn(r)=>r.palette).fold(fn(v)=>v,fn(e)=>[]);
    let rgb=c.parsePalette(words);
    return rgb==Ok(c.palette([0x0000ef,0xf70000])) &&
        rgb.map(fn(rows)=>rows.map(fn(row)=>c.text(row)))==Ok(["#0000ef","#f70000"]) &&
        c.parse("#FfFfaA")==Ok(c.rgb(0xffffaa)) && c.parse("#00000g")==Err("Expected #rrggbb") &&
        c.parsePalette(["#010101","#012"])==Err("Expected #rrggbb");
}
