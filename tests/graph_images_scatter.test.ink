module Studio.GraphImageScatterTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_scatter.ink" as a;
import "../src/portimages_patterns.ink" as p;
import "../src/rig.ink" as r;
import "std:json" as j;
import "graph_images_fixtures.ink" as f;
import "graph_images_scatter_fixtures.ink" as s;

fn inspection(result:Result<a.Inspected,String>)->a.Inspected {
    let bad=a.Inspection{status:"",instanceId:0,shapeId:0,visiblePixels:0,coverageSum:0f64,bounds:None,placement:None,sample:None};
    return result.fold(fn(v)=>v,fn(e)=>a.Inspected{value:bad,mask:f.empty()});
}
fn test_original_surface_and_intersecting_selection()->Bool {
    let surface=s.field(a.surface(s.input()));
    let o=a.Options{..a.options(),shapeIds:Some([1]),instanceRange:Some(a.Span{low:2,high:3})};
    let selected=s.result(a.mask(surface,a.Query.Filter(o),0f64));
    let reverse=a.Options{..a.options(),shapeIds:Some([1]),invert:true};
    let inverted=s.result(a.mask(surface,a.Query.Filter(reverse),0f64));
    return selected.selection.ids==[3] && a.valid(surface) &&
        selected.value.raster.data==[0f64,0f64,0f64,0f64,1f64,0.25f64,0f64,0f64] &&
        inverted.value.raster.data==[0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64] &&
        selected.value.descriptor.precision=="float32" && g.valid(selected.value,Some("mask"));
}
fn test_original_fractional_seeded_choices_survive_selection_reuse()->Bool {
    let surface=s.fixture();
    let half=a.Options{..a.options(),fraction:0.5f64,seed:Some(19f64)};
    let subset=s.result(a.mask(surface,a.Query.Filter(half),-7f64));
    let saved=s.result(a.mask(surface,a.Query.Saved(subset.selection),777f64));
    let none=s.result(a.mask(surface,a.Query.Filter(a.Options{..half,fraction:0f64}),19f64));
    let inherited=s.result(a.mask(surface,a.Query.Filter(a.Options{..half,seed:None}),0f64));
    let largest=s.result(a.mask(surface,a.Query.Filter(a.Options{..half,seed:None}),9007199254740991f64));
    return subset.selection.ids==[1,2] && saved==subset && none.selection.ids==[] &&
        subset.value.raster.data==[1f64,0.5f64,1f64,0f64,0f64,0f64,1f64,0f64] &&
        inherited.selection.ids==[3] && largest.selection.ids==[1,3];
}
fn test_original_inspection_includes_precise_sample_and_visible_bounds()->Bool {
    let source=s.fixture();
    let stored=a.Surface{..source,instanceId:g.Image{..source.instanceId,raster:g.Raster{..source.instanceId.raster,storage:"array"}}};
    let found=inspection(a.inspect(stored,a.at(1,0)));
    let value=found.value;
    let bounds=a.Bounds{firstX:0,firstY:0,lastX:2,lastY:1};
    let n=0.0039215686274509665f64;
    let sample=a.Sample{texel:a.Texel{x:1,y:0},coverage:0.5f64,uv:Some(g.pair(0.75f64,0.5f64)),height:Some(0.75f64),
        normal:Some(r.point(n,n,1f64))};
    return value.coverageSum==1.5f64 && a.valid(stored) && value.visiblePixels==2 && value.status=="visible" &&
        value.instanceId==1 && value.shapeId==1 && value.bounds==Some(bounds) && value.sample==Some(sample) &&
        value.placement==Some(a.placement(1,1)) && found.mask.raster.data==[1f64,0.5f64,0f64,0f64,0f64,0f64,0f64,0f64];
}
fn test_original_missing_occluded_and_background_are_distinct()->Bool {
    let source=s.fixture();
    let missing=inspection(a.inspect(a.Surface{..source,layout:None},a.instance(4)));
    let occluded=inspection(a.inspect(source,a.instance(4)));
    let background=inspection(a.inspect(source,a.at(3,0)));
    let first=inspection(a.inspect(source,a.instance(2)));
    let empty=buffer_fill(8,0f64).freeze();
    return missing.value.status=="missing" && missing.value.instanceId==4 && missing.value.shapeId==0 &&
        occluded.value.status=="occluded" && occluded.value.shapeId==2 && occluded.value.placement==Some(a.placement(4,2)) &&
        occluded.value.sample==None && occluded.value.bounds==None && occluded.mask.raster.data==empty &&
        background.value.status=="background" && background.value.instanceId==0 && background.mask.raster.data==empty &&
        background.value.sample.fold(fn(q)=>q.uv==None && q.coverage==0f64 && q.height==Some(0.75f64),fn(u)=>false) &&
        first.value.sample.fold(fn(q)=>q.texel==a.Texel{x:2,y:0},fn(u)=>false);
}
fn test_edit_outputs_keep_selected_order_and_bounded_library_ids()->Bool {
    let choice=a.selection([3,1,4096]);
    let hide=a.edit(choice,a.hide());
    let replacement=a.edit(choice,a.replace(32));
    let expected=[p.Association{id:3,shapeId:32},p.Association{id:1,shapeId:32},p.Association{id:4096,shapeId:32}];
    let error="Scatter edit needs hide or a replacement library shape ID";
    let malformed=a.EditOptions{action:"hide",shapeId:Some(1)};
    let duplicate=a.selection([1,1]);
    return hide==Ok(a.Edits{hide:[3,1,4096],replace:[]}) && replacement==Ok(a.Edits{hide:[],replace:expected}) &&
        a.edit(choice,a.replace(33))==Err(error) && a.edit(choice,a.replace(0))==Err(error) &&
        a.edit(choice,malformed)==Err(error) && a.edit(duplicate,a.hide())==Err("Scatter edit needs a valid selection and edit options");
}
fn test_original_rejects_inconsistent_visible_shape_grid_or_sampling()->Bool {
    let maps=s.input();
    let conflicts=s.ids([1f64,2f64,2f64,0f64,1f64,1f64,2f64,0f64]);
    let mismatched=f.mask([1f64,1f64]);
    let id=maps.instanceId;
    let linear=g.Image{..id,descriptor:g.Descriptor{..id.descriptor,sampling:"linear"}};
    let damaged=a.Inputs{..maps,shapeId:conflicts};
    let bad=a.Inputs{..maps,instanceId:linear};
    return a.surface(damaged)==Err("Scatter IDs and coverage must identify the same visible instance") &&
        a.surface(a.Inputs{..maps,coverage:mismatched})==Err("Scatter maps must have aligned grids and addressing") &&
        a.surface(bad)==Err("Scatter surface needs discrete IDs, planar RG UVs, coverage and optional height and normal") &&
        !a.valid(a.packet(damaged)) && !a.valid(a.packet(bad));
}
fn test_rejects_bad_layout_and_coverage_associations()->Bool {
    let maps=s.input();
    let absent=a.Layout{placements:[a.placement(1,1),a.placement(2,2)],attributes:[]};
    let duplicate=a.Layout{..absent,placements:absent.placements.concat([a.placement(2,2)])};
    let wrong=a.Layout{..absent,placements:absent.placements.concat([a.placement(3,2)])};
    let invalid=s.ids([0f64,1f64,2f64,0f64,3f64,3f64,2f64,0f64]);
    let excess=s.ids([1f64,1f64,2f64,0f64,4097f64,4097f64,2f64,0f64]);
    let malformed=a.Inputs{..maps,instanceId:invalid};
    let tooLarge=a.Inputs{..maps,instanceId:excess,layout:None};
    let conflict="Scatter layout is inconsistent with the visible instance IDs";
    return a.surface(a.Inputs{..maps,layout:Some(absent)})==Err("Scatter layout omits a visible instance") &&
        a.surface(a.Inputs{..maps,layout:Some(duplicate)})==Err(conflict) && a.surface(a.Inputs{..maps,layout:Some(wrong)})==Err(conflict) &&
        !a.valid(a.packet(malformed)) && !a.valid(a.packet(tooLarge)) && !a.valid(a.Surface{..a.packet(maps),version:2});
}
fn test_rejects_invalid_selection_and_inspection_coordinates()->Bool {
    let surface=s.fixture();
    let reversed=a.Options{..a.options(),instanceRange:Some(a.Span{low:3,high:1})};
    let bad="Invalid scatter selection IDs, fraction or seed";
    let invalid="Scatter inspection needs an in-bounds pixel or a positive instance ID";
    let saved=a.Selection{..a.selection([2]),version:2};
    let both=a.Probe{..a.at(0,0),instanceId:Some(3)};
    return a.mask(surface,a.Query.Filter(reversed),0f64)==Err(bad) && a.mask(surface,s.select([1,1]),0f64)==Err(bad) &&
        a.mask(surface,s.select([4097]),0f64)==Err(bad) && a.mask(surface,a.all(),0.1f64)==Err(bad) &&
        a.mask(surface,a.Query.Saved(saved),0f64)==Err("Invalid saved scatter selection") &&
        a.inspect(surface,a.at(4,1))==Err(invalid) && a.inspect(surface,a.instance(0))==Err(invalid) &&
        a.inspect(surface,both)==Err("Scatter inspection takes one pixel or one instance ID");
}
fn test_graph_ports_share_visible_selection_inspection_and_edit()->Bool {
    let inputs=s.input();
    let built=a.runScatterSurface(inputs).fold(fn(v)=>v.value,fn(e)=>s.empty());
    let filter=a.Query.Filter(a.Options{..a.options(),fraction:0.5f64});
    let mask=s.result(a.runScatterMask(built,filter,19f64));
    let found=inspection(a.runScatterInspect(built,a.instance(1)));
    let changes=a.runScatterEdit(mask.selection,a.hide());
    let hidden=a.Edits{hide:[1,2],replace:[]};
    return mask.selection.ids==[1,2] && found.value.status=="visible" && found.value.coverageSum==1.5f64 &&
        changes==Ok(a.Changes{value:hidden}) && built.instanceId==inputs.instanceId;
}
fn test_large_ids_sort_once_and_keep_coverage_metadata()->Bool {
    let id=f.gray([4096f64,1f64,4096f64,4f64]);
    let shape=f.gray([2f64,1f64,2f64,4096f64]);
    let coords=f.image(g.uniform([0.5f64,0.5f64],4,1,g.Settings{..g.settings("data"),layout:Some("rg"),units:Some("uv")}));
    let spec=g.Settings{..g.settings("mask"),materialSeed:Some(42f64),precision:Some("unorm8")};
    let coverage=f.image(g.declare(g.raster(4,1,1,[128f64,32f64,64f64,1f64]),spec));
    let source=s.field(a.surface(a.inputs(id,shape,coords,coverage)));
    let selected=s.result(a.mask(source,a.all(),0f64));
    let selectedRange=a.Options{..a.options(),shapeRange:Some(a.Span{low:2,high:4096})};
    let range=s.result(a.mask(source,a.Query.Filter(selectedRange),0f64));
    return selected.selection.ids==[1,4,4096] && range.selection.ids==[4,4096] &&
        selected.value.descriptor.materialSeed==Some(42f64) && selected.value.descriptor.precision=="float32" &&
        f.near(selected.value.raster.data,[128f64/255f64,32f64/255f64,64f64/255f64,1f64/255f64],1e-7f64);
}
fn test_layout_details_and_premultiplied_normal_survive_inspection()->Bool {
    let maps=s.input();
    let tag=j.Member{key:"kind",value:j.text("disc")};
    let row=a.Placement{..a.placement(2,2),attributes:[tag]};
    let layout=a.Layout{placements:[a.placement(1,1),row,a.placement(3,1)],attributes:[tag]};
    let n=g.Settings{..g.settings("normal"),layout:Some("xyza"),normalOrientation:Some("directx"),alpha:Some("premultiplied")};
    let normals=f.image(g.uniform([0.25f64,-0.25f64,0.5f64,0.5f64],4,2,n));
    let source=s.field(a.surface(a.Inputs{..maps,layout:Some(layout),normal:Some(normals),height:None}));
    let result=inspection(a.inspect(source,a.instance(2)));
    return result.value.placement==Some(row) && source.layout==Some(layout) &&
        result.value.sample.fold(fn(q)=>q.height==None && q.normal==Some(r.point(0.5f64,-0.5f64,1f64)),fn(u)=>false);
}
