module Studio.SurfaceLook;
import "pixel_labels.ink" as label;
import "portpixel_look.ink" as pixel;
import "std:json" as j;
import "pixel_values.ink" as v;
import "surface_palette.ink" as pal;
import "facing_colors.ink" as f;
import "rig.ink" as r;

fn packed(x:j.Json,palette:List<u32>)->Option<u32> {
    return pal.pigment(palette,v.word(x,4294967295),v.text(x));
}

fn disabled(fields:List<j.Member>,name:String)->Bool {
    return !v.has(fields,name) || v.get(fields,name)==j.boolean(false);
}
fn value(fields:List<j.Member>,name:String,defaultValue:f64)->f64 {
    return if v.has(fields,name) {v.number(v.get(fields,name))} else {defaultValue};
}
fn vector(x:j.Json)->r.Point {
    let a=v.items(x);
    if length(a)!=3 {return r.point(v.missing_number(),0f64,0f64);}
    return r.point(v.number(a.at_or(0,j.null())),v.number(a.at_or(1,j.null())),v.number(a.at_or(2,j.null())));
}
fn axis(fields:List<j.Member>,name:String,fallback:r.Point)->r.Point {
    let val=v.get(fields,name);
    return if val==j.null() {fallback} else {vector(val)};
}
record Palette {colors:List<u32>,roles:List<j.Member>,}
fn prefix(text:String,end:u32)->String {
    return string_slice(text,0,end).fold(fn(s)=>s,fn(e)=>"");
}
fn roleSlots(roles:List<j.Member>,text:String)->List<j.Json> {
    let size=string_byte_len(text);
    if size==0 {return [];}
    if v.has(roles,text) {return v.items(v.get(roles,text));}
    let dot=repeat_until(size,size,fn(k)=>false,fn(i)=>fn(k)=>choose(label.byte(text,i)==46,i,k));
    if dot>=size || dot+1==size {return [];}
    let slots=v.items(v.get(roles,prefix(text,dot)));
    let stop=string_slice(text,dot+1,size).fold(fn(s)=>s,fn(e)=>"");
    let len=string_byte_len(stop);
    let digits=repeat_until(len,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>label.digit(label.byte(stop,i)));
    let number=if digits && (len==1 || label.byte(stop,0)!=48) {
        f64_from_decimal(stop).fold(fn(x)=>x,fn(e)=>-1f64)
    } else {-1f64};
    let count=f64_from_u32(length(slots));
    let at=pixel.stop(stop,count,number);
    if !pixel.valid_index(at,count) {return [];}
    return [slots.at_or(v.as_word(at),j.null())];
}
// Alias targets are selected from the scene alone. An exact dotted role
// takes precedence over a suffix such as ".shadow" or ".1".
fn slotNumber(i:u32)->j.Json {
    var digits:String="";
    var x:u32=i;
    for place in 0..10 {
        if place==0 || x!=0 {
            let d=rem_or(x,10,0);
            let ch=string_slice("0123456789",d,d+1).fold(fn(letter)=>letter,fn(e)=>"");
            digits=string_concat(ch,digits);
            x=quot_or(x,10,0);
        }
    }
    return j.number(digits);
}
fn selectSlots(p:Palette,x:j.Json)->List<j.Json> {
    let name=v.text(x);
    if name=="" {return [x];}
    if label.byte(name,0)!=35 {return roleSlots(p.roles,name);}
    let word=pal.literal(name).fold(fn(w)=>w,fn(e)=>16777216);
    var out:Buffer<j.Json>=Buffer.empty();
    var i:u32=0;
    for color in p.colors {
        if color==word {out=out.push(slotNumber(i));}
        i=i+1;
    }
    return out.freeze();
}
fn bindRoles(settings:j.Json,palette:List<u32>,roles:j.Json)->Result<Palette,String> {
    let fields=v.fields(settings);
    let scene=Palette{colors:palette,roles:v.fields(roles)};
    if !v.has(fields,"paletteRoles") {return Ok(scene);}
    let raw=v.get(fields,"paletteRoles");
    let aliases=v.fields(raw);
    if !j.members(raw).fold(fn(a)=>true,fn(e)=>false) || length(aliases)>64 {return Err("Invalid surface aliases");}
    var bound:Buffer<j.Member>=Buffer.empty();
    var valid:Bool=true;
    for pair in aliases {
        let slots=selectSlots(scene,pair.value);
        valid=valid && label.present(pair.key) && label.byte(pair.key,0)!=35 && length(slots)>0;
        for slot in slots {valid=valid && v.word(slot,4294967295)<length(palette);}
        bound=bound.push(j.Member{key:pair.key,value:j.array(slots)});
    }
    if !valid {return Err("Invalid palette role or stop");}
    for pair in scene.roles {
        if !v.has(aliases,pair.key) {bound=bound.push(pair);}
    }
    let entries=bound.freeze();
    return Ok(Palette{colors:palette,roles:entries});
}
fn color(x:j.Json,p:Palette)->r.Point {
    let name=v.text(x);
    if name!="" && label.byte(name,0)!=35 {
        let slots=roleSlots(p.roles,name);
        if length(slots)!=1 {return vector(j.null());}
        return packed(slots.at_or(0,j.null()),p.colors).fold(fn(word)=>f.rgb(word),fn(e)=>vector(j.null()));
    }
    return packed(x,p.colors).fold(fn(word)=>f.rgb(word),fn(e)=>vector(x));
}

