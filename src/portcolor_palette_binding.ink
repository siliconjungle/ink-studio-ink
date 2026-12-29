module Studio.PaletteBinding;
import "portcolor_palette.ink" as k;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_roles.ink" as r;
import "portcolor_palette_recipe.ink" as recipe;
import "portcolor_palette_animation.ink" as animation;
import "splat_builder.ink" as builder;
import "animation_presentation.ink" as presentation;
import "pixel_look_settings.ink" as settings;
import "pixel_look.ink" as look;
import "std:json" as j;
import "js_math.ink" as math;

// A world view retains the native geometry, current presentation state,
// optional palette roles and caller-owned metadata. The owner passes the
// latest source view on each update so removed fields disappear as well.
record World {
    scene:builder.World,paletteRoles:Option<List<r.Role>>,anim:presentation.World,metadata:List<j.Member>,
}
pub fn world(scene:builder.World,roles:Option<List<r.Role>>)->World {
    let anim=presentation.World{kick:None,zoom:None,bars:None,grade:None};
    return World{scene:scene,paletteRoles:roles,anim:anim,metadata:[]};
}
enum Program {Recipe(recipe.Recipe),Animation(animation.Animation),}
enum Sample {Recipe(recipe.Recipe),Frame(animation.Frame),}
pub fn fixed(value:recipe.Recipe)->Program {return Program.Recipe(value);}
pub fn animated(value:animation.Animation)->Program {return Program.Animation(value);}
pub fn sample(source:Program,seconds:f64)->Result<Sample,String> {
    return match source {
        Program.Recipe(value)=>Ok(Sample.Recipe(value)),
        Program.Animation(program)=>animation.sample(program,seconds).map(fn(frame)=>Sample.Frame(frame)),
    };
}
fn keyTimes(source:Program)->List<f64> {
    return match source {Program.Recipe(value)=>[0f64],Program.Animation(program)=>program.keyTimes,};
}
fn colors(value:Sample)->List<List<f64>> {
    return match value {Sample.Recipe(v)=>v.rgb,Sample.Frame(v)=>v.rgb,};
}
fn roles(value:Sample)->List<r.Role> {
    return match value {Sample.Recipe(v)=>v.roles,Sample.Frame(v)=>v.roles,};
}
fn palette(value:Sample)->List<u32> {
    return match value {Sample.Recipe(v)=>v.palette,Sample.Frame(v)=>v.palette,};
}

