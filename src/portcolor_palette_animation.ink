module Studio.PaletteAnimation;
import "portcolor_palette.ink" as k;
import "portcolor_palette_path.ink" as p;
import "portcolor_palette_recipe.ink" as recipe;
import "portcolor_palette_roles.ink" as r;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;

record Key {time:f64,recipe:recipe.Definition,}
pub fn key(seconds:f64,value:recipe.Recipe)->Key {
    return Key{time:seconds,recipe:recipe.snapshot(value)};
}
record Definition {keys:List<Key>,playback:String,space:String,hue:String,interpolation:String,}
pub fn definition(keys:List<Key>)->Definition {
    return Definition{keys:keys,playback:"clamp",space:"lch",hue:"short",interpolation:"smooth"};
}
record Animation {
    duration:f64,roles:List<r.Role>,keyTimes:List<f64>,palettes:List<List<u32>>,definition:Definition,
}
record Frame {
    time:f64,phase:f64,palette:List<u32>,rgb:List<List<f64>>,roles:List<r.Role>,ramps:List<recipe.Ramp>,
}
fn validTimes(times:List<f64>)->Bool {
    var prior:f64= -1f64;
    var ok:Bool=times.at_or(0,1f64)==0f64;
    for time in times {
        ok=ok && time>prior && time<=1000000000f64;
        prior=time;
    }
    return ok;
}
// The first recipe owns the output layout. Later recipes may be authored
// in any order, but every name must retain exactly its original shade count.
record Aligned {roles:List<r.Role>,words:List<List<u32>>,}
fn align(current:Aligned,entry:Key)->Result<Aligned,String> {
    let value=recipe.recipe(entry.recipe)?;
    if length(current.roles)==0 {return Ok(Aligned{roles:value.roles,words:[value.palette]});}
    var valid:Bool=length(value.roles)==length(current.roles);
    var next:Buffer<u32>=Buffer.empty();
    for role in current.roles {
        let ids=r.indices(value.roles,role.name);
        valid=valid && length(ids)==length(role.indices);
        for id in ids {next=next.push(value.palette.at_or(id,0));}
    }
    if !valid {return Err("Animated roles and shade counts must stay constant");}
    return Ok(Aligned{roles:current.roles,words:current.words.concat([next.freeze()])});
}
pub fn animate(def:Definition)->Result<Animation,String> {
    let n=length(def.keys);
    if n<2 || n>128 || !r.has(["clamp","loop","pingpong"],def.playback) ||
        !r.has(["lab","lch"],def.space) || !p.validHue(def.hue) || !p.validMode(def.interpolation) {
        return Err("Invalid palette animation settings");
    }
    let times=def.keys.map(fn(entry)=>entry.time);
    if !validTimes(times) {return Err("Animation keys must increase from time zero through at most 1e9 seconds");}
    let initial:Result<Aligned,String>=Ok(Aligned{roles:[],words:[]});
    let output=foldl(def.keys,initial,fn(entry)=>fn(prior)=>prior.fold(fn(v)=>align(v,entry),fn(e)=>Err(e)))?;
    // Recipe frames are RGB8. Distinct byte values cannot pass the loop's
    // sub-byte matching threshold, so compare aligned words exactly.
    if def.playback=="loop" && output.words.at_or(0,[])!=output.words.at_or(n-1,[]) {
        return Err("Loop endpoints must match");
    }
    return Ok(Animation{duration:times.at_or(n-1,0f64),roles:output.roles,keyTimes:times,
        palettes:output.words,definition:def});
}
fn interpolate(a:List<f64>,b:List<f64>,t:f64,space:String,hue:String)->List<f64> {
    if t==0f64 {return a;}
    if t==1f64 {return b;}
    if space=="lab" {
        let left=c.lab(a);
        let right=c.lab(b);
        return c.gamut(left.map_indexed(fn(i)=>fn(x)=>core.blend(x,right.at_or(i,0f64),t)));
    }
    let start=p.point(a);
    let end=p.point(b);
    return p.encode(k.interpolate(start.at_or(0,0f64),start.at_or(1,0f64),start.at_or(2,0f64),
        end.at_or(0,0f64),end.at_or(1,0f64),end.at_or(2,0f64),t,hue));
}
pub fn sample(program:Animation,seconds:f64)->Result<Frame,String> {
    if !is_finite(seconds) {return Err("Animation time must be finite");}
    let phase=k.phase(seconds,program.duration,program.definition.playback);
    let times=program.keyTimes;
    let high=core.segment(times,phase,length(times));
    let low=if high==0 {0} else {high-1};
    let t=p.weight(times.at_or(low,0f64),times.at_or(high,0f64),phase,program.definition.interpolation);
    let a=program.palettes.at_or(low,[]);
    let b=program.palettes.at_or(high,[]);
    let space=program.definition.space;
    let hue=program.definition.hue;
    let rgb=a.map_indexed(fn(i)=>fn(word)=>interpolate(c.rgb(word),c.rgb(b.at_or(i,0)),t,space,hue));
    let palette=rgb.map(fn(color)=>c.packed(color));
    return Ok(Frame{time:seconds,phase:phase,palette:palette,rgb:rgb,roles:program.roles,ramps:recipe.ramps(program.roles,palette)});
}
pub fn snapshot(program:Animation)->Definition {return program.definition;}