fn band(raw:j.Json,p:Palette,shift:Bool)->f.Band {
    let fields=v.fields(raw);
    let key=choose(shift,"steps","color");
    let ok=v.only(fields,["maxAngle",key]) && v.has(fields,key);
    let a=if ok {v.number(v.get(fields,"maxAngle"))} else {-1f64};
    let x=v.get(fields,key);
    if shift {return f.Band{maxAngle:a,color:None,steps:v.number(x)};}
    let paint:Option<r.Point>=if x==j.null() {None} else {Some(color(x,p))};
    return f.Band{maxAngle:a,color:paint,steps:0f64};
}
fn facing(fields:List<j.Member>,p:Palette,inherited:Option<j.Json>,validateOnly:Bool)->Result<Option<f.Facing>,String> {
    if disabled(fields,"facingColors") {return Ok(None);}
    let values=v.fields(v.get(fields,"facingColors"));
    let mode=if v.has(values,"mode") {v.text(v.get(values,"mode"))} else {"replace"};
    let shift=mode=="shift";
    let explicit=v.has(values,"ramp");
    if (!shift && (mode!="replace" || explicit)) || !v.only(values,["mode","bands","ramp"]) {
        return Err("Invalid facingColors mode or settings");
    }
    let stops=v.items(v.get(values,"bands"));
    if length(stops)<1 || length(stops)>8 {return Err("Expected one to eight facing bands");}
    let bands=stops.map(fn(item)=>band(item,p,shift));
    let ramp=if explicit {v.get(values,"ramp")} else {inherited.fold(fn(x)=>x,fn(e)=>j.null())};
    let validateMissing=validateOnly && !explicit && inherited==None;
    var colors:List<r.Point>=[];
    if shift && !validateMissing {
        let items=v.items(ramp);
        if length(items)<1 || length(items)>64 {return Err("Invalid facing ramp");}
        colors=items.map(fn(x)=>color(x,p));
    }
    let profile=f.prepareFacing(shift,bands,colors,[],validateMissing)?;
    return Ok(Some(profile));
}
fn isDirectionalLayer(raw:j.Json)->Bool {
    let layer=v.fields(raw);
    return v.text(v.get(layer,"type"))=="directionalColor" && !disabled(layer,"views");
}
// Object.entries accepts both the named layer object and an ordered
// array. Preserve order and count every active signed layer before
// checking strength: even a zero-strength duplicate is invalid.
fn signedLayers(fields:List<j.Member>)->List<j.Json> {
    let raw=v.get(fields,"layers");
    let rows=j.elements(raw).fold(fn(a)=>a,fn(e)=>v.fields(raw).map(fn(pair)=>pair.value));
    return rows.filter(fn(layer)=>isDirectionalLayer(layer));
}
fn direction(fields:List<j.Member>,p:Palette)->Result<Option<f.Direction>,String> {
    let layers=signedLayers(fields);
    if length(layers)==0 {return Ok(None);}
    if length(layers)>1 {return Err("Multiple signed directionalColor layers");}
    let layer=v.fields(layers.at_or(0,j.null()));
    let views=v.fields(v.get(layer,"views"));
    let names=["left","right","front","back"];
    if length(views)==0 || !v.only(views,names) {return Err("Invalid directional views");}
    let axes=v.fields(v.get(layer,"axes"));
    if (v.has(layer,"axes") && !j.members(v.get(layer,"axes")).fold(fn(x)=>true,fn(e)=>false)) ||
        !v.only(axes,["right","front"]) {return Err("Invalid directional axes");}
    let forbidden=["mask","drive","lightingRamp","rotation","stage","steps"];
    if length(forbidden.filter(fn(key)=>!disabled(layer,key)))>0 {return Err("Unsupported signed layer option");}
    var colors:Buffer<Option<r.Point>>=Buffer.empty();
    for key in names {
        let x=v.get(views,key);
        let swatch:Option<r.Point>=if x==j.null() {None} else {Some(color(x,p))};
        colors=colors.push(swatch);
    }
    let list=colors.freeze();
    let spec=f.Layer{right:axis(axes,"right",r.identity().x),front:axis(axes,"front",r.identity().z),views:list,
        strength:value(layer,"strength",1f64),blendAngle:value(layer,"blendAngle",0f64)};
    let prepared=f.prepareDirection([spec])?;
    if prepared.strength==0f64 {return Ok(None);}
    return Ok(Some(prepared));
}