record Link {from:String,to:String,}
pub fn link(from:String,to:String)->Link {return Link{from:from,to:to};}
record Assignment {slot:u32,left:u32,right:u32,t:f64,}
record Layout {
    base:List<u32>,initial:List<r.Role>,tracked:List<r.Role>,assignments:List<Assignment>,mapped:List<Bool>,partial:Bool,
}
fn assignment(slot:u32,i:u32,count:u32,ids:List<u32>)->Assignment {
    let shade=if count==1 {0.5f64} else {f64_from_u32(i)/f64_from_u32(count-1)};
    let pins=k.shade(shade,f64_from_u32(length(ids)));
    return Assignment{slot:slot,left:ids.at_or(c.index(pins.at_or(0,0f64)),0),
        right:ids.at_or(c.index(pins.at_or(1,0f64)),0),t:pins.at_or(2,0f64)};
}
fn mappedLayout(base:List<u32>,provided:List<r.Role>,initial:List<r.Role>,links:List<Link>)->Result<Layout,String> {
    if length(links)==0 || !r.unique(links.map(fn(row)=>row.from)) || !r.unique(provided.map(fn(row)=>row.name)) {
        return Err("Binding roles must map world role names to recipe role names");
    }
    var valid:Bool=true;
    var tracked:Buffer<r.Role>=Buffer.empty();
    var assignments:Buffer<Assignment>=Buffer.empty();
    var mapped:Buffer<Bool>=buffer_fill(length(base),false);
    for row in links {
        let slots=r.indices(provided,row.from);
        let ids=r.indices(initial,row.to);
        valid=valid && r.name(row.from,false) && r.name(row.to,false) && r.valid(slots,length(base)) && length(ids)>0;
        if valid {
            tracked=tracked.push(r.role(row.from,slots));
            var i:u32=0;
            for slot in slots {
                assignments=assignments.push(assignment(slot,i,length(slots),ids));
                mapped=mapped.set(slot,true);
                i=i+1;
            }
        }
    }
    if !valid {return Err("Unknown mapped role or invalid world role slots");}
    let active=mapped.freeze();
    return Ok(Layout{base:base,initial:initial,tracked:tracked.freeze(),assignments:assignments.freeze(),
        mapped:active,partial:length(active.filter(fn(hit)=>!hit))>0});
}
fn layout(input:World,source:Program,links:Option<List<Link>>)->Result<Layout,String> {
    let base=input.scene.palette;
    if length(base)==0 || length(base)>64 || length(base.filter(fn(word)=>word>16777215))>0 {
        return Err("Binding needs 1 to 64 packed world swatches");
    }
    let first=sample(source,0f64)?;
    let initial=roles(first);
    if links!=None {
        let provided=input.paletteRoles.fold(fn(values)=>values,fn(e)=>[]);
        return mappedLayout(base,provided,initial,links.fold(fn(values)=>values,fn(e)=>[]));
    }
    if base!=palette(first) {return Err("World palette must match the first recipe or have a role mapping");}
    let same=c.series(length(base)).map(fn(i)=>Assignment{slot:i,left:i,right:i,t:0f64});
    return Ok(Layout{base:base,initial:initial,tracked:[],assignments:same,
        mapped:buffer_fill(length(base),true).freeze(),partial:false});
}
fn layoutsMatch(plan:Layout,input:World)->Bool {
    let current=input.paletteRoles.fold(fn(values)=>values,fn(e)=>[]);
    return foldl(plan.tracked,true,fn(row)=>fn(ok)=>ok && r.indices(current,row.name)==row.indices);
}
fn matches(a:List<f64>,b:List<f64>)->Bool {
    return math.abs(a.at_or(0,0f64)-b.at_or(0,0f64))<1e-6f64 &&
        math.abs(a.at_or(1,0f64)-b.at_or(1,0f64))<1e-6f64 &&
        math.abs(a.at_or(2,0f64)-b.at_or(2,0f64))<1e-6f64;
}
fn store(data:Buffer<f32>,slot:u32,rgb:List<f64>)->Buffer<f32> {
    return data.set(3*slot,f32_from_f64(rgb.at_or(0,0f64))).set(3*slot+1,f32_from_f64(rgb.at_or(1,0f64)))
        .set(3*slot+2,f32_from_f64(rgb.at_or(2,0f64)));
}
fn read(grade:List<f32>,i:u32)->List<f64> {
    return [f64_from_f32(grade.at_or(i*3,0.0)),f64_from_f32(grade.at_or(i*3+1,0.0)),f64_from_f32(grade.at_or(i*3+2,0.0))];
}
record Scratch {data:Buffer<f32>,issue:Option<String>,}
fn unmapped(data:Buffer<f32>,plan:Layout,prior:Option<List<f32>>)->Scratch {
    if !plan.partial {return Scratch{data:data,issue:None};}
    let grade=prior.fold(fn(values)=>values,fn(e)=>[]);
    if prior!=None && (length(grade)<length(plan.base)*3 || !foldl(grade,true,fn(x)=>fn(ok)=>ok && is_finite(f64_from_f32(x)))) {
        return Scratch{data:data,issue:Some("Invalid prior grade")};
    }
    var scratch:Buffer<f32>=data;
    var i:u32=0;
    for word in plan.base {
        if !plan.mapped.at_or(i,false) {
            scratch=store(scratch,i,if prior==None {c.rgb(word)} else {read(grade,i)});
        }
        i=i+1;
    }
    return Scratch{data:scratch,issue:None};
}
fn assign(data:Buffer<f32>,plan:Layout,rgb:List<List<f64>>)->Scratch {
    var seen:Map<u32,List<f64>>=Map.empty();
    var scratch:Buffer<f32>=data;
    var valid:Bool=true;
    for row in plan.assignments {
        let color=animation.interpolate(rgb.at_or(row.left,[]),rgb.at_or(row.right,[]),row.t,"lch","short");
        let prior=seen.get_or(row.slot,[]);
        valid=valid && (length(prior)==0 || matches(prior,color));
        seen=seen.set(row.slot,color);
        scratch=store(scratch,row.slot,color);
    }
    let issue:Option<String>=if valid {None} else {Some("Overlapping role mappings disagree on a palette slot")};
    return Scratch{data:scratch,issue:issue};
}
// Packed splats only identify the source RGB. Check aliases after float32
// rounding, while overlapping assignments above compare the original RGB.
fn aliases(data:Buffer<f32>,base:List<u32>)->Scratch {
    var seen:Map<u32,List<f64>>=Map.empty();
    var i:u32=0;
    var valid:Bool=true;
    for word in base {
        let rgb=[f64_from_f32(data.at_or(i,0.0)),f64_from_f32(data.at_or(i+1,0.0)),f64_from_f32(data.at_or(i+2,0.0))];
        let prior=seen.get_or(word,[]);
        if length(prior)==0 {seen=seen.set(word,rgb);}
        else {valid=valid && matches(prior,rgb);}
        i=i+3;
    }
    let issue:Option<String>=if valid {None} else {Some("Duplicate source colors cannot animate to different colors")};
    return Scratch{data:data,issue:issue};
}
fn fill(data:Buffer<f32>,plan:Layout,prior:Option<List<f32>>,frame:Result<Sample,String>)->Scratch {
    let table:Result<List<List<f64>>,String>=frame.map(fn(value)=>colors(value));
    let error:Option<String>=table.fold(fn(v)=>None,fn(e)=>Some(e));
    if error!=None {return Scratch{data:data,issue:error};}
    let initial=unmapped(data,plan,prior);
    if initial.issue!=None {return initial;}
    let changed=assign(initial.data,plan,table.fold(fn(v)=>v,fn(e)=>[]));
    if changed.issue!=None {return changed;}
    return aliases(changed.data,plan.base);
}

