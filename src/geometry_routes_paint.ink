module Studio.GeometryRoutesPaint;
import "render_mask_cels.ink" as cels;
import "pixel_labels.ink" as labels;
import "pixel_raster.ink" as pixels;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "geometry_routes.ink" as r;
import "rig.ink" as v;
import "js_math.ink" as js;
import "js_number.ink" as number;

// Texture words use the RenderOutputs layout, with red in the low byte.
record Image {width:u32,height:u32,pixels:List<u32>,pivot:Option<p.UV>,}
enum Swatch {Index(u32),Text(String),RGB(v.Point),}
record Role {name:String,slots:List<u32>,}
record Palette {entries:Option<List<Swatch>>,scene:List<u32>,roles:List<Role>,}
pub fn palette()->Palette {return Palette{entries:None,scene:[],roles:[]};}
fn finite(q:p.UV)->Bool {return is_finite(q.x) && is_finite(q.y);}
fn dimensions(w:u32,h:u32)->Bool {return w>0 && h>0 && w<=8192 && h<=8192 && w*h<=16777216;}
fn unknown()->String {return "Pixel stamp needs a known scene palette index or a #rrggbb swatch";}
fn byte(value:f64)->u32 {return m.unsigned(number.round(js.min(255f64,js.max(0f64,value))));}
fn pack(red:u32,green:u32,blue:u32,alpha:u32)->u32 {
    return red|wrapping_shl(green,8)|wrapping_shl(blue,16)|wrapping_shl(alpha,24);
}
fn raw(values:List<f64>,channels:u32)->List<u32> {
    var words:Buffer<u32>=Buffer.empty();
    var components:Buffer<f64>=buffer_fill(4,0f64);
    var channel:u32=0;
    for value in values {
        components=components.set(channel,value);
        channel=channel+1;
        if channel==channels {
            let red=byte(components.at_or(0,0f64));
            let green=if channels<3 {red} else {byte(components.at_or(1,0f64))};
            let blue=if channels<3 {red} else {byte(components.at_or(2,0f64))};
            let alpha=if channels==2 || channels==4 {byte(255f64*v.sat(components.at_or(channels-1,0f64)/255f64))} else {255};
            words=words.push(pack(red,green,blue,alpha));
            channel=0;
        }
    }
    return words.freeze();
}
// Use zero for inferred channel count. Scalar and two-channel images
// supply greyscale with optional straight alpha.
pub fn raster(w:u32,h:u32,data:List<f64>,channels:u32,pivot:Option<p.UV>)->Result<Image,String> {
    if !dimensions(w,h) {return Err("Raster dimensions exceed the canvas budget");}
    let n=if channels==0 {quot_or(length(data),w*h,0)} else {channels};
    if n==0 || n>4 || length(data)!=w*h*n || !foldl(data,true,fn(x)=>fn(ok)=>ok && is_finite(x)) {
        return Err("Expected a raster with one to four finite channels");
    }
    if !pivot.fold(fn(q)=>finite(q),fn(u)=>true) {return Err("Raster pivot needs two finite coordinates");}
    return Ok(Image{width:w,height:h,pixels:raw(data,n),pivot:pivot});
}
fn valid(color:Swatch)->Bool {
    return match color {
        Swatch.Index(index)=>index<16777214,
        Swatch.Text(text)=>labels.present(text) && (labels.byte(text,0)!=35 || labels.rgb(text)),
        Swatch.RGB(point)=>r.finite(point),
    };
}
fn ramp(roles:List<Role>,name:String)->Option<List<u32>> {
    let empty:Option<List<u32>>=None;
    return foldl(roles,empty,fn(role)=>fn(prior)=>if role.name==name {Some(role.slots)} else {prior});
}
fn stop(text:String,size:u32)->u32 {
    if text=="shadow" {return 0;}
    if text=="midtone" {return quot_or(size-1,2,0);}
    if text=="highlight" {return size-1;}
    let n=string_byte_len(text);
    if n==0 || (n>1 && labels.byte(text,0)==48) {return size;}
    var value:u32=0;
    for i in p.indices(n) {
        let ch=labels.byte(text,i);
        if value>=size || !labels.digit(ch) {value=size;}
        else {value=value*10+ch-48;}
    }
    return value;
}
fn slot(text:String,roles:List<Role>)->Result<u32,String> {
    let whole=ramp(roles,text);
    var dot:u32=string_byte_len(text);
    for i in p.indices(string_byte_len(text)) {if labels.byte(text,i)==46 {dot=i;}}
    let exact=whole!=None || dot==string_byte_len(text);
    let name=if exact {text} else {string_slice(text,0,dot).fold(fn(a)=>a,fn(u)=>"")};
    let entries=ramp(roles,name).fold(fn(row)=>row,fn(u)=>[]);
    let size=length(entries);
    if size==0 {return Err(string_concat("Unknown or empty palette role: ",name));}
    if exact && size!=1 {return Err(string_concat("Palette role ",string_concat(name," needs a specific stop for a single color")));}
    let tag=if exact {"shadow"} else {string_slice(text,dot+1,string_byte_len(text)).fold(fn(a)=>a,fn(u)=>"")};
    let i=stop(tag,size);
    if i>=size {return Err(string_concat("Unknown palette ramp stop: ",text));}
    return Ok(entries.at_or(i,0));
}
fn scene(colors:List<u32>,i:u32)->Result<u32,String> {
    let color=colors.at_or(i,16777216);
    if color>16777215 {return Err(unknown());}
    return Ok(color);
}
fn textColor(text:String,colors:Palette)->Result<u32,String> {
    if labels.rgb(text) {return Ok(pixels.parse_color(text,6));}
    if length(colors.roles)==0 {return Err(unknown());}
    let i=slot(text,colors.roles)?;
    return scene(colors.scene,i);
}
fn resolve(color:Swatch,colors:Palette)->Result<u32,String> {
    return match color {
        Swatch.Index(index)=>scene(colors.scene,index),
        Swatch.Text(text)=>textColor(text,colors),
        Swatch.RGB(q)=>Ok(byte(255f64*v.sat(q.x))*65536+byte(255f64*v.sat(q.y))*256+byte(255f64*v.sat(q.z))),
    };
}
fn resolveSlot(i:u32,colors:Palette)->Result<u32,String> {
    let swatch=colors.entries.fold(fn(items)=>items.at_or(i,Swatch.Index(i)),fn(u)=>Swatch.Index(i));
    return resolve(swatch,colors);
}
fn paint(frame:cels.Frame,colors:Palette)->Result<List<u32>,String> {
    var cache:Map<u32,u32>=Map.empty();
    var words:Buffer<u32>=Buffer.empty();
    var issue0:String="";
    var i:u32=0;
    for value in frame.slots {
        if issue0=="" {
            if value<0 {words=words.push(0);}
            else {
                let index=m.unsigned(f64_from_i32(value));
                var packed:u32=cache.get_or(index,16777216);
                if packed==16777216 {
                    let result=resolveSlot(index,colors);
                    issue0=result.fold(fn(x)=>"",fn(err)=>err);
                    packed=result.fold(fn(color)=>color,fn(err)=>0);
                    cache=cache.set(index,packed);
                }
                words=words.push(pack(wrapping_shr(packed,16),(wrapping_shr(packed,8)&255),packed&255,frame.alpha.at_or(i,255)));
            }
        }
        i=i+1;
    }
    if issue0!="" {return Err(issue0);}
    return Ok(words.freeze());
}
// The original stamps are prepared once at model creation. Animation
// phase can change this selected cel, while render time scrolls the UVs.
pub fn indexed(art:cels.Art,colors:Palette,pivot:Option<p.UV>)->Result<Image,String> {
    if !colors.entries.fold(fn(swatches)=>length(swatches)>0 && foldl(swatches,true,fn(c)=>fn(ok)=>ok && valid(c)),fn(u)=>true) {
        return Err("Pixel stamp needs valid playback and palette swatches");
    }
    let sheet=cels.prepare(cels.Art{..art,paletteSize:colors.entries.map(fn(entries)=>length(entries))})?;
    let words=paint(cels.frame(sheet,0f64),colors)?;
    return Ok(Image{width:art.width,height:art.height,pixels:words,pivot:pivot});
}
pub fn rows(values:List<String>,swatches:List<String>)->Result<Image,String> {
    let cell=cels.Cel{..cels.cel([],[]),rows:values};
    let art=cels.art(string_byte_len(values.at_or(0,"")),length(values),[cell]);
    let colors=Palette{..palette(),entries:Some(swatches.map(fn(text)=>Swatch.Text(text)))};
    return indexed(art,colors,None);
}
