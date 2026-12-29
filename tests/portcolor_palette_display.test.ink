module Studio.PaletteDisplayTests;
import "../src/portcolor_palette_chart.ink" as chart;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_raster.ink" as raster;
import "../src/render_effect_indexed.ink" as projection;
import "../src/surface_look.ink" as look;
import "../src/rig.ink" as r;
import "../src/portcolor_palette_review.ink" as review;
import "../src/pixel_look_settings.ink" as display;
import "../src/pixel_look.ink" as pixel;
import "std:json" as j;

fn prepare(input:chart.Chart,bad:Bool)->Result<projection.Raster,String> {
    let source=chart.indexed(input,Some([3f64,3f64]),false);
    let slots:List<Option<u32>>=source.slots.map_indexed(fn(i)=>fn(v)=>if bad && i==0 {Some(9)} else {v});
    let asset=chart.indexedAsset(chart.Indexed{..source,slots:slots});
    return projection.prepare(asset,j.object([]),look.Palette{colors:[0xffffff],roles:[]});
}
fn test_top_left_chart_as_projected_indexed_asset()->Bool {
    let settings=chart.Settings{..chart.settings("swatches"),labels:false,columns:2,cell:[1,1],gap:1};
    let art=chart.chart(c.palette([0x191f2c,0x202634,0x2b8c86,0xfce4b4]),settings);
    let layer=art.fold(fn(v)=>prepare(v,false),fn(e)=>Err(e));
    let invalid=art.fold(fn(v)=>prepare(v,true),fn(e)=>Err(e));
    let gap=layer.map(fn(v)=>projection.read(v,1.5f64,0.5f64,0f64).amount);
    let first=layer.map(fn(v)=>projection.read(v,0.5f64,2.5f64,0f64).rgb);
    let last=layer.map(fn(v)=>projection.read(v,2.5f64,0.5f64,0f64).rgb);
    return gap==Ok(0f64) && first==Ok(r.point(25f64/255f64,31f64/255f64,44f64/255f64)) &&
        last==Ok(r.point(252f64/255f64,228f64/255f64,180f64/255f64)) &&
        invalid.fold(fn(v)=>false,fn(e)=>true);
}
fn recovered(art:chart.Chart)->Result<raster.Report,String> {
    let image=chart.raster(art);
    let input=raster.Image{..raster.raster(image.w,image.h,image.rgb),alpha:Some(image.alpha)};
    return raster.extract(input,32,"visible");
}
fn test_chart_raster_roundtrip_counts_visible_colors()->Bool {
    let settings=chart.Settings{..chart.settings("swatches"),labels:false,columns:2,cell:[2,3],gap:1};
    let art=chart.chart(c.palette([0x123456,0xabcdef,0x123456]),settings);
    let result=art.fold(fn(v)=>recovered(v),fn(e)=>Err(e));
    return result.map(fn(report)=>report.palette)==Ok(["#123456","#abcdef"]) &&
        result.map(fn(report)=>report.swatches.map(fn(x)=>x.pixels))==Ok([12,6]) &&
        result.map(fn(report)=>report.alpha.transparent)==Ok(17) && result.map(fn(report)=>report.alpha.included)==Ok(18);
}

fn remap(name:String)->j.Json {
    return j.object([j.Member{key:"from",value:j.text(name)},j.Member{key:"to",value:j.text("#6e7b84")}]);
}
fn grade(enabled:Bool)->Result<List<Option<List<f64>>>,String> {
    let palette:List<u32>=[0x111b29,0x272c42,0x59617a,0xb7bccd];
    let scene=j.object([j.Member{key:"stone",value:j.array([j.number("1"),j.number("2"),j.number("3")])}]);
    let changes=j.array([remap("stone.1"),remap("stone.2")]);
    let raw=if enabled {j.object([j.Member{key:"rules",value:changes}])} else {j.boolean(false)};
    let rules=display.prepareRemap(palette,scene,raw)?;
    let frame=display.framePalette(palette,[],pixel.Plan{..pixel.empty(),remap:rules},None,true,false)?;
    let entries=if length(frame.grade)>0 {pixel.gradePalette(frame.grade)} else {palette};
    let slots:List<u32>=[1,2,3];
    return Ok(slots.map(fn(i)=>Some(c.rgb(entries.at_or(i,0)))));
}
fn test_scene_role_grade_collapses_two_stops_and_disabling_restores_them()->Bool {
    let d=review.settings(c.palette([0x272c42,0x59617a,0xb7bccd]));
    let graded=grade(true).fold(fn(rows)=>review.reviewRamp(review.Definition{..d,resolved:Some(rows)}),fn(e)=>Err(e));
    let plain=grade(false).fold(fn(rows)=>review.reviewRamp(review.Definition{..d,resolved:Some(rows)}),fn(e)=>Err(e));
    let stops=graded.map(fn(report)=>report.stops.map(fn(row)=>row.resolved));
    let collapsed=graded.map(fn(report)=>report.flags.filter(fn(f)=>f.kind=="resolved-collapse").map(fn(f)=>f.indices));
    return stops==Ok([Some("#272c42"),Some("#6e7b84"),Some("#6e7b84")]) && collapsed==Ok([[1,2]]) &&
        plain.map(fn(report)=>report.stops.map(fn(row)=>row.resolved))==Ok([Some("#272c42"),Some("#59617a"),Some("#b7bccd")]) &&
        plain.map(fn(report)=>report.flags.filter(fn(f)=>f.kind=="resolved-collapse"))==Ok([]);
}
