module Studio.RenderMaskRaster;

import "std:json" as json;
import "pixel_values.ink" as v;
import "pixel_labels.ink" as labels;
import "pixel_mask.ink" as mask;
import "pixel_raster.ink" as raster;
import "portpixel_stamp.ink" as stamp;
import "surface_look.ink" as read;
import "render_stage_masks.ink" as forms;
import "render_mask_cels.ink" as cels;
import "splats_effects.ink" as fx;

// splat-effects.js raster and pixel-stamps.js prepare. Decode bytes,
// indexed slots, rows and paint shapes once, never in the splat loop.
fn array(value:json.Json)->Bool {return json.elements(value).fold(fn(a)=>true,fn(e)=>false);}
fn object(value:json.Json)->Bool {return json.members(value).fold(fn(a)=>true,fn(e)=>false);}
fn option(m:List<json.Member>,key:String,fallback:String)->String {
    return json.lookup(m,key).fold(fn(value)=>v.text(value),fn(unit)=>fallback);
}
fn booleanFlag(m:List<json.Member>,key:String)->Bool {
    if !v.has(m,key) {return true;}
    let raw=v.get(m,key);
    return raw==json.boolean(true) || raw==json.boolean(false);
}
fn pair(m:List<json.Member>,name:String,defaultValue:f64)->fx.UV {
    if !v.has(m,name) {return forms.uv(defaultValue,defaultValue);}
    let row=v.items(v.get(m,name));
    if length(row)!=2 {return forms.uv(v.missing_number(),0f64);}
    return forms.uv(v.number(row.at_or(0,json.null())),v.number(row.at_or(1,json.null())));
}
fn grid(m:List<json.Member>,n:u32)->Result<mask.Grid,String> {
    let w=v.word(v.get(m,"width"),1048576);
    let h=v.word(v.get(m,"height"),1048576);
    if w==0 || h==0 || n==0 || f64_from_u32(w)*f64_from_u32(h)*f64_from_u32(n)>1048576f64 {
        return Err("Invalid mask dimensions or frame budget");
    }
    return Ok(mask.Grid{width:w,height:h});
}
fn channel(name:String)->u32 {
    if name=="red" {return 0;}
    if name=="green" {return 1;}
    if name=="blue" {return 2;}
    if name=="luminance" {return 3;}
    return choose(name=="alpha",4,5);
}
fn bytes(raw:json.Json)->List<u32> {return v.items(raw).map(fn(q)=>v.word(q,255));}
fn image(raw:json.Json)->Result<forms.Texture,String> {
    let m=v.fields(raw);
    let rows=v.items(v.get(m,"frames"));
    let size=grid(m,length(rows))?;
    let channels=read.value(m,"channels",4f64);
    if (channels!=3f64 && channels!=4f64) || !booleanFlag(m,"wrap") || !booleanFlag(m,"repeat") {
        return Err("Expected RGB or RGBA mask frames and boolean texture flags");
    }
    let spec=fx.Image{width:f64_from_u32(size.width),height:f64_from_u32(size.height),channels:channels,
        frames:f64_from_u32(length(rows)),fps:read.value(m,"fps",1f64),wrap:v.flag(m,"wrap",false),repeat:v.flag(m,"repeat",false)};
    let stride=size.width*size.height*choose(channels==3f64,3,4);
    if !foldl(rows,true,fn(frame)=>fn(ok)=>ok && length(v.items(frame))==stride) {return Err("Invalid texture mask frame length");}
    let frames=rows.map(fn(frame)=>bytes(frame));
    return Ok(forms.Texture{image:spec,frames:frames,channel:4,scale:forms.uv(1f64,1f64),
        offset:forms.uv(0f64,0f64),projection:forms.xz()});
}
pub fn colorFrames(raw:json.Json)->Result<forms.Texture,String> {
    let decoded=image(raw)?;
    return forms.checkedTexture(decoded);
}
pub fn texture(m:List<json.Member>,p:forms.Projection)->Result<forms.Source,String> {
    let raw=image(v.get(m,"raster"))?;
    let lane=channel(option(m,"channel","alpha"));
    return forms.texture(forms.Texture{..raw,channel:lane,projection:p,scale:pair(m,"scale",1f64),offset:pair(m,"offset",0f64)});
}

