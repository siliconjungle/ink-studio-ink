module Studio.PaletteDisplayTests;
import "../src/portcolor_palette_chart.ink" as chart;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_raster.ink" as raster;
import "../src/render_effect_indexed.ink" as projection;
import "../src/surface_look.ink" as look;
import "../src/rig.ink" as r;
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
