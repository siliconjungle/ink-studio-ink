module Studio.GraphImageChannelTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_ports.ink" as p;
import "../src/graph_images_channels.ink" as c;
import "../src/graph_images_color.ink" as color;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn grid(data:List<f64>,s:g.Settings,channels:u32)->g.Image {
    let raw=g.Raster{..g.raster(2,1,channels,data),pivot:Some(g.pair(1f64,0.5f64))};
    return f.image(g.declare(raw,s));
}
fn planes(result:Result<List<c.Named>,String>)->List<c.Named> {return result.fold(fn(items)=>items,fn(e)=>[]);}
fn at(items:List<c.Named>,index:u32)->g.Image {return items.at_or(index,c.named("",f.empty())).value;}
fn plan(result:Result<p.Plan,String>)->p.Plan {
    return result.fold(fn(v)=>v,fn(e)=>p.Plan{operation:"",inputs:[],outputs:[]});
}
fn rgb()->g.Image {
    return grid([29f64,90f64,111f64,62f64,193f64,205f64],g.Settings{..g.settings("color"),precision:Some("unorm8")},3);
}
fn u16()->g.Image {return grid([30001f64,30002f64],g.Settings{..g.settings("data"),precision:Some("unorm16")},1);}
fn hdr()->g.Image {return grid([-3.5f64,2.25f64],g.Settings{..g.settings("data"),precision:Some("float32")},1);}
fn test_original_split_native_samples_and_pack_round_trip()->Bool {
    let s=g.Settings{..g.settings("color"),precision:Some("unorm16"),alpha:Some("premultiplied"),
        colorSpace:Some("srgb-linear"),tiling:g.edges("wrap","clamp"),pixelPitchMm:Some(g.pair(0.5f64,0.75f64)),materialSeed:Some(31f64)};
    let source=grid([12001f64,12002f64,12003f64,32001f64,0f64,0f64,0f64,0f64],s,4);
    let channels=[c.select("red","r"),c.index("green",1),c.select("blue","b"),c.select("coverage","alpha")];
    let split=planes(c.split(source,channels));
    let red=at(split,0);
    let coverage=at(split,3);
    let target=c.Target{..c.target("color"),colorSpace:s.colorSpace,alpha:s.alpha};
    let packed=f.image(c.pack(split,split.map(fn(entry)=>c.route(entry.name,"r")),target));
    return packed==source && red.raster.data==[12001f64,0f64] && at(split,1).raster.data==[12002f64,0f64] &&
        at(split,2).raster.data==[12003f64,0f64] && coverage.raster.data==[32001f64,0f64] &&
        coverage.descriptor.intent=="mask" && red.descriptor.materialSeed==Some(31f64) &&
        red.descriptor.pixelPitchMm==s.pixelPitchMm && red.raster.pivot==Some(g.pair(1f64,0.5f64));
}
fn test_split_distinguishes_named_fourth_lane_from_coverage()->Bool {
    let data=grid([1f64,2f64,3f64,4f64,5f64,6f64,7f64,8f64],g.settings("data"),4);
    let a=at(planes(c.split(data,[c.select("a","a")])),0);
    let h=grid([-2.75f64,5.5f64],g.Settings{..g.settings("height"),units:Some("art-px"),precision:Some("float32")},1);
    let normal=f.normals([-0.25f64,0.5f64,1f64,0.25f64,-0.5f64,0f64],3,g.Settings{..g.settings("normal"),normalOrientation:Some("directx")});
    let x=at(planes(c.split(normal,[c.select("x","x")])),0);
    return a.raster.data==[4f64,8f64] && a.descriptor.intent=="data" &&
        c.split(data,[c.select("coverage","alpha")])==Err("Image layout rgba has no channel alpha") &&
        at(planes(c.split(h,[c.index("h",0)])),0)==h && x.raster.data==[-0.25f64,0.25f64] &&
        x.descriptor.normalOrientation==None && x.descriptor.normalSpace==None;
}
fn test_original_shuffle_constants_and_numeric_selectors()->Bool {
    let routes:List<c.Shuffle>=[c.lane("b"),c.Shuffle.Lane(c.Selector.Index(0)),c.Shuffle.Constant(1f64),c.lane("b")];
    let reordered=f.image(c.shuffle(rgb(),routes,c.target("data")));
    return reordered.raster.data==[111f64,29f64,255f64,111f64,205f64,62f64,255f64,205f64] &&
        reordered.descriptor.layout=="rgba" && reordered.descriptor.alpha=="none" &&
        c.shuffle(rgb(),[c.lane("a")],c.target("data"))==Err("Image layout rgb has no channel a") &&
        f.failed(c.shuffle(rgb(),[c.Shuffle.Constant(1.25f64)],c.target("data")));
}
fn test_original_pack_promotes_integer_width_and_mixed_precision()->Bool {
    let data=c.target("data");
    let inputs=[c.named("rgb",rgb()),c.named("u16",u16()),c.named("hdr",hdr())];
    let integer=f.image(c.pack(inputs,[c.route("u16","r"),c.route("rgb","g"),c.Route.Constant(0.5f64)],data));
    let mixed=f.image(c.pack(inputs,[c.route("hdr","r"),c.route("rgb","g"),c.Route.Constant(-0.125f64)],data));
    let constants=f.image(c.pack([c.named("hdr",hdr())],[c.Route.Constant(-3f64),c.Route.Constant(5f64)],data));
    return integer.descriptor.precision=="unorm16" && integer.raster.data==[30001f64,23130f64,32768f64,30002f64,49601f64,32768f64] &&
        mixed.descriptor.precision=="float64" && mixed.raster.data==[-3.5f64,90f64/255f64,-0.125f64,2.25f64,193f64/255f64,-0.125f64] &&
        constants.raster.data==[-3f64,5f64,-3f64,5f64] && constants.descriptor.precision=="float32";
}
fn test_packing_checks_only_routed_images_and_requires_alignment()->Bool {
    let inputs=[c.named("unused",f.empty()),c.named("rgb",rgb()),c.named("moved",f.gray([0f64,1f64]))];
    let ok=f.image(c.pack(inputs,[c.route("rgb","g")],c.target("data")));
    let moved=c.pack(inputs,[c.route("rgb","r"),c.route("moved","r")],c.target("data"));
    return ok.raster.data==[90f64,193f64] && moved==Err("Image packing sources must match extent, pivot, pitch, tiling and sampling") &&
        c.pack(inputs,[c.route("absent","r")],c.target("data"))==Err("Unknown image packing source absent") &&
        f.failed(c.pack(inputs,[c.Route.Constant(1f64)],c.target("data"))) &&
        f.failed(c.pack(inputs,[c.Route.Constant(m.nan())],c.target("data")));
}
fn test_pack_requires_units_and_valid_association()->Bool {
    let h=grid([0.25f64,0.5f64],g.Settings{..g.settings("height"),units:Some("mm")},1);
    let inputs=[c.named("h",h),c.named("d",u16())];
    let routes=[c.route("h","r"),c.route("d","r")];
    let t=c.Target{..c.target("data"),units:Some("mix")};
    let alpha=c.Target{..c.target("color"),alpha:Some("premultiplied")};
    let invalid:List<c.Route>=[c.Route.Constant(0.8f64),c.Route.Constant(0f64),c.Route.Constant(0f64),c.Route.Constant(0.5f64)];
    return f.failed(c.pack(inputs,routes,c.target("data"))) && f.image(c.pack(inputs,routes,t)).descriptor.units=="mix" &&
        c.pack([c.named("d",u16())],invalid,alpha)==Err("Packed channels do not match the output alpha encoding");
}
fn test_original_signed_hdr_shuffle_rejects_retagging()->Bool {
    let tagged=g.Settings{..g.settings("color"),colorSpace:Some("srgb-linear")};
    let source=grid([4f64,-0.25f64,0.5f64,0.5f64,0.25f64,0.5f64,1f64,0f64],tagged,4);
    let dest=color.Target{..color.target("color"),alpha:Some("premultiplied")};
    let premult=f.image(color.convert(source,dest,color.strict()));
    let split=planes(c.split(premult,[c.select("rawRed","r"),c.select("a","alpha")]));
    let straight=f.image(color.convert(premult,color.Target{..dest,alpha:Some("straight")},color.strict()));
    let t=c.Target{..c.target("color"),colorSpace:tagged.colorSpace};
    let routes=[c.lane("b"),c.lane("r"),c.lane("g"),c.lane("alpha")];
    let shuffled=f.image(c.shuffle(straight,routes,t));
    return shuffled.raster.data==[0.5f64,4f64,-0.25f64,0.5f64,0f64,0f64,0f64,0f64] &&
        at(split,0).raster.data==[2f64,0f64] && at(split,1).raster.data==[0.5f64,0f64] &&
        f.failed(c.shuffle(premult,routes,t)) && f.failed(c.shuffle(straight,routes,c.target("color")));
}
fn test_original_channel_math_fractional_codes_and_broadcast()->Bool {
    let source=u16();
    let increment=0.25f64/65535f64;
    let sum=f.image(c.channelMath(source,c.Operand.Scalar(increment),"add",c.mathOptions()));
    let signed=f.image(c.channelMath(sum,c.Operand.Scalar(0.5f64),"subtract",c.mathOptions()));
    let options=c.MathOptions{..c.mathOptions(),precision:"unorm16"};
    let quantized=f.image(c.channelMath(source,c.Operand.Scalar(increment),"add",options));
    let mixed=f.image(c.pack([c.named("source",source)],[c.Route.Input(c.index("source",0)),c.Route.Constant(1f64)],c.target("data")));
    let product=f.image(c.channelMath(mixed,c.Operand.Image(source),"multiply",c.mathOptions()));
    let a=30001f64/65535f64;
    let b=30002f64/65535f64;
    return quantized.raster.data==[30001f64,30002f64] && sum.descriptor.precision=="float64" &&
        sum.raster.data==[a+increment,b+increment] && signed.raster.data.at_or(1,1f64)<0f64 &&
        product.raster.data==[a*a,a,b*b,b];
}
fn test_channel_math_errors_and_clamping_are_distinct()->Bool {
    let source=u16();
    let options=c.MathOptions{precision:"unorm16",outOfRange:"error"};
    let clamp=c.MathOptions{..options,outOfRange:"clamp"};
    let clipped=f.value(c.runChannelMath(source,c.Operand.Scalar(5f64),"add",clamp));
    let mask=f.mask([0.2f64,0.8f64]);
    let invalid=c.channelMath(source,c.Operand.Scalar(0f64),"divide",c.mathOptions());
    return invalid==Err("Image channel math returned a nonfinite sample at index 0") &&
        clipped.raster.data==[65535f64,65535f64] && f.failed(c.channelMath(source,c.Operand.Scalar(5f64),"add",options)) &&
        f.failed(c.channelMath(mask,c.Operand.Scalar(1f64),"add",c.mathOptions())) &&
        f.failed(c.channelMath(rgb(),c.Operand.Scalar(1f64),"multiply",c.mathOptions())) &&
        f.failed(c.channelMath(source,c.Operand.Image(mask),"multiply",c.mathOptions()));
}
fn test_named_math_operators_and_invalid_index()->Bool {
    let source=f.gray([1f64,2f64,3f64]);
    let names=["add","subtract","multiply","divide","min","max","difference","power","greater","less","equal"];
    let expected=[5f64,1f64,6f64,1.5f64,2f64,3f64,1f64,9f64,1f64,0f64,0f64];
    var values:Buffer<f64>=Buffer.empty();
    for name in names {
        let result=f.image(c.channelMath(source,c.Operand.Scalar(2f64),name,c.mathOptions()));
        values=values.push(result.raster.data.at_or(2,-1f64));
    }
    let error=c.channelMath(source,c.Operand.Image(f.gray([1f64,1f64,0f64])),"divide",c.mathOptions());
    return values.freeze()==expected && error==Err("Image channel math returned a nonfinite sample at index 2") &&
        f.failed(c.channelMath(source,c.Operand.Scalar(1f64),"unknown",c.mathOptions()));
}
fn defaultNode()->p.Node {return p.Node{inputs:p.Binding.Missing,params:p.Binding.Missing};}
fn test_original_stock_channel_node_pipeline()->Bool {
    let s=g.Settings{..g.settings("color"),layout:Some("rgba"),precision:Some("unorm16")};
    let fill=f.image(g.uniform([1f64,0.5f64,0.25f64,0.75f64],2,1,s));
    let selectors=[c.select("red","r"),c.select("alpha","alpha")];
    let splitPlan=plan(c.specializeSplit(c.Channels.Missing,c.Channels.Wrapped(selectors)));
    let separate=planes(c.runSplit(splitPlan,fill,selectors));
    let arithmetic=f.value(c.runChannelMath(at(separate,1),c.Operand.Scalar(0.25f64/65535f64),"subtract",c.mathOptions()));
    let shufflePlan=plan(c.specializeShuffle(defaultNode()));
    let original=f.value(c.runShuffle(shufflePlan,fill,[c.lane("r"),c.lane("b"),c.lane("g"),c.lane("alpha")],None));
    let packPlan=plan(c.specializePack(defaultNode()));
    let routes:List<c.Route>=[c.Route.Input(c.index("alpha",0)),c.Route.Constant(0.5f64),c.Route.Input(c.index("color",2)),c.Route.Input(c.index("color",3))];
    let sources=[c.named("alpha",arithmetic),c.named("color",original)];
    let result=f.value(c.runPack(packPlan,sources,routes,None));
    let expected=[49151f64/65535f64-0.25f64/65535f64,0.5f64,32768f64/65535f64,49151f64/65535f64];
    return result.raster.data==expected.concat(expected) && result.descriptor.precision=="float64" &&
        splitPlan.outputs==[p.port("red","typedImage"),p.port("alpha","typedImage")] && g.valid(result,None);
}
fn test_router_literal_validation_precedes_runtime_lane_lookup()->Bool {
    let names=[c.select("depth","z")];
    let compiled=plan(c.specializeSplit(c.Channels.Literal(names),c.Channels.Missing));
    let invalid=c.specializeSplit(c.Channels.Literal([c.index("a",4)]),c.Channels.Missing);
    let dynamic=p.Node{..defaultNode(),inputs:p.Binding.Link("descriptor")};
    let typed=plan(c.specializePack(p.node(g.settings("normal"))));
    let shuffle=plan(c.specializeShuffle(defaultNode()));
    return invalid==Err("image.split needs literal channel selectors keyed by output name") &&
        c.runSplit(compiled,rgb(),names)==Err("Image layout rgb has no channel z") &&
        c.specializePack(dynamic)==Err("image.pack needs a literal descriptor with an image intent") &&
        c.specializeShuffle(dynamic)==Err("image.shuffle needs a literal descriptor with an image intent") &&
        typed.outputs==[p.port("value","normalImage")] && shuffle.inputs.take(1)==[p.port("source","typedImage")];
}
fn test_reject_duplicate_or_empty_output_sets_and_too_many_sources()->Bool {
    let source=rgb();
    let duplicate=[c.select("a","r"),c.index("a",1)];
    let many=buffer_fill(33,c.named("source",source)).freeze();
    return c.split(source,duplicate)==Err("Image split needs one to four named output selectors") &&
        c.split(source,[])==Err("Image split needs one to four named output selectors") &&
        f.failed(c.pack(many,[c.route("source","r")],c.target("data"))) &&
        f.failed(c.shuffle(source,[],c.target("data"))) &&
        f.failed(c.shuffle(source,[c.Shuffle.Constant(m.infinity())],c.target("data")));
}
