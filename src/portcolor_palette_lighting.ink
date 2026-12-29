module Studio.PaletteLighting;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_roles.ink" as r;

enum Hint {Index(u32),Color(List<f64>),}
pub fn index(i:u32)->Hint {return Hint.Index(i);}
pub fn color(rgb:List<f64>)->Hint {return Hint.Color(rgb);}
record Material {name:String,base:Hint,preset:Option<String>,bounce:Option<Hint>,candidates:Option<List<u32>>,}
pub fn material(name:String,base:Hint)->Material {
    return Material{name:name,base:base,preset:None,bounce:None,candidates:None};
}
record Definition {palette:List<List<f64>>,roles:List<r.Role>,materials:List<Material>,}
record Swatches {shadow:u32,bounce:u32,halfShade:u32,base:u32,highlight:u32,neutralizer:u32,}
record DraftRamp {name:String,swatches:Swatches,positions:List<f64>,interpolation:String,}
record Draft {format:String,version:u32,palette:List<String>,roles:List<r.Role>,ramps:List<DraftRamp>,}
record Ramp {role:String,positions:List<f64>,interpolation:String,}
record Approval {palette:List<u32>,roles:List<r.Role>,ramps:List<Ramp>,}
pub fn tones()->List<String> {return ["shadow","bounce","half-shade","base","highlight","neutralizer"];}
pub fn slots(s:Swatches)->List<u32> {return [s.shadow,s.bounce,s.halfShade,s.base,s.highlight,s.neutralizer];}
record Preset {levels:List<f64>,chroma:List<f64>,positions:List<f64>,}
fn known(name:String)->Bool {return name=="cloth" || name=="iron" || name=="stone" || name=="skin";}
fn preset(name:String)->Preset {
    if name=="cloth" {
        return Preset{levels:[0.54f64,0.68f64,0.85f64,0.40f64],chroma:[0.82f64,0.70f64,0.96f64,0.65f64],
            positions:[0f64,0.20f64,0.47f64,0.74f64,1f64]};
    }
    if name=="iron" {
        return Preset{levels:[0.43f64,0.62f64,0.80f64,0.76f64],chroma:[0.62f64,0.60f64,0.76f64,0.40f64],
            positions:[0f64,0.15f64,0.38f64,0.70f64,1f64]};
    }
    if name=="skin" {
        return Preset{levels:[0.61f64,0.73f64,0.88f64,0.38f64],chroma:[1.10f64,0.95f64,1.04f64,0.68f64],
            positions:[0f64,0.21f64,0.49f64,0.75f64,1f64]};
    }
    return Preset{levels:[0.50f64,0.66f64,0.84f64,0.48f64],chroma:[0.77f64,0.63f64,0.89f64,0.59f64],
        positions:[0f64,0.23f64,0.49f64,0.73f64,1f64]};
}
fn check(palette:List<List<f64>>,roles:List<r.Role>)->Result<Bool,String> {
    let count=length(palette);
    if count==0 || count>48 {return Err("Lighting ramps need 1–48 source swatches");}
    if !c.checked(palette) {return Err("Lighting ramp swatches need finite RGB");}
    if !r.unique(roles.map(fn(role)=>role.name)) ||
        !foldl(roles,true,fn(role)=>fn(ok)=>ok && r.name(role.name,true) && r.valid(role.indices,count)) {
        return Err("Existing palette roles need names and valid palette indices");
    }
    return Ok(true);
}
fn hint(value:Hint,lab:List<List<f64>>)->Result<List<f64>,String> {
    return match value {
        Hint.Index(i)=>if i<length(lab) {Ok(lab.at_or(i,[]))} else {Err("Lighting ramp hint is outside the palette")},
        Hint.Color(rgb)=>if c.valid(rgb) {Ok(c.lab(rgb))} else {Err("Lighting ramp hints need finite RGB")},
    };
}
fn part(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn square(x:f64)->f64 {return x*x;}
fn mix(x:f64,y:f64,t:f64)->f64 {return x+(y-x)*t;}
fn distance(a:List<f64>,b:List<f64>)->f64 {
    return 2f64*square(part(a,0)-part(b,0))+square(part(a,1)-part(b,1))+square(part(a,2)-part(b,2));
}
fn neutral(base:List<f64>,rgb:List<f64>)->f64 {
    return 0.6f64*square(part(base,0)-part(rgb,0))+4f64*(square(part(rgb,1))+square(part(rgb,2)));
}
fn nearest(ids:List<u32>,lab:List<List<f64>>,target:List<f64>,gray:Bool)->u32 {
    var chosen:u32=0;
    var error:f64=1e9f64;
    for i in ids {
        let row=lab.at_or(i,[]);
        let d=if gray {neutral(target,row)} else {distance(row,target)};
        if d<error {chosen=i;error=d;}
    }
    return chosen;
}
fn wanted(p:Preset,base:List<f64>,bounce:List<f64>)->List<List<f64>> {
    let l=part(base,0);
    let a=part(base,1);
    let b=part(base,2);
    let y=p.levels;
    let x=p.chroma;
    return [[l*part(y,0),a*part(x,0),b*part(x,0)],
        [l*part(y,1),mix(a*part(x,1),part(bounce,1),0.58f64),mix(b*part(x,1),part(bounce,2),0.58f64)],
        [l*part(y,2),a*part(x,2),b*part(x,2)],base,[mix(l,1f64,part(y,3)),a*part(x,3),b*part(x,3)]];
}
record Chain {error:f64,indices:List<u32>,}
fn absent()->Chain {return Chain{error:1e9f64,indices:[]};}
fn best(a:Chain,b:Chain)->Chain {return if b.error<a.error {b} else {a};}
// With candidates ordered by lightness, all earlier slots are legal
// predecessors. Only a repeat of the current slot pays the reuse penalty.
// A running minimum therefore preserves the first tie in linear time.
fn advance(prior:List<Chain>,ids:List<u32>,lab:List<List<f64>>,goal:List<f64>,base:u32,fixed:Bool)->List<Chain> {
    var prefix:Chain=absent();
    var out:Buffer<Chain>=Buffer.empty();
    var i:u32=0;
    for slot in ids {
        let same=prior.at_or(i,absent());
        let from=best(prefix,Chain{..same,error:same.error+0.006f64});
        let valid=(!fixed || slot==base) && length(from.indices)>0;
        let next=Chain{error:from.error+distance(lab.at_or(slot,[]),goal),indices:from.indices.concat([slot])};
        out=out.push(if valid {next} else {absent()});
        prefix=best(prefix,same);
        i=i+1;
    }
    return out.freeze();
}
fn orderedRamp(lab:List<List<f64>>,candidates:List<u32>,goals:List<List<f64>>,base:u32)->Swatches {
    let order=c.order(candidates.map(fn(i)=>part(lab.at_or(i,[]),0)));
    let ids=order.map(fn(i)=>candidates.at_or(i,0));
    let initial=ids.map(fn(i)=>Chain{error:distance(lab.at_or(i,[]),goals.at_or(0,[])),indices:[i]});
    let final=repeat_until(4,initial,fn(rows)=>false,fn(i)=>fn(rows)=>advance(rows,ids,lab,goals.at_or(i+1,[]),base,i==2));
    let selected=foldl(final,absent(),fn(row)=>fn(prior)=>best(prior,row)).indices;
    return Swatches{shadow:selected.at_or(0,0),bounce:selected.at_or(1,0),halfShade:selected.at_or(2,0),
        base:selected.at_or(3,0),highlight:selected.at_or(4,0),neutralizer:nearest(candidates,lab,lab.at_or(base,[]),true)};
}
fn contains(ids:List<u32>,i:u32)->Bool {return length(ids.filter(fn(slot)=>slot==i))>0;}
fn suggestOne(m:Material,lab:List<List<f64>>)->Result<DraftRamp,String> {
    if !r.name(m.name,true) {return Err("Lighting material needs a valid name");}
    let style=m.preset.fold(fn(s)=>s,fn(n)=>if known(m.name) {m.name} else {"stone"});
    if !known(style) {return Err("Lighting preset must be cloth, iron, stone or skin");}
    let available=c.series(length(lab));
    let source=m.candidates.fold(fn(ids)=>ids,fn(n)=>available);
    if !r.valid(source,length(lab)) {return Err("Lighting candidates must be nonempty source palette indices");}
    let ids=available.filter(fn(i)=>contains(source,i));
    let wantedBase=hint(m.base,lab)?;
    let base=match m.base {Hint.Index(i)=>i,Hint.Color(rgb)=>nearest(ids,lab,wantedBase,false),};
    if !contains(ids,base) {return Err(string_concat(m.name," base must be in its candidates"));}
    let v=lab.at_or(base,[]);
    let fallback=[part(v,0),part(v,1)*0.74f64,part(v,2)*0.74f64+0.018f64];
    let bounce=m.bounce.fold(fn(value)=>hint(value,lab),fn(n)=>Ok(fallback))?;
    let p=preset(style);
    let swatches=orderedRamp(lab,ids,wanted(p,v,bounce),base);
    return Ok(DraftRamp{name:m.name,swatches:swatches,positions:p.positions,interpolation:"smooth"});
}
fn append(out:Result<List<DraftRamp>,String>,row:Material,lab:List<List<f64>>)->Result<List<DraftRamp>,String> {
    let prior=out?;
    let ramp=suggestOne(row,lab)?;
    return Ok(prior.concat([ramp]));
}
pub fn suggest(d:Definition)->Result<Draft,String> {
    if length(d.materials)==0 || length(d.materials)>32 || !r.unique(d.materials.map(fn(m)=>m.name)) {
        return Err("Lighting ramps need a palette and 1–32 named materials");
    }
    let checked=check(d.palette,d.roles)?;
    let lab=d.palette.map(fn(rgb)=>c.lab(c.bytes(rgb)));
    let start:Result<List<DraftRamp>,String>=Ok([]);
    let ramps=foldl(d.materials,start,fn(row)=>fn(out)=>append(out,row,lab))?;
    return Ok(Draft{format:"ink-studio/lighting-ramp-draft",version:1,palette:d.palette.map(fn(rgb)=>c.text(rgb)),
        roles:d.roles,ramps:ramps});
}
fn named(row:DraftRamp)->List<r.Role> {
    let ids=slots(row.swatches);
    let diffuse=c.series(5).map(fn(i)=>ids.at_or(i,0));
    let prefix=string_concat(row.name,".");
    let details=tones().map_indexed(fn(i)=>fn(t)=>r.role(string_concat(prefix,t),[ids.at_or(i,0)]));
    return [r.role(row.name,diffuse)].concat(details);
}
fn valid(row:DraftRamp,count:u32)->Result<List<r.Role>,String> {
    if !r.name(row.name,true) || !r.valid(slots(row.swatches),count) {
        return Err(string_concat(string_concat("Lighting draft ",row.name)," needs all six named swatch indices"));
    }
    let mode=row.interpolation;
    if !c.increasing(row.positions,5) || (mode!="step" && mode!="linear" && mode!="smooth") {
        return Err(string_concat(string_concat("Lighting draft ",row.name)," needs five increasing positions and a valid interpolation"));
    }
    return Ok(named(row));
}
fn exportRamp(out:Result<List<r.Role>,String>,row:DraftRamp,count:u32)->Result<List<r.Role>,String> {
    let prior=out?;
    let roles=valid(row,count)?;
    let names=prior.map(fn(v)=>v.name);
    let overlap=roles.filter(fn(role)=>r.has(names,role.name));
    if length(overlap)>0 {return Err(string_concat("Lighting ramp role names overlap at ",overlap.at_or(0,r.role("",[])).name));}
    return Ok(prior.concat(roles));
}
pub fn approve(draft:Draft)->Result<Approval,String> {
    if draft.format!="ink-studio/lighting-ramp-draft" || draft.version!=1 || length(draft.ramps)<1 || length(draft.ramps)>32 {
        return Err("Approval needs a version 1 lighting ramp draft");
    }
    let palette=c.parsePalette(draft.palette)?;
    let checked=check(palette,draft.roles)?;
    let start:Result<List<r.Role>,String>=Ok([]);
    let added=foldl(draft.ramps,start,fn(row)=>fn(out)=>exportRamp(out,row,length(palette)))?;
    let roles=foldl(added,draft.roles,fn(role)=>fn(out)=>r.assign(out,role));
    let ramps=draft.ramps.map(fn(row)=>Ramp{role:row.name,positions:row.positions,interpolation:row.interpolation});
    return Ok(Approval{palette:palette.map(fn(v)=>c.packed(v)),roles:roles,ramps:ramps});
}
