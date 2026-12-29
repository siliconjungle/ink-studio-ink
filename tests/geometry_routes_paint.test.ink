module Studio.GeometryRoutesPaintTests;
import "../src/geometry_routes_paint.ink" as t;
import "../src/geometry_profile.ink" as p;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;
import "../src/render_mask_cels.ink" as c;

fn words(image:Result<t.Image,String>)->List<u32> {return image.fold(fn(row)=>row.pixels,fn(err)=>[]);}
fn failed(image:Result<t.Image,String>)->Bool {return image.fold(fn(row)=>false,fn(err)=>err!="");}
fn palette(entries:List<t.Swatch>)->t.Palette {return t.Palette{..t.palette(),entries:Some(entries)};}
fn test_indexed()->Bool {
    let cel=c.Cel{..c.cel([],[]),rows:["0.10","1120"]};
    let swatches=[t.Swatch.Text("#112244"),t.Swatch.Text("#ff4430"),t.Swatch.RGB(v.point(0.5f64,-1f64,2f64))];
    let image=t.indexed(c.art(4,2,[cel]),palette(swatches),None);
    let perPixel=t.indexed(c.art(3,1,[c.cel([0,0,0],[127,128,0])]),palette([t.Swatch.Text("#ff4430")]),None);
    return words(image)==[4282655249,0,4281353471,4282655249,4281353471,4281353471,4294901888,4282655249] &&
        words(perPixel)==[2133869823,2150647039,0] && words(t.rows([".0"],["#112244"]))==[0,4282655249];
}
fn test_phase()->Bool {
    let art=c.Art{..c.art(1,1,[c.cel([0],[]),c.cel([1],[])]),fps:2f64,phase:0.5f64};
    let colors=palette([t.Swatch.Text("#112244"),t.Swatch.Text("#ff4430")]);
    return words(t.indexed(art,colors,None))==[4281353471] &&
        words(t.indexed(c.Art{..art,phase:0f64},colors,None))==[4282655249];
}
fn scene(swatches:List<t.Swatch>)->t.Palette {
    let roles=[t.Role{name:"tone",slots:[0,1,2,3]},t.Role{name:"other.highlight",slots:[2]}];
    return t.Palette{..palette(swatches),roles:roles,scene:[4386,2241348,5596791,8952234]};
}
fn test_ramps()->Bool {
    let entries=["tone.shadow","tone.midtone","tone.highlight","tone.2","other.highlight"].map(fn(s)=>t.Swatch.Text(s));
    let art=c.art(6,1,[c.cel([0,1,2,3,4,5],[])]);
    let image=t.indexed(art,scene(entries.concat([t.Swatch.Index(2)])),None);
    let fallback=t.Palette{..t.palette(),scene:[2241348,5596791]};
    return words(image)==[4280422656,4282659618,4289370504,4286015061,4286015061,4286015061] &&
        words(t.indexed(c.art(2,1,[c.cel([1,0],[])]),fallback,None))==[4286015061,4282659618];
}
fn test_bad_swatches()->Bool {
    let shape=c.art(1,1,[c.cel([0],[])]);
    let names=["tone","tone.01","tone.4","missing.1","#1100ZZ","#abc","  "];
    return foldl(names,true,fn(s)=>fn(ok)=>ok && failed(t.indexed(shape,scene([t.Swatch.Text(s)]),None))) &&
        failed(t.indexed(shape,scene([t.Swatch.Index(4)]),None)) && failed(t.rows(["02"],["#112244"])) &&
        failed(t.rows(["0","01"],["#112244"])) && failed(t.rows([],[]));
}
fn test_channels()->Bool {
    let mono=t.raster(2,1,[-20.1f64,300f64],0,None);
    let gray=t.raster(2,1,[13.75f64,127.5f64,12f64,0f64],2,None);
    let rgb=t.raster(2,1,[1.4f64,1.5f64,255.1f64,1.6f64,7.4f64,12.5f64],0,None);
    let pivot:Option<p.UV>=Some(p.uv(-0.5f64,7f64));
    let rgba=t.raster(2,1,[128.1f64,10f64,80f64,15f64,20f64,30f64,40f64,0f64],4,pivot);
    return words(mono)==[4278190080,4294967295] && words(gray)==[2148404750,789516] &&
        words(rgb)==[4294902273,4279043842] && words(rgba)==[256903808,2629140] && rgba.fold(fn(a)=>a.pivot==pivot,fn(e)=>false);
}
fn test_bad_channels()->Bool {
    return failed(t.raster(1,1,[1f64],4,None)) && failed(t.raster(0,1,[],0,None)) &&
        failed(t.raster(1,1,[js.infinity()],1,None)) && failed(t.raster(1,1,[0f64],0,Some(p.uv(js.nan(),0f64)))) &&
        failed(t.raster(1,1,[0f64,1f64,2f64,3f64,4f64],5,None)) && failed(t.raster(8193,1,[],0,None));
}
