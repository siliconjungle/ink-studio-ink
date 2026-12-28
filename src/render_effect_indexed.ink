module Studio.RenderEffectIndexed;

import "std:json" as j;
import "pixel_values.ink" as v;
import "pixel_labels.ink" as labels;
import "geometry_math.ink" as math;
import "surface_look.ink" as look;
import "facing_colors.ink" as color;
import "render_effect_ramp.ink" as ramp;
import "render_mask_raster.ink" as art;
import "render_stage_masks.ink" as mask;
import "portpixel_indexed.ink" as cycles;
import "portpixel_stamp.ink" as stamp;
import "rig.ink" as r;

// src/palette-cycles.js and src/splat-effects.js indexedRaster. Keep
// palette indices distinct even when two authored slots have equal RGB.
record Group {indices:List<u32>,period:f64,forward:Bool,phase:f64,}
record Raster {stream:mask.Sequence,groups:List<Group>,colors:List<r.Point>,palette:List<r.Point>,}
record Pixel {rgb:r.Point,amount:f64,}
record Picks {seen:Map<u32,Bool>,ids:Buffer<u32>,valid:Bool,}

pub fn colors(raw:j.Json,p:look.Palette)->Result<List<r.Point>,String> {
    let items=v.items(raw);
    if length(items)<1 || length(items)>48 {return Err("Surface output palettes need 1 to 48 colors");}
    return swatches(items,p);
}
fn swatches(items:List<j.Json>,p:look.Palette)->Result<List<r.Point>,String> {
    var out:Buffer<r.Point>=Buffer.empty();
    var valid:Bool=true;
    for item in items {
        let q=ramp.pigment(p,item);
        valid=valid && q.fold(fn(c)=>true,fn(why)=>false);
        out=out.push(q.fold(fn(c)=>c,fn(why)=>r.zero()));
    }
    if !valid {return Err("Invalid surface color in a local palette");}
    return Ok(out.freeze());
}
fn inclusive(raw:j.Json)->Result<List<u32>,String> {
    let a=v.items(raw);
    let lo=v.word(a.at_or(0,j.null()),16777213);
    let hi=v.word(a.at_or(1,j.null()),16777213);
    if length(a)!=2 || hi<=lo || hi>16777213 || hi-lo>=256 {return Err("Invalid palette cycle range");}
    let start:Buffer<u32>=Buffer.empty();
    let filled=repeat_until(hi-lo+1,start,fn(x)=>false,fn(i)=>fn(x)=>x.push(lo+i));
    return Ok(filled.freeze());
}
fn indices(m:List<j.Member>,roles:List<j.Member>,local:Bool)->Result<List<u32>,String> {
    let role=v.has(m,"role");
    let range=v.has(m,"range");
    let slots=v.has(m,"slots");
    if (role && (range || slots || local)) || (range && slots) {return Err("Choose one palette cycle selector");}
    if range {return inclusive(v.get(m,"range"));}
    let raw=if role {v.get(roles,v.text(v.get(m,"role")))} else {v.get(m,"slots")};
    return Ok(v.items(raw).map(fn(q)=>v.word(q,16777213)));
}
fn group(item:j.Member,roles:List<j.Member>,local:Bool)->Result<Group,String> {
    let m=v.fields(item.value);
    if !labels.present(item.key) || !v.only(m,["role","range","slots","period","phase","direction"]) {
        return Err("Expected a named palette cycle");
    }
    let order=indices(m,roles,local)?;
    let period=v.number(v.get(m,"period"));
    let phase=look.value(m,"phase",0f64);
    let direction=art.option(m,"direction","forward");
    if length(order)<2 || !is_finite(period) || !(period>0f64) || !is_finite(phase) ||
        (direction!="forward" && direction!="reverse") {
        return Err("A palette cycle needs two slots, a positive period and valid direction and phase");
    }
    return Ok(Group{indices:order,period:period,phase:phase,forward:direction=="forward"});
}
fn groups(raw:j.Json,roles:List<j.Member>,local:Bool,limit:u32)->Result<List<Group>,String> {
    if !art.object(raw) {return Err("Palette cycles must be named in an object");}
    var active:Map<u32,Bool>=Map.empty();
    var result:Buffer<Group>=Buffer.empty();
    var message:String="";
    for entry in v.fields(raw) {
        let q=group(entry,roles,local);
        let next=q.fold(fn(a)=>a,fn(why)=>Group{indices:[],period:1f64,phase:0f64,forward:true});
        if message=="" {message=q.fold(fn(a)=>"",fn(why)=>why);}
        for slot in next.indices {
            if slot>=limit {message="Indexed slot outside the palette";}
            if active.get_or(slot,false) {message="Palette cycles cannot share a slot within one raster";}
            active=active.set(slot,true);
        }
        result=result.push(next);
    }
    if message!="" {return Err(message);}
    return Ok(result.freeze());
}
fn add(q:Picks,index:u32,n:u32)->Picks {
    if index>=n {return Picks{..q,valid:false};}
    if q.seen.get_or(index,false) {return q;}
    return Picks{seen:q.seen.set(index,true),ids:q.ids.push(index),valid:q.valid};
}
fn palette(stream:mask.Sequence,rules:List<Group>,rows:List<r.Point>)->Result<List<r.Point>,String> {
    let n=length(rows);
    var q:Picks=Picks{seen:Map.empty(),ids:Buffer.empty(),valid:true};
    for entry in stream.strip.frames {
        for slot in entry.slots {
            if slot>=0 {q=add(q,math.unsigned(f64_from_i32(slot)),n);}
        }
    }
    for g in rules {for index in g.indices {q=add(q,index,n);}}
    if !q.valid {return Err("Indexed slot outside the palette");}
    return Ok(q.ids.freeze().map(fn(id)=>rows.at_or(id,r.zero())));
}
pub fn prepare(raw:j.Json,cycling:j.Json,p:look.Palette)->Result<Raster,String> {
    let stream=art.sequence(raw,mask.xz())?;
    let m=v.fields(raw);
    let local=v.has(m,"palette");
    let table:Result<List<r.Point>,String>=if local {colors(v.get(m,"palette"),p)} else {Ok(p.colors.map(fn(rgb)=>color.rgb(rgb)))};
    let source=table?;
    let rules=groups(cycling,p.roles,local,length(source))?;
    let selected=palette(stream,rules,source)?;
    return Ok(Raster{stream:stream,groups:rules,colors:source,palette:selected});
}
fn donor(g:Group,index:u32,time:f64)->u32 {
    let n=f64_from_u32(length(g.indices));
    let shift=cycles.offset(time,g.period,g.phase,n,g.forward);
    return math.unsigned(cycles.donor(f64_from_u32(index),shift,n));
}
fn transfer(rules:List<Group>,value:u32,time:f64)->u32 {
    var slot:u32=value;
    for g in rules {
        var i:u32=0;
        for id in g.indices {
            if id==value {slot=g.indices.at_or(donor(g,i,time),value);}
            i=i+1;
        }
    }
    return slot;
}
pub fn read(p:Raster,u:f64,vv:f64,time:f64)->Pixel {
    let t=if is_finite(time) {time} else {0f64};
    let frame=mask.image(p.stream,t);
    let offset=stamp.layout(u,vv,frame.size.u,frame.size.v,f64_from_u32(frame.width),f64_from_u32(frame.height),frame.wrap,frame.top);
    let empty=Pixel{rgb:r.zero(),amount:0f64};
    if offset<0f64 {return empty;}
    let i=math.unsigned(offset);
    let slot=frame.slots.at_or(i,-1);
    if slot<0 {return empty;}
    let index=transfer(p.groups,math.unsigned(f64_from_i32(slot)),t);
    let paint=p.colors.at_or(index,r.zero());
    return Pixel{rgb:paint,amount:f64_from_u32(frame.alpha.at_or(i,255))/255f64};
}
