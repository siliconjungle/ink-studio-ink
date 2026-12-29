module Studio.PaletteAnimationTests;
import "../src/portcolor_palette_animation.ink" as p;
import "../src/portcolor_palette_recipe.ink" as recipe;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_roles.ink" as roles;
import "../src/js_math.ink" as math;

fn duo(primary:u32,accent:u32,reverse:Bool)->recipe.Definition {
    let anchors=[recipe.anchor("primary",c.rgb(primary)),recipe.anchor("accent",c.rgb(accent))];
    let a=recipe.role("primary","primary");
    let b=recipe.role("accent","accent");
    return recipe.definition(anchors,if reverse {[b,a]} else {[a,b]});
}
fn cyan()->recipe.Definition {return duo(0x4caaa7,0xedaa67,false);}
fn violet()->recipe.Definition {return duo(0xa57fd3,0xc7c864,false);}
fn key(time:f64,def:recipe.Definition)->p.Key {return p.Key{time:time,recipe:def};}
fn pair()->p.Definition {return p.definition([key(0f64,cyan()),key(4f64,violet())]);}
fn looped()->p.Definition {
    return p.Definition{..pair(),playback:"loop",keys:[key(0f64,cyan()),key(4f64,violet()),key(8f64,cyan())]};
}
fn frame(program:Result<p.Animation,String>,t:f64)->Result<p.Frame,String> {
    return program.fold(fn(v)=>p.sample(v,t),fn(e)=>Err(e));
}
fn palette(program:Result<p.Animation,String>,t:f64)->List<u32> {
    return frame(program,t).fold(fn(v)=>v.palette,fn(e)=>[]);
}
fn test_loop_seek_order_and_editable_snapshot()->Bool {
    let a=p.animate(looped());
    let first=frame(a,1.37f64);
    let seeks=[7f64,2f64,0f64,9f64, -1f64].map(fn(t)=>frame(a,t));
    let b=a.fold(fn(v)=>p.animate(p.snapshot(v)),fn(e)=>Err(e));
    let mid:List<u32>=[0x000102,0x000b13,0x082c3f,0x3c739d,0x5e9cd6,0x85b0df,0xc4d6ee,0xe6ebf4,
        0x110700,0x412c09,0xa5833d,0xdfb95c,0xe1c782,0xe8dfc1,0xeeebe1];
    return palette(a, -1f64)==palette(a,7f64) && palette(a,0f64)==palette(a,8f64) && frame(a,1.37f64)==first &&
        a.map(fn(v)=>v.keyTimes)==Ok([0f64,4f64,8f64]) && a.map(fn(v)=>v.duration)==Ok(8f64) &&
        seeks.map(fn(result)=>result.map(fn(v)=>v.phase))==[Ok(7f64),Ok(2f64),Ok(0f64),Ok(1f64),Ok(7f64)] &&
        frame(a, -1f64).map(fn(v)=>v.time)==Ok(-1f64) && palette(a,2f64)==mid && palette(b,2f64)==mid;
}
fn test_role_order_aligns_by_name_in_the_first_layout()->Bool {
    let first=recipe.recipe(cyan());
    let other=recipe.recipe(duo(0xa57fd3,0xc7c864,true));
    let x=first.fold(fn(v)=>p.key(0f64,v),fn(e)=>key(1f64,cyan()));
    let y=other.fold(fn(v)=>p.key(4f64,v),fn(e)=>key(1f64,cyan()));
    let program=p.animate(p.definition([x,y]));
    let end=frame(program,4f64);
    let ramp=end.map(fn(v)=>recipe.ramp(v.ramps,"primary"));
    return end.map(fn(v)=>v.roles)==first.map(fn(v)=>v.roles) && ramp==other.map(fn(v)=>recipe.ramp(v.ramps,"primary")) &&
        end.map(fn(v)=>roles.indices(v.roles,"primary"))==Ok([1,2,3,4,5,6,7]) &&
        other.map(fn(v)=>roles.indices(v.roles,"primary"))==Ok([8,9,10,11,12,13,14]) &&
        frame(program,4f64).map(fn(v)=>v.palette)==recipe.recipe(violet()).map(fn(v)=>v.palette) &&
        frame(program,0f64).map(fn(v)=>v.rgb)==first.map(fn(v)=>v.rgb);
}
fn test_clamp_and_pingpong_boundaries()->Bool {
    let a=p.animate(p.Definition{..pair(),playback:"pingpong"});
    let b=p.animate(pair());
    return palette(a,1f64)==palette(a,7f64) && palette(a,0f64)==palette(a,8f64) &&
        palette(a,1f64)==palette(a, -1f64) && frame(a,4f64).map(fn(v)=>v.phase)==Ok(4f64) &&
        frame(b, -1f64).map(fn(v)=>v.palette)==recipe.recipe(cyan()).map(fn(v)=>v.palette) &&
        frame(b,100f64).map(fn(v)=>v.palette)==recipe.recipe(violet()).map(fn(v)=>v.palette) &&
        frame(b,math.infinity())==Err("Animation time must be finite");
}
fn test_step_at_exact_key_and_unquantized_lab_midframe()->Bool {
    let held=p.animate(p.Definition{..pair(),interpolation:"step"});
    let linear=p.animate(p.Definition{..pair(),playback:"pingpong",interpolation:"linear",space:"lab"});
    let mid=frame(linear,2f64);
    let bytes:List<u32>=[0x000102,0x040911,0x1d2937,0x5b6f8c,0x8297be,0x9daccb,0xcfd4e4,0xe9ebf0,
        0x110700,0x402c0d,0xa28444,0xdbba66,0xdec889,0xe7e0c3,0xeeece1];
    return frame(held,3f64).map(fn(v)=>v.palette)==recipe.recipe(cyan()).map(fn(v)=>v.palette) &&
        frame(held,4f64).map(fn(v)=>v.palette)==recipe.recipe(violet()).map(fn(v)=>v.palette) &&
        mid.map(fn(v)=>v.palette)==Ok(bytes) && mid.map(fn(v)=>v.rgb.at_or(1,[]))==
            Ok([0.016458185754751074f64,0.03680737144742631f64,0.06552909089000028f64]) &&
        mid.map(fn(v)=>v.rgb!=c.palette(bytes))==Ok(true);
}
fn basic(ink:u32,lamp:u32,bg:u32,reverse:Bool)->recipe.Definition {
    let a=recipe.fixed("ink",c.rgb(ink));
    let b=recipe.fixed("lamp",c.rgb(lamp));
    return recipe.Definition{background:Some(c.rgb(bg)),anchors:[recipe.anchor("a",c.rgb(ink))],roles:if reverse {[b,a]} else {[a,b]}};
}
fn test_directed_hue_arcs_and_neutral_hue_borrowing()->Bool {
    let a=basic(0x101010,0xab1234,0x223344,false);
    let b=basic(0x129374,0x2288cd,0xac3318,true);
    let end=basic(0xeeeeee,0x123456,0x111111,false);
    let def=p.definition([key(0f64,a),key(0.77f64,b),key(3.29f64,end),key(6.32f64,a)]);
    let short=p.animate(def);
    let long=p.animate(p.Definition{..def,hue:"long"});
    let up=p.animate(p.Definition{..def,hue:"increasing"});
    let down=p.animate(p.Definition{..def,hue:"decreasing"});
    return palette(short,2f64)==[0x5d261a,0x8dbfad,0x1e5d92] && palette(long,2f64)==[0x5d261a,0x8dbfad,0x7a5000] &&
        palette(up,2f64)==palette(short,2f64) && palette(down,2f64)==palette(long,2f64) &&
        frame(short,0.77f64).map(fn(v)=>v.rgb)==Ok(c.palette([0xac3318,0x129374,0x2288cd]));
}
fn test_layout_time_and_playback_guards()->Bool {
    let changed=recipe.Definition{..violet(),roles:[recipe.shaped("primary",recipe.style("primary"),3),recipe.role("accent","accent")]};
    let renamed=recipe.Definition{..violet(),roles:[recipe.role("other","primary"),recipe.role("accent","accent")]};
    let issue="Animated roles and shade counts must stay constant";
    let invalid=[p.Definition{..pair(),space:"rgb"},p.Definition{..pair(),hue:"direct"},p.Definition{..pair(),playback:"repeat"},
        p.Definition{..pair(),interpolation:"bezier"},p.definition([key(0f64,cyan())]),p.definition([key(1f64,cyan()),key(2f64,violet())]),
        p.definition([key(0f64,cyan()),key(0f64,violet())]),p.definition([key(0f64,cyan()),key(math.nan(),cyan())]),
        p.definition([key(0f64,cyan()),key(1.1e9f64,violet())])];
    return p.animate(p.Definition{..pair(),playback:"loop"})==Err("Loop endpoints must match") &&
        p.animate(p.definition([key(0f64,cyan()),key(1f64,changed)]))==Err(issue) &&
        p.animate(p.definition([key(0f64,cyan()),key(1f64,renamed)]))==Err(issue) &&
        invalid.filter(fn(v)=>p.animate(v).fold(fn(ok)=>true,fn(e)=>false))==[];
}
fn test_key_count_limit_and_reordered_closing_frame()->Bool {
    let even=basic(0x101010,0xab1234,0x223344,false);
    let odd=basic(0x101010,0xab1234,0x223344,true);
    let keys=c.series(128).map(fn(i)=>key(if i==127 {1e9f64} else {f64_from_u32(i)},if (i&1)==0 {even} else {odd}));
    let full=p.animate(p.Definition{..p.definition(keys),playback:"loop"});
    let tooMany=p.animate(p.definition(keys.concat([key(1e9f64,even)])));
    return full.map(fn(v)=>v.duration)==Ok(1e9f64) && frame(full,1e9f64).map(fn(v)=>v.phase)==Ok(0f64) &&
        palette(full,127f64)==[0x223344,0x101010,0xab1234] && tooMany==Err("Invalid palette animation settings");
}
