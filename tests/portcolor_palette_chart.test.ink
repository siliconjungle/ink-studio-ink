module Studio.PaletteChartTests;
import "../src/portcolor_palette_chart.ink" as p;
import "../src/portcolor_palette_colors.ink" as c;
fn fixture()->List<List<f64>> {return c.palette([0x191f2c,0x202634,0x2b8c86,0xfce4b4]);}
fn test_original_indices_transparent_gaps_and_duplicate()->Bool {
    let colors=fixture().concat([c.rgb(0x191f2c)]);
    let settings=p.Settings{..p.settings("swatches"),labels:false,columns:2,cell:[2,2],gap:1};
    let chart=p.chart(colors,settings);
    let image=chart.map(fn(v)=>p.indexed(v,None,false));
    let slots=image.map(fn(v)=>v.slots).fold(fn(v)=>v,fn(e)=>[]);
    let first=c.series(5).map(fn(i)=>slots.at_or(i,Some(9)));
    let last=c.series(5).map(fn(i)=>slots.at_or(i+35,Some(9)));
    return first==[Some(0),Some(0),None,Some(1),Some(1)] && last==[Some(4),Some(4),None,None,None] &&
        image.map(fn(v)=>[v.width,v.height])==Ok([5,8]) && image.map(fn(v)=>v.size)==Ok([1f64,1.6f64]) &&
        image.map(fn(v)=>v.origin)==Ok("top-left") && chart.map(fn(v)=>p.raster(v).alpha.at_or(2,255))==Ok(0);
}
fn test_oklab_bars_hsv_saturation_and_ranked_pairs()->Bool {
    let palette=c.palette([0,0xffffff,0xe00000,0xdf0000,0xffffff]);
    let brightness=p.chart(palette,p.settings("brightness"));
    let saturation=p.chart(palette,p.settings("saturation"));
    let pairs=p.chart(palette,p.settings("closest-pairs"));
    let values=saturation.map(fn(v)=>v.cells.map(fn(cell)=>cell.value));
    let widths=brightness.map(fn(v)=>v.cells.map(fn(cell)=>cell.pixels));
    let first=pairs.map(fn(v)=>v.cells.filter(fn(cell)=>cell.bounds.at_or(1,1)==0 && cell.bounds.at_or(0,99)<68));
    return widths==Ok([Some(0),Some(104),Some(59),Some(59),Some(104)]) &&
        values==Ok([Some(0f64),Some(0f64),Some(1f64),Some(1f64),Some(0f64)]) &&
        first.map(fn(rows)=>rows.map(fn(cell)=>cell.indices))==Ok([Some([1,4]),Some([2,3])]) &&
        pairs.map(fn(v)=>v.cells.filter(fn(cell)=>cell.distance==Some(0f64)).map(fn(cell)=>cell.indices))==Ok([Some([1,4])]);
}
fn test_bayer_pair_order_requested_and_actual_shares()->Bool {
    let d=p.Settings{..p.settings("dither-pairs"),pairs:Some([[3,0]]),labels:false,cell:[4,4],gap:0};
    let chart=p.chart(fixture(),d);
    let cells=chart.map(fn(v)=>v.cells).fold(fn(v)=>v,fn(e)=>[]);
    let shares=cells.map(fn(cell)=>cell.share);
    let actual=cells.map(fn(cell)=>cell.actualShare);
    let ids=chart.map(fn(v)=>p.raster(v).indices).fold(fn(v)=>v,fn(e)=>[]);
    let first=c.series(20).map(fn(i)=>ids.at_or(i,-1));
    return actual==shares && shares==[Some(0f64),Some(0.25f64),Some(0.5f64),Some(0.75f64),Some(1f64)] &&
        length(cells.filter(fn(cell)=>cell.indices==Some([3,0])))==5 &&
        first==[3,3,3,3,0,3,0,3,0,3,0,3,0,0,0,0,0,0,0,0] &&
        length(ids.filter(fn(i)=>i==0))==40 && length(ids.filter(fn(i)=>i==3))==40;
}
fn test_two_digit_labels_and_indexed_size()->Bool {
    let chart=p.chart(fixture(),p.settings("swatches"));
    let image=chart.map(fn(v)=>p.indexed(v,Some([3f64,3f64]),true));
    let ids=chart.map(fn(v)=>v.indices).fold(fn(v)=>v,fn(e)=>[]);
    let scan=c.series(12).map(fn(i)=>ids.at_or(i+135,-1));
    return scan==[0,3,3,3,0,0,0,3,3,3,0,0] && image.map(fn(v)=>v.wrap)==Ok(true) &&
        image.map(fn(v)=>v.size)==Ok([3f64,3f64]) &&
        image.map(fn(v)=>v.palette)==Ok(["#191f2c","#202634","#2b8c86","#fce4b4"]);
}
fn test_invalid_pairs_labels_palette_and_budget()->Bool {
    let d=p.settings("dither-pairs");
    let s=p.settings("swatches");
    let mode="Dither charts take a list of pairs and 1–17 mix shares. Pair charts need at least two swatches";
    let huge=p.Settings{..s,cell:[256,128],columns:48};
    let same=p.Settings{..d,pairs:Some([[2,2]])};
    return p.chart(fixture(),same)==Err("A dither pair needs two distinct palette indices") &&
        p.chart(fixture(),p.Settings{..d,pairs:Some([])})==Err("Use 1–48 dither pairs") &&
        p.chart(c.palette([0x111111]),p.settings("closest-pairs"))==Err(mode) &&
        p.chart(fixture(),p.Settings{..s,mix:Some([0f64])})==Err(mode) &&
        p.chart(fixture(),p.Settings{..d,mix:Some([1.01f64])})==Err(mode) &&
        p.chart(fixture(),p.Settings{..s,cell:[13,10]})==Err("Palette chart cells, labels, columns or limit are out of range") &&
        p.chart(c.palette(c.series(48)),huge)==Err("Palette chart exceeds 1,048,576 pixels") &&
        p.chart([[0f64,0f64]],s)==Err("Palette swatches need finite normalized RGB");
}
