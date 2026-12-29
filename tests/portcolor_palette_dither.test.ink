module Studio.PaletteDitherTests;
import "../src/portcolor_palette_dither.ink" as d;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_policy.ink" as p;
import "../src/portcolor_palette_roles.ink" as roles;
import "../src/portcolor_palette_chart.ink" as chart;
import "../src/render_effect_indexed.ink" as projection;
import "../src/rig.ink" as r;
import "std:json" as j;

fn gate(a:p.Selector,b:p.Selector,lo:f64,hi:f64)->p.Rule {
    return p.Rule{colors:[a,b],lightness:Some([lo,hi])};
}
fn fixture(reversed:Bool)->d.Definition {
    let colors:List<u32>=[0x172940,0x486182,0x1c5c62,0x64a18c,0x8c413e,0xd88b65,0xf3dcb5];
    let a=gate(p.name("#172940"),p.name("#486182"),0.36f64,0.56f64);
    let b=gate(p.name("#1c5c62"),p.name("#64a18c"),0.46f64,0.68f64);
    let z=gate(p.name("#8c413e"),p.name("#d88b65"),0.49f64,0.72f64);
    let rules=if reversed {[z,b,a].map(fn(row)=>p.Rule{..row,colors:[row.colors.at_or(1,p.index(0)),row.colors.at_or(0,p.index(0))]})}
        else {[a,b,z]};
    let policy=p.Policy{..p.palette(colors,rules),reserved:[p.reserve(p.name("#F3DCB5"))]};
    return d.Definition{target:c.rgb(0x344c66),size:[48,24],policy:policy};
}
fn slots(image:chart.Indexed)->List<u32> {
    return image.slots.map(fn(slot)=>slot.fold(fn(i)=>i,fn(e)=>2));
}
fn test_best_pair_omits_nearest_solid_and_ignores_rule_order()->Bool {
    let a=d.fitDither(fixture(false),p.scene([],[]));
    let b=d.fitDither(fixture(true),p.scene([],[]));
    let image=a.map(fn(result)=>d.indexed(result,None,false));
    return a.map(fn(v)=>v.report.solid.color)==Ok("#1c5c62") &&
        a.map(fn(v)=>v.report.fit.colors)==Ok(["#172940","#486182"]) &&
        a.map(fn(v)=>v.report.fit.average)==Ok("#364b68") &&
        a.map(fn(v)=>v.report.fit.share)==Ok(0.5f64) &&
        a.map(fn(v)=>v.report.fit.error<v.report.solid.error/10f64)==Ok(true) &&
        image.map(fn(art)=>length(art.slots.filter(fn(slot)=>slot==Some(1))))==Ok(576) &&
        a.map(fn(v)=>v.report.fit.secondPixels)==Ok(576) &&
        a.map(fn(v)=>v.report)==b.map(fn(v)=>v.report) && image==b.map(fn(v)=>d.indexed(v,None,false));
}
fn gray(pattern:String,scale:f64)->p.Policy {
    let base=p.palette([0,0xffffff],[p.rule(p.word(0),p.word(0xffffff))]);
    return p.Policy{..base,dither:p.Dither{..base.dither,pattern:pattern,scale:scale}};
}
fn test_native_crop_attainability_and_solid_fallback()->Bool {
    let ctx=p.scene([],[]);
    let value=d.Definition{target:c.rgb(0xbcbcbc),policy:gray("bayer",1f64),size:[4,4]};
    let standard=d.fitDither(value,ctx);
    let crop=d.fitDither(d.Definition{..value,size:[3,3],target:c.rgb(0x9c9c9c)},ctx);
    let tiny=d.fitDither(d.Definition{..value,size:[1,1]},ctx);
    let check=d.fitDither(d.Definition{..value,size:[3,3],policy:gray("checker",1f64)},ctx);
    return crop.map(fn(v)=>v.report.fit.secondPixels)==Ok(3) &&
        crop.map(fn(v)=>v.report.fit.share)==Ok(1f64/3f64) && standard.map(fn(v)=>v.report.fit.average)==Ok("#bcbcbc") &&
        standard.map(fn(v)=>v.report.fit.secondPixels)==Ok(8) &&
        tiny.map(fn(v)=>v.report.fit.error==v.report.solid.error && v.report.fit.colors==[v.report.solid.color])==Ok(true) &&
        tiny.map(fn(v)=>slots(d.indexed(v,None,false)))==Ok([0]) &&
        check.map(fn(v)=>v.report.fit.share)==Ok(5f64/9f64) &&
        check.map(fn(v)=>slots(d.indexed(v,None,false)))==Ok([1,0,1,0,1,0,1,0,1]);
}
fn test_scene_roles_lightness_and_reserved_exact_match()->Bool {
    let ctx=p.scene([0,0xffffff,0xff0000],[roles.role("gray",[0,1]),roles.role("accent",[2])]);
    let rule=gate(p.name("gray.shadow"),p.name("gray.highlight"),0.78f64,0.82f64);
    let policy=p.Policy{..p.policy([rule]),reserved:[p.reserve(p.name("accent"))]};
    let def=d.definition(c.rgb(0xbcbcbc),policy);
    let open=d.fitDither(def,ctx);
    let exact=d.fitDither(d.Definition{..def,target:c.rgb(0xff0000)},ctx);
    let closed=p.options([p.Rule{..rule,lightness:Some([0.6f64,0.7f64])}]);
    let modes=[closed,p.options([]),p.Dither{..policy.dither,pattern:"none"}];
    let restricted=modes.map(fn(mode)=>d.fitDither(d.Definition{..def,policy:p.Policy{..policy,dither:mode}},ctx));
    let disabled=p.options([p.rule(p.name("gray.0"),p.name("accent"))]);
    let missing=p.Dither{..policy.dither,pairs:None};
    return open.map(fn(v)=>v.report.fit.colors)==Ok(["#000000","#ffffff"]) &&
        exact.map(fn(v)=>v.report.fit.colors)==Ok(["#ff0000"]) && exact.map(fn(v)=>v.report.fit.error)==Ok(0f64) &&
        restricted.map(fn(result)=>result.map(fn(v)=>length(v.report.fit.colors)))==[Ok(1),Ok(1),Ok(1)] &&
        d.fitDither(d.Definition{..def,policy:p.Policy{..policy,dither:missing}},ctx)==Err("Dither fitting needs an explicit dither.pairs list") &&
        d.fitDither(d.Definition{..def,policy:p.Policy{..policy,dither:disabled}},ctx).fold(fn(v)=>false,fn(e)=>true);
}
fn test_reservation_matching_and_mixing_are_independent()->Bool {
    let dark=p.name("#202020");
    let accent=p.name("#b0b0b0");
    let mix=p.Reservation{color:accent,matchable:false,dither:true};
    let matchOnly=p.Reservation{color:accent,matchable:true,dither:false};
    let policy=p.Policy{..p.palette([0x202020],[p.rule(dark,accent)]),reserved:[mix]};
    let ctx=p.scene([],[]);
    let def=d.Definition{target:c.rgb(0x838383),policy:policy,size:[4,4]};
    let fitted=d.fitDither(def,ctx);
    let exact=d.fitDither(d.Definition{..def,target:c.rgb(0xb0b0b0)},ctx);
    let nearest=p.Policy{..policy,dither:p.options([]),reserved:[matchOnly]};
    let solid=d.fitDither(d.definition(c.rgb(0xa0a0a0),nearest),ctx);
    let conflict=p.Policy{..policy,reserved:[mix,matchOnly]};
    return fitted.map(fn(v)=>v.report.fit.colors)==Ok(["#202020","#b0b0b0"]) &&
        fitted.map(fn(v)=>v.report.solid.color)==Ok("#202020") && solid.map(fn(v)=>v.report.solid.color)==Ok("#b0b0b0") &&
        exact.map(fn(v)=>v.report.fit.colors)==Ok(["#b0b0b0"]) &&
        d.fitDither(d.Definition{..def,policy:conflict},ctx)==Err("Conflicting reserved swatch access");
}
fn test_checker_scale_projection_and_transparent_preview()->Bool {
    let ctx=p.scene([],[]);
    let checker=gray("checker",2f64);
    let policy=p.Policy{..checker,dither:p.Dither{..checker.dither,strength:1f64}};
    let def=d.Definition{target:c.rgb(0xbcbcbc),policy:policy,size:[4,4]};
    let fit=d.fitDither(def,ctx);
    let image=fit.map(fn(v)=>d.indexed(v,Some([4f64,4f64]),true));
    let layer=image.fold(fn(v)=>projection.prepare(chart.indexedAsset(v),j.object([]),ctx),fn(e)=>Err(e));
    let preview=fit.map(fn(v)=>d.preview(v));
    return image.map(fn(v)=>slots(v))==Ok([1,1,0,0,1,1,0,0,0,0,1,1,0,0,1,1]) &&
        layer.map(fn(v)=>projection.read(v,4.5f64,3.5f64,0f64).rgb)==Ok(r.point(1f64,1f64,1f64)) &&
        layer.map(fn(v)=>projection.read(v,2.5f64,3.5f64,0f64).rgb)==Ok(r.zero()) &&
        preview.map(fn(v)=>[v.width,v.height])==Ok([16,4]) &&
        preview.map(fn(v)=>v.palette)==Ok(["#bcbcbc","#ffffff","#000000","#ffffff"]) &&
        preview.map(fn(v)=>length(v.slots.filter(fn(slot)=>slot==None)))==Ok(16) &&
        preview.map(fn(v)=>v.slots.at_or(12,None))==Ok(Some(3));
}
fn test_seeded_blue_noise_matches_the_native_crop()->Bool {
    let base=fixture(false);
    let noise=p.Dither{..base.policy.dither,pattern:"blue-noise",seed:3f64};
    let def=d.Definition{..base,size:[10,8],policy:p.Policy{..base.policy,dither:noise}};
    let a=d.fitDither(def,p.scene([],[]));
    let image=a.map(fn(v)=>slots(d.indexed(v,None,false)));
    let pixels=image.map(fn(v)=>length(v.filter(fn(slot)=>slot==1)));
    return pixels==a.map(fn(v)=>v.report.fit.secondPixels) && pixels==Ok(40) &&
        a.map(fn(v)=>v.report.pattern)==Ok("blue-noise") &&
        image==Ok([1,1,1,0,1,0,0,1,1,0, 0,0,0,1,0,1,1,0,1,0, 0,1,1,0,0,1,0,1,0,0, 1,0,1,0,1,1,0,1,0,1,
            1,0,1,0,1,0,0,1,1,1, 1,0,1,0,1,0,1,0,0,0, 0,0,1,0,1,1,0,1,0,1, 1,0,1,0,1,0,0,1,1,0]);
}
fn test_target_policy_pair_and_scene_guards()->Bool {
    let def=d.Definition{target:c.rgb(0xbcbcbc),policy:gray("bayer",1f64),size:[2,2]};
    let ctx=p.scene([0,0xffffff,0x1000000],[roles.role("gray",[0,1]),roles.role("bad",[8])]);
    let black=p.word(0);
    let white=p.word(0xffffff);
    let bad=[p.rule(black,black),p.rule(black,p.name("gray")),p.rule(black,p.name("bad")),
        p.rule(black,p.name("gray.01")),p.rule(white,p.index(2)),p.rule(black,p.word(0x00ffff)),
        gate(black,white,0.7f64,0.2f64),gate(black,white,0f64,1.01f64),p.Rule{colors:[black],lightness:None}];
    let modes=bad.map(fn(rule)=>p.options([rule])).concat([p.options(c.series(257).map(fn(i)=>p.rule(black,white)))]);
    let policies=modes.map(fn(mode)=>p.Policy{..def.policy,dither:mode}).concat([
        p.palette(c.series(49),[]),p.palette([],[]),p.Policy{..def.policy,source:"inside"},
        p.Policy{..def.policy,matchMode:"xyz"},p.Policy{..def.policy,reserved:[p.reserve(black),p.reserve(white)]}]);
    let errors=policies.map(fn(policy)=>d.fitDither(d.Definition{..def,policy:policy},ctx).fold(fn(v)=>false,fn(e)=>true));
    let sizes:List<List<u32>>=[[0,4],[2,257],[4],[1,1,1]];
    let invalid=sizes.map(fn(size)=>d.fitDither(d.Definition{..def,size:size},ctx).fold(fn(v)=>false,fn(e)=>true));
    return errors==buffer_fill(length(policies),true).freeze() && invalid==[true,true,true,true] &&
        d.fitDither(d.Definition{..def,target:[0f64,1.2f64,0f64]},ctx)==Err("Dither target needs a normalized RGB triple") &&
        d.fitDither(d.Definition{..def,target:[0f64,0f64]},ctx)==Err("Dither target needs a normalized RGB triple");
}
fn test_dither_tuning_and_region_validation()->Bool {
    let base=gray("bayer",1f64);
    let dither=base.dither;
    let mask=j.object([j.Member{key:"type",value:j.text("axis")},j.Member{key:"axis",value:j.text("x")}]);
    let region=p.Region{mask:mask,scale:Some(64f64),strength:Some(0f64)};
    let good=p.Dither{..dither,space:Some("world"),spacing:Some(0.2f64),origin:Some([0f64,1f64,2f64]),
        fade:Some([0f64,2f64]),regions:[region],scale:0.015625f64,seed: -9007199254740991f64};
    let invalid=[p.Dither{..dither,space:Some("sky")},p.Dither{..dither,seed:1.5f64},
        p.Dither{..dither,spacing:Some(1f64)},p.Dither{..good,spacing:Some(0f64)},p.Dither{..good,origin:Some([1f64])},
        p.Dither{..dither,fade:Some([1f64,1f64])},p.Dither{..dither,scale:0.01f64},p.Dither{..dither,strength:1.1f64},
        p.Dither{..dither,regions:[p.Region{..region,mask:j.object([])}]},p.Dither{..dither,scale:65f64},
        p.Dither{..dither,regions:buffer_fill(33,region).freeze()},p.Dither{..dither,pattern:"unknown"}];
    let ctx=p.scene([],[]);
    let def=d.Definition{target:c.rgb(0xbcbcbc),policy:p.Policy{..base,dither:good},size:[4,4]};
    let failures=invalid.map(fn(mode)=>d.fitDither(d.Definition{..def,policy:p.Policy{..base,dither:mode}},ctx));
    return d.fitDither(def,ctx).map(fn(v)=>v.report.fit.colors)==Ok(["#ffffff"]) &&
        failures.filter(fn(result)=>result!=Err("Invalid palette or dither settings"))==[];
}
fn test_role_expansion_coalesces_quantized_colors_before_authorizing_pairs()->Bool {
    let ctx=p.scene([0x111111,0xff0000,0x111111,0x777777],[roles.role("ink",[2,0]),roles.role(" ",[0])]);
    let rule=p.rule(p.name("ink"),p.index(1));
    let select=[p.name("ink"),p.color([1f64,0f64,0f64]),p.index(0)];
    let policy=p.Policy{..p.policy([rule]),palette:Some(select),reserved:[p.reserve(p.index(3)),p.reserve(p.name("#777777"))]};
    let def=d.Definition{target:[0.466f64,0.467f64,0.467f64],size:[4,4],policy:policy};
    let exact=d.fitDither(def,ctx);
    let denied=p.Policy{..policy,dither:p.options([p.rule(p.name(" "),p.index(1))])};
    return exact.map(fn(v)=>v.report.target)==Ok("#777777") &&
        exact.map(fn(v)=>v.report.solid.error)==Ok(0f64) && exact.map(fn(v)=>v.report.fit.colors)==Ok(["#777777"]) &&
        d.fitDither(d.Definition{..def,policy:denied},ctx).fold(fn(v)=>false,fn(e)=>true);
}
fn regionFit(mask:j.Json)->d.Definition {
    let base=gray("checker",1f64);
    let region=p.Region{mask:mask,scale:Some(2f64),strength:None};
    let tuning=p.Dither{..base.dither,regions:[region]};
    return d.Definition{target:c.rgb(0xbcbcbc),policy:p.Policy{..base,dither:tuning},size:[2,2]};
}
fn test_regions_require_mask_objects_and_default_null_spaces()->Bool {
    let axis=j.object([j.Member{key:"type",value:j.text("axis")},j.Member{key:"space",value:j.null()}]);
    let field=j.object([j.Member{key:"type",value:j.text("field")},j.Member{key:"field",value:j.text("pattern")},
        j.Member{key:"channel",value:j.text("red")},j.Member{key:"space",value:j.null()}]);
    let query=j.object([j.Member{key:"type",value:j.text("query")},j.Member{key:"field",value:j.text("wetness")},
        j.Member{key:"space",value:j.null()}]);
    let ctx=p.scene([],[]);
    let disabled=regionFit(j.boolean(false));
    let invalid="Invalid palette or dither settings";
    return d.fitDither(disabled,ctx)==Err(invalid) && d.reviewDither(disabled,d.defaults(),ctx)==Err(invalid) &&
        d.fitDither(regionFit(axis),ctx).map(fn(v)=>v.report.fit.secondPixels)==Ok(2) &&
        d.fitDither(regionFit(field),ctx).map(fn(v)=>v.report.fit.secondPixels)==Ok(2) &&
        d.reviewDither(regionFit(query),d.defaults(),ctx).map(fn(v)=>v.report.scale)==Ok(1f64);
}
fn test_indexed_region_checks_slots_without_changing_the_crop()->Bool {
    let one=j.number("1");
    let pixel=[j.Member{key:"width",value:one},j.Member{key:"height",value:one},
        j.Member{key:"palette",value:j.array([j.text("#121212")])}];
    let valid=j.object(pixel.concat([j.Member{key:"slots",value:j.array([j.number("0")])}]));
    let bad=j.object(pixel.concat([j.Member{key:"slots",value:j.array([one])}]));
    let kind=j.Member{key:"type",value:j.text("indexed")};
    let mask=j.object([kind,j.Member{key:"raster",value:valid}]);
    let invalid=j.object([kind,j.Member{key:"raster",value:bad}]);
    let ctx=p.scene([],[]);
    let fit=d.fitDither(regionFit(mask),ctx);
    return fit.map(fn(v)=>v.report.fit.secondPixels)==Ok(2) &&
        d.fitDither(regionFit(invalid),ctx)==Err("Invalid palette or dither settings");
}
