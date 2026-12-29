module Studio.GraphImageWarpTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_flow.ink" as flow;
import "../src/graph_images_warps.ink" as a;
import "../src/graph_images_resample.ink" as res;
import "../src/graph_images_color.ink" as color;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn wrapped()->res.Output {return res.Output{..res.output(),border:g.border("wrap")};}
fn constant(x:f64)->g.Image {return f.gray([x]);}
fn square()->g.Image {return f.image(g.declare(g.raster(2,2,1,[1f64,2f64,3f64,4f64]),g.settings("data")));}
fn row()->g.Image {return f.gray([10f64,20f64,30f64,40f64,50f64]);}
fn test_original_directional_signed_center_units_and_independent_intensity()->Bool {
    let source=f.gray([11f64,22f64,33f64,44f64]);
    let map=constant(0.75f64);
    let direction=a.Direction{..a.direction(),control:flow.Control{..flow.control(),amount:2f64},center:0.25f64};
    let reverse=a.Direction{..direction,control:flow.Control{..direction.control,amount:-2f64}};
    let normalized=a.Direction{..direction,control:flow.Control{..direction.control,amount:0.5f64,units:"normalized"}};
    let forward=f.image(a.directionalWarp(source,map,direction,wrapped(),None));
    let backwards=f.image(a.directionalWarp(source,map,reverse,wrapped(),None));
    let relative=f.image(a.directionalWarp(source,map,normalized,wrapped(),None));
    let mask=f.gray([1f64,0f64,1f64,0f64]);
    let gated=f.image(a.directionalWarp(source,map,direction,wrapped(),Some(mask)));
    let open=res.Output{..res.output(),border:g.border("transparent")};
    let vertical=f.image(a.directionalWarp(square(),constant(1f64),a.Direction{..a.direction(),angle:90f64},open,None));
    return forward.raster.data==[44f64,11f64,22f64,33f64] && backwards.raster.data==[22f64,33f64,44f64,11f64] &&
        relative==forward && gated.raster.data==[44f64,22f64,22f64,44f64] && vertical.raster.data==[0f64,0f64,1f64,2f64];
}
fn test_original_circular_heading_interpolation_and_smoothing()->Bool {
    let source=row();
    let distance=constant(1f64);
    let seam=f.gray([0.99f64,0.01f64]);
    let out=res.size(1,1);
    let base=f.image(a.nonuniformWarp(source,distance,seam,a.angular(),out,None));
    let smooth=flow.Control{..flow.control(),smooth:1,mapBorder:g.border("wrap")};
    let options=a.Angular{..a.angular(),direction:a.Direction{..a.direction(),control:smooth}};
    let blurred=f.image(a.nonuniformWarp(source,distance,seam,options,out,None));
    let reverse=a.Angular{direction:a.Direction{..a.direction(),angle:180f64},directionScale:0f64};
    let flipped=f.image(a.nonuniformWarp(source,distance,seam,reverse,out,None));
    let still=f.image(a.nonuniformWarp(source,distance,f.gray([0f64,0.5f64]),a.angular(),out,None));
    let angles=f.gray([0f64,0.5f64,0f64,0.5f64,0f64]);
    let alternating=f.image(a.nonuniformWarp(source,distance,angles,a.angular(),wrapped(),None));
    return base.raster.data==[20f64] && blurred==base && flipped.raster.data==[40f64] && still.raster.data==[30f64] &&
        alternating.raster.data==[50f64,30f64,20f64,50f64,40f64];
}
fn test_original_rg_vectors_integer_decoding_and_y_up()->Bool {
    let source=f.image(g.declare(g.raster(3,2,1,[1f64,2f64,3f64,4f64,5f64,6f64]),g.settings("data")));
    let vector=f.lift([1f64,-1f64],2,g.settings("data"));
    let o=res.Output{..res.output(),border:g.Border{u:Some("wrap"),v:Some("transparent")}};
    let down=f.image(a.vectorWarp(source,vector,a.vector(),o,None));
    let up=f.image(a.vectorWarp(source,vector,a.Vector{..a.vector(),yAxis:"up"},o,None));
    let packed=f.lift([255f64,0f64],2,g.Settings{..g.settings("data"),precision:Some("unorm8")});
    let decoded=f.image(a.vectorWarp(source,packed,a.vector(),o,None));
    return down.raster.data==[6f64,4f64,5f64,0f64,0f64,0f64] && up.raster.data==[0f64,0f64,0f64,3f64,1f64,2f64] &&
        decoded==down && f.failed(a.vectorWarp(source,vector,a.Vector{..a.vector(),encoding:Some("unorm")},o,None)) &&
        f.failed(a.vectorWarp(source,constant(1f64),a.vector(),o,None));
}
fn test_original_slope_direction_seams_and_constant_plane()->Bool {
    let height=f.height([0f64,1f64,2f64,3f64,4f64],"art-px");
    let source=row();
    let linear=res.Output{..res.output(),filter:Some("linear")};
    let down=f.image(a.slopeWarp(source,height,a.slope(),linear,None));
    let up=f.image(a.slopeWarp(source,height,a.Slope{..a.slope(),slope:"uphill"},linear,None));
    let flat=f.image(a.slopeWarp(source,constant(10f64),a.slope(),res.output(),None));
    let options=a.Slope{..a.slope(),control:flow.Control{..flow.control(),mapBorder:g.border("wrap")}};
    let shifted=f.image(a.slopeWarp(source,height,options,res.Output{..linear,border:g.border("wrap")},None));
    return flat.raster.data==source.raster.data && f.near(down.raster.data,[15f64,30f64,40f64,50f64,50f64],1e-9f64) &&
        f.near(up.raster.data,[10f64,10f64,20f64,30f64,45f64],1e-9f64) &&
        f.close(shifted.raster.data.at_or(0,0f64),45f64,1e-9f64) && f.close(shifted.raster.data.at_or(4,0f64),35f64,1e-9f64);
}
fn test_slope_rescales_sparse_driver_to_source_resolution()->Bool {
    let sparse=f.gray([0.5f64,2.5f64,4.5f64,6.5f64]);
    let dense=f.gray([0f64,1f64,2f64,3f64,4f64,5f64,6f64,7f64]);
    let spaced=f.gray([10f64,20f64,30f64,40f64,50f64,60f64,70f64,80f64]);
    let linear=res.Output{..res.output(),filter:Some("linear")};
    let a1=f.image(a.slopeWarp(spaced,sparse,a.slope(),linear,None));
    let b1=f.image(a.slopeWarp(spaced,dense,a.slope(),linear,None));
    return f.close(a1.raster.data.at_or(3,0f64),b1.raster.data.at_or(3,1f64),1e-9f64) &&
        f.close(b1.raster.data.at_or(3,0f64),50f64,1e-9f64);
}
fn test_original_gaussian_driver_borders_are_independent()->Bool {
    let source=f.gray([0f64,10f64,20f64,30f64,40f64]);
    let driver=f.gray([1f64,0f64,0f64,0f64,0f64]);
    let control=flow.Control{..flow.control(),smooth:1,mapFilter:"nearest"};
    let clamp=a.Direction{..a.direction(),control:control};
    let wrap=a.Direction{..a.direction(),control:flow.Control{..control,mapBorder:g.border("wrap")}};
    let output=res.Output{..res.output(),filter:Some("linear")};
    let wrapped=f.image(a.directionalWarp(source,driver,wrap,output,None));
    let clamped=f.image(a.directionalWarp(source,driver,clamp,output,None));
    let weight=m.exp(-2f64)/(1f64+2f64*m.exp(-2f64));
    return m.abs(clamped.raster.data.at_or(4,0f64)-40f64)<=1e-9f64 &&
        f.close(wrapped.raster.data.at_or(1,0f64),10f64*(1f64-weight),1e-9f64) &&
        f.close(wrapped.raster.data.at_or(4,0f64),40f64-10f64*weight,1e-9f64);
}
fn opposed(mode:String,amount:f64)->a.Multi {
    let control=flow.Control{..flow.control(),amount:amount,mapBorder:g.border("wrap")};
    return a.Multi{direction:a.Direction{..a.direction(),control:control},axes:1,combine:mode};
}
fn test_original_opposed_chaining_and_independent_combinations()->Bool {
    let source=f.gray([0f64,12f64,60f64,24f64,48f64]);
    let distance=constant(1f64);
    let authored=f.gray([0f64,1f64,1f64,1f64,0f64]);
    let cancelled=f.image(a.multiDirectionalWarp(source,distance,opposed("chain",1f64),wrapped(),None));
    let chained=f.image(a.multiDirectionalWarp(source,authored,opposed("chain",1f64),wrapped(),None));
    let reverse=f.image(a.multiDirectionalWarp(source,authored,opposed("chain",-1f64),wrapped(),None));
    let mean=f.image(a.multiDirectionalWarp(source,distance,opposed("average",1f64),wrapped(),None));
    let lo=f.image(a.multiDirectionalWarp(source,distance,opposed("min",1f64),wrapped(),None));
    let hi=f.image(a.multiDirectionalWarp(source,distance,opposed("max",1f64),wrapped(),None));
    let reverseMean=f.image(a.multiDirectionalWarp(source,distance,opposed("average",-1f64),wrapped(),None));
    return chained.raster.data==[0f64,0f64,60f64,24f64,48f64] && cancelled==source &&
        reverse.raster.data==[0f64,12f64,60f64,48f64,48f64] && mean.raster.data==[30f64,30f64,18f64,54f64,12f64] &&
        lo.raster.data==[12f64,0f64,12f64,48f64,0f64] && hi.raster.data==[48f64,60f64,24f64,60f64,24f64] &&
        reverseMean==mean;
}
fn test_original_native_16_bit_and_associated_averages()->Bool {
    let s=g.Settings{..g.settings("color"),precision:Some("unorm16")};
    let source=f.lift([65535f64,0f64,0f64,0f64,10f64,20f64,30f64,8f64,0f64,0f64,65535f64,65535f64],4,s);
    let driver=constant(1f64);
    let moved=f.image(a.directionalWarp(source,driver,a.direction(),wrapped(),None));
    let blended=f.image(a.multiDirectionalWarp(source,driver,opposed("average",1f64),wrapped(),None));
    let zero=a.Multi{..opposed("max",0f64),axes:4};
    let disabled=f.image(a.multiDirectionalWarp(source,driver,zero,res.output(),None));
    let alternating=f.gray([0f64,1f64,0f64,1f64,0f64,1f64,0f64,1f64]);
    let output=res.Output{..wrapped(),width:Some(2),mip:res.Mip.Auto("linear")};
    let reduced=f.image(a.directionalWarp(alternating,driver,a.direction(),output,None));
    return moved.descriptor==source.descriptor && disabled.raster.data==source.raster.data &&
        moved.raster.data==[0f64,0f64,65535f64,65535f64,65535f64,0f64,0f64,0f64,10f64,20f64,30f64,8f64] &&
        blended.raster.data==[0f64,0f64,65531f64,32772f64,0f64,0f64,65535f64,32768f64,10f64,20f64,30f64,4f64] &&
        reduced.raster.data==[0.5f64,0.5f64];
}
fn test_rejects_malformed_fields_and_unbounded_addresses()->Bool {
    let source=row();
    let one=constant(1f64);
    let huge=a.Direction{..a.direction(),control:flow.Control{..flow.control(),amount:1e6f64}};
    let infinite=a.Direction{..a.direction(),control:flow.Control{..flow.control(),amount:m.infinity()}};
    let off=a.Direction{..a.direction(),control:flow.Control{..flow.control(),amount:0f64}};
    let map=constant(1e6f64);
    return a.directionalWarp(source,map,huge,res.output(),None)==Err("Displaced image address exceeds its coordinate range") &&
        f.failed(a.directionalWarp(source,one,infinite,res.output(),None)) &&
        f.failed(a.directionalWarp(source,one,off,res.output(),Some(constant(1.01f64)))) &&
        f.failed(a.nonuniformWarp(source,one,constant(1e7f64),a.angular(),res.output(),None)) &&
        f.failed(a.slopeWarp(source,one,a.Slope{..a.slope(),slope:"sideways"},res.output(),None)) &&
        f.failed(a.multiDirectionalWarp(source,one,a.Multi{..a.multi(),axes:3},res.output(),None)) &&
        f.failed(a.vectorWarp(source,f.lift([1f64,0f64],2,g.settings("data")),a.Vector{..a.vector(),yAxis:"left"},res.output(),None));
}
fn test_field_and_path_budgets_precede_driver_allocation()->Bool {
    let wide=g.Extent{width:2500,height:1200};
    let wider=g.Extent{width:2501,height:1200};
    let multi=flow.Spec{..flow.defaults("multi",flow.control()),axes:4};
    let bad=a.Direction{..a.direction(),control:flow.Control{..flow.control(),smooth:33}};
    let driver=constant(1f64);
    return flow.budget(multi,wide,true,8000000) && !flow.budget(multi,wider,true,8000000) &&
        !flow.budget(multi,wide,false,8000001) && f.failed(a.directionalWarp(row(),driver,bad,res.output(),None));
}
fn test_original_intensity_warp_and_display_graph()->Bool {
    let source=f.image(g.uniform([0.3f64,0.5f64,0.7f64],4,1,g.settings("color")));
    let map=f.image(g.uniform([1f64],4,1,g.settings("data")));
    let gate=f.image(g.uniform([0.5f64],4,1,g.settings("mask")));
    let direction=a.Direction{..a.direction(),control:flow.Control{..flow.control(),amount:2f64}};
    let output=res.Output{..res.output(),border:g.border("transparent")};
    let result=f.value(a.runDirectionalWarp(source,map,Some(gate),direction,output));
    let display=color.runToDisplay(result,None).fold(fn(v)=>v.value,fn(e)=>f.empty().raster);
    let prefix=[display.data.at_or(0,1f64),display.data.at_or(1,1f64),display.data.at_or(2,1f64),
        display.data.at_or(3,0f64),display.data.at_or(4,0f64),display.data.at_or(5,0f64)];
    return prefix==[0f64,0f64,0f64,77f64,128f64,179f64] && g.valid(result,Some("color"));
}
fn test_warp_graph_drivers_and_coverage_ports()->Bool {
    let source=row();
    let map=constant(1f64);
    let gate=f.mask([1f64,0f64,1f64,0f64,1f64]);
    let angle=constant(0.5f64);
    let angular=f.value(a.runNonuniformWarp(source,map,angle,Some(gate),a.angular(),wrapped()));
    let field=f.lift([1f64,0f64],2,g.settings("data"));
    let vector=f.value(a.runVectorWarp(source,field,Some(gate),a.vector(),wrapped()));
    let height=f.height([0f64,1f64,2f64,3f64,4f64],"mm");
    let moved=f.value(a.runSlopeWarp(source,height,Some(gate),a.slope(),res.Output{..wrapped(),filter:Some("linear")}));
    let mixed=f.value(a.runMultiDirectionalWarp(source,map,Some(gate),opposed("average",1f64),wrapped()));
    return angular.raster.data==[20f64,20f64,40f64,40f64,10f64] && vector.raster.data==[50f64,20f64,20f64,40f64,40f64] &&
        f.near(moved.raster.data,[15f64,20f64,40f64,40f64,30f64],1e-9f64) &&
        mixed.raster.data==[35f64,20f64,30f64,40f64,25f64];
}
fn test_smoothing_respects_intensity_resolution_and_wrap()->Bool {
    let map=f.gray([1f64,0f64,0f64,0f64,0f64]);
    let gate=f.gray([0.5f64,1f64,0f64]);
    let control=flow.Control{..flow.control(),smooth:1,mapBorder:g.border("wrap")};
    let options=a.Direction{..a.direction(),control:control};
    let output=res.Output{..wrapped(),filter:Some("linear")};
    let result=f.image(a.directionalWarp(row(),map,options,output,Some(gate)));
    return f.near(result.raster.data,[23.597610744212094f64,19.322513566916566f64,30f64,40f64,49.757368182378855f64],1e-12f64);
}
fn test_automatic_mips_on_smoothed_chained_premultiplied_color()->Bool {
    let data=[0f64,0f64,0f64,0f64,62298f64,60627f64,12479f64,65535f64,
        12055f64,3202f64,807f64,15799f64,33544f64,6192f64,19731f64,55462f64];
    let spec=g.Settings{..g.settings("color"),alpha:Some("premultiplied"),precision:Some("unorm16")};
    let source=f.image(g.declare(g.raster(2,2,4,data),spec));
    let control=flow.Control{..flow.control(),smooth:1,mapBorder:g.border("wrap"),amount:0.73f64};
    let dirs=a.Direction{..a.direction(),angle:71f64,control:control};
    let op=a.Multi{..a.multi(),axes:4,direction:dirs};
    let output=res.Output{..res.size(1,1),filter:Some("linear"),mip:res.Mip.Auto("linear"),border:g.border("wrap")};
    let driver=f.gray([1f64,0f64,0.5f64]);
    let gate=f.gray([0.75f64,0.4f64]);
    let result=f.value(a.runMultiDirectionalWarp(source,driver,Some(gate),op,output));
    return result.raster.data==[27706f64,23009f64,9062f64,34199f64] && result.descriptor==source.descriptor;
}
fn test_original_gaussian_shift_follows_wrapped_driver_and_source()->Bool {
    let source=f.gray([0f64,10f64,20f64,30f64,40f64]);
    let driver=f.gray([1f64,0f64,0f64,0f64,0f64]);
    let shifted=f.gray([40f64,0f64,10f64,20f64,30f64]);
    let shiftedDriver=f.gray([0f64,1f64,0f64,0f64,0f64]);
    let control=flow.Control{..flow.control(),smooth:1,mapFilter:"nearest",mapBorder:g.border("wrap")};
    let direction=a.Direction{..a.direction(),control:control};
    let output=res.Output{..wrapped(),filter:Some("linear")};
    let base=f.image(a.directionalWarp(source,driver,direction,output,None));
    let moved=f.image(a.directionalWarp(shifted,shiftedDriver,direction,output,None));
    let order:List<u32>=[4,0,1,2,3];
    let expected=order.map(fn(i)=>base.raster.data.at_or(i,-1f64));
    return length(base.raster.data)==5 && f.near(moved.raster.data,expected,1e-9f64);
}
