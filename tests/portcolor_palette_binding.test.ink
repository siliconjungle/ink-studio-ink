module Studio.PaletteBindingTests;
import "../src/portcolor_palette_binding.ink" as p;
import "../src/portcolor_palette_animation.ink" as animation;
import "../src/portcolor_palette_recipe.ink" as recipe;
import "../src/portcolor_palette_roles.ink" as roles;
import "../src/portcolor_palette_path.ink" as path;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_raster.ink" as raster;
import "../src/portcolor_palette_stats.ink" as stats;
import "../src/splat_builder.ink" as builder;
import "../src/animation_presentation.ink" as presentation;
import "../src/rig.ink" as r;
import "../src/pixel_look.ink" as look;
import "../src/render_color_stages.ink" as stage;
import "../src/js_math.ink" as math;
import "std:json" as j;

record Setup {world:p.World,cyan:recipe.Recipe,violet:recipe.Recipe,program:animation.Animation,}
fn setup()->Result<Setup,String> {
    let a=recipe.duotone(c.rgb(0x4caaa7),c.rgb(0xedaa67),recipe.defaults())?;
    let b=recipe.duotone(c.rgb(0xa57fd3),c.rgb(0xc7c864),recipe.defaults())?;
    let keys=[animation.key(0f64,a),animation.key(4f64,b),animation.key(8f64,a)];
    let program=animation.animate(animation.Definition{..animation.definition(keys),playback:"loop"})?;
    let start=builder.makeBuilder(1,a.palette);
    let paint=builder.swatch(start.settings,roles.indices(a.roles,"primary").at_or(3,0),3f64);
    let scene=builder.finish(builder.disc(start,r.zero(),r.point(0f64,0f64,1f64),0.8f64,0.01f64,paint));
    return Ok(Setup{world:p.world(scene,Some(a.roles)),cyan:a,violet:b,program:program});
}
fn grade(view:p.World)->List<f32> {return view.anim.grade.fold(fn(values)=>values,fn(e)=>[]);}
fn word(view:p.World,i:u32)->u32 {
    let values=grade(view);
    return c.packed([f64_from_f32(values.at_or(3*i,0.0)),f64_from_f32(values.at_or(3*i+1,0.0)),f64_from_f32(values.at_or(3*i+2,0.0))]);
}
fn withGrade(view:p.World,values:List<f32>)->p.World {
    return p.World{..view,anim:presentation.World{..view.anim,grade:Some(values)}};
}
fn empty(palette:List<u32>,names:List<roles.Role>)->p.World {
    return p.world(builder.finish(builder.makeBuilder(0,palette)),Some(names));
}
fn changed(input:p.World)->p.World {
    let data=input.scene.data.map_indexed(fn(i)=>fn(x)=>if i==1 {0.1} else {x});
    let fog=j.object([j.Member{key:"start",value:j.number("0.8")}]);
    return p.World{..input,scene:builder.World{..input.scene,data:data},metadata:[j.Member{key:"fog",value:fog}],
        anim:presentation.World{..input.anim,zoom:Some(1.5f64)}};
}
record Changes {geometry:Bool,sourceUntouched:Bool,changed:Bool,synced:Bool,absent:Bool,rejected:Bool,restored:Bool,}
fn edits(live:p.Binding,original:p.World)->Changes {
    let first=grade(live.world);
    let middle=p.update(live,original,2f64);
    let geometry=middle.world.scene.data==original.scene.data && length(original.scene.data)==16;
    let untouched=original.anim.grade==None && original.scene.data.at_or(1,1.0)==0.0;
    let difference=first!=grade(middle.world) && word(middle.world,4)==0x5e9cd6;
    let moved=changed(original);
    let next=p.update(middle,moved,3f64);
    let sync=next.issue==None && next.world.metadata==moved.metadata && next.world.scene.data==moved.scene.data &&
        next.world.anim.zoom==Some(1.5f64);
    let end=p.update(next,original,4f64);
    let absent=end.world.metadata==[] && end.world.anim.zoom==None && word(end.world,4)==0xa57fd3;
    let before=grade(end.world);
    let bad=p.update(end,empty([0],[]),1f64);
    let rejected=bad.issue==Some("Source palette layout changed, rebind it") && grade(bad.world)==before &&
        bad.grade.at_or(12,0.0)==before.at_or(12,1.0);
    let restored=p.update(bad,original,8f64);
    return Changes{geometry:geometry,sourceUntouched:untouched,changed:difference,synced:sync,absent:absent,rejected:rejected,
        restored:restored.issue==None && grade(restored.world)==first};
}
fn test_live_world_keeps_geometry_and_synchronizes_source_changes()->Bool {
    let result=setup().map(fn(f)=>edits(p.bind(f.world,p.animated(f.program),None),f.world));
    return result.map(fn(v)=>v.geometry)==Ok(true) && result.map(fn(v)=>v.sourceUntouched)==Ok(true) &&
        result.map(fn(v)=>v.changed && v.synced && v.absent && v.rejected && v.restored)==Ok(true);
}
fn mapped(f:Setup)->p.World {
    let slots=[roles.role("wall",[1,2,3]),roles.role("lamp",[8,9,10])];
    let source=p.World{..f.world,paletteRoles:Some(slots)};
    let colors=f.cyan.palette;
    let values=c.series(length(colors)*3).map(fn(i)=>if i==42 {0.3} else {
        f32_from_f64(c.rgb(colors.at_or(quot_or(i,3,0),0)).at_or(rem_or(i,3,0),0f64))
    });
    return withGrade(source,values);
}
fn links()->Option<List<p.Link>> {return Some([p.link("wall","primary"),p.link("lamp","accent")]);}
fn test_named_role_resampling_preserves_unmapped_grade()->Bool {
    let source=setup();
    let view=source.map(fn(f)=>p.update(p.bind(mapped(f),p.fixed(f.violet),links()),mapped(f),2f64).world);
    let first=view.map(fn(v)=>[word(v,1),word(v,2),word(v,3)]);
    let last=view.map(fn(v)=>[word(v,8),word(v,9),word(v,10)]);
    let prior=view.map(fn(v)=>grade(v).at_or(42,0.0));
    return prior==Ok(0.3) && first==Ok([0x090618,0xa57fd3,0xefe8f2]) && last==Ok([0x0d0900,0xc7c864,0xeaede2]) &&
        view.map(fn(v)=>word(v,4))==Ok(0x4caaa7) && view.map(fn(v)=>v.paletteRoles)==source.map(fn(f)=>mapped(f).paletteRoles);
}
record Invalid {layout:Bool,prior:Bool,nonfinite:Bool,time:Bool,restored:Bool,}
fn invalidUpdates(live:p.Binding,source:p.World)->Invalid {
    let before=grade(live.world);
    let moved=p.World{..source,paletteRoles:Some([roles.role("wall",[2,3,4]),roles.role("lamp",[8,9,10])])};
    let a=p.update(live,moved,1f64);
    let layout=a.issue==Some("Source role layout changed, rebind it") && grade(a.world)==before;
    let b=p.update(a,withGrade(source,[0.0]),1f64);
    let prior=b.issue==Some("Invalid prior grade") && grade(b.world)==before;
    let bad=grade(source).concat([f32_from_f64(math.nan())]);
    let x=p.update(b,withGrade(source,bad),1f64);
    let nonfinite=x.issue==Some("Invalid prior grade") && grade(x.world)==before;
    let y=p.update(x,source,math.infinity());
    let time=y.issue==Some("Binding time must be finite") && grade(y.world)==before;
    let update=grade(source).map_indexed(fn(i)=>fn(v)=>if i==42 {0.6} else {v});
    let valid=p.update(y,withGrade(source,update),0f64);
    return Invalid{layout:layout,prior:prior,nonfinite:nonfinite,time:time,
        restored:valid.issue==None && valid.grade.at_or(42,0.0)==0.6 && grade(valid.world).at_or(42,0.0)==0.6};
}
fn test_bad_layout_or_prior_grade_keeps_last_commit()->Bool {
    let result=setup().map(fn(f)=>invalidUpdates(p.bind(mapped(f),p.fixed(f.violet),links()),mapped(f)));
    return result.map(fn(v)=>v.layout)==Ok(true) && result.map(fn(v)=>v.prior && v.nonfinite && v.time && v.restored)==Ok(true);
}
fn aliases()->Result<animation.Animation,String> {
    let options=recipe.Options{..recipe.defaults(),roles:Some([recipe.fixed("a",c.rgb(0x123456)),recipe.fixed("b",c.rgb(0x123456))])};
    let other=recipe.Options{..options,roles:Some([recipe.fixed("a",c.rgb(0x884422)),recipe.fixed("b",c.rgb(0x228844))])};
    let first=recipe.duotone(c.rgb(0x4caaa7),c.rgb(0xedaa67),options)?;
    let last=recipe.duotone(c.rgb(0x4caaa7),c.rgb(0xedaa67),other)?;
    return animation.animate(animation.definition([animation.key(0f64,first),animation.key(1f64,last)]));
}
fn overlap(f:Setup)->p.World {
    return p.World{..f.world,paletteRoles:Some([roles.role("a",[1,2]),roles.role("b",[2,3])])};
}
fn test_preflight_checks_all_keys_for_aliases_and_overlapping_roles()->Bool {
    let same=aliases().map(fn(a)=>p.bind(empty(a.palettes.at_or(0,[]),[]),p.animated(a),None).issue);
    let maps:Option<List<p.Link>>=Some([p.link("a","primary"),p.link("b","accent")]);
    let conflict=setup().map(fn(f)=>p.bind(overlap(f),p.fixed(f.violet),maps).issue);
    return same==Ok(Some("Duplicate source colors cannot animate to different colors")) &&
        conflict==Ok(Some("Overlapping role mappings disagree on a palette slot"));
}
fn subpixel(a:u32,b:u32,single:u32)->recipe.Definition {
    return recipe.definition([recipe.anchor("a",c.rgb(0))],
        [recipe.pathRole("mix",path.words([a,b]),2),recipe.fixed("single",c.rgb(single))]);
}
fn transition()->Result<animation.Animation,String> {
    let a=animation.Key{time:0f64,recipe:subpixel(0,0x080000,0x010000)};
    let b=animation.Key{time:1f64,recipe:subpixel(0x000800,0,0x000100)};
    return animation.animate(animation.Definition{..animation.definition([a,b]),space:"lab",interpolation:"linear"});
}
fn collides(live:p.Binding,source:p.World,why:String)->Bool {
    let first=grade(live.world);
    let valid=live.issue==None && word(live.world,0)==0x010000;
    let mid=p.update(live,source,0.5f64);
    let rejected=mid.issue==Some(why) && grade(mid.world)==first && mid.grade.at_or(0,0.0)==first.at_or(0,1.0);
    let last=p.update(mid,source,1f64);
    return valid && rejected && last.issue==None && word(last.world,0)==0x000100;
}
// Lab animation and LCh shade resampling agree at both keys but disagree
// between them. A failed middle seek must leave the live grade untouched.
fn test_interpolated_overlap_and_alias_conflicts_are_atomic()->Bool {
    let a=empty([0x214454],[roles.role("wall",[0]),roles.role("lamp",[0])]);
    let b=empty([0x214454,0x214454],[roles.role("wall",[0]),roles.role("lamp",[1])]);
    let mapping:Option<List<p.Link>>=Some([p.link("wall","mix"),p.link("lamp","single")]);
    let v=transition();
    let one=v.map(fn(x)=>collides(p.bind(a,p.animated(x),mapping),a,"Overlapping role mappings disagree on a palette slot"));
    let two=v.map(fn(x)=>collides(p.bind(b,p.animated(x),mapping),b,"Duplicate source colors cannot animate to different colors"));
    return one==Ok(true) && two==Ok(true);
}
fn redCurve()->look.Plan {
    let stops=[stage.stop(0f64,stage.rgb(0f64,0f64,0f64)),stage.stop(1f64,stage.rgb(0.2f64,1f64,1f64))];
    return look.Plan{..look.empty(),transfer:look.Curves{ramp:[],channels:stops}};
}
fn discColor(view:p.World,plan:look.Plan)->Result<u32,String> {
    let frame=p.framePalette(view,plan,None,true,false)?;
    let index=view.scene.faces.at_or(0,None).fold(fn(face)=>c.index(face.index),fn(e)=>64);
    return Ok(look.gradePalette(frame.grade).at_or(index,16777216));
}
record Display {before:u32,after:u32,curved:u32,ignored:Bool,unchanged:Bool,}
fn compose(live:p.Binding,base:p.World)->Result<Display,String> {
    let initial=live.world;
    let end=p.update(live,base,4f64);
    let before=discColor(initial,look.empty())?;
    let after=discColor(end.world,look.empty())?;
    let curved=discColor(end.world,redCurve())?;
    let hidden=p.framePalette(end.world,look.empty(),None,true,true)?;
    return Ok(Display{before:before,after:after,curved:curved,ignored:hidden.grade==[],
        unchanged:end.world.scene.data==base.scene.data && end.world.scene.faces==base.scene.faces});
}
fn test_animated_disc_uses_existing_grade_and_downstream_color_curves()->Bool {
    let shown=setup().fold(fn(f)=>compose(p.bind(f.world,p.animated(f.program),None),f.world),fn(e)=>Err(e));
    return shown.map(fn(v)=>v.before!=v.after)==Ok(true) && shown.map(fn(v)=>v.unchanged && v.ignored)==Ok(true) &&
        shown.map(fn(v)=>[v.before,v.after,v.curved])==Ok([0x4caaa7,0xa57fd3,0x217fd3]);
}
// The original palette-recipes software render resolves this disc to
// these slot counts at 80x80. Grading changes the output swatches after
// the resolve, so the exact same pixels feed all three color histograms.
fn resolved(colors:List<u32>)->raster.Image {
    let counts:List<u32>=[2338,1176,184,186,2516,0,0,0,0,0,0,0,0,0,0];
    var table:Buffer<u32>=Buffer.empty();
    for word in colors {
        table=table.push(wrapping_shr(word,16)).push(wrapping_shr(word,8)&255).push(word&255);
    }
    return raster.indexed(80,80,table.freeze(),counts,[]);
}
fn test_bound_disc_recolors_resolved_slots_and_changes_accent_share()->Bool {
    let scene=setup();
    let view=scene.map(fn(f)=>p.update(p.bind(f.world,p.animated(f.program),None),f.world,4f64).world);
    let plain=view.fold(fn(v)=>p.framePalette(v,look.empty(),None,true,false),fn(e)=>Err(e)).map(fn(f)=>look.gradePalette(f.grade));
    let curved=view.fold(fn(v)=>p.framePalette(v,redCurve(),None,true,false),fn(e)=>Err(e)).map(fn(f)=>look.gradePalette(f.grade));
    let base=scene.map(fn(f)=>f.world.scene.palette).fold(fn(words)=>words,fn(e)=>[]);
    let first=resolved(base);
    let end=plain.fold(fn(words)=>stats.compareDistributions(first,resolved(words),stats.defaults()),fn(e)=>Err(e));
    let grade=curved.fold(fn(words)=>stats.compareDistributions(first,resolved(words),stats.defaults()),fn(e)=>Err(e));
    return plain!=curved && plain.map(fn(words)=>words.take(5))==Ok([0x010103,0x090618,0x292143,0x755d9f,0xa57fd3]) &&
        curved.map(fn(words)=>words.take(5))==Ok([0x000103,0x020618,0x082143,0x175d9f,0x217fd3]) &&
        end.map(fn(v)=>v.reference.hue.map(fn(row)=>row.pixels))==Ok([0,0,0,0,0,0,4062,0,0,0,0,0,2338]) &&
        end.map(fn(v)=>v.studio.hue.map(fn(row)=>row.pixels))==Ok([0,0,0,0,0,0,0,0,1360,2702,0,0,2338]) &&
        grade.map(fn(v)=>v.studio.hue.map(fn(row)=>row.pixels))==Ok([0,0,0,0,0,0,0,2886,1176,0,0,0,2338]) &&
        end.map(fn(v)=>v.differences.tones.accents)==Ok(0f64) &&
        grade.map(fn(v)=>v.differences.tones.accents)==Ok(2702f64/6400f64);
}
fn invalidInputs(f:Setup)->List<Option<String>> {
    let source=p.fixed(f.cyan);
    let input=mapped(f);
    let missing=empty([0,1],[roles.role("masonry",[2])]);
    let targets:Option<List<p.Link>>=Some([p.link("masonry","primary")]);
    return [p.bind(empty([],[]),source,None).issue,p.bind(empty(c.series(65),[]),source,None).issue,
        p.bind(empty([16777216],[]),source,None).issue,p.bind(input,p.fixed(f.violet),None).issue,
        p.bind(input,source,Some([])).issue,p.bind(input,source,targets).issue,p.bind(missing,source,targets).issue,
        p.bind(input,source,Some([p.link("wall","mystery")])).issue];
}
fn test_bad_world_sizes_colors_and_role_mappings()->Bool {
    let errors=setup().map(fn(f)=>invalidInputs(f));
    let size:Option<String>=Some("Binding needs 1 to 64 packed world swatches");
    let role:Option<String>=Some("Unknown mapped role or invalid world role slots");
    let valid=setup().map(fn(f)=>p.bind(f.world,p.fixed(f.cyan),None).issue);
    return valid==Ok(None) && errors==Ok([size,size,size,Some("World palette must match the first recipe or have a role mapping"),
        Some("Binding roles must map world role names to recipe role names"),role,role,role]);
}
fn test_sixty_four_slots_singleton_midpoint_and_partial_grade_fallback()->Bool {
    let input=empty(c.series(64),[roles.role("wall",[63])]);
    let mapping:Option<List<p.Link>>=Some([p.link("wall","primary")]);
    let view=setup().map(fn(f)=>p.bind(input,p.fixed(f.violet),mapping).world);
    let slots=view.map(fn(v)=>[word(v,0),word(v,62),word(v,63)]);
    return view.map(fn(v)=>length(grade(v)))==Ok(192) && slots==Ok([0,62,0xa57fd3]) &&
        view.map(fn(v)=>v.scene.palette)==Ok(c.series(64)) && input.anim.grade==None;
}
fn test_recipe_and_animation_sources_expose_seekable_samples_and_role_defaults()->Bool {
    let fixture=setup();
    let static=fixture.map(fn(f)=>p.sample(p.fixed(f.violet),1f64)==Ok(p.Sample.Recipe(f.violet)));
    let moving=fixture.map(fn(f)=>p.sample(p.animated(f.program),7f64)==animation.sample(f.program,7f64).map(fn(v)=>p.Sample.Frame(v)));
    let base=fixture.map(fn(f)=>p.World{..f.world,paletteRoles:None});
    let view=fixture.map(fn(f)=>p.bind(withGrade(p.World{..f.world,paletteRoles:None},[0.0]),p.animated(f.program),None).world);
    return static==Ok(true) && moving==Ok(true) && base.map(fn(v)=>v.paletteRoles)==Ok(None) &&
        view.map(fn(v)=>v.paletteRoles)==fixture.map(fn(f)=>Some(f.cyan.roles)) &&
        view.map(fn(v)=>length(grade(v)))==Ok(45) && view.map(fn(v)=>word(v,4))==Ok(0x4caaa7);
}
