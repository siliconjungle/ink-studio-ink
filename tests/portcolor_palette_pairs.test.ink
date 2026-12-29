module Studio.PalettePairsTests;
import "../src/portcolor_palette_pairs.ink" as p;
import "../src/portcolor_palette_colors.ink" as c;
fn fixture()->List<List<f64>> {return c.palette([0x151925,0x161925,0x151925,0xff0000,0x00a600,0xf5e4b8]);}
fn test_duplicate_and_independent_ranks()->Bool {
    let review=p.reviewPairs(fixture(),p.defaults());
    let pairs=review.map(fn(v)=>v.report.pairs).fold(fn(rows)=>rows,fn(e)=>[]);
    let first=pairs.filter(fn(row)=>row.distanceRank<=3);
    let chromatic=pairs.filter(fn(row)=>row.indices==[3,4]);
    let thresholds=p.Thresholds{..p.defaults().thresholds,maxDistance:0f64};
    let byLight=p.reviewPairs(fixture(),p.Settings{..p.defaults(),thresholds:thresholds,sort:"lightness"});
    return review.map(fn(v)=>v.report.counts.pairs)==Ok(15) &&
        review.map(fn(v)=>v.report.counts.duplicate)==Ok(1) &&
        first.map(fn(row)=>row.indices)==[[0,2],[0,1],[1,2]] &&
        first.map(fn(row)=>row.classification)==["duplicate","close","close"] &&
        chromatic.map(fn(row)=>row.classification=="distinct" && row.lowLightnessSeparation && row.lightnessRank<row.distanceRank)==[true] &&
        byLight.map(fn(v)=>v.report.counts.close)==Ok(0) && byLight.map(fn(v)=>v.report.counts.duplicate)==Ok(1) &&
        byLight.map(fn(v)=>v.report.pairs.map(fn(row)=>row.lightnessRank))==Ok([1,2,3,4,5,6,7,8,9,10,11,12,13,14,15]) &&
        review.map(fn(v)=>v.report.duplicateGroups)==Ok([p.Group{swatch:"#151925",indices:[0,2]}]);
}
fn scaled(native:p.Picture,view:p.Picture)->Bool {
    let ids=c.series(view.w*view.h);
    return foldl(ids,true,fn(i)=>fn(ok)=>ok && samePixel(native,view,i));
}
fn samePixel(native:p.Picture,view:p.Picture,i:u32)->Bool {
    let source=quot_or(quot_or(i,view.w,0),8,0)*native.w+quot_or(rem_or(i,view.w,0),8,0);
    return native.alpha.at_or(source,256)==view.alpha.at_or(i,257) &&
        native.rgb.at_or(source*3,256)==view.rgb.at_or(i*3,257) &&
        native.rgb.at_or(source*3+1,256)==view.rgb.at_or(i*3+1,257) &&
        native.rgb.at_or(source*3+2,256)==view.rgb.at_or(i*3+2,257);
}
fn test_native_and_eightfold_preview()->Bool {
    let report=p.reviewPairs(fixture(),p.Settings{..p.defaults(),limit:5,columns:2});
    let blank=p.Picture{w:0,h:0,rgb:[],alpha:[]};
    let a=report.fold(fn(v)=>p.preview(v,1),fn(e)=>Err(e)).fold(fn(v)=>v,fn(e)=>blank);
    let b=report.fold(fn(v)=>p.preview(v,8),fn(e)=>Err(e)).fold(fn(v)=>v,fn(e)=>blank);
    let bytes=c.series(15).map(fn(i)=>a.rgb.at_or(i,256));
    return [a.w,a.h,b.w,b.h]==[5,5,40,40] && a.alpha.at_or(2,255)==0 &&
        bytes==[21,25,37,21,25,37,0,0,0,21,25,37,22,25,37] &&
        length(a.alpha.filter(fn(v)=>v==255))==10 && scaled(a,b);
}
fn test_empty_and_complete_256_slot_reports()->Bool {
    let empty=p.reviewPairs([],p.defaults());
    let many=p.reviewPairs(c.palette(c.series(256)),p.Settings{..p.defaults(),limit:2});
    let pixels=empty.fold(fn(v)=>p.preview(v,1),fn(e)=>Err(e));
    return many.map(fn(r)=>r.report.counts.pairs)==Ok(32640) &&
        many.map(fn(r)=>length(r.report.cells))==Ok(2) && empty.map(fn(r)=>r.report.counts.pairs)==Ok(0) &&
        pixels.map(fn(v)=>v.alpha)==Ok([0]) &&
        many.fold(fn(v)=>p.preview(v,0),fn(e)=>Err(e))==Err("Palette pair preview exceeds its scale or pixel budget");
}
fn test_pair_limits_and_scale_budget()->Bool {
    let issue="Use up to 256 swatches, thresholds in [0, 1], a distance or lightness sort, and valid preview dimensions";
    let bad=p.Thresholds{..p.defaults().thresholds,maxDistance: -0.1f64};
    let report=p.reviewPairs(c.palette(c.series(24)),p.Settings{..p.defaults(),columns:16,limit:256});
    return p.reviewPairs(fixture(),p.Settings{..p.defaults(),thresholds:bad})==Err(issue) &&
        p.reviewPairs(c.palette(c.series(257)),p.defaults())==Err(issue) &&
        p.reviewPairs(fixture(),p.Settings{..p.defaults(),columns:0})==Err(issue) &&
        p.reviewPairs(fixture(),p.Settings{..p.defaults(),limit:257})==Err(issue) &&
        p.reviewPairs(fixture(),p.Settings{..p.defaults(),sort:"rgb"})==Err(issue) &&
        report.fold(fn(v)=>p.preview(v,64),fn(e)=>Err(e))==Err("Palette pair preview exceeds its scale or pixel budget");
}
