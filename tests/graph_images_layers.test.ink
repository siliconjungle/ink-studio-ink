module Studio.GraphImageLayerTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_layers.ink" as a;
import "../src/graph_images_maps.ink" as maps;
import "../src/graph_images_normals.ink" as n;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;
import "std:json" as j;

fn get(patch:Result<a.Patch,String>)->a.Patch {
    return patch.fold(fn(v)=>v,fn(e)=>a.Patch{maps:[],metadata:[]});
}
fn failed(value:Result<a.Patch,String>)->Bool {return value.fold(fn(v)=>false,fn(e)=>true);}
fn image(patch:a.Patch,name:String)->g.Image {
    let found=patch.maps.filter(fn(v)=>v.name==name);
    return found.at_or(0,a.Output{name:"",raster:f.empty()}).raster;
}
fn samples(patch:a.Patch,name:String)->List<f64> {return image(patch,name).raster.data;}
fn scalar(name:String,x:List<f64>)->a.Channel {return a.channel(name,f.gray(x));}
fn height(x:List<f64>)->a.Channel {return a.channel("height",f.height(x,"mm"));}
fn flow(x:f64,y:f64)->a.Channel {return a.channel("flow",f.lift([x,y],2,g.settings("data")));}
fn uv(index:String)->j.Member {return j.Member{key:"texCoord",value:j.number(index)};}
fn label(s:String)->j.Member {return j.Member{key:"label",value:j.text(s)};}
fn finish()->a.Channel {
    let grid=g.Raster{..g.raster(4,1,1,[0.25f64,0.25f64,0.25f64,0.25f64]),pivot:Some(g.pair(2f64,0f64))};
    let source=f.image(g.declare(grid,g.Settings{..g.settings("data"),pixelPitchMm:Some(g.pair(0.3f64,0.8f64))}));
    return a.Channel{name:"roughness",raster:source,metadata:[label("Foundry finish"),uv("0")]};
}
fn test_original_height_dominance_and_per_map_resolution()->Bool {
    let base=[height([0.8f64,0.1f64]),finish(),scalar("ao",[0.5f64,0.5f64]),scalar("opacity",[1f64,1f64]),flow(-0.5f64,0.5f64)];
    let lip=a.Channel{name:"mask.edge",raster:f.mask([1f64,1f64]),metadata:[label("Lip")]};
    let front=[height([0.6f64,0.6f64]),scalar("roughness",[0.75f64,0.75f64]),scalar("ao",[0.6f64,0.6f64]),lip];
    let rules=[a.rule("ao","multiply",1f64),a.rule("roughness","copy",0.5f64)];
    let gate=a.Height{..a.height(),offset:0.1f64};
    let o=a.Options{..a.options(),opacity:0.5f64,height:Some(gate),channels:rules};
    let result=get(a.layerMaterials(base,front,o,Some(f.mask([0.4f64,0.8f64]))));
    let rough=image(result,"roughness");
    let expected=a.Details{name:"mask.edge",metadata:[label("Lip")]};
    return f.near(samples(result,"height"),[0.8f64,0.34f64],1e-7f64) &&
        f.near(samples(result,"roughness"),[0.25f64,0.25f64,0.35f64,0.35f64],1e-7f64) &&
        f.near(samples(result,"ao"),[0.5f64,0.42f64],1e-7f64) &&
        f.near(samples(result,"mask.edge"),[0f64,0.4f64],1e-7f64) && result.metadata==[expected] &&
        result.maps.map(fn(c)=>c.name)==["height","roughness","ao","mask.edge"] &&
        rough.raster.pivot==Some(g.pair(2f64,0f64)) && rough.descriptor.pixelPitchMm==Some(g.pair(0.3f64,0.8f64));
}
fn test_original_soft_height_gate_and_cross_unit_rejection()->Bool {
    let gate=a.Height{..a.height(),softness:0.2f64};
    let o=a.Options{..a.options(),height:Some(gate)};
    let soft=get(a.layerMaterials([height([0.5f64])],[height([0.6f64])],o,None));
    let meters=a.channel("height",f.height([0.2f64],"m"));
    let invalid=a.layerMaterials([height([0.1f64])],[meters],a.Options{..o,height:Some(a.height())},None);
    return f.near(samples(soft,"height"),[0.584375f64],1e-7f64) && invalid==Err("Material heights must use matching units");
}
fn offset(x:f64,border:String,filter:String)->a.Options {
    let o=a.options();
    let t=maps.Affine{..o.transform,offset:g.pair(x,0f64)};
    return a.Options{..o,transform:t,sampling:a.Sampling{filter:Some(filter),border:g.border(border)}};
}
fn test_original_layer_and_base_masks_at_transparent_borders()->Bool {
    let base=[scalar("roughness",[0f64,0f64,0f64,0f64])];
    let front=[scalar("roughness",[1f64,0.2f64,0.3f64,0.4f64])];
    let mask=f.mask([1f64,0f64,0f64,0f64]);
    let transform=offset(0.25f64,"transparent","nearest");
    let layer=get(a.layerMaterials(base,front,transform,Some(mask)));
    let stationary=get(a.layerMaterials(base,front,a.Options{..transform,maskSpace:"base"},Some(mask)));
    let fine=offset(0.125f64,"transparent","linear");
    let edged=get(a.layerMaterials(base,front,fine,Some(f.mask([1f64,1f64,1f64,1f64]))));
    let wrapped=get(a.layerMaterials(base,front,offset(0.25f64,"wrap","nearest"),None));
    return f.near(samples(edged,"roughness"),[0.5f64,0.6f64,0.25f64,0.35f64],1e-7f64) &&
        samples(layer,"roughness")==[0f64,1f64,0f64,0f64] && samples(stationary,"roughness")==[0f64,0f64,0f64,0f64] &&
        samples(wrapped,"roughness")==[0.4f64,1f64,0.2f64,0.3f64];
}
fn rotation(deg:f64)->a.Options {
    return a.Options{..a.options(),transform:maps.Affine{..a.options().transform,rotation:deg}};
}
fn normal(values:List<f64>,s:g.Settings)->a.Channel {return a.channel("normal",f.normals(values,length(values),s));}
fn test_original_flow_and_tangent_normals_transform_in_opposite_directions()->Bool {
    let s=g.settings("normal");
    let flat=normal([0f64,0f64,1f64],s);
    let raised=normal([0.6f64,0f64,0.8f64],s);
    let world=normal([0.6f64,0f64,0.8f64],g.Settings{..s,normalSpace:Some("world")});
    let move=flow(0.4f64,0f64);
    let turned=get(a.layerMaterials([flat,move],[raised,move],rotation(90f64),None));
    let mirrored=get(a.layerMaterials([flat,move],[raised,move],offset(1f64,"mirror","nearest"),None));
    let global=get(a.layerMaterials([world],[world],rotation(90f64),None));
    let wrong=a.layerMaterials([flat,move],[world],a.options(),None);
    return f.near(samples(turned,"normal"),[0f64,-0.6f64,0.8f64],1e-7f64) &&
        f.near(samples(turned,"flow"),[0f64,0.4f64],1e-7f64) &&
        f.near(samples(mirrored,"normal"),[-0.6f64,0f64,0.8f64],1e-7f64) &&
        f.near(samples(mirrored,"flow"),[-0.4f64,0f64],1e-7f64) &&
        f.near(samples(global,"normal"),[0.6f64,0f64,0.8f64],1e-7f64) &&
        wrong==Err("Material layer normal needs matching units or normal space");
}
fn test_original_directx_detail_uses_shared_normal_combination()->Bool {
    let raised=normal([0.6f64,0f64,0.8f64],g.settings("normal"));
    let tilted=normal([0f64,0.6f64,0.8f64],g.Settings{..g.settings("normal"),normalOrientation:Some("directx")});
    var good:Bool=true;
    for method in ["rnm","whiteout","lerp"] {
        let o=a.Options{..a.options(),channels:[a.rule("normal",method,0.7f64)]};
        let result=get(a.layerMaterials([raised],[tilted],o,None));
        let expected=f.image(n.normalCombine(raised.raster,tilted.raster,n.Combine{method:method,amount:0.7f64,precision:None},None));
        good=good && length(result.maps)==1 && f.near(samples(result,"normal"),expected.raster.data,1e-7f64);
    }
    return good;
}
fn pigment(name:String,values:List<f64>,space:String,alpha:String)->a.Channel {
    let settings=g.Settings{..g.settings("color"),colorSpace:Some(space),alpha:Some(alpha)};
    return a.channel(name,f.image(g.declare(g.raster(1,1,length(values),values),settings)));
}
fn test_original_linear_light_compositing_preserves_hdr_and_premultiplication()->Bool {
    let black=pigment("baseColor",[0f64,0f64,0f64],"srgb","none");
    let emission=pigment("emission",[4f64,2f64,1f64],"srgb-linear","none");
    let paint=pigment("baseColor",[0.5f64,0.5f64,0.5f64,0.5f64],"srgb","premultiplied");
    let glow=pigment("emission",[2f64,4f64,3f64],"srgb-linear","none");
    let merged=get(a.layerMaterials([black,emission],[paint,glow],a.options(),None));
    let target=pigment("baseColor",[0f64,0f64,0f64,0.25f64],"srgb-linear","premultiplied");
    let result=get(a.layerMaterials([target],[paint,glow],a.options(),None));
    return f.near(samples(merged,"baseColor"),[0.735356983f64,0.735356983f64,0.735356983f64],1e-7f64) &&
        samples(merged,"emission")==[2f64,4f64,3f64] && samples(result,"baseColor")==[0.5f64,0.5f64,0.5f64,0.625f64] &&
        image(result,"baseColor").descriptor.alpha=="premultiplied";
}
fn test_original_keep_and_overrides_only_return_changes()->Bool {
    let base=[scalar("roughness",[0.3f64]),scalar("opacity",[0.75f64])];
    let front=[scalar("roughness",[0.6f64]),scalar("opacity",[0.1f64])];
    let replacement=[scalar("roughness",[0.2f64]),scalar("opacity",[0.1f64])];
    let keep=a.Options{..a.options(),defaultMode:"keep"};
    let only=a.Options{..keep,channels:[a.rule("roughness","copy",1f64)]};
    let missing=a.Options{..a.options(),channels:[a.rule("pigment","copy",1f64)]};
    let changed=get(a.layerMaterials(base,replacement,only,None));
    let skipped=a.layerMaterials(base,front,keep,None);
    let off=a.layerMaterials(base,front,a.Options{..a.options(),opacity:0f64},None);
    let empty=a.Patch{maps:[],metadata:[]};
    return f.near(samples(changed,"roughness"),[0.2f64],1e-7f64) && length(changed.maps)==1 &&
        skipped==Ok(empty) && off==Ok(empty) && a.layerMaterials(base,front,missing,None)==Err("Material rule names an unknown map pigment") &&
        a.layerMaterials(base,front,a.options(),Some(f.gray([1.5f64])))==Err("Material layer mask.layer samples must be in [0, 1]");
}
fn test_new_channels_get_neutral_values_and_only_new_metadata()->Bool {
    let metadata=[label("Weathering"),j.Member{key:"detail",value:j.object([uv("2")])}];
    let dust=a.Channel{name:"mask.dust",raster:f.mask([0.5f64]),metadata:metadata};
    let fresh=[scalar("roughness",[0.5f64]),scalar("opacity",[0.5f64]),scalar("ao",[0.5f64]),scalar("metalness",[0.5f64]),dust];
    let result=get(a.layerMaterials([],fresh,a.Options{..a.options(),opacity:0.25f64},None));
    let changes=get(a.layerMaterials([dust],fresh,a.options(),None));
    let detail=a.Details{name:"mask.dust",metadata:metadata};
    return samples(result,"roughness")==[0.875f64] && samples(result,"opacity")==[0.875f64] &&
        samples(result,"ao")==[0.875f64] && samples(result,"metalness")==[0.125f64] &&
        samples(result,"mask.dust")==[0.125f64] && result.metadata.filter(fn(row)=>row.name=="mask.dust")==[detail] &&
        length(changes.metadata)==4 && changes.metadata.filter(fn(row)=>row.name=="mask.dust")==[];
}
fn test_disabled_channels_skip_untyped_inputs_and_uv_conflicts()->Bool {
    let base=[finish()];
    let conflict=a.Channel{..scalar("roughness",[0.5f64]),metadata:[uv("1")]};
    let invalid=a.channel("roughness",f.empty());
    let keep=a.Options{..a.options(),defaultMode:"keep"};
    let off=a.Options{..a.options(),channels:[a.rule("roughness","copy",0f64)]};
    let empty=a.Patch{maps:[],metadata:[]};
    return a.layerMaterials(base,[conflict],a.options(),None)==Err("Material layer map roughness uses different UV sets") &&
        a.layerMaterials(base,[conflict],off,None)==Ok(empty) && a.layerMaterials([invalid],[conflict],keep,None)==Ok(empty) &&
        a.layerMaterials([invalid],[conflict],a.options(),None)==Err("Material layer map roughness needs a typed image. Use image.declare.") &&
        failed(a.layerMaterials(base,[invalid],a.options(),None));
}
fn test_transparent_and_zero_strength_preserve_hidden_native_color()->Bool {
    let source=f.bytes(4,[200f64,50f64,3f64,0f64,255f64,0f64,0f64,255f64]);
    let coat=f.bytes(4,[255f64,255f64,0f64,0f64,0f64,255f64,0f64,255f64]);
    let base=[a.channel("baseColor",source)];
    let layer=[a.channel("baseColor",coat)];
    let result=get(a.layerMaterials(base,layer,a.options(),None));
    let masked=get(a.layerMaterials(base,layer,a.options(),Some(f.mask([1f64,0f64]))));
    return samples(result,"baseColor")==[200f64,50f64,3f64,0f64,0f64,255f64,0f64,255f64] &&
        image(masked,"baseColor")==source && image(result,"baseColor").descriptor==source.descriptor;
}
fn test_invalid_rules_reach_base_only_and_inactive_channels()->Bool {
    let back=[scalar("ao",[1f64])];
    let coat=[scalar("roughness",[0.3f64])];
    let bad=a.Options{..a.options(),channels:[a.rule("ao","rnm",1f64)]};
    let disabled=a.Options{..a.options(),channels:[a.rule("roughness","switch",0f64)]};
    let over=a.Options{..a.options(),channels:[a.rule("roughness","copy",1.2f64)]};
    let world=normal([1f64,0f64,0f64],g.Settings{..g.settings("normal"),normalSpace:Some("world")});
    let tangent=a.Options{..a.options(),channels:[a.rule("normal","whiteout",0.5f64)]};
    return a.layerMaterials(back,coat,bad,None)==Err("Invalid material blend mode or opacity for ao") &&
        failed(a.layerMaterials(back,coat,disabled,None)) && failed(a.layerMaterials(back,coat,over,None)) &&
        failed(a.layerMaterials([world],[world],tangent,None)) && failed(a.layerMaterials(back,coat.concat(coat),a.options(),None));
}
fn test_invalid_height_gate_flow_units_and_scalar_samples()->Bool {
    let back=[height([1f64])];
    let front=[height([2f64])];
    let soft=a.Options{..a.options(),height:Some(a.Height{..a.height(),softness: -1f64})};
    let gate=a.Options{..a.options(),height:Some(a.height())};
    let encoded=f.lift([64f64,128f64],2,g.Settings{..g.settings("data"),precision:Some("unorm8")});
    let badUnit=f.lift([0.5f64],1,g.Settings{..g.settings("data"),units:Some("mm")});
    let overflow=a.layerMaterials([height([-1e308f64])],[height([1e308f64])],gate,None);
    return failed(a.layerMaterials(back,front,soft,None)) && failed(a.layerMaterials([],front,gate,None)) &&
        failed(a.layerMaterials(back,[],gate,None)) && failed(a.layerMaterials([], [a.channel("flow",encoded)],a.options(),None)) &&
        failed(a.layerMaterials([], [a.channel("ao",badUnit)],a.options(),None)) &&
        a.layerMaterials([], [scalar("metalness",[1.1f64])],a.options(),None)==Err("Material layer metalness samples must be in [0, 1]") &&
        overflow==Err("Material height difference exceeds its numeric range");
}
fn test_invalid_material_settings_fail_even_without_an_active_channel()->Bool {
    let o=a.options();
    let singular=maps.Affine{..o.transform,x:r.point(1f64,1f64,0f64),y:r.point(2f64,2f64,1f64)};
    let bad=a.Sampling{..a.sampling(),filter:Some("bilinear")};
    let edge=a.Sampling{..a.sampling(),border:g.border("none")};
    return failed(a.layerMaterials([],[],a.Options{..o,transform:singular},None)) &&
        failed(a.layerMaterials([],[],a.Options{..o,sampling:bad},None)) && failed(a.layerMaterials([],[],a.Options{..o,sampling:edge},None)) &&
        failed(a.layerMaterials([],[],a.Options{..o,opacity:m.infinity()},None)) &&
        failed(a.layerMaterials([],[],a.Options{..o,maskSpace:"uv"},None)) &&
        failed(a.layerMaterials([],[],a.Options{..o,defaultMode:"copy"},None)) &&
        failed(a.layerMaterials([],[],o,Some(f.height([1f64],"mm"))));
}
fn test_numeric_uv_indices_compare_by_value_and_new_normal_has_flat_basis()->Bool {
    let a0=a.Channel{..scalar("roughness",[0.2f64]),metadata:[uv("1")]};
    let a1=a.Channel{..scalar("roughness",[0.4f64]),metadata:[uv("1.0")]};
    let coat=normal([0.6f64,0f64,0.8f64],g.settings("normal"));
    let o=a.Options{..a.options(),channels:[a.rule("normal","rnm",0.25f64)]};
    let changed=get(a.layerMaterials([a0],[a1,coat],o,None));
    return samples(changed,"roughness")==[0.4f64] && length(changed.metadata)==1 &&
        f.near(samples(changed,"normal"),[0.1559625734730109f64,0f64,0.9877629653290689f64],1e-10f64);
}
