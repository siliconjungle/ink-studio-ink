module Studio.PaletteRecipe;
import "portcolor_palette_path.ink" as p;
import "portcolor_palette_roles.ink" as r;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;
import "js_math.ink" as m;

// Each role has exactly one source. Role resolution and path preview
// resolution are independent, including single-shade roles at the midpoint.
record Anchor {name:String,color:List<f64>,}
record Style {anchor:String,lightness:List<f64>,chromaScale:List<f64>,hueShift:List<f64>,curves:p.Channels,}
record Reference {anchor:String,reference:p.Definition,pivot:f64,strength:f64,hueStrength:f64,}
enum Source {Color(List<f64>),Path(p.Definition),Anchor(Style),Reference(Reference),}
record Role {name:String,steps:u32,source:Source,}
record Definition {anchors:List<Anchor>,roles:List<Role>,background:Option<List<f64>>,}
record Options {roles:Option<List<Role>>,background:Option<List<f64>>,}
pub fn defaults()->Options {return Options{roles:None,background:None};}
pub fn anchor(name:String,color:List<f64>)->Anchor {return Anchor{name:name,color:color};}
pub fn style(key:String)->Style {
    return Style{anchor:key,lightness:[0.14f64,0.94f64],chromaScale:[0.3f64,1f64,0.12f64],
        hueShift:[-16f64,10f64],curves:p.channels()};
}
pub fn shaped(name:String,settings:Style,steps:u32)->Role {
    return Role{name:name,steps:steps,source:Source.Anchor(settings)};
}
pub fn role(name:String,key:String)->Role {return shaped(name,style(key),7);}
pub fn fixed(name:String,color:List<f64>)->Role {return Role{name:name,steps:1,source:Source.Color(color)};}
pub fn pathRole(name:String,profile:p.Definition,steps:u32)->Role {
    return Role{name:name,steps:steps,source:Source.Path(profile)};
}
pub fn reference(name:String,key:String,profile:p.Definition,steps:u32)->Role {
    let input=Reference{anchor:key,reference:profile,pivot:0.5f64,strength:1f64,hueStrength:1f64};
    return Role{name:name,steps:steps,source:Source.Reference(input)};
}
pub fn definition(anchors:List<Anchor>,roles:List<Role>)->Definition {
    return Definition{anchors:anchors,roles:roles,background:None};
}
enum Sampler {Color(List<f64>),Path(p.Profile),}
record Resolved {name:String,steps:u32,sampler:Sampler,}
record Ramp {name:String,colors:List<u32>,}
record Recipe {
    palette:List<u32>,rgb:List<List<f64>>,roles:List<r.Role>,ramps:List<Ramp>,paths:List<Resolved>,definition:Definition,
}
fn validNames(names:List<String>)->Bool {
    return length(names)>0 && length(names)<=32 && r.unique(names) && foldl(names,true,fn(s)=>fn(ok)=>ok && r.name(s,false));
}
fn validate(def:Definition)->Result<Bool,String> {
    if !validNames(def.anchors.map(fn(item)=>item.name)) || !c.checked(def.anchors.map(fn(item)=>item.color)) ||
        !def.background.fold(fn(rgb)=>c.valid(rgb),fn(e)=>true) {
        return Err("Use 1 to 32 named anchors and normalized RGB");
    }
    let names=def.roles.map(fn(item)=>item.name);
    if !validNames(names) || r.has(names,"background") {return Err("Invalid roles or reserved background name");}
    if !foldl(def.roles,true,fn(item)=>fn(ok)=>ok && item.steps>=1 && item.steps<=32) {
        return Err("Role steps must be in [1, 32]");
    }
    let first:u32=1;
    let size=foldl(def.roles,first,fn(item)=>fn(n)=>n+item.steps);
    if size>48 {return Err("Recipes allow up to 48 slots including background");}
    return Ok(true);
}
fn find(anchors:List<Anchor>,key:String)->Result<List<f64>,String> {
    let hits=anchors.filter(fn(a)=>a.name==key);
    if length(hits)!=1 {return Err("Unknown role anchor");}
    return Ok(hits.at_or(0,anchor("",[])).color);
}
fn range(values:List<f64>,n:u32,lo:f64,hi:f64)->Bool {
    return length(values)==n && foldl(values,true,fn(x)=>fn(ok)=>ok && x>=lo && x<=hi);
}
fn smooth(input:Option<p.Channel>,defaults:List<f64>)->Option<p.Channel> {
    return if input!=None {input} else {Some(p.curve([0f64,0.5f64,1f64],defaults,"smooth"))};
}
fn generated(anchors:List<Anchor>,settings:Style,steps:u32)->Result<Sampler,String> {
    let color=find(anchors,settings.anchor)?;
    let a=p.point(color);
    let lo=settings.lightness.at_or(0,0f64);
    let hi=settings.lightness.at_or(1,0f64);
    if !range(settings.lightness,2,0f64,1f64) || lo>hi || !range(settings.chromaScale,3,0f64,8f64) ||
        !range(settings.hueShift,2, -360f64,360f64) {return Err("Invalid role lightness, chroma scale or hue shift");}
    let light=[lo,core.bound(a.at_or(0,0f64),lo,hi),hi];
    let chroma=settings.chromaScale.map(fn(x)=>m.min(1f64,a.at_or(1,0f64)*x));
    let h=a.at_or(2,0f64);
    let hues=[h+settings.hueShift.at_or(0,0f64),h,h+settings.hueShift.at_or(1,0f64)];
    let channels=p.Channels{lightness:smooth(settings.curves.lightness,light),chroma:smooth(settings.curves.chroma,chroma),
        hue:smooth(settings.curves.hue,hues)};
    return p.prepare(p.Definition{..p.absolute(channels),steps:steps}).map(fn(profile)=>Sampler.Path(profile));
}
fn transferred(anchors:List<Anchor>,settings:Reference,steps:u32)->Result<Sampler,String> {
    let color=find(anchors,settings.anchor)?;
    let options=p.Options{steps:steps,pivot:settings.pivot,strength:settings.strength,hueStrength:settings.hueStrength};
    return p.prepare(p.reference(settings.reference,color,options)).map(fn(profile)=>Sampler.Path(profile));
}
fn resolve(anchors:List<Anchor>,item:Role)->Result<Resolved,String> {
    let steps=if item.steps==1 {2} else {item.steps};
    let path:Result<Sampler,String>=match item.source {
        Source.Color(rgb)=>if item.steps==1 && c.valid(rgb) {Ok(Sampler.Color(rgb))} else {Err("A constant role has one normalized color")},
        Source.Path(def)=>p.prepare(def).map(fn(profile)=>Sampler.Path(profile)),
        Source.Anchor(settings)=>generated(anchors,settings,steps),
        Source.Reference(settings)=>transferred(anchors,settings,steps),
    };
    return path.map(fn(sampler)=>Resolved{name:item.name,steps:item.steps,sampler:sampler});
}
fn background(def:Definition)->List<f64> {
    let a=p.point(def.anchors.at_or(0,anchor("",[])).color);
    return def.background.fold(fn(color)=>c.bytes(color),
        fn(e)=>c.bytes(p.encode([0.065f64,m.min(a.at_or(1,0f64),0.018f64),a.at_or(2,0f64)])));
}
fn sample(s:Sampler,t:f64)->List<f64> {
    return match s {Sampler.Color(rgb)=>rgb,Sampler.Path(profile)=>p.sampled(profile,t),};
}
fn shade(i:u32,n:u32)->f64 {return if n==1 {0.5f64} else {f64_from_u32(i)/f64_from_u32(n-1)};}
pub fn ramps(roles:List<r.Role>,words:List<u32>)->List<Ramp> {
    return roles.map(fn(item)=>Ramp{name:item.name,colors:item.indices.map(fn(i)=>words.at_or(i,0))});
}
pub fn ramp(rows:List<Ramp>,name:String)->List<u32> {
    return rows.filter(fn(row)=>row.name==name).at_or(0,Ramp{name:"",colors:[]}).colors;
}
pub fn recipe(def:Definition)->Result<Recipe,String> {
    let valid=validate(def)?;
    let start:Result<List<Resolved>,String>=Ok([Resolved{name:"background",steps:1,sampler:Sampler.Color(background(def))}]);
    let paths=foldl(def.roles,start,fn(item)=>fn(prior)=>prior.fold(fn(rows)=>
        resolve(def.anchors,item).map(fn(entry)=>rows.concat([entry])),fn(e)=>Err(e)))?;
    var palette:List<u32>=[];
    var roles:Buffer<r.Role>=Buffer.empty();
    for item in paths {
        let offset=length(palette);
        let ids=c.series(item.steps);
        let words=ids.map(fn(i)=>c.packed(sample(item.sampler,shade(i,item.steps))));
        palette=palette.concat(words);
        roles=roles.push(r.role(item.name,ids.map(fn(i)=>offset+i)));
    }
    let layout=roles.freeze();
    return Ok(Recipe{palette:palette,rgb:c.palette(palette),roles:layout,ramps:ramps(layout,palette),paths:paths,definition:def});
}
pub fn duotone(primary:List<f64>,accent:List<f64>,options:Options)->Result<Recipe,String> {
    let roles=options.roles.fold(fn(rows)=>rows,fn(e)=>[role("primary","primary"),role("accent","accent")]);
    let anchors=[anchor("primary",primary),anchor("accent",accent)];
    return recipe(Definition{anchors:anchors,roles:roles,background:options.background});
}
fn selectRole(value:Recipe,key:String,t:f64)->Result<Sampler,String> {
    let rows=value.paths.filter(fn(item)=>item.name==key);
    if length(rows)!=1 {return Err("Unknown palette role");}
    if !is_finite(t) {return Err("Shade must be finite");}
    return Ok(rows.at_or(0,Resolved{name:"",steps:0,sampler:Sampler.Color([])}).sampler);
}
pub fn sampleRole(value:Recipe,key:String,t:f64)->Result<List<f64>,String> {
    let s=selectRole(value,key,t)?;
    return Ok(sample(s,t));
}
record Inspection {role:String,shade:f64,requested:List<f64>,mapped:List<f64>,rgb:List<f64>,hex:u32,gamutMapped:Bool,}
fn fixedInspection(rgb:List<f64>)->p.Inspection {
    let point=p.point(rgb);
    return p.Inspection{requested:point,mapped:point,rgb:rgb,hex:c.packed(rgb),gamutMapped:false};
}
pub fn inspectRole(value:Recipe,key:String,t:f64)->Result<Inspection,String> {
    let s=selectRole(value,key,t)?;
    let detail:Result<p.Inspection,String>=match s {
        Sampler.Color(rgb)=>Ok(fixedInspection(rgb)),
        Sampler.Path(profile)=>p.describe(profile,t),
    };
    let info=detail?;
    return Ok(Inspection{role:key,shade:core.sat(t),requested:info.requested,mapped:info.mapped,
        rgb:info.rgb,hex:info.hex,gamutMapped:info.gamutMapped});
}
pub fn snapshot(value:Recipe)->Definition {return value.definition;}
