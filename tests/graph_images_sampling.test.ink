module Studio.GraphImageSamplingTests;
import "../src/graph_images.ink" as g;
import "../src/graph_images_sampling.ink" as a;
import "../src/portimages_core.ink" as k;
import "../src/js_math.ink" as m;
import "graph_images_fixtures.ink" as f;

fn at(u:f64)->g.Pair {return g.pair(u,0.5f64);}
fn gray(result:Result<a.Gray,String>)->a.Gray {
    return result.fold(fn(v)=>v,fn(e)=>a.Gray{value:-999f64,cache:a.createCache()});
}
fn color(result:Result<a.Read,String>)->a.Read {
    return result.fold(fn(v)=>v,fn(e)=>a.Read{value:[],cache:a.createCache()});
}
fn grid(w:u32,h:u32,data:List<f64>)->g.Image {return f.image(g.declare(g.raster(w,h,1,data),g.settings("data")));}
fn test_original_texel_centers_borders_and_unbounded_periodic_uvs()->Bool {
    let s=g.Settings{..g.settings("data"),tiling:g.edges("wrap","clamp")};
    let map=f.image(g.declare(g.raster(2,2,1,[0f64,1f64,2f64,3f64]),s));
    let o=a.options();
    let mirrored=a.Options{..o,wrapU:"mirror",wrapV:"wrap"};
    let open=a.Options{..o,wrapU:"clamp",wrapV:"transparent"};
    let linear=a.Options{..o,filter:"linear"};
    let center=a.sampleGray(map,g.pair(0.5f64,0.5f64),linear);
    return center==Ok(1.5f64) && a.sampleGray(map,g.pair(0.25f64,0.25f64),o)==Ok(0f64) &&
        a.sampleGray(map,g.pair(0.75f64,0.25f64),o)==Ok(1f64) &&
        a.sampleGray(map,g.pair(0.25f64,0.75f64),o)==Ok(2f64) &&
        a.sampleGray(map,g.pair(1.75f64,1.5f64),o)==Ok(3f64) &&
        a.sampleGray(map,g.pair(1.25f64,1.5f64),mirrored)==Ok(3f64) &&
        a.sampleGray(map,g.pair(1.25f64,1.5f64),open)==Ok(0f64) &&
        a.sampleGray(map,g.pair(-1.7976931348623157e308f64,0.75f64),o)==Ok(2f64);
}
fn test_original_linear_rgba_ignores_hidden_color_at_both_levels()->Bool {
    let bytes=f.bytes(3,[0f64,0f64,0f64,255f64,255f64,255f64]);
    let rgb=g.Image{..bytes,descriptor:g.Descriptor{..bytes.descriptor,sampling:"linear"}};
    let raw=f.bytes(4,[255f64,0f64,0f64,0f64,0f64,255f64,0f64,128f64]);
    let result=[0f64,1f64,0f64,64f64/255f64];
    let midpoint=a.sampleColor(rgb,at(0.5f64),a.options());
    let linear=a.Options{..a.options(),filter:"linear"};
    let mip=a.Options{..a.options(),mip:1f64};
    let transparent=a.Options{..a.options(),wrapU:"transparent"};
    return midpoint==Ok([0.5f64,0.5f64,0.5f64,1f64]) && a.sampleColor(raw,at(0.5f64),linear)==Ok(result) &&
        a.sampleColor(raw,at(0.5f64),mip)==Ok(result) && a.sampleColor(raw,at(0.25f64),a.options())==Ok([0f64,0f64,0f64,0f64]) &&
        a.sampleColor(rgb,at(1f64),transparent)==Ok([1f64,1f64,1f64,0.5f64]);
}
fn test_premultiplied_color_and_unbounded_display_p3_primaries()->Bool {
    let options=g.Settings{..g.settings("color"),precision:Some("unorm8")};
    let rgba=f.lift([128f64,0f64,0f64,128f64],4,g.Settings{..options,alpha:Some("premultiplied")});
    let p3=f.lift([255f64,0f64,0f64],3,g.Settings{..options,colorSpace:Some("display-p3")});
    let rgb=a.sampleColor(p3,at(0.5f64),a.options()).fold(fn(v)=>v,fn(e)=>[]);
    return a.sampleColor(rgba,at(0.5f64),a.options())==Ok([1f64,0f64,0f64,128f64/255f64]) &&
        f.near(rgb,[1.2249401762805596f64,-0.04205695470968818f64,-0.019637554590334436f64,1f64],1e-12f64);
}
fn test_original_odd_mips_are_shared_and_fractionally_blended()->Bool {
    let map=grid(3,3,[1f64,2f64,3f64,4f64,5f64,6f64,7f64,8f64,9f64]);
    let uv=g.pair(1f64/6f64,1f64/6f64);
    let raw=gray(a.readGray(map,uv,a.options(),a.createCache()));
    let first=gray(a.readGray(map,uv,a.Options{..a.options(),mip:1f64},raw.cache));
    let blend=gray(a.readGray(map,uv,a.Options{..a.options(),mip:0.25f64},first.cache));
    let nearest=a.Options{..a.options(),mipFilter:"nearest",mip:0.51f64};
    let up=gray(a.readGray(map,uv,nearest,blend.cache));
    let down=gray(a.readGray(map,uv,a.Options{..nearest,mip:0.49f64},up.cache));
    let far=gray(a.readGray(map,uv,a.Options{..a.options(),mip:8f64,wrapU:"mirror"},down.cache));
    let integer=f.image(g.declare(g.raster(2,2,1,[0f64,0f64,65535f64,65535f64]),g.Settings{..g.settings("data"),precision:Some("unorm16")}));
    let other=gray(a.readGray(integer,at(0.5f64),nearest,far.cache));
    return first.cache.bytes==8 && raw.value==1f64 && raw.cache.bytes==0 && f.close(first.value,5f64,1e-9f64) &&
        f.close(blend.value,2f64,1e-9f64) && f.close(up.value,5f64,1e-9f64) && down.value==1f64 &&
        f.close(far.value,5f64,1e-9f64) && far.cache.bytes==8 && other.value==0.5f64 && other.cache.bytes==16;
}
fn test_two_level_odd_chain_retains_uncovered_edge_area()->Bool {
    let data=k.seq(15).map(fn(i)=>f64_from_u32(i*i)-3f64);
    let map=grid(5,3,data);
    let uv=g.pair(0.12f64,0.6f64);
    let o=a.Options{..a.options(),filter:"linear",wrapU:"wrap",mip:0.3f64};
    let one=gray(a.readGray(map,uv,o,a.createCache()));
    let two=gray(a.readGray(map,uv,a.Options{..o,mip:1.2f64},one.cache));
    let last=gray(a.readGray(map,uv,a.Options{..o,mip:16f64},two.cache));
    return f.close(one.value,49.1108f64,1e-12f64) && one.cache.bytes==16 &&
        f.close(two.value,58.21546666666667f64,1e-12f64) && two.cache.bytes==24 &&
        f.close(last.value,64.66666666666667f64,1e-12f64) && last.cache.bytes==24;
}
fn test_cache_validates_only_color_and_unitless_scalar_tags()->Bool {
    let cache=a.createCache();
    let source=f.bytes(3,[255f64,0f64,0f64]);
    let mask=f.mask([1f64]);
    let data=f.gray([-2f64,3f64]);
    let height=f.height([1f64],"mm");
    let wrong=g.Image{..data,version:2};
    return length(cache.entries)==0 && cache.bytes==0 && a.valid("colorImage",source,cache) &&
        a.valid("grayImage",mask,cache) && a.valid("grayImage",data,cache) &&
        !a.valid("grayImage",height,cache) && !a.valid("grayImage",source,cache) &&
        !a.valid("colorImage",data,cache) && !a.valid("grayImage",wrong,cache) && !a.valid("heightImage",height,cache);
}
fn test_original_invalid_texture_uv_mip_and_address_controls()->Bool {
    let data=f.gray([0.5f64]);
    let height=f.height([1f64],"mm");
    let center=at(0.5f64);
    let badChannel=a.sampleGray(height,center,a.options());
    let badUV=a.sampleGray(data,g.pair(0.5f64,m.infinity()),a.options());
    let badFilter=a.sampleGray(data,center,a.Options{..a.options(),filter:"cubic"});
    let badMip=a.sampleGray(data,center,a.Options{..a.options(),mip:-0.1f64});
    let badBorder=a.sampleGray(data,center,a.Options{..a.options(),wrapU:"zero"});
    return badChannel==Err("Expected a typed grayscale texture") && a.sampleColor(data,center,a.options())==Err("Expected a typed color texture") &&
        badUV==Err("Function texture sampling needs two finite UV coordinates") &&
        badFilter==Err("Invalid function texture filter or mip choice") && badMip==badFilter &&
        badBorder==Err("Unknown image border policy");
}
fn test_cache_accounts_for_rgba_lanes_and_enforces_192_mib()->Bool {
    let source=f.bytes(3,[255f64,0f64,0f64,0f64,0f64,255f64]);
    let mip=a.Options{..a.options(),mip:1f64};
    let limit:u32=192*1024*1024;
    let enough=a.Cache{..a.createCache(),bytes:limit-32};
    let over=a.Cache{..a.createCache(),bytes:limit-31};
    let redBlue=color(a.readColor(source,at(0.5f64),mip,enough));
    let again=color(a.readColor(source,at(0.2f64),mip,redBlue.cache));
    return redBlue.cache.bytes==limit && redBlue.value==[0.5f64,0f64,0.5f64,1f64] && again==redBlue &&
        a.valid("colorImage",source,again.cache) && a.readColor(source,at(0.5f64),mip,over)==Err("Function texture mips exceed the working memory budget");
}
fn test_original_cache_rebuilds_changed_content_at_the_same_extent()->Bool {
    let old=grid(2,2,[0f64,0f64,0f64,1f64]);
    let replacement=grid(2,2,[1f64,1f64,1f64,0f64]);
    let mip=a.Options{..a.options(),mip:1f64};
    let uv=g.pair(0.25f64,0.25f64);
    let first=gray(a.readGray(old,uv,mip,a.createCache()));
    let changed=gray(a.readGray(replacement,uv,mip,first.cache));
    let again=gray(a.readGray(old,g.pair(0.75f64,0.75f64),mip,changed.cache));
    return changed.value==0.75f64 && first.value==0.25f64 && again.value==0.25f64 &&
        again.cache.bytes==16 && length(again.cache.entries)==2;
}
fn test_independent_pigment_and_stencil_uvs_in_coat_function()->Bool {
    let pigment=f.bytes(3,[255f64,0f64,0f64,0f64,0f64,255f64]);
    let stencil=f.mask([0f64,1f64]);
    let wrap=a.Options{..a.options(),wrapU:"wrap"};
    var values:Buffer<List<f64>>=Buffer.empty();
    for x in [0.25f64,0.75f64,1.25f64] {
        let paint=a.sampleColor(pigment,at(x),wrap).fold(fn(rgb)=>rgb,fn(e)=>[]);
        let gate=a.sampleGray(stencil,at(x+0.5f64),wrap).fold(fn(v)=>v,fn(e)=>-1f64);
        let mixed=paint.map_indexed(fn(i)=>fn(v)=>k.mix(if i==3 {1f64} else {0f64},v,gate));
        values=values.push(mixed);
    }
    let result=values.freeze();
    return result==[[1f64,0f64,0f64,1f64],[0f64,0f64,0f64,1f64],[1f64,0f64,0f64,1f64]];
}
