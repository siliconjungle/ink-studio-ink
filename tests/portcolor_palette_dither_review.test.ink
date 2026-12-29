module Studio.PaletteDitherReviewTests;
import "../src/portcolor_palette_dither.ink" as d;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_policy.ink" as p;
import "../src/portcolor_palette_roles.ink" as roles;

fn fixture()->d.Definition {
    let rules=[p.rule(p.word(0x6f6f6f),p.word(0x909090)),p.rule(p.word(0x202020),p.word(0xe0e0e0)),
        p.rule(p.word(0x46607a),p.word(0x3c5074))];
    let policy=p.palette([0x202020,0x6f6f6f,0x909090,0xe0e0e0,0x46607a,0x3c5074],rules);
    return d.Definition{target:c.rgb(0x808080),size:[64,32],policy:policy};
}
fn flags(item:d.Pair)->List<String> {return item.flags.fold(fn(rows)=>rows,fn(e)=>["unavailable"]);}
fn share(item:d.Pair)->f64 {return item.mix.fold(fn(mix)=>mix.share,fn(e)=>-1f64);}
fn edgeCount(item:d.Pair)->u32 {return item.texture.fold(fn(t)=>t.edges.different,fn(e)=>0);}
fn gain(report:d.ReviewReport,item:d.Pair)->Bool {
    return item.gain==item.mix.map(fn(mix)=>report.solid.error-mix.error);
}
fn test_error_gain_texture_and_independent_flags()->Bool {
    let result=d.reviewDither(fixture(),d.defaults(),p.scene([],[]));
    let strict=d.reviewDither(fixture(),d.Settings{minGain:0.1f64,textureLimit:0.1f64,share:None},p.scene([],[]));
    let amounts=result.map(fn(v)=>v.report.pairs.map(fn(pair)=>share(pair)));
    let flagsByPair=result.map(fn(v)=>v.report.pairs.map(fn(pair)=>flags(pair)));
    let useful=result.map(fn(v)=>v.report.pairs.map(fn(pair)=>pair.useful));
    let edges=result.map(fn(v)=>v.report.pairs.map(fn(pair)=>edgeCount(pair)));
    let gains=result.map(fn(v)=>v.report.pairs.map(fn(pair)=>gain(v.report,pair)));
    let tightened=strict.map(fn(v)=>v.report.pairs.map(fn(pair)=>flags(pair)).at_or(1,[]));
    return result.map(fn(v)=>v.report.solid.color)==Ok("#909090") &&
        amounts==Ok([0.25f64,0.5f64,0.0625f64]) && gains==Ok([true,true,true]) &&
        edges==Ok([2000,4000,488]) && flagsByPair==Ok([["high-texture"],[],["no-improvement"]]) &&
        useful==Ok([Some(false),Some(true),Some(false)]) && tightened==Ok(["small-improvement","high-texture"]);
}
fn checker()->d.Definition {
    let rules=[p.rule(p.word(0),p.word(0xffffff)),
        p.Rule{colors:[p.word(0),p.word(0x404040)],lightness:Some([0f64,0.4f64])}];
    let policy=p.palette([0,0xffffff,0x404040],rules);
    return d.Definition{target:c.rgb(0xbcbcbc),size:[3,3],policy:p.Policy{..policy,dither:p.Dither{..policy.dither,pattern:"checker"}}};
}
fn states(result:d.Review)->List<String> {return result.report.pairs.map(fn(item)=>item.status);}
fn test_share_snaps_to_crop_and_unavailable_rows_have_no_tiles()->Bool {
    let ctx=p.scene([],[]);
    let value=checker();
    let s=d.Settings{..d.defaults(),share:Some(0.5f64)};
    let review=d.reviewDither(value,s,ctx);
    let image=review.fold(fn(v)=>d.reviewIndexed(v,0,None,false),fn(e)=>Err(e));
    let slots=image.map(fn(v)=>v.slots.map(fn(x)=>x.fold(fn(i)=>i,fn(e)=>2)));
    let tiny=d.reviewDither(d.Definition{..value,size:[1,1]},s,ctx);
    let locked=p.Policy{..value.policy,reserved:[p.reserve(p.word(0xbcbcbc))]};
    let off=p.Policy{..value.policy,dither:p.Dither{..value.policy.dither,pattern:"none"}};
    let reserved=d.reviewDither(d.Definition{..value,policy:locked},s,ctx);
    let disabled=d.reviewDither(d.Definition{..value,policy:off},s,ctx);
    return slots==Ok([1,0,1,0,1,0,1,0,1]) &&
        review.map(fn(v)=>v.report.pairs.map(fn(item)=>share(item)))==Ok([5f64/9f64, -1f64]) &&
        review.map(fn(v)=>states(v))==Ok(["reviewed","outside-lightness"]) &&
        tiny.map(fn(v)=>states(v))==Ok(["no-mixed-coverage","outside-lightness"]) &&
        reserved.map(fn(v)=>states(v))==Ok(["reserved-target","reserved-target"]) &&
        disabled.map(fn(v)=>states(v))==Ok(["dither-disabled","dither-disabled"]) &&
        review.fold(fn(v)=>d.reviewPreview(v,1),fn(e)=>Err(e))==Err("Choose a reviewed dither pair index") &&
        review.fold(fn(v)=>d.reviewIndexed(v,2,None,false),fn(e)=>Err(e))==Err("Choose a reviewed dither pair index");
}
fn test_pair_order_dotted_roles_duplicate_endpoints_and_inclusive_ranges()->Bool {
    let ctx=p.scene([0,0xffffff,0xededed,0],[roles.role("gray",[0,1]),roles.role("duplicate",[3,0]),roles.role("gray.midtone",[2])]);
    let target=c.rgb(0xbcbcbc);
    let light=c.lab(target).at_or(0,0f64);
    let rules=[p.Rule{colors:[p.name("gray.midtone"),p.index(1)],lightness:Some([light,light])},
        p.Rule{colors:[p.index(1),p.name("duplicate")],lightness:Some([0.8f64,1f64])},
        p.rule(p.name("gray.shadow"),p.name("gray.1"))];
    let result=d.reviewDither(d.definition(target,p.policy(rules)),d.defaults(),ctx);
    let ranges=result.map(fn(v)=>v.report.pairs.map(fn(item)=>item.lightnessRanges));
    let colors=result.map(fn(v)=>v.report.pairs.map(fn(item)=>item.colors));
    return colors==Ok([["#000000","#ffffff"],["#ffffff","#ededed"]]) &&
        ranges==Ok([[Some([0.8f64,1f64]),None],[Some([light,light])]]) &&
        result.map(fn(v)=>states(v))==Ok(["reviewed","reviewed"]);
}
fn test_nearest_lower_share_on_tie_and_comparison_stripes()->Bool {
    let value=checker();
    let bayer=p.Policy{..value.policy,dither:p.Dither{..value.policy.dither,pattern:"bayer"}};
    let s=d.Settings{..d.defaults(),share:Some(0.46875f64)};
    let result=d.reviewDither(d.Definition{..value,policy:bayer,size:[4,4]},s,p.scene([],[]));
    let tile=result.fold(fn(v)=>d.reviewIndexed(v,0,Some([2f64,1f64]),true),fn(e)=>Err(e));
    let art=result.fold(fn(v)=>d.reviewPreview(v,0),fn(e)=>Err(e));
    let amounts=result.map(fn(v)=>v.report.pairs.map(fn(item)=>share(item)));
    return amounts==Ok([0.4375f64, -1f64]) &&
        tile.map(fn(v)=>length(v.slots.filter(fn(slot)=>slot==Some(1))))==Ok(7) &&
        tile.map(fn(v)=>v.wrap && v.origin=="top-left" && v.size==[2f64,1f64])==Ok(true) &&
        art.map(fn(v)=>[v.width,v.height])==Ok([22,4]) &&
        art.map(fn(v)=>v.palette)==Ok(["#bcbcbc","#ffffff","#b1b1b1","#000000","#ffffff"]) &&
        art.map(fn(v)=>length(v.slots.filter(fn(slot)=>slot==None)))==Ok(24) &&
        art.map(fn(v)=>v.slots.at_or(18,None))==Ok(Some(4));
}
fn test_maximum_crop_nonwrapping_edges()->Bool {
    let policy=p.palette([0,0xffffff],[p.rule(p.word(0),p.word(0xffffff))]);
    let input=d.Definition{target:c.rgb(0xbcbcbc),policy:policy,size:[256,256]};
    let report=d.reviewDither(input,d.defaults(),p.scene([],[]));
    let edge=d.Edges{different:130560,total:130560,share:1f64};
    return report.map(fn(v)=>v.report.pairs.map(fn(pair)=>pair.texture.map(fn(t)=>t.edges)))==Ok([Some(edge)]) &&
        report.map(fn(v)=>v.report.pairs.map(fn(pair)=>pair.mix.map(fn(mix)=>mix.secondPixels)))==Ok([Some(32768)]);
}
fn test_review_settings_limits_and_pair_count()->Bool {
    let value=checker();
    let ctx=p.scene([],[]);
    let invalid=[d.Settings{..d.defaults(),share:Some(1f64)},d.Settings{..d.defaults(),share:Some(0f64)},
        d.Settings{..d.defaults(),textureLimit: -1f64},d.Settings{..d.defaults(),minGain: -0.1f64}];
    let cases=invalid.map(fn(s)=>d.reviewDither(value,s,ctx));
    let rules=buffer_fill(256,p.rule(p.word(0),p.word(1))).freeze();
    let max=p.palette(c.series(48),rules);
    let accepted=d.reviewDither(d.Definition{..value,policy:max},d.defaults(),ctx);
    return cases.filter(fn(result)=>result!=Err("Use nonnegative review limits and a share strictly between 0 and 1"))==[] &&
        accepted.map(fn(v)=>v.report.pairs.map(fn(pair)=>length(pair.lightnessRanges)))==Ok([256]);
}
fn coverageCounts(items:List<d.Pair>)->List<u32> {
    // Each row gives second-color pixels and changed edges from the original
    // crop. The partial tile and fractional scale break edge-count symmetry.
    let expected:List<List<u32>>=[
        [4356,17292],[8646,34387],[12936,44408],[17292,54572],[21781,72461],
        [25030,85457],[28849,95773],[32668,106032],[37090,94735],[40852,85462],
        [44614,70471],[49036,52916],[53458,41553],[57163,32411],[61518,14991]];
    let actual=items.map(fn(item)=>[item.mix.fold(fn(mix)=>mix.secondPixels,fn(e)=>0),edgeCount(item)]);
    return expected.map(fn(row)=>length(actual.filter(fn(value)=>value==row)));
}
fn test_scaled_bayer_edges_at_every_cutoff_for_256_pairs()->Bool {
    let scene=p.scene(c.series(32).map(fn(i)=>i*8*0x010101),[]);
    let pairs=c.series(256).map(fn(i)=>p.rule(p.index(quot_or(i,16,0)),p.index(16+rem_or(i,16,0))));
    let base=p.policy(pairs);
    let policy=p.Policy{..base,dither:p.Dither{..base.dither,scale:0.84375f64}};
    let input=d.Definition{target:c.rgb(0x7c7c7c),policy:policy,size:[255,256]};
    let result=d.reviewDither(input,d.defaults(),scene);
    let frequencies=result.map(fn(v)=>coverageCounts(v.report.pairs));
    let total:u32=254*256+255*255;
    let totals=result.map(fn(v)=>v.report.pairs.map(fn(item)=>item.texture.fold(fn(t)=>t.edges.total,fn(e)=>0)));
    return frequencies==Ok([22,22,41,40,25,17,17,14,12,9,8,8,8,4,9]) &&
        totals==Ok(buffer_fill(256,total).freeze());
}
