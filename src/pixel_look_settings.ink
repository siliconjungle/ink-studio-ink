module Studio.PixelLookSettings;
import "std:json" as j;
import "pixel_values.ink" as v;
import "pixel_labels.ink" as labels;
import "pixel_look.ink" as look;
import "surface_look.ink" as surface;
import "surface_palette.ink" as pal;
import "render_color_stages.ink" as stage;

// Keep authored settings at the boundary. Prepared tones and remaps can
// be retained across frames without traversing the source document again.
fn stops(raw:j.Json)->List<look.Stop> {
    let rows=v.items(raw);
    if length(rows)<2 || length(rows)>48 {return [];}
    var out:Buffer<look.Stop>=Buffer.empty();
    for row in rows {
        let pair=v.items(row);
        let at=v.number(pair.at_or(0,j.null()));
        let color=pal.literal(v.text(pair.at_or(1,j.null()))).fold(fn(x)=>x,fn(e)=>16777216);
        out=out.push(look.Stop{at:at,color:choose(length(pair)==2,color,16777216)});
    }
    return out.freeze();
}
pub fn toneSettings(raw:j.Json)->Result<Option<look.Settings>,String> {
    if raw==j.boolean(false) {return Ok(None);}
    let base=look.stipple();
    if raw==j.text("stipple") {return Ok(Some(base));}
    let fields=v.fields(raw);
    if !j.members(raw).fold(fn(x)=>true,fn(e)=>false) ||
        !v.only(fields,["preset","pattern","seed","amount","cutoff","preserveDots","stops"]) {
        return Err("Expected stipple or a tone settings object");
    }
    if v.has(fields,"preset") && v.text(v.get(fields,"preset"))!="stipple" {return Err("Unknown tone preset");}
    if v.has(fields,"preserveDots") && !j.as_boolean(v.get(fields,"preserveDots")).fold(fn(x)=>true,fn(e)=>false) {
        return Err("Tone preserveDots must be a boolean");
    }
    let pattern=if v.has(fields,"pattern") {v.text(v.get(fields,"pattern"))} else {base.pattern};
    let ramp=if v.has(fields,"stops") {stops(v.get(fields,"stops"))} else {base.stops};
    let settings=look.Settings{cutoff:surface.value(fields,"cutoff",base.cutoff),pattern:pattern,
        amount:surface.value(fields,"amount",base.amount),seed:surface.value(fields,"seed",base.seed),
        preserveDots:v.flag(fields,"preserveDots",base.preserveDots),stops:ramp};
    if !look.valid(settings) {return Err("Invalid tone settings");}
    return Ok(Some(settings));
}
pub fn prepareTone(raw:j.Json)->Result<Option<look.Tone>,String> {
    let s=toneSettings(raw)?;
    if s==None {return Ok(None);}
    let t=look.prepareTone(s.fold(fn(x)=>x,fn(unit)=>look.stipple()))?;
    return Ok(Some(t));
}

// A numeric source denotes a slot. A numeric destination denotes RGB24.
// Role names, dotted stops and duplicate hex matches use the same
// selector as SurfaceLook. A destination must resolve to one colour.
fn target(p:surface.Palette,x:j.Json)->u32 {
    let name=v.text(x);
    if name=="" {return v.word(x,16777215);}
    let literal=pal.literal(name);
    if literal!=None {return literal.fold(fn(w)=>w,fn(unit)=>16777216);}
    if labels.byte(name,0)==35 || !labels.present(name) {return 16777216;}
    let slots=surface.roleSlots(p.roles,name);
    if length(slots)!=1 {return 16777216;}
    return p.colors.at_or(v.word(slots.at_or(0,j.null()),4294967295),16777216);
}
fn selectors(p:surface.Palette,x:j.Json)->List<u32> {
    let slots=surface.selectSlots(p,x);
    return slots.map(fn(a)=>v.word(a,4294967295));
}
pub fn prepareRemap(palette:List<u32>,roles:j.Json,raw:j.Json)->Result<look.Remap,String> {
    if raw==j.boolean(false) {return Ok(look.empty().remap);}
    let fields=v.fields(raw);
    let rules=v.get(fields,"rules");
    let locks=if v.has(fields,"protect") {v.get(fields,"protect")} else {j.array([])};
    if !v.only(fields,["rules","protect"]) || !j.elements(rules).fold(fn(a)=>length(a)<=1024,fn(e)=>false) ||
        !j.elements(locks).fold(fn(a)=>length(a)<=1024,fn(e)=>false) {return Err("Invalid display palette remap");}
    let p=surface.Palette{colors:palette,roles:v.fields(roles)};
    let targets=expand(p,v.items(rules))?;
    let locked=protectedSlots(p,v.items(locks))?;
    return Ok(resolve(palette,targets,locked));
}
fn expand(p:surface.Palette,rules:List<j.Json>)->Result<List<u32>,String> {
    let palette=p.colors;
    var valid:Bool=length(palette)>0;
    for word in palette {valid=valid && word<=16777215;}
    var targets:Buffer<u32>=buffer_fill(length(palette),16777216);
    for row in rules {
        let pair=v.fields(row);
        let output=target(p,v.get(pair,"to"));
        let slots=selectors(p,v.get(pair,"from"));
        valid=valid && v.only(pair,["from","to"]) && output<=16777215 && length(slots)>0;
        for slot in slots {
            valid=valid && slot<length(palette);
            if valid {targets=targets.set(slot,output);}
        }
    }
    if !valid {return Err("Invalid palette, selector or remap target");}
    return Ok(targets.freeze());
}
fn protectedSlots(p:surface.Palette,locks:List<j.Json>)->Result<List<Bool>,String> {
    let palette=p.colors;
    var valid:Bool=true;
    var locked:Buffer<Bool>=buffer_fill(length(palette),false);
    for selector in locks {
        let slots=selectors(p,selector);
        valid=valid && length(slots)>0;
        for slot in slots {
            valid=valid && slot<length(palette);
            if valid {locked=locked.set(slot,true);}
        }
    }
    if !valid {return Err("Invalid palette, selector or remap target");}
    return Ok(locked.freeze());
}
fn resolve(palette:List<u32>,targets:List<u32>,locked:List<Bool>)->look.Remap {
    var resolved:Buffer<look.Rule>=Buffer.empty();
    var protected:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for word in palette {
        if locked.at_or(i,false) {protected=protected.push(i);}
        else {
            let value=targets.at_or(i,16777216);
            if value<16777216 {resolved=resolved.push(look.Rule{slot:i,target:look.swatch(value)});}
        }
        i=i+1;
    }
    return look.Remap{rules:resolved.freeze(),protect:protected.freeze()};
}

// PixelLook.framePalette: a tone overrides grading, but the animation
// palette remains available to the scene unless explicitly suppressed.
record Frame {tone:Option<look.Tone>,colorGrade:List<stage.RGB>,grade:List<stage.RGB>,}
pub fn framePalette(palette:List<u32>,animation:List<stage.RGB>,plan:look.Plan,tone:Option<look.Tone>,
    grading:Bool,ignoreLookGrade:Bool)->Result<Frame,String> {
    let prior:List<stage.RGB>=if ignoreLookGrade {[]} else {animation};
    let plain=Frame{tone:tone,colorGrade:[],grade:prior};
    if !grading || tone!=None {return Ok(plain);}
    let colors=look.colorGrade(palette,prior,plan)?;
    if length(colors)==0 {return Ok(plain);}
    return Ok(Frame{..plain,colorGrade:colors,grade:colors});
}