// Thread the same two affine buffers through every seek. The world exposes
// an immutable grade snapshot to existing animation and frame readers.
// On failure the previous grade and view remain available for another seek.
record Binding {
    source:Program,plan:Option<Layout>,world:World,grade:Buffer<f32>,scratch:Buffer<f32>,issue:Option<String>,
}
fn publish(binding:Binding,input:World,plan:Layout)->Binding {
    var grade:Buffer<f32>=binding.grade;
    var values:Buffer<f32>=Buffer.empty();
    for i in c.series(length(plan.base)*3) {
        let x=binding.scratch.at_or(i,0.0);
        grade=grade.set(i,x);
        values=values.push(x);
    }
    let anim=presentation.World{..input.anim,grade:Some(values.freeze())};
    let names:Option<List<r.Role>>=if input.paletteRoles==None {Some(plan.initial)} else {input.paletteRoles};
    let view=World{..input,anim:anim,paletteRoles:names};
    return Binding{source:binding.source,plan:Some(plan),world:view,grade:grade,scratch:binding.scratch,issue:None};
}
pub fn update(binding:Binding,input:World,seconds:f64)->Binding {
    if binding.plan==None {return binding;}
    if !is_finite(seconds) {return Binding{..binding,issue:Some("Binding time must be finite")};}
    let plan=binding.plan.fold(fn(v)=>v,fn(e)=>Layout{base:[],initial:[],tracked:[],assignments:[],mapped:[],partial:false});
    if input.scene.palette!=plan.base {return Binding{..binding,issue:Some("Source palette layout changed, rebind it")};}
    if !layoutsMatch(plan,input) {return Binding{..binding,issue:Some("Source role layout changed, rebind it")};}
    let trial=fill(binding.scratch,plan,input.anim.grade,sample(binding.source,seconds));
    let next=Binding{source:binding.source,plan:binding.plan,world:binding.world,grade:binding.grade,scratch:trial.data,issue:trial.issue};
    if trial.issue!=None {return next;}
    return publish(next,input,plan);
}
fn failed(input:World,source:Program,why:Option<String>)->Binding {
    return Binding{source:source,plan:None,world:input,grade:Buffer.empty(),scratch:Buffer.empty(),issue:why};
}
fn start(input:World,source:Program,plan:Layout)->Binding {
    let n=length(plan.base)*3;
    let initial=Scratch{data:buffer_fill(n,0.0),issue:None};
    let checked=fold_until(keyTimes(source),initial,fn(time)=>fn(s)=>s.issue!=None,
        fn(time)=>fn(s)=>fill(s.data,plan,input.anim.grade,sample(source,time)));
    if checked.issue!=None {return failed(input,source,checked.issue);}
    let binding=Binding{source:source,plan:Some(plan),world:input,grade:buffer_fill(n,0.0),scratch:checked.data,issue:None};
    return update(binding,input,0f64);
}
pub fn bind(input:World,source:Program,links:Option<List<Link>>)->Binding {
    return match layout(input,source,links) {
        Ok(plan)=>start(input,source,plan),
        Err(reason)=>failed(input,source,Some(reason)),
    };
}
// Feed the ordinary frame palette pass so authored curves and grade
// suppression follow the same ordering as other presentation effects.
pub fn framePalette(view:World,plan:look.Plan,tone:Option<look.Tone>,grading:Bool,ignoreGrade:Bool)->Result<settings.Frame,String> {
    let grade=view.anim.grade.fold(fn(v)=>v,fn(e)=>[]);
    let rgb=c.series(quot_or(length(grade),3,0)).map(fn(i)=>look.triple(read(grade,i)));
    return settings.framePalette(view.scene.palette,rgb,plan,tone,grading,ignoreGrade);
}
