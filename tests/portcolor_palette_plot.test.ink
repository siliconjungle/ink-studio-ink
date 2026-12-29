module Studio.PalettePlotTests;
import "../src/portcolor_palette_plot.ink" as p;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette.ink" as k;
import "../src/splat_builder.ink" as b;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as math;
fn test_rgb_cube_and_perceptual_scale()->Bool {
    let palette=c.palette([0,0xffffff,0xff0000,0x00ff00,0x0000ff]);
    let d=p.Settings{..p.defaults(),size:2f64};
    let rgb=p.plot(palette,d);
    let lab=p.plot(palette,p.Settings{..d,space:"oklab"});
    let points=[r.point(-1f64,-1f64,-1f64),r.point(1f64,1f64,1f64),r.point(1f64,-1f64,-1f64),
        r.point(-1f64,1f64,-1f64),r.point(-1f64,-1f64,1f64)];
    let rows=lab.map(fn(v)=>v.points).fold(fn(v)=>v,fn(e)=>[]);
    let red=rows.at_or(2,p.point(0,c.rgb(0),false,1f64));
    let blue=rows.at_or(4,red);
    let span=k.delta(red.coordinates,blue.coordinates)*2f64;
    return rgb.map(fn(v)=>v.points.map(fn(row)=>row.position))==Ok(points) &&
        rgb.map(fn(v)=>v.axes.map(fn(a)=>a.label))==Ok(["R","G","B"]) &&
        lab.map(fn(v)=>v.axes.map(fn(a)=>a.label))==Ok(["a","L","b"]) &&
        k.delta(red.coordinates,[0.62795536f64,0.22486306f64,0.12584630f64])<1e-6f64 &&
        math.abs(span-r.magnitude(r.sub(red.position,blue.position)))<1e-12f64;
}
fn empty()->p.Plot {return p.Plot{space:"",size:0f64,radius:0f64,frame:"",axes:[],points:[]};}
fn test_emit_translated_swatches_and_metadata()->Bool {
    let d=p.Settings{..p.defaults(),size:2f64,frame:Some("off")};
    let plot=p.plot(c.palette([0xff0000,0x123789]),d).fold(fn(v)=>v,fn(e)=>empty());
    let options=p.Placement{..p.placement(),origin:r.point(3f64,3f64,3f64),scale:2f64,id:Some("instrument")};
    let output=p.emit(plot,b.makeBuilder(1,[0]),options);
    let world=b.finish(output.next);
    let first=c.series(4).map(fn(i)=>f64_from_f32(world.data.at_or(i,f32_from_f64(0f64))));
    let tags=p.TagRange{first:0,end:2,object:"instrument",tags:["palette-plot-swatch"]};
    return world.count==2 && first==[5f64,1f64,1f64,3f64] &&
        world.data.at_or(7,f32_from_f64(0f64))==f32_from_f64(255f64) && world.data.at_or(11,f32_from_f64(0f64))==f32_from_f64(48f64) &&
        world.data.at_or(23,f32_from_f64(0f64))==f32_from_f64(f64_from_u32(0x893712)) &&
        output.issue==None && output.labels==[] && output.ranges.filter(fn(row)=>row.end==2)==[tags];
}
fn test_box_axis_labels_and_append_ranges()->Bool {
    let plot=p.plot(c.palette([0xff0000]),p.defaults()).fold(fn(v)=>v,fn(e)=>empty());
    let builder=b.makeBuilder(1,[0]);
    let previous=b.iso(builder,r.zero(),0.1f64,b.pigment(r.zero(),1f64));
    let o=p.Placement{..p.placement(),origin:r.point(1f64,0f64,0f64),id:Some("axes")};
    let output=p.emit(plot,previous,o);
    let world=b.finish(output.next);
    let positions=[r.point(3f64,-2f64,-2f64),r.point(-1f64,2f64,-2f64),r.point(-1f64,-2f64,2f64)];
    return output.labels.map(fn(l)=>l.label)==["R","G","B"] &&
        output.labels.map(fn(l)=>l.at)==positions && output.ranges.map(fn(row)=>[row.first,row.end])==[[1,184],[184,185]] &&
        world.count==185 && length(world.data)==2960 && world.issue==None &&
        output.ranges.map(fn(row)=>row.tags)==[["palette-plot-frame"],["palette-plot-swatch"]];
}
fn test_plot_and_placement_limits()->Bool {
    let colors=c.palette([0]);
    let bad="Use 1–256 swatches, rgb or oklab space, a positive plot size, radius in [.001, .15], and box, axes or off";
    let plot=p.plot(colors,p.defaults()).fold(fn(v)=>v,fn(e)=>empty());
    let rejected=p.emit(plot,b.makeBuilder(1,[0]),p.Placement{..p.placement(),id:Some(" ")});
    let world=b.finish(rejected.next);
    return p.plot([[]],p.defaults())==Err("A palette plot swatch needs three finite RGB channels") &&
        p.plot(colors,p.Settings{..p.defaults(),space:"hsl"})==Err(bad) &&
        p.plot(colors,p.Settings{..p.defaults(),size:0.009f64})==Err(bad) &&
        p.plot(colors,p.Settings{..p.defaults(),radius:0.151f64})==Err(bad) &&
        p.plot(colors,p.Settings{..p.defaults(),frame:Some("border")})==Err(bad) &&
        rejected.issue!=None && world.count==0;
}
