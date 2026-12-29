module Studio.GraphImageRegionTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_regions.ink" as a;
import "../src/portimages_patterns.ink" as p;
import "../src/portimages_core.ink" as k;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn empty()->a.Field {
    return a.Field{format:"",version:0,seed:0f64,regions:[],labels:f.empty(),positions:f.empty()};
}
fn field(result:Result<a.Field,String>)->a.Field {return result.fold(fn(v)=>v,fn(e)=>empty());}
fn failed(result:Result<a.Field,String>)->Bool {return result.fold(fn(v)=>false,fn(e)=>true);}
fn mask(w:u32,h:u32,indices:List<u32>,settings:g.Settings)->g.Image {
    var data:Buffer<f64>=buffer_fill(w*h,0f64);
    for i in indices {data=data.set(i,255f64);}
    let raw=g.Raster{..g.raster(w,h,1,data.freeze()),storage:"unorm8"};
    return f.image(g.declare(raw,settings));
}
fn binary(w:u32,h:u32,indices:List<u32>)->g.Image {return mask(w,h,indices,g.settings("mask"));}
fn wrap()->a.Flood {return a.Flood{..a.flood(),border:g.border("wrap")};}
fn sample(image:g.Image,offset:u32,count:u32)->List<f64> {
    return k.seq(count).map(fn(i)=>image.raster.data.at_or(i+offset,-1f64));
}
fn first(source:a.Field)->a.Row {
    let flags=a.Flags{x:false,y:false};
    return source.regions.at_or(0,a.Row{id:0,area:0,seed:a.Seed{x:0,y:0},bounds:p.Box{x:0f64,y:0f64,width:0f64,height:0f64},
        center:g.pair(0f64,0f64),chartCenter:g.pair(0f64,0f64),angle:0f64,crosses:flags,winding:flags});
}
fn corners()->g.Image {
    let spec=g.Settings{..g.settings("mask"),tiling:g.edges("wrap","wrap"),pixelPitchMm:Some(g.pair(0.4f64,0.6f64))};
    return mask(7,5,[0,6,28,34],spec);
}
fn test_original_four_corners_make_one_unwrapped_chart()->Bool {
    let source=corners();
    let result=field(a.floodRegions(source,a.flood(),0f64));
    let split=field(a.floodRegions(source,a.Flood{..a.flood(),border:g.border("clamp")},0f64));
    let east=g.Border{u:None,v:Some("mirror")};
    let across=field(a.floodRegions(source,a.Flood{..a.flood(),border:east},0f64));
    let expected=a.Row{id:1,area:4,seed:a.Seed{x:0,y:0},bounds:p.Box{x:6f64,y:4f64,width:2f64,height:2f64},
        center:g.pair(0f64,0f64),chartCenter:g.pair(7f64,5f64),angle:0f64,
        crosses:a.Flags{x:true,y:true},winding:a.Flags{x:false,y:false}};
    return result.labels.raster.data.at_or(34,0f64)==1f64 && result.regions==[expected] &&
        result.labels.descriptor.pixelPitchMm==Some(g.pair(0.4f64,0.6f64)) && a.valid(result) &&
        length(split.regions)==4 && length(across.regions)==2;
}
fn test_original_four_corners_local_uv_position_area_and_bounds()->Bool {
    let result=field(a.floodRegions(corners(),a.flood(),0f64));
    let o=a.mapOptions();
    let norm=a.MapOptions{..o,units:"normalized"};
    let position=f.image(a.regionMap(result,"position",o));
    let uv=f.image(a.regionMap(result,"localUV",o));
    let boxes=f.image(a.regionMap(result,"bounds",norm));
    let area=f.image(a.regionMap(result,"area",o));
    let center=f.image(a.regionMap(result,"center",o));
    let xy=f.image(a.regionMap(result,"position",norm));
    let id=f.image(a.regionMap(result,"id",o));
    return sample(uv,0,2)==[0.75f64,0.75f64] && sample(uv,68,2)==[0.25f64,0.25f64] &&
        sample(position,0,2)==[7.5f64,5.5f64] && sample(center,0,2)==[0f64,0f64] &&
        f.near(sample(boxes,0,4),[6f64/7f64,0.8f64,2f64/7f64,0.4f64],1e-6f64) &&
        f.near(sample(xy,0,2),[7.5f64/7f64,1.1f64],1e-6f64) && boxes.descriptor.units=="unitless" &&
        area.raster.data.filter(fn(v)=>v>0f64)==[4f64,4f64,4f64,4f64] && id==result.labels && position==result.positions;
}
fn test_original_four_or_eight_neighbors_across_a_corner()->Bool {
    let source=binary(6,5,[0,29]);
    let open=field(a.floodRegions(source,wrap(),0f64));
    let joined=field(a.floodRegions(source,a.Flood{..wrap(),connectivity:8},0f64));
    let box=p.Box{x:5f64,y:4f64,width:2f64,height:2f64};
    let orientation=f.image(a.regionMap(joined,"orientation",a.mapOptions()));
    let gradient=f.image(a.regionMap(joined,"gradient",a.MapOptions{..a.mapOptions(),align:"orientation"}));
    let single=f.image(a.regionMap(open,"gradient",a.MapOptions{..a.mapOptions(),angle:90f64}));
    return length(open.regions)==2 && length(joined.regions)==1 && first(joined).bounds==box &&
        f.close(first(joined).angle,0.7853981633974483f64,1e-6f64) &&
        f.close(orientation.raster.data.at_or(0,0f64),0.7853981633974483f64,1e-6f64) &&
        gradient.raster.data.at_or(0,0f64)==1f64 && gradient.raster.data.at_or(29,1f64)==0f64 &&
        single.raster.data.at_or(0,0f64)==0.5f64;
}
fn test_original_winding_axes_and_single_texel_chart()->Bool {
    let source=binary(6,5,[0,1,2,3,4,5,24,25]);
    let result=field(a.floodRegions(source,wrap(),0f64));
    let r=first(result);
    let uv=f.image(a.regionMap(result,"localUV",a.mapOptions()));
    let one=field(a.floodRegions(binary(1,1,[0]),a.Flood{..wrap(),connectivity:8},0f64));
    let both=a.Flags{x:true,y:true};
    let xOnly=a.Flags{x:true,y:false};
    let box=p.Box{x:0f64,y:4f64,width:6f64,height:2f64};
    return r.area==8 && r.winding==xOnly && r.crosses==both && r.bounds==box &&
        f.near(sample(uv,0,2),[1f64/12f64,0.75f64],1e-6f64) && first(one).winding==both;
}
fn seeded(indices:List<u32>)->g.Image {
    return mask(8,2,indices,g.Settings{..g.settings("mask"),materialSeed:Some(31f64)});
}
fn test_original_stable_ids_survive_removal_and_area_filtering()->Bool {
    let source=seeded([0,13,14]);
    let all=field(a.floodRegions(source,a.flood(),55f64));
    let removed=field(a.floodRegions(seeded([13,14]),a.flood(),55f64));
    let filtered=field(a.floodRegions(source,a.Flood{..a.flood(),minArea:2f64},55f64));
    let left=f.image(a.regionMap(all,"randomValue",a.mapOptions()));
    let middle=f.image(a.regionMap(removed,"randomValue",a.mapOptions()));
    let right=f.image(a.regionMap(filtered,"randomValue",a.mapOptions()));
    let large=a.MapOptions{..a.mapOptions(),seed:Some(4294967327f64)};
    let changed=f.image(a.regionMap(all,"randomValue",large));
    return removed.labels==filtered.labels && all.regions.map(fn(r)=>r.id)==[1,14] && all.seed==31f64 &&
        middle==right && left.raster.data.at_or(13,0f64)==middle.raster.data.at_or(13,1f64) &&
        left.raster.data.at_or(13,0f64)==0.8238122963812202f64 && left.descriptor.precision=="float64" &&
        changed.raster.data.at_or(13,0f64)==0.2043492964003235f64;
}
fn test_original_seeded_color_hash_and_rgba_palette()->Bool {
    let result=field(a.floodRegions(seeded([0,13,14]),a.flood(),0f64));
    let o=a.mapOptions();
    let single=f.image(a.regionMap(result,"randomColor",a.MapOptions{..o,palette:Some(["#a42663"])}));
    let choices=a.MapOptions{..o,palette:Some(["#10203040","#abefFF","#a42663"])};
    let palette=f.image(a.regionMap(result,"randomColor",choices));
    let rgb=f.image(a.regionMap(result,"randomColor",o));
    return sample(single,52,8)==[164f64,38f64,99f64,255f64,164f64,38f64,99f64,255f64] &&
        sample(single,4,4)==[0f64,0f64,0f64,0f64] && sample(rgb,0,4)==[118f64,25f64,189f64,255f64] &&
        sample(palette,52,4)==[16f64,32f64,48f64,64f64] && sample(rgb,52,4)==[249f64,58f64,185f64,255f64] &&
        palette.descriptor.precision=="unorm8" && palette.descriptor.materialSeed==Some(31f64) &&
        g.valid(palette,Some("color"));
}
fn seam()->a.Field {
    let spec=g.Settings{..g.settings("mask"),pixelPitchMm:Some(g.pair(0.2f64,0.3f64))};
    return field(a.floodRegions(mask(5,1,[0,4],spec),wrap(),0f64));
}
fn texture()->g.Image {
    let data=[100f64,200f64,300f64,65535f64,1f64,2f64,3f64,65535f64];
    return f.image(g.declare(g.Raster{..g.raster(2,1,4,data),storage:"unorm16"},g.settings("color")));
}
fn test_original_region_lookup_preserves_native_codes_across_seam()->Bool {
    let result=seam();
    let source=texture();
    let o=a.lookup();
    let mapped=f.image(a.regionLookup(result,source,o));
    let center=f.image(a.regionLookup(result,source,a.Lookup{..o,coordinates:"center"}));
    let seed=f.image(a.regionLookup(result,source,a.Lookup{..o,coordinates:"seed"}));
    let pos=f.image(a.regionLookup(result,source,a.Lookup{..o,coordinates:"position"}));
    let edge=g.Border{u:Some("wrap"),v:None};
    let mixed=f.image(a.regionLookup(result,source,a.Lookup{coordinates:"center",filter:Some("linear"),border:edge}));
    return sample(mixed,0,4)==[51f64,101f64,152f64,65535f64] && seed==center &&
        sample(center,0,4)==sample(center,16,4) && sample(pos,16,4)==[1f64,2f64,3f64,65535f64] &&
        mapped.descriptor.pixelPitchMm==Some(g.pair(0.2f64,0.3f64)) && mapped.descriptor.tiling==g.edges("wrap","wrap") &&
        mapped.raster.data==[1f64,2f64,3f64,65535f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,100f64,200f64,300f64,65535f64];
}
fn test_original_alpha_luminance_explicit_red_and_inverted_selection()->Bool {
    let data=[65535f64,0f64,0f64,65535f64,65535f64,0f64,0f64,0f64,0f64,65535f64,0f64,32768f64,0f64,0f64,0f64,65535f64];
    let source=f.image(g.declare(g.Raster{..g.raster(4,1,4,data),storage:"unorm16"},g.settings("color")));
    let o=a.flood();
    let alpha=field(a.floodRegions(source,o,0f64));
    let red=field(a.floodRegions(source,a.Flood{..o,channel:Some("r")},0f64));
    let luma=field(a.floodRegions(source,a.Flood{..o,channel:Some("luminance")},0f64));
    let invert=field(a.floodRegions(source,a.Flood{..o,invert:true},0f64));
    let none=field(a.floodRegions(source,a.Flood{..o,threshold:2f64},0f64));
    let gradient=f.image(a.regionMap(none,"gradient",a.mapOptions()));
    return alpha.labels.raster.data==[1f64,0f64,3f64,3f64] && red.labels.raster.data==[1f64,0f64,0f64,0f64] &&
        luma.labels.raster.data==[0f64,0f64,3f64,0f64] && invert.labels.raster.data==[0f64,2f64,0f64,0f64] &&
        gradient.raster.data==[0f64,0f64,0f64,0f64] && a.valid(none);
}
fn brokenLabel(source:a.Field,data:List<f64>)->a.Field {
    let grid=g.Raster{..source.labels.raster,data:data,storage:"array"};
    return a.Field{..source,labels:g.Image{..source.labels,raster:grid}};
}
fn test_original_graph_ports_accept_serialized_labels_and_reject_damage()->Bool {
    let source=f.mask([1f64,0f64,0f64,1f64]);
    let fallback=a.Ports{value:empty(),labels:f.empty(),regions:[]};
    let result=a.runFloodRegions(source,a.Flood{..wrap(),seed:Some(15f64)},77f64).fold(fn(v)=>v,fn(e)=>fallback);
    let mapped=f.value(a.runRegionMap(result.value,"randomValue",a.mapOptions()));
    let stored=brokenLabel(result.value,result.labels.raster.data);
    let read=f.image(a.regionMap(stored,"randomValue",a.mapOptions()));
    let damaged=brokenLabel(stored,[1f64,0f64,2f64,1f64]);
    return a.valid(damaged)==false && a.valid(stored) && length(result.regions)==1 &&
        result.labels==result.value.labels && result.regions==result.value.regions && mapped==read &&
        mapped.raster.data==[0.9656365998089314f64,0f64,0f64,0.9656365998089314f64] &&
        f.failed(a.regionMap(damaged,"id",a.mapOptions())) && f.failed(a.regionLookup(damaged,texture(),a.lookup()));
}
fn test_graph_seed_precedence_and_texture_grid_metadata()->Bool {
    let source=f.lift([1f64,0f64,1f64],1,g.Settings{..g.settings("mask"),sampling:"linear"});
    let fallback=a.Ports{value:empty(),labels:f.empty(),regions:[]};
    let result=a.runFloodRegions(source,wrap(),-7f64).fold(fn(v)=>v,fn(e)=>fallback);
    let material=field(a.floodRegions(seeded([0]),a.flood(),-7f64));
    let fixed=field(a.floodRegions(seeded([0]),a.Flood{..a.flood(),seed:Some(3f64)},-7f64));
    let tex=f.lift([4f64,9f64],1,g.Settings{..g.settings("data"),materialSeed:Some(4f64),pixelPitchMm:Some(g.pair(2f64,1f64))});
    let mapped=f.value(a.runRegionLookup(result.value,tex,a.lookup()));
    let colors=f.value(a.runRegionMap(result.value,"randomColor",a.mapOptions()));
    return result.value.seed== -7f64 && material.seed==31f64 && fixed.seed==3f64 &&
        fixed.labels.descriptor.materialSeed==Some(31f64) && result.labels.descriptor.sampling=="nearest" &&
        mapped.raster.pivot==source.raster.pivot && mapped.descriptor.materialSeed==Some(4f64) &&
        mapped.descriptor.pixelPitchMm==None && mapped.raster.data==[9f64,0f64,4f64] &&
        sample(colors,0,4)==[166f64,65f64,228f64,255f64];
}
fn test_rejects_invalid_labels_rows_positions_and_domains()->Bool {
    let field=seam();
    let r=first(field);
    let positions=field.positions;
    let edge=g.Raster{..positions.raster,data:[4f64,0.5f64,0f64,0f64,0f64,0f64,0f64,0f64,4.5f64,0.5f64]};
    let invalid=g.Image{..positions,raster:edge};
    let shifted=g.Image{..positions,raster:g.Raster{..positions.raster,pivot:Some(g.pair(0f64,0f64))}};
    let missing=g.Image{..positions,descriptor:g.Descriptor{..positions.descriptor,units:"unitless"}};
    return a.valid(field) && !a.valid(a.Field{..field,version:2}) && !a.valid(a.Field{..field,seed:1.5f64}) &&
        !a.valid(a.Field{..field,positions:invalid}) && !a.valid(a.Field{..field,positions:shifted}) &&
        !a.valid(a.Field{..field,positions:missing}) && !a.valid(a.Field{..field,regions:[r,r]}) &&
        !a.valid(brokenLabel(field,[1f64,0.5f64,0f64,0f64,1f64])) && !a.valid(brokenLabel(field,[0f64,0f64,0f64,0f64,1f64]));
}
fn test_rejects_invalid_region_seeds_centers_area_and_angle()->Bool {
    let fld=seam();
    let r=first(fld);
    let badBox=p.Box{..r.bounds,x:2.5f64};
    let far=a.Row{..r,chartCenter:g.pair(4f64,0.5f64)};
    let seed=a.Row{..r,seed:a.Seed{x:1,y:0}};
    return !a.valid(a.Field{..fld,regions:[far]}) && !a.valid(a.Field{..fld,regions:[seed]}) &&
        !a.valid(a.Field{..fld,regions:[a.Row{..r,id:0}]}) && !a.valid(a.Field{..fld,regions:[a.Row{..r,angle:1.58f64}]}) &&
        !a.valid(a.Field{..fld,regions:[a.Row{..r,center:g.pair(5f64,0.5f64)}]}) &&
        !a.valid(a.Field{..fld,regions:[a.Row{..r,bounds:badBox}]}) && !a.valid(a.Field{..fld,regions:[a.Row{..r,area:6}]});
}
fn test_flood_rejects_missing_channels_bad_borders_and_invalid_limits()->Bool {
    let source=f.mask([0f64,0.5f64,1f64]);
    let o=a.flood();
    let kept=field(a.floodRegions(source,a.Flood{..o,minArea:2f64},9007199254740991f64));
    return kept.labels.raster.data==[0f64,2f64,2f64] && failed(a.floodRegions(source,o,9007199254740992f64)) &&
        failed(a.floodRegions(source,a.Flood{..o,threshold:m.infinity()},0f64)) &&
        failed(a.floodRegions(source,a.Flood{..o,minArea:0f64},0f64)) && failed(a.floodRegions(source,a.Flood{..o,minArea:1.5f64},0f64)) &&
        failed(a.floodRegions(source,a.Flood{..o,connectivity:6},0f64)) &&
        failed(a.floodRegions(source,a.Flood{..o,border:g.border("periodic")},0f64)) &&
        failed(a.floodRegions(source,a.Flood{..o,channel:Some("alpha")},0f64)) && failed(a.floodRegions(f.empty(),o,0f64));
}
fn test_rejects_invalid_region_map_and_lookup_settings()->Bool {
    let source=seam();
    let o=a.mapOptions();
    let malformed=a.MapOptions{..o,palette:Some(["#abCDez"])};
    let lookup=a.lookup();
    let tex=texture();
    return f.failed(a.regionMap(source,"width",o)) && f.failed(a.regionMap(source,"area",a.MapOptions{..o,units:"mm"})) &&
        f.failed(a.regionMap(source,"gradient",a.MapOptions{..o,align:"uv"})) &&
        f.failed(a.regionMap(source,"gradient",a.MapOptions{..o,angle:m.infinity()})) &&
        f.failed(a.regionMap(source,"id",a.MapOptions{..o,palette:Some([])})) &&
        f.failed(a.regionMap(source,"randomColor",malformed)) && f.image(a.regionMap(source,"id",malformed))==source.labels &&
        f.failed(a.regionLookup(source,tex,a.Lookup{..lookup,coordinates:"global"})) &&
        f.failed(a.regionLookup(source,tex,a.Lookup{..lookup,filter:Some("cubic")})) &&
        f.failed(a.regionLookup(source,tex,a.Lookup{..lookup,border:g.border("black")})) &&
        f.failed(a.regionLookup(source,f.empty(),lookup));
}