fn slot(value:json.Json)->i32 {
    if value==json.null() {return -1;}
    return v.integer(value,0,16777213).fold(fn(id)=>id,fn(unit)=> -3);
}
fn field(m:List<json.Member>,name:String,n:u32)->Bool {
    return !v.has(m,name) || length(v.items(v.get(m,name)))==n;
}
fn frame(m:List<json.Member>,g:mask.Grid,timed:Bool)->Result<cels.Cel,String> {
    let n=g.width*g.height;
    if (v.has(m,"rows") && v.has(m,"slots")) || !field(m,"rows",g.height) || !field(m,"slots",n) || !field(m,"alpha",n) {
        return Err("Indexed masks require one row, slot or alpha at each address");
    }
    let rows=v.items(v.get(m,"rows")).map(fn(item)=>v.text(item));
    let slots=v.items(v.get(m,"slots")).map(fn(item)=>slot(item));
    let alpha=bytes(v.get(m,"alpha"));
    let duration:Option<f64>=if timed && v.has(m,"duration") {Some(v.number(v.get(m,"duration")))} else {None};
    let cel=cels.Cel{..cels.cel(slots,alpha),rows:rows,duration:duration};
    if !v.has(m,"strokes") {return Ok(cel);}
    return drawn(cel,v.get(m,"strokes"),g);
}
// Use the same ordered shape painter as the Pixel Workshop. Validate
// every input slot before a later stroke can overwrite an invalid one.
fn drawn(cel:cels.Cel,raw:json.Json,g:mask.Grid)->Result<cels.Cel,String> {
    let strokes=v.items(raw);
    if !array(raw) || length(strokes)>4096 || !cels.properties(cel,g.width,g.height) ||
        !cels.validSlots(cel.slots,16777214) {return Err("Invalid mask stroke inputs");}
    let base=stamp.paint(g.width,g.height,cel.slots,cel.rows,[]);
    let slots=raster.stamp_slots(g,base.slots,strokes)?;
    return Ok(cels.Cel{..cel,slots:slots,rows:[]});
}
fn shade(value:json.Json)->Bool {
    let name=v.text(value);
    if name!="" {return labels.present(name) && (labels.byte(name,0)!=35 || labels.rgb(name));}
    if v.word(value,16777213)<=16777213 {return true;}
    return forms.finite(read.vector(value));
}
fn palette(m:List<json.Member>)->Result<Option<u32>,String> {
    if !v.has(m,"palette") {return Ok(None);}
    let colors=v.items(v.get(m,"palette"));
    if length(colors)==0 || !foldl(colors,true,fn(value)=>fn(ok)=>ok && shade(value)) {
        return Err("Expected nonempty indexed palette");
    }
    return Ok(Some(length(colors)));
}
record Draft {grid:mask.Grid,timed:Bool,rows:List<json.Json>,}
fn draft(raw:json.Json,m:List<json.Member>)->Result<Draft,String> {
    let timed=v.has(m,"frames");
    let still=v.has(m,"slots") || v.has(m,"rows") || v.has(m,"strokes");
    if timed==still || (timed && v.has(m,"alpha")) {return Err("Expected a single indexed cel or an animation");}
    let rows=if timed {v.items(v.get(m,"frames"))} else {[raw]};
    if length(rows)>2048 || !foldl(rows,true,fn(row)=>fn(ok)=>ok && object(row)) {return Err("Invalid indexed frames");}
    let size=grid(m,length(rows))?;
    return Ok(Draft{grid:size,rows:rows,timed:timed});
}
fn decode(d:Draft)->Result<List<cels.Cel>,String> {
    var cells:Buffer<cels.Cel>=Buffer.empty();
    var issue:String="";
    for row in d.rows {
        let parsed=frame(v.fields(row),d.grid,d.timed);
        cells=match parsed {Ok(cel)=>cells.push(cel),Err(e)=>cells,};
        issue=match parsed {Ok(cel)=>issue,Err(e)=>e,};
    }
    if issue!="" {return Err(issue);}
    return Ok(cells.freeze());
}
fn art(raw:json.Json,m:List<json.Member>)->Result<cels.Art,String> {
    let d=draft(raw,m)?;
    let mode=option(m,"playback","loop");
    if mode!="once" && mode!="loop" {return Err("Expected loop or once playback");}
    let size=palette(m)?;
    let frames=decode(d)?;
    return Ok(cels.Art{..cels.art(d.grid.width,d.grid.height,frames),paletteSize:size,
        fps:read.value(m,"fps",12f64),phase:read.value(m,"phase",0f64),once:mode=="once"});
}
pub fn sequence(raw:json.Json,p:forms.Projection)->Result<forms.Sequence,String> {
    let m=v.fields(raw);
    let origin=option(m,"origin","top-left");
    if !booleanFlag(m,"wrap") || (origin!="top-left" && origin!="bottom-left") {return Err("Invalid mask layout");}
    let a=art(raw,m)?;
    return forms.sequence(a,pair(m,"size",1f64),v.flag(m,"wrap",false),origin=="top-left",p);
}
pub fn indexed(raw:json.Json,p:forms.Projection)->Result<forms.Source,String> {
    let seq=sequence(raw,p)?;
    return Ok(forms.Source.Animated(seq));
}
