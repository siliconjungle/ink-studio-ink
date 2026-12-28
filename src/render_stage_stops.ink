module Studio.RenderStageStops;

import "std:json" as json;
import "pixel_labels.ink" as labels;
import "pixel_values.ink" as v;
import "portcolor_core.ink" as core;
import "render_color_stages.ink" as c;
import "render_stage_space.ink" as space;
import "render_stage_curves.ink" as curve;
import "surface_look.ink" as scene;

// Read display-referred color-curves.js definitions. A render stage
// resolves ramp values through render-stages.albedo before interpolation.
// The original material palette, including each named role, is immutable.
record Source {lane:u32,mode:String,paint:scene.Palette,output:Option<space.Profile>,}
record Knots {points:List<curve.Knot>,ids:List<String>,}
fn option(m:List<json.Member>,key:String,fallback:String)->String {
    return json.lookup(m,key).fold(fn(x)=>v.text(x),fn(unit)=>fallback);
}
fn letter(c0:u32)->Bool {return labels.letter(c0) || (c0>=65 && c0<=90);}
fn tail(c0:u32)->Bool {return letter(c0) || labels.digit(c0) || c0==95 || c0==46 || c0==45;}
fn named(name:String)->Bool {
    let size=string_byte_len(name);
    if size==0 || size>100 || !letter(labels.byte(name,0)) {return false;}
    return repeat_until(size-1,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>tail(labels.byte(name,i+1)));
}
fn mode(s:String)->Bool {return s=="step" || s=="smooth" || s=="linear" || s=="bezier";}
fn rgbValid(rgb:c.RGB)->Bool {return core.unit(rgb.r) && core.unit(rgb.g) && core.unit(rgb.b);}
fn pigment(raw:json.Json,p:Source)->Result<c.RGB,String> {
    if p.lane!=0 {
        let y=v.number(raw);
        if !is_finite(y) || (p.output==None && !core.unit(y)) {return Err("Invalid scalar output for this contract");}
        return Ok(c.rgb(y,y,y));
    }
    // Explicit triples already use the output encoding. Hex paint
    // and palette roles are display RGB and need conversion first.
    if p.output!=None && json.elements(raw).fold(fn(row)=>true,fn(e)=>false) {
        let triple=scene.vector(raw);
        let value=c.rgb(triple.x,triple.y,triple.z);
        if !space.finite(value) {return Err("Expected three finite output components");}
        return Ok(value);
    }
    let resolved=scene.color(raw,p.paint);
    let rgb=c.rgb(resolved.x,resolved.y,resolved.z);
    if !rgbValid(rgb) {return Err("Expected a literal color, scene palette slot, role or RGB triple");}
    let paint=c.unpack(c.litWord(rgb));
    return match p.output {
        None=>Ok(paint),
        Some(to)=>space.convert(space.working(),space.Profile{..to,policy:"preserve"},paint),
    };
}
fn handle(m:List<json.Member>,name:String,extended:Bool)->Result<Option<curve.Handle>,String> {
    if !v.has(m,name) {return Ok(None);}
    let pair=v.items(v.get(m,name));
    let x=v.number(pair.at_or(0,json.null()));
    let y=v.number(pair.at_or(1,json.null()));
    if length(pair)!=2 || !is_finite(x) || !is_finite(y) || (!extended && !core.unit(y)) {return Err("Invalid curve handle");}
    return Ok(Some(curve.Handle{x:x,y:y}));
}
fn short(pair:List<json.Json>,p:Source)->Result<curve.Knot,String> {
    let x=v.number(pair.at_or(0,json.null()));
    if length(pair)!=2 || !is_finite(x) || (p.lane!=0 && p.output==None && !core.unit(x)) {return Err("Invalid stop pair");}
    let rgb=pigment(pair.at_or(1,json.null()),p)?;
    return Ok(curve.Knot{x:x,value:rgb,mode:p.mode,incoming:None,outgoing:None});
}
fn rich(m:List<json.Member>,p:Source)->Result<curve.Knot,String> {
    let x=v.number(v.get(m,"at"));
    let interpolation=option(m,"interpolation",p.mode);
    if !is_finite(x) || (p.lane!=0 && p.output==None && !core.unit(x)) || !mode(interpolation) ||
        !v.only(m,["id","at","value","interpolation","in","out"]) {return Err("Invalid named stop");}
    let rgb=pigment(v.get(m,"value"),p)?;
    let extended=p.lane!=0 && p.output!=None;
    let incoming=handle(m,"in",extended)?;
    let outgoing=handle(m,"out",extended)?;
    return Ok(curve.Knot{x:x,value:rgb,mode:interpolation,incoming:incoming,outgoing:outgoing});
}
fn append(previous:Knots,raw:json.Json,p:Source)->Result<Knots,String> {
    let m=v.fields(raw);
    var ids:List<String>=previous.ids;
    if v.has(m,"id") {
        let name=v.text(v.get(m,"id"));
        if !named(name) || foldl(ids,false,fn(id)=>fn(found)=>found || id==name) {return Err("Invalid or duplicate stop ID");}
        ids=ids.concat([name]);
    }
    let either=if length(m)>0 {rich(m,p)} else {short(v.items(raw),p)};
    let knot=either?;
    return Ok(Knots{points:previous.points.concat([knot]),ids:ids});
}
fn compile(rows:List<json.Json>,p:Source,cycling:Bool)->Result<curve.Path,String> {
    var pending:Result<Knots,String>=Ok(Knots{points:[],ids:[]});
    for row in rows {
        pending=match pending {Ok(knots)=>append(knots,row,p),Err(e)=>Err(e),};
    }
    let knots=pending?;
    let empty=curve.Knot{x:0f64,value:c.rgb(0f64,0f64,0f64),mode:"linear",incoming:None,outgoing:None};
    return curve.build(knots.points.at_or(0,empty),knots.points.drop(1),p.lane,cycling);
}
fn path(raw:json.Json,lane:u32,paint:scene.Palette,output:Option<space.Profile>)->Result<curve.Path,String> {
    let m=v.fields(raw);
    let interpolation=option(m,"interpolation","linear");
    let address=option(m,"address","clamp");
    let rows=v.items(v.get(m,"stops"));
    if !v.only(m,["stops","interpolation","address"]) || !mode(interpolation) ||
        (address!="clamp" && address!="repeat") || length(rows)<2 || length(rows)>256 {
        return Err("A transfer needs 2 to 256 stops and a valid interpolation and address");
    }
    return compile(rows,Source{lane:lane,mode:interpolation,paint:paint,output:output},address=="repeat");
}
record Channels {ramp:Option<json.Json>,red:Option<json.Json>,green:Option<json.Json>,blue:Option<json.Json>,}
fn definitions(raw:json.Json)->Result<Channels,String> {
    let m=v.fields(raw);
    if !v.only(m,["ramp","channels","color"]) {return Err("Expected display RGB ramp and channels");}
    let channels=v.get(m,"channels");
    let fields=v.fields(channels);
    let invalid=channels!=json.null() && json.members(channels).fold(fn(a)=>false,fn(e)=>true);
    if invalid || !v.only(fields,["red","green","blue"]) {return Err("Expected red, green or blue channels");}
    if !v.has(m,"ramp") && length(fields)==0 {return Err("Missing transfer curves");}
    return Ok(Channels{ramp:json.lookup(m,"ramp"),red:json.lookup(fields,"red"),
        green:json.lookup(fields,"green"),blue:json.lookup(fields,"blue")});
}
pub fn prepare(raw:json.Json,paint:scene.Palette)->Result<List<curve.Path>,String> {
    if v.has(v.fields(raw),"color") {return Err("Expected an output color contract");}
    return prepareIn(raw,paint,None);
}
pub fn prepareIn(raw:json.Json,paint:scene.Palette,output:Option<space.Profile>)->Result<List<curve.Path>,String> {
    let d=definitions(raw)?;
    let sources=[d.ramp,d.red,d.green,d.blue];
    var ready:Result<List<curve.Path>,String>=Ok([]);
    for lane in 0..4 {
        let spec=sources.at_or(lane,None);
        if spec!=None {
            let row=path(spec.fold(fn(x)=>x,fn(unit)=>json.null()),lane,paint,output);
            ready=match ready {
                Ok(paths)=>row.fold(fn(value)=>Ok(paths.concat([value])),fn(err)=>Err(err)),
                Err(err)=>Err(err),
            };
        }
    }
    return ready;
}
