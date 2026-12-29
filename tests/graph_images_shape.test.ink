module Studio.GraphImageShapeTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_shape.ink" as a;
import "../src/graph_images_planar.ink" as p;
import "../src/graph_images_transfer.ink" as curves;
import "../src/portimages_core.ink" as k;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn result(value:Result<a.Output,String>)->a.Output {
    let info=a.Info{kind:"",bounds:a.options().bounds,spacing:g.pair(0f64,0f64),units:"",samples:0};
    let blank=f.empty();
    return value.fold(fn(v)=>v,fn(e)=>a.Output{value:blank,mask:blank,distance:blank,height:blank,info:info});
}
fn failed(value:Result<a.Output,String>)->Bool {return value.fold(fn(v)=>false,fn(e)=>true);}
fn at(x:f64,y:f64)->a.Options {
    return a.Options{bounds:a.bounds(x-0.5f64,y-0.5f64,x+0.5f64,y+0.5f64),samples:1,precision:"float64"};
}
fn pixel(image:g.Image)->f64 {return image.raster.data.at_or(0,m.infinity());}
fn distance(shape:p.Definition,x:f64,y:f64)->f64 {return pixel(result(a.shape(shape,1,1,at(x,y))).distance);}
fn scalar(shape:p.Definition,x:f64,y:f64)->f64 {return pixel(result(a.shape(shape,1,1,at(x,y))).value);}
fn close(x:f64,y:f64)->Bool {return f.close(x,y,1e-10f64);}
fn zero()->g.Pair {return g.pair(0f64,0f64);}
fn rect(o:p.Rectangle)->p.Definition {return p.leaf(p.Node.Rectangle(o));}
fn disc(r:f64)->p.Definition {return p.leaf(p.Node.Disc(p.Circle{center:zero(),radius:r}));}
fn test_original_signed_rectangle_rounding_rotation_and_disc()->Bool {
    let box=p.Rectangle{..p.rectangle(),center:zero(),size:g.pair(4f64,2f64)};
    let center=result(a.shape(rect(box),1,1,at(0f64,0f64)));
    let rounded=rect(p.Rectangle{..box,radius:0.5f64});
    let rotated=rect(p.Rectangle{..box,angle:90f64});
    return center.distance.raster.data==[ -1f64] && close(distance(rect(box),3f64,2f64),sqrt(2f64)) &&
        close(distance(rounded,2f64,1f64),(sqrt(2f64)-1f64)*0.5f64) &&
        close(distance(rotated,0f64,1.5f64),-0.5f64) && close(distance(disc(2f64),3f64,4f64),3f64);
}
fn test_original_regular_polygon_and_star_tips()->Bool {
    let diamond=p.leaf(p.Node.Regular(p.Regular{center:zero(),radius:1f64,angle:0f64,sides:4}));
    let settings=p.Star{..p.star(),center:zero(),radius:1f64,tips:4,innerRadius:Some(0.25f64)};
    let star=p.leaf(p.Node.Star(settings));
    let turned=p.leaf(p.Node.Star(p.Star{..settings,angle:45f64}));
    let inside=result(a.shape(star,1,1,at(0f64,-0.8f64)));
    let t=sqrt(0.5f64);
    return pixel(inside.distance)<0f64 && distance(star,0.4f64,0.4f64)>0f64 &&
        close(distance(diamond,0f64,0f64),-t) && close(distance(diamond,0f64,-1f64),0f64) &&
        close(distance(turned,t,-t),0f64);
}
fn test_original_triangle_open_and_closed_round_strokes()->Bool {
    let triangle=p.leaf(p.Node.Polygon([zero(),g.pair(0.8f64,0f64),g.pair(0f64,0.8f64)]));
    let outside=result(a.shape(triangle,1,1,at(0.7f64,0.7f64)));
    let opts=p.Stroke{points:[zero(),g.pair(1f64,0f64),g.pair(1f64,1f64)],width:0.2f64,closed:false};
    let stroke=p.leaf(p.Node.Stroke(opts));
    let closed=p.leaf(p.Node.Stroke(p.Stroke{..opts,closed:true}));
    return pixel(outside.distance)>0f64 && close(distance(triangle,0.2f64,0.2f64),-0.2f64) &&
        close(distance(stroke,-0.05f64,0f64),-0.05f64) && close(distance(stroke,0.92f64,0.08f64),-0.02f64) &&
        close(distance(closed,0.5f64,0.5f64),-0.1f64);
}
fn test_original_nested_union_subtraction_and_intersection_keep_a_hole()->Bool {
    let ring=p.symbol([p.part("union",disc(1f64)),p.part("subtract",disc(0.4f64))]);
    let right=rect(p.Rectangle{..p.rectangle(),center:g.pair(0.5f64,0f64),size:g.pair(1f64,2f64)});
    let half=p.symbol([p.part("union",ring),p.part("intersect",right)]);
    let filled=result(a.shape(half,1,1,at(0.7f64,0f64)));
    return pixel(filled.distance)<0f64 && distance(half,-0.7f64,0f64)>0f64 &&
        close(distance(ring,0f64,0f64),0.4f64) && close(distance(ring,0f64,0.7f64),-0.3f64);
}
fn test_original_profile_addressing_and_normalized_gradient()->Bool {
    let line=p.Linear{from:zero(),to:g.pair(0.4f64,0f64),address:"clamp"};
    let linear=p.linear(line,None);
    let repeated=p.linear(p.Linear{..line,address:"repeat"},None);
    let mirror=p.linear(p.Linear{..line,address:"mirror"},None);
    let curve=curves.definition([curves.scalar(0f64,0.25f64),curves.scalar(0.5f64,0.75f64),curves.scalar(1f64,0f64)]);
    let ramp=p.gradient(linear,curve);
    let sample=result(a.shape(ramp,1,1,at(0.2f64,0.55f64)));
    return m.abs(pixel(sample.value)-0.75f64)<1e-10f64 && sample.value.descriptor.intent=="data" &&
        close(scalar(linear,0.2f64,0.55f64),0.5f64) && close(scalar(repeated,0.5f64,0.55f64),0.25f64) &&
        close(scalar(mirror,0.5f64,0.55f64),0.75f64) && scalar(linear,-0.2f64,0.55f64)==0f64 &&
        scalar(ramp,-0.2f64,0.55f64)==0f64;
}
fn test_original_radial_center_spot_core_and_clipped_ring()->Bool {
    let settings=p.Radial{..p.ring(),center:zero(),innerRadius:0.2f64,radius:1f64};
    let radial=p.radial(settings,None);
    let profile=p.Spot{center:zero(),radius:1f64,core:Some(0.2f64),falloff:"linear"};
    let spot=p.leaf(p.Node.Spot(profile));
    let clipped=p.radial(p.Radial{..settings,address:"mirror"},Some(disc(2f64)));
    let center=result(a.shape(radial,1,1,at(0.2f64,0f64)));
    return close(pixel(center.value),0f64) && close(scalar(radial,0.6f64,0f64),0.5f64) &&
        close(scalar(spot,0.4f64,0f64),0.75f64) && close(scalar(clipped,1.4f64,0f64),0.5f64);
}
fn height(source:p.Definition,x:f64)->f64 {return pixel(result(a.shape(source,1,1,at(x,0f64))).height);}
fn test_original_bevel_changes_only_height_and_preserves_signed_contour()->Bool {
    let square=rect(p.Rectangle{..p.rectangle(),center:zero(),size:g.pair(2f64,2f64)});
    let base=p.Bevel{width:0.25f64,height:0.4f64,profile:"linear",side:"inside"};
    let linear=p.bevel(square,base);
    let round=p.bevel(square,p.Bevel{..base,profile:"round"});
    let smooth=p.bevel(square,p.Bevel{..base,profile:"smooth"});
    let outer=p.bevel(square,p.Bevel{..base,side:"outside"});
    let both=p.bevel(square,p.Bevel{..base,height:-0.4f64,side:"both"});
    let edge=result(a.shape(round,1,1,at(1.125f64,0f64)));
    return pixel(edge.distance)==0.125f64 && close(height(linear,0.875f64),0.2f64) &&
        close(height(round,0.875f64),0.4f64*sqrt(0.75f64)) && close(height(smooth,0.95f64),0.4f64*0.104f64) &&
        close(height(outer,1.125f64),0.2f64) && close(height(both,1f64),-0.2f64) && height(linear,1.125f64)==0f64;
}
fn corresponding(coarse:g.Image,fine:g.Image)->Bool {
    let first=buffer(coarse.raster.data);
    let b=buffer(fine.raster.data);
    var ok:Bool=true;
    for y in 0..7 {
        for x in 0..7 {
            if !close(first.at_or(y*7+x,2f64),b.at_or((y*3+1)*21+x*3+1,3f64)) {ok=false;}
        }
    }
    return ok;
}
fn test_original_center_positions_and_antialiased_masks_across_resolutions()->Bool {
    let source=p.disc(0.37f64);
    let opts=a.Options{..a.options(),precision:"float64"};
    let coarse=result(a.shape(source,7,7,opts));
    let fine=result(a.shape(source,21,21,opts));
    let aa=result(a.shape(source,7,7,a.Options{..a.options(),samples:4}));
    return coarse.distance.descriptor.units=="shape-units" && fine.info.spacing==g.pair(1f64/21f64,1f64/21f64) &&
        corresponding(coarse.distance,fine.distance) && coarse.value==coarse.mask &&
        length(coarse.height.raster.data.filter(fn(v)=>v!=0f64))==0 &&
        length(aa.mask.raster.data.filter(fn(v)=>v>0f64 && v<1f64))>0 &&
        coarse.mask.descriptor.sampling=="nearest" && aa.mask.descriptor.sampling=="linear";
}
fn test_original_partial_pixel_averages_only_visible_profile_over_full_area()->Bool {
    let clip=rect(p.Rectangle{..p.rectangle(),center:g.pair(0.25f64,0.5f64),size:g.pair(0.5f64,1f64)});
    let source=p.linear(p.Linear{from:zero(),to:g.pair(1f64,0f64),address:"clamp"},Some(clip));
    let clipped=result(a.shape(source,1,1,a.Options{..a.options(),samples:2}));
    return clipped.mask.raster.data.at_or(0,0f64)==0.5f64 && clipped.value.raster.data.at_or(0,0f64)==0.125f64 &&
        clipped.info.kind=="linear" && clipped.info.samples==2 && clipped.value.descriptor.intent=="data";
}
fn test_original_shape_ports_rebake_a_shared_definition_after_edits()->Bool {
    let seal=p.disc(0.24f64);
    let small=result(a.runShape(seal,5,5,a.options()));
    let large=result(a.runShape(seal,15,15,a.options()));
    let edited=result(a.runShape(p.disc(0.33f64),5,5,a.options()));
    return small.distance.raster.data.at_or(12,1f64)==large.distance.raster.data.at_or(112,2f64) &&
        small.distance.raster.data.at_or(12,0f64)==m.fround(-0.24f64) &&
        edited.distance.raster.data.at_or(12,0f64)==m.fround(-0.33f64) &&
        edited.distance.raster.data!=small.distance.raster.data && small.info.kind=="disc";
}
fn test_original_bake_limits_apply_before_allocating_planes()->Bool {
    let source=p.leaf(p.Node.Star(p.Star{..p.star(),tips:32}));
    let high=a.Options{..a.options(),samples:4};
    let reverse=a.Options{..a.options(),bounds:a.bounds(1f64,0f64,0f64,1f64)};
    return a.shape(source,1024,1024,high)==Err("Shape bake exceeds its sample budget") &&
        failed(a.shape(p.disc(0.32f64),4,4,reverse)) && failed(a.shape(source,0,1,a.options())) &&
        failed(a.shape(source,2001,2000,a.options())) &&
        failed(a.shape(source,1,1,a.Options{..high,samples:3})) &&
        failed(a.shape(source,1,1,a.Options{..high,precision:"unorm8"}));
}
fn bad(source:p.Definition)->Bool {return failed(a.shape(source,1,1,a.options()));}
fn test_rejects_malformed_children_invalid_ramps_and_degenerate_contours()->Bool {
    let repeated=p.Stroke{..p.stroke(),points:[zero(),zero()]};
    let straight=p.linear(p.line(),None);
    let ramp=curves.definition([curves.scalar(0f64,1f64),curves.scalar(1f64,-0.01f64)]);
    let badSymbol=p.symbol([p.part("subtract",p.window())]);
    return failed(a.shape(p.leaf(p.Node.Stroke(repeated)),1,1,a.options())) &&
        bad(p.leaf(p.Node.Bevel(p.bevelOptions()))) && bad(p.Definition{nodes:[p.Node.Disc(p.circle()),p.Node.Spot(p.spot())]}) &&
        bad(badSymbol) && bad(p.gradient(straight,ramp)) && bad(p.gradient(p.window(),ramp)) &&
        bad(p.radial(p.Radial{..p.ring(),innerRadius:0.38f64},None)) &&
        bad(p.linear(p.Linear{..p.line(),address:"reverse"},None)) && bad(p.disc(0f64));
}
fn test_nested_profile_depth_limit_and_outermost_bevel()->Bool {
    let level=p.Bevel{..p.bevelOptions(),height:0.45f64};
    var nested:p.Definition=p.linear(p.line(),None);
    for i in 0..6 {nested=p.bevel(nested,p.bevelOptions());}
    let last=p.bevel(nested,level);
    let image=result(a.shape(last,1,1,at(0.5f64,0.5f64)));
    return close(pixel(image.height),0.45f64) && close(pixel(image.value),0.5f64) &&
        image.info.kind=="bevel" && failed(a.shape(p.bevel(last,level),1,1,a.options()));
}
