module Studio.GraphImageNoiseTests;
import "../src/graph_images_noise.ink" as a;
import "../src/graph_images.ink" as g;
import "../src/js_math.ink" as m;
import "../src/js_number.ink" as js;
import "graph_images_fixtures.ink" as f;

fn missing()->a.Output {
    let zero=g.pair(0f64,0f64);
    let info=a.Info{family:"",dimension:0,seed:0f64,periods:[],output:"",units:"",tiling:"",
        mean:None,deviation:None,rankSize:None,sigma:None,density:None,metric:None,jitter:None,carrier:None,
        octaves:None,octaveRange:None,gain:None,lacunarity:None,angle:None,aspect:None,wander:None,
        disorder:None,animationSpeed:None,loopSeconds:None,phase:None,width:0,height:0,extent:zero,
        offset:[],baseExtent:zero,requestedExtent:zero,scale:0f64,tileOffset:zero,nonSquareExpansion:false,
        address:g.edges("",""),precision:""};
    return a.Output{value:f.empty(),info:info};
}
fn out(result:Result<a.Output,String>)->a.Output {return result.fold(fn(v)=>v,fn(e)=>missing());}
fn failed(result:Result<a.Output,String>)->Bool {return result.fold(fn(v)=>false,fn(e)=>true);}
fn raw(o:a.Options)->a.Options {return a.Options{..o,precision:"float64",output:"native"};}
fn xy(e:f64)->Option<g.Pair> {return Some(g.pair(e,e));}
fn first(image:a.Output)->f64 {return image.value.raster.data.at_or(0,m.infinity());}
fn near(x:f64,y:f64)->Bool {return f.close(x,y,1e-10f64);}
fn pixels(result:Result<a.Output,String>)->List<f64> {return out(result).value.raster.data;}
fn families()->List<String> {
    return ["perlin","simplex","gaussian","white","blue","worley","voronoi","cellular",
        "fractal","ridged","anisotropic","directional"];
}
fn test_original_twelve_seeded_maps_and_native_descriptor()->Bool {
    // Original graphImages.noise(family,4,4,{seed:17}), first two codes of each map.
    let expected=[0.5f64,0.5f64,0.5133730173110962f64,0.6240664720535278f64,
        0.4536830484867096f64,0.3783715069293976f64,0.3905439078807831f64,0.23276512324810028f64,
        0.65625f64,0.34375f64,0.12801875174045563f64,0.3642282485961914f64,
        0.2868516743183136f64,0.7028495669364929f64,0.30815011262893677f64,0.3291432559490204f64,
        0.38999998569488525f64,0.6327817440032959f64,0.6507499814033508f64,0.6011054515838623f64,
        0.6215072870254517f64,0.339589923620224f64,0.5276045799255371f64,0.40761804580688477f64];
    let opts=a.Options{..a.options(),seed:Some(17f64)};
    let source=out(a.noise("perlin",16,12,opts,0f64,0f64));
    let replay=out(a.noise("perlin",16,12,opts,1f64,0f64));
    let high=out(a.noise("perlin",16,12,a.Options{..opts,seed:Some(4294967313f64)},0f64,0f64));
    var codes:Buffer<f64>=Buffer.empty();
    var valid:Bool=true;
    var distinct:List<List<f64>>=[];
    for name in families() {
        let value=out(a.noise(name,4,4,opts,0f64,0f64)).value;
        let data=value.raster.data;
        let nearest=name=="white" || name=="gaussian" || name=="blue" || name=="voronoi";
        if !g.valid(value,Some("data")) || (value.descriptor.sampling=="nearest")!=nearest ||
            length(data.filter(fn(x)=>!g.unit(x)))!=0 {valid=false;}
        if length(distinct.filter(fn(previous)=>previous==data))==0 {distinct=distinct.concat([data]);}
        codes=codes.push(data.at_or(0,-1f64)).push(data.at_or(1,-1f64));
    }
    return length(distinct)==12 && source.value.descriptor.materialSeed==Some(17f64) && source.value.descriptor.precision=="float32" &&
        source.value.raster.data==replay.value.raster.data && source.value.raster.data!=high.value.raster.data &&
        first(source)==0.7439135909080505f64 && codes.freeze()==expected && valid;
}
fn test_original_four_dimensional_simplex_repeats_only_on_enabled_axes()->Bool {
    let opts=a.Options{..a.options(),dimension:4,extent:Some(g.pair(5f64,7f64)),precision:"float64",
        offset:Some([0f64,0f64,1.5f64,2f64]),slicePeriods:Some([None,Some(6f64)]),
        tiling:g.Border{u:Some("wrap"),v:Some("mirror")},seed:Some(34f64)};
    let base=out(a.noise("simplex",12,8,opts,0f64,0f64));
    let repeated=a.Options{..opts,offset:Some([5f64,0f64,1.5f64,8f64])};
    let shifted=a.Options{..opts,offset:Some([0f64,0f64,2.5f64,2f64])};
    let same=pixels(a.noise("simplex",12,8,repeated,0f64,0f64));
    let changed=pixels(a.noise("simplex",12,8,shifted,0f64,0f64));
    return base.info.periods==[Some(5f64),None,None,Some(6f64)] && base.info.tiling=="smooth-periodic-blend" &&
        base.value.descriptor.tiling==g.edges("wrap","mirror") && near(first(base),0.5253493566649153f64) &&
        f.near(base.value.raster.data,same,1e-9f64) && length(changed)==96 && base.value.raster.data!=changed;
}
fn point(name:String,x:f64,y:f64,o:a.Options)->f64 {
    let options=a.Options{..o,offset:Some([x-0.5f64,y-0.5f64]),extent:xy(1f64),tiling:g.border("clamp")};
    return first(out(a.noise(name,1,1,options,0f64,0f64)));
}
fn test_original_cell_metrics_signed_offsets_and_nearest_labels()->Bool {
    let o=a.Options{..raw(a.options()),jitter:Some(0f64)};
    let distance=out(a.noise("worley",4,4,a.Options{..o,precision:"float32"},0f64,0f64));
    let one=point("voronoi",0.1f64,0.2f64,o);
    return distance.value.descriptor.units=="noise-cells" && near(point("worley",0.1f64,0.2f64,o),0.5f64) &&
        near(point("worley",0.1f64,0.2f64,a.Options{..o,metric:Some("manhattan")}),0.7f64) &&
        near(point("worley",0.1f64,0.2f64,a.Options{..o,metric:Some("chebyshev")}),0.4f64) &&
        point("cellular",0.5f64,0.5f64,o)==1f64 && point("cellular",1f64,0.5f64,o)==0f64 &&
        one==point("voronoi",0.9f64,0.8f64,o) && one!=point("voronoi",1.1f64,0.2f64,o);
}
fn test_original_blue_tile_visits_every_rank_exactly_once()->Bool {
    let o=a.Options{..a.options(),precision:"float64",seed:Some(45f64)};
    let tile=out(a.noise("blue",16,12,o,0f64,0f64));
    var seen:Buffer<Bool>=buffer_fill(192,false);
    var ok:Bool=true;
    for x in tile.value.raster.data {
        let i=js.uint32(floor(x*192f64));
        if seen.at_or(i,true) || !near(x,(f64_from_u32(i)+0.5f64)/192f64) {ok=false;}
        else {seen=seen.set(i,true);}
    }
    return tile.info.rankSize==Some(a.size(16,12)) && tile.info.tiling=="toroidal-ranks" &&
        tile.value.descriptor.sampling=="nearest" && length(tile.value.raster.data)==192 && ok;
}
fn test_original_gaussian_native_and_normalized_distribution()->Bool {
    let o=a.Options{..a.options(),precision:"float64",seed:Some(8f64)};
    let gauss=pixels(a.noise("gaussian",96,96,raw(o),0f64,0f64));
    let unit=buffer(pixels(a.noise("gaussian",96,96,o,0f64,0f64)));
    var mean:f64=0f64;
    var squares:f64=0f64;
    var i:u32=0;
    var good:Bool=true;
    for value in gauss {
        let normalized=m.max(0f64,m.min(1f64,0.5f64+value/6f64));
        if !near(unit.at_or(i,-1f64),normalized) {good=false;}
        mean=mean+value;
        squares=squares+value*value;
        i=i+1;
    }
    return i==9216 && good && m.abs(mean/9216f64)<0.04f64 && m.abs(sqrt(squares/9216f64)-1f64)<0.04f64;
}
fn test_original_oriented_noise_decouples_along_and_across_axes()->Bool {
    let o=a.Options{..a.options(),angle:Some(90f64),wander:Some(0f64),seed:Some(34f64),precision:"float64"};
    let sample=point("directional",0.78f64,0.1f64,o);
    let bands=out(a.noise("directional",1,1,a.Options{..o,tiling:g.border("clamp")},0f64,0f64));
    let base=a.Options{..a.options(),aspect:Some(1f64),seed:Some(3f64),precision:"float64"};
    let stretch=a.Options{..base,angle:Some(30f64),aspect:Some(6f64)};
    let x=4.5f64*sqrt(0.75f64)-0.2f64;
    let y=2.25f64+sqrt(0.75f64)*0.4f64;
    return bands.info.tiling=="open" && near(sample,point("directional",0.78f64,5.5f64,o)) &&
        sample!=point("directional",1.78f64,0.1f64,o) &&
        near(point("anisotropic",x,y,stretch),point("anisotropic",0.75f64,0.4f64,base));
}
fn test_original_open_strip_wraps_only_the_horizontal_period()->Bool {
    let opts=a.Options{..a.options(),precision:"float64",extent:Some(g.pair(5f64,1f64)),
        tiling:g.Border{u:Some("wrap"),v:Some("clamp")},seed:Some(7f64)};
    let base=a.Options{..opts,offset:Some([ -2.25f64,0.625f64])};
    let along=a.Options{..opts,offset:Some([2.75f64,0.625f64])};
    let across=a.Options{..opts,offset:Some([ -2.25f64,5.625f64])};
    let origin=first(out(a.noise("perlin",1,1,base,0f64,0f64)));
    let repeat=first(out(a.noise("perlin",1,1,along,0f64,0f64)));
    let shifted=first(out(a.noise("perlin",1,1,across,0f64,0f64)));
    return near(origin,repeat) && origin!=shifted && is_finite(shifted);
}
fn test_original_repeat_and_mirror_at_3d_slice_offsets()->Bool {
    let o=a.Options{..a.options(),dimension:3,seed:Some(23f64),extent:Some(g.pair(8f64,4f64)),
        offset:Some([ -0.5f64,1f64,2.25f64]),precision:"float64"};
    let offset=a.Options{..o,tileOffset:g.pair(0.25f64,-0.5f64)};
    let manual=a.Options{..o,offset:Some([1.5f64,3f64,2.25f64])};
    let loop=a.Options{..o,tileOffset:g.pair(3.25f64,0.5f64)};
    let mirror=a.Options{..o,tileOffset:g.pair(0f64,-0.5f64),tiling:g.Border{u:None,v:Some("mirror")}};
    let shifted=out(a.noise("perlin",32,24,offset,0f64,0f64));
    let repeated=pixels(a.noise("perlin",32,24,loop,0f64,0f64));
    let direct=pixels(a.noise("perlin",32,24,manual,0f64,0f64));
    let open=out(a.noise("perlin",32,24,mirror,0f64,0f64));
    return shifted.info.offset==[1.5f64,3f64,2.25f64] && shifted.value.raster.data==direct &&
        shifted.value.raster.data==repeated && open.info.offset==[ -0.5f64,-1f64,2.25f64] &&
        open.value.raster.data!=shifted.value.raster.data;
}
fn test_original_non_square_expansion_matches_explicit_simplex_extent()->Bool {
    let o=a.Options{..a.options(),extent:xy(4f64),precision:"float64",seed:Some(27f64),scale:1.25f64,nonSquareExpansion:true};
    let direct=a.Options{..o,extent:Some(g.pair(10f64,5f64)),scale:1f64,nonSquareExpansion:false};
    let expanded=out(a.noise("simplex",48,24,o,0f64,0f64));
    let exact=out(a.noise("simplex",48,24,direct,0f64,0f64));
    let vertical=out(a.noise("simplex",24,48,o,0f64,0f64));
    let discrete=out(a.noise("white",48,24,a.Options{..a.options(),nonSquareExpansion:true},0f64,0f64));
    return expanded.info.extent==g.pair(10f64,5f64) && expanded.value.raster.data==exact.value.raster.data &&
        vertical.info.extent==g.pair(5f64,10f64) && discrete.info.extent==g.pair(48f64,24f64) &&
        expanded.info.baseExtent==g.pair(4f64,4f64) && expanded.info.tiling=="circular-embedding";
}
fn test_original_wrapped_lattice_and_rank_steps_preserve_open_span()->Bool {
    let perlin=a.Options{..a.options(),extent:xy(4f64),scale:1.15f64,nonSquareExpansion:true,
        tiling:g.Border{u:Some("wrap"),v:Some("clamp")}};
    let scaled=out(a.noise("perlin",32,20,perlin,0f64,0f64));
    let ranks=a.Options{..a.options(),rankSize:Some(a.size(8,5)),scale:0.55f64};
    let blue=out(a.noise("blue",32,20,ranks,0f64,0f64));
    let simplex=out(a.noise("simplex",32,20,a.Options{..a.options(),extent:xy(4f64),scale:1.15f64},0f64,0f64));
    return scaled.info.periods==[Some(7f64),None] && near(scaled.info.requestedExtent.x,7.36f64) &&
        near(scaled.info.extent.y,4.6f64) && blue.info.extent==g.pair(16f64,10f64) &&
        blue.info.periods==[Some(16f64),Some(10f64)] && simplex.info.extent==g.pair(4.6f64,4.6f64) &&
        failed(a.noise("perlin",32,20,a.Options{..a.options(),extent:xy(4.6f64)},0f64,0f64));
}
fn band(o:a.Options,low:u32,high:u32)->a.Options {return a.Options{..o,octaveRange:Some(a.range(low,high))};}
fn relative(name:String,o:a.Options,x:f64,y:f64)->Bool {
    let low=point(name,x,y,band(o,1,1));
    let high=point(name,x,y,band(o,2,2));
    let stack=band(o,1,2);
    let mix=point(name,x,y,a.Options{..stack,gain:Some(0.25f64)});
    let zero=point(name,x,y,a.Options{..stack,gain:Some(0f64)});
    let count=point(name,x,y,a.Options{..o,octaves:Some(4)});
    return near(mix,(low+0.25f64*high)/1.25f64) && zero==low && count==point(name,x,y,band(o,0,3));
}
fn test_original_octave_range_preserves_frequency_and_relative_gain()->Bool {
    let o=a.Options{..raw(a.options()),seed:Some(56f64),lacunarity:Some(2.45f64),tiling:g.border("clamp")};
    let stack=band(o,1,2);
    let mixed=out(a.noise("fractal",1,1,a.Options{..stack,gain:Some(0.25f64)},0f64,0f64));
    var good:Bool=true;
    for name in ["fractal","ridged"] {
        if !relative(name,o,0.12f64,0.62f64) || !relative(name,o,1.4f64,2.9f64) || !relative(name,o,-4.31f64,0.7f64) {good=false;}
    }
    return mixed.info.octaves==Some(2) && mixed.info.octaveRange==Some(a.range(1,2)) && good;
}
fn test_original_cell_disorder_preserves_zero_jitter_and_site_ids()->Bool {
    let o=a.Options{..a.options(),extent:xy(4f64),precision:"float64",seed:Some(19f64),disorder:Some(0f64)};
    let next=a.Options{..o,disorder:Some(0.47f64)};
    let initial=pixels(a.noise("voronoi",16,16,o,0f64,0f64));
    let moved=pixels(a.noise("voronoi",16,16,next,0f64,0f64));
    let centered=pixels(a.noise("cellular",16,16,a.Options{..o,jitter:Some(0f64)},0f64,0f64));
    let fixed=pixels(a.noise("cellular",16,16,a.Options{..next,jitter:Some(0f64)},0f64,0f64));
    let lost=initial.filter(fn(v)=>length(moved.filter(fn(x)=>x==v))==0);
    let added=moved.filter(fn(v)=>length(initial.filter(fn(x)=>x==v))==0);
    return centered==fixed && length(centered)==256 && initial!=moved && length(lost)==0 && length(added)==0;
}
fn test_original_graph_seed_replay_and_unorm16_override()->Bool {
    let o=a.options();
    let pinned=a.Options{..o,seed:Some(501f64),precision:"unorm16"};
    let base=out(a.runNoise("perlin",16,12,o,2f64,0f64));
    let replay=out(a.runNoise("perlin",16,12,o,2f64,0f64));
    let other=out(a.runNoise("perlin",16,12,o,3f64,0f64));
    let locked=out(a.runNoise("perlin",16,12,pinned,2f64,0f64));
    let still=out(a.runNoise("perlin",16,12,pinned,3f64,0f64));
    return locked.value.descriptor.materialSeed==Some(501f64) && locked.value.raster.storage=="unorm16" &&
        locked.value.raster.data==still.value.raster.data && base.info.seed!=other.info.seed &&
        base.value.raster.data==replay.value.raster.data && base.value.raster.data!=other.value.raster.data;
}
fn test_original_graph_clock_rewind_and_looped_disorder()->Bool {
    let o=a.Options{..a.options(),seed:Some(83f64),disorder:Some(0.25f64),animationSpeed:Some(0.5f64)};
    let initial=out(a.runNoise("ridged",16,12,o,0f64,0f64));
    let next=out(a.runNoise("ridged",16,12,o,0f64,0.25f64));
    let loop=out(a.runNoise("ridged",16,12,o,0f64,2f64));
    let rewind=out(a.runNoise("ridged",16,12,o,0f64,0f64));
    let reverse=a.Options{..o,animationSpeed:Some(-0.5f64)};
    let back=out(a.runNoise("ridged",16,12,reverse,0f64,-0.25f64));
    return next.info.phase==Some(0.375f64) && next.info.loopSeconds==Some(2f64) &&
        initial.value.raster.data!=next.value.raster.data && initial.value==loop.value &&
        initial==rewind && next.value==back.value;
}
fn seam(name:String,o:a.Options,x:f64)->a.Output {
    // Move a single pixel center to the field coordinates in the seam probe.
    let extent=o.extent.fold(fn(v)=>v,fn(u)=>g.pair(5f64,7f64));
    let xy=[x-extent.x/2f64,1.43f64-extent.y/2f64];
    let offset=if o.dimension==4 {xy.concat([0.82f64,1.2f64])} else {xy};
    let opts=a.Options{..o,extent:Some(extent),offset:Some(offset),precision:"float64"};
    return out(a.noise(name,1,1,opts,23f64,0f64));
}
fn continuous(name:String,o:a.Options,tiling:String)->Bool {
    let left=seam(name,o,0f64);
    let period=left.info.extent.x;
    let right=seam(name,o,period);
    let before=seam(name,o,period-1e-5f64);
    let after=seam(name,o,1e-5f64);
    let slope=(first(after)-first(left))/1e-5f64;
    let other=(first(right)-first(before))/1e-5f64;
    return left.info.tiling==tiling && near(first(left),first(right)) && f.close(slope,other,0.001f64);
}
fn test_original_smooth_lattice_circular_and_blended_seam_derivatives()->Bool {
    let ordinary=a.options();
    let planar=a.Options{..ordinary,extent:Some(g.pair(5.25f64,7f64))};
    let volume=a.Options{..ordinary,dimension:4,slicePeriods:Some([None,Some(3f64)])};
    let image=out(a.noise("simplex",1,1,planar,23f64,0f64));
    return image.info.tiling=="circular-embedding" && continuous("perlin",ordinary,"gradient-lattice") &&
        continuous("simplex",planar,"circular-embedding") && continuous("simplex",volume,"smooth-periodic-blend") &&
        continuous("anisotropic",ordinary,"smooth-periodic-blend") && continuous("directional",ordinary,"smooth-periodic-blend");
}
fn test_original_forward_and_reverse_disorder_on_all_animated_families()->Bool {
    let o=a.Options{..a.options(),extent:Some(g.pair(7f64,5f64)),offset:Some([ -3.17f64,-0.74f64]),
        animationSpeed:Some(0.25f64),precision:"float64",seed:Some(57f64)};
    let reverse=a.Options{..o,animationSpeed:Some(-0.25f64)};
    let fixed=a.Options{..o,animationSpeed:None,disorder:Some(0.28125f64)};
    let start=out(a.noise("perlin",1,1,o,0f64,1.125f64));
    var good:Bool=true;
    for name in ["perlin","simplex","worley","voronoi","cellular","fractal","ridged","anisotropic","directional"] {
        let next=out(a.noise(name,1,1,o,0f64,1.125f64));
        let loop=out(a.noise(name,1,1,o,0f64,5.125f64));
        let back=out(a.noise(name,1,1,reverse,0f64,-1.125f64));
        let held=out(a.noise(name,1,1,fixed,0f64,20f64));
        if next.value!=loop.value || next.value!=back.value || next.value!=held.value || next.info.phase!=Some(0.28125f64) {
            good=false;
        }
    }
    return start.info.loopSeconds==Some(4f64) && good;
}
fn test_original_noise_rejects_budgets_and_native_integer_samples()->Bool {
    let o=a.options();
    let volume=a.Options{..o,dimension:3};
    let moving=a.Options{..volume,animationSpeed:Some(0.5f64)};
    let integer=a.Options{..o,output:"native",precision:"unorm8"};
    return a.noise("voronoi",4096,4096,o,0f64,0f64)==Err("Noise image extent exceeds its four-million-texel budget") &&
        a.noise("voronoi",1024,1024,volume,0f64,0f64)==Err("Noise image exceeds its family work budget") &&
        a.noise("cellular",420,420,moving,0f64,0f64)==Err("Noise image exceeds its family work budget") &&
        a.noise("cellular",420,420,moving,0f64,0.5f64)==Err("Noise image exceeds its family work budget") &&
        failed(a.noise("gaussian",8,8,integer,0f64,0f64)) && failed(a.noise("blue",4,4,volume,0f64,0f64)) &&
        failed(a.noise("white",1,1,o,9007199254740992f64,0f64));
}
fn test_original_noise_rejects_inapplicable_controls_and_ambiguous_octaves()->Bool {
    let o=a.options();
    let invalid=a.Options{..o,scale:0f64};
    let ambiguous=a.Options{..o,octaves:Some(3),octaveRange:Some(a.range(1,3))};
    return a.noise("perlin",12,12,invalid,0f64,0f64)==Err("Invalid noise scale, tile offset or non-square expansion") &&
        a.noise("fractal",1,1,ambiguous,0f64,0f64)==Err("Choose octaveRange or octaves for a noise stack") &&
        failed(a.noise("blue",1,1,a.Options{..o,animationSpeed:Some(0.5f64)},0f64,0f64)) &&
        failed(a.noise("gaussian",1,1,a.Options{..o,disorder:Some(0.25f64)},0f64,0f64)) &&
        failed(a.noise("perlin",1,1,a.Options{..o,jitter:Some(0.5f64)},0f64,0f64)) &&
        failed(a.noise("fractal",1,1,band(o,4,2),0f64,0f64)) &&
        failed(a.noise("perlin",1,1,a.Options{..o,animationSpeed:Some(1e-320f64)},0f64,0f64));
}
fn test_invalid_noise_rank_periods_coordinates_and_lattice_range()->Bool {
    let o=a.options();
    let ranks=a.Options{..o,rankSize:Some(a.size(8,8)),extent:Some(g.pair(12f64,8f64))};
    let far=a.Options{..o,extent:xy(1e6f64),tiling:g.border("clamp"),tileOffset:g.pair(64f64,0f64)};
    let stack=a.Options{..o,extent:xy(1e6f64),octaveRange:Some(a.range(7,7)),lacunarity:Some(4f64)};
    return a.noise("blue",1,1,ranks,0f64,0f64)==Err("Blue noise periods must be multiples of its 4–96 texel rank tile") &&
        a.noise("simplex",1,1,far,0f64,0f64)==Err("Noise tile offset exceeds its coordinate budget") &&
        failed(a.noise("ridged",1,1,stack,0f64,0f64)) &&
        failed(a.noise("fractal",1,1,a.Options{..o,lacunarity:Some(1.23f64)},0f64,0f64)) &&
        failed(a.noise("perlin",1,1,a.Options{..o,dimension:3,offset:Some([1f64,2f64])},0f64,0f64)) &&
        failed(a.noise("gaussian",1,1,a.Options{..o,deviation:Some(0f64)},0f64,0f64)) &&
        failed(a.noise("white",1,1,a.Options{..o,pixelPitchMm:xy(0f64)},0f64,0f64));
}