// SurfaceLook.prepareFacing and SurfaceLook.prepareDirection. None is the
// original null profile. An absent inherited ramp differs from an empty one.
pub fn prepareFacing(settings:j.Json,palette:List<u32>,paletteRoles:j.Json,inheritedRamp:Option<j.Json>,validateOnly:Bool)->Result<Option<f.Facing>,String> {
    let p=bindRoles(settings,palette,paletteRoles)?;
    return facing(v.fields(settings),p,inheritedRamp,validateOnly);
}
pub fn prepareDirection(settings:j.Json,palette:List<u32>,paletteRoles:j.Json)->Result<Option<f.Direction>,String> {
    let p=bindRoles(settings,palette,paletteRoles)?;
    return direction(v.fields(settings),p);
}

record Surface {settings:j.Json,facingRamp:Option<j.Json>,}
fn profile(surface:Surface,palette:List<u32>,roles:j.Json)->Result<f.Profile,String> {
    let p=bindRoles(surface.settings,palette,roles)?;
    let fields=v.fields(surface.settings);
    let a=facing(fields,p,surface.facingRamp,false)?;
    let d=direction(fields,p)?;
    return Ok(f.Profile{facing:a.fold(fn(item)=>item,fn(e)=>f.none().facing),
        direction:d.fold(fn(item)=>item,fn(e)=>f.none().direction)});
}
fn enabled(s:Surface)->Bool {
    let fields=v.fields(s.settings);
    if !disabled(fields,"facingColors") && v.get(fields,"facingColors")!=j.null() {return true;}
    return length(signedLayers(fields))>0;
}
record World {
    count:u32,pal:List<u32>,paletteRoles:j.Json,surfaces:List<Surface>,
    surfaceData:List<f32>,pix:List<f32>,bid:List<u32>,
}
// app.prepareViewColors. Do not resolve aliases, allocate point rows or
// inspect rig data for a world without an active view-dependent layer.
pub fn prepareViewColors(w:World)->Result<Option<f.Binding>,String> {
    if length(w.surfaceData)==0 || length(w.surfaces.filter(fn(s)=>enabled(s)))==0 {return Ok(None);}
    if w.count>quot_or(length(w.surfaceData),8,0) {return Err("Truncated surfaceData");}
    var profiles:Buffer<f.Profile>=Buffer.empty();
    var error:String="";
    for surface in w.surfaces {
        let prepared=profile(surface,w.pal,w.paletteRoles);
        if error=="" {error=prepared.fold(fn(item)=>"",fn(e)=>e);}
        profiles=profiles.push(prepared.fold(fn(item)=>item,fn(e)=>f.none()));
    }
    if error!="" {return Err(error);}
    let list=profiles.freeze();
    if length(list.filter(fn(item)=>item!=f.none()))==0 {return Ok(None);}
    let points=buffer_fill(w.count,0).freeze().map_indexed(fn(i)=>fn(dummy)=>point(w,i));
    return Ok(f.table(list,points));
}
fn point(w:World,i:u32)->f.Point {
    let k=i*8;
    let id=f64_from_f32(w.surfaceData.at_or(k,0.0));
    let surface=if id>=1f64 && floor(id)==id {v.as_word(id)} else {0};
    let normal=r.point(f64_from_f32(w.surfaceData.at_or(k+1,0.0)),f64_from_f32(w.surfaceData.at_or(k+2,0.0)),
        f64_from_f32(w.surfaceData.at_or(k+3,0.0)));
    return f.Point{surface:surface,normal:normal,pixel:w.pix.at_or(k,0.0)!=0.0,bone:w.bid.at_or(i,0)};
}
