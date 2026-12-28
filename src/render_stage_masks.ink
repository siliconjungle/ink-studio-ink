module Studio.RenderStageMasks;
import "splats_effects.ink" as fx;
import "portpixel_stamp.ink" as stamp;
import "render_mask_cels.ink" as cels;
import "render_spatial_grade.ink" as spatial;
import "render_effect_context.ink" as fields;
import "render_field_query.ink" as queries;
import "geometry_math.ink" as geometry;
import "rig.ink" as r;

// KIT.splatEffects.prepareMask, used by KIT.rendering.colorStages.create.
// Surface material and lit rules sample the authored point at time 0.
// A texture has RGB or RGBA byte frames. An indexed mask takes a
// static or time-selected PixelStamps cel with -1 for unpainted and 0 for slot zero.
record Frame {basis:fx.Basis,origin:r.Point,radius:f64,}
enum Projection {Axial(Frame),Ribbon(List<fx.Segment>),}
record Texture {
    image:fx.Image,frames:List<List<u32>>,channel:u32,scale:fx.UV,offset:fx.UV,projection:Projection,
}
record Indexed {
    width:u32,height:u32,slots:List<i32>,alpha:List<u32>,size:fx.UV,
    wrap:Bool,top:Bool,projection:Projection,
}
record Sequence {strip:cels.Strip,size:fx.UV,wrap:Bool,top:Bool,projection:Projection,}
record Query {context:spatial.Context,channel:String,fallback:Option<f64>,}
record Field {projection:Projection,channel:fields.Channel,}
enum Source {Color(Texture),Cut(Indexed),Animated(Sequence),Grade(Query),Projected(Field),Queried(queries.Query),}
record Binding {next:fields.Context,source:Source,revision:u32,reused:Bool,}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn uv(u:f64,v:f64)->fx.UV {return fx.UV{u:u,v:v};}
fn validUV(p:fx.UV)->Bool {return is_finite(p.u) && is_finite(p.v);}
fn positive(p:fx.UV)->Bool {return validUV(p) && p.u>0f64 && p.v>0f64;}
fn planar(origin:r.Point,a:fx.Basis,radius:f64)->Projection {
    return Projection.Axial(Frame{basis:a,origin:origin,radius:radius});
}
pub fn xz()->Projection {
    let a=r.identity();
    return planar(r.zero(),fx.basis(a.x,a.z,a.y,false),0f64);
}
pub fn plane(origin:r.Point,along:r.Point,across:r.Point)->Result<Projection,String> {
    let a=fx.basis(along,across,r.identity().y,false);
    if !finite(origin) || !a.ok || !a.usable {return Err("Expected finite plane and independent axes");}
    return Ok(planar(origin,a,0f64));
}
pub fn cylinder(origin:r.Point,along:r.Point,up:r.Point,radius:f64)->Result<Projection,String> {
    let a=fx.basis(along,r.zero(),up,true);
    if !finite(origin) || !a.ok || !a.usable || !is_finite(radius) || radius<=0f64 {
        return Err("Expected positive cylinder radius and independent axes");
    }
    return Ok(planar(origin,a,radius));
}
pub fn ribbon(points:List<r.Point>,up:r.Point)->Result<Projection,String> {
    if length(points)<2 || length(points)>64 {return Err("Expected 2 to 64 ribbon points");}
    let a=fx.ribbon(points,up);
    if !a.ok {return Err("Ribbon points must define a side");}
    return Ok(Projection.Ribbon(a.segments));
}
pub fn project(m:Projection,p:r.Point)->fx.UV {
    return match m {
        Projection.Axial(a)=>fx.projected(a.basis,p,a.origin,a.radius),
        Projection.Ribbon(s)=>fx.nearest(s,p),
    };
}

pub fn rgba(width:u32,height:u32,bytes:List<u32>)->Texture {
    let a=fx.Image{width:f64_from_u32(width),height:f64_from_u32(height),channels:4f64,
        frames:1f64,fps:1f64,wrap:false,repeat:false};
    return Texture{image:a,frames:[bytes],channel:4,scale:uv(1f64,1f64),offset:uv(0f64,0f64),projection:xz()};
}
fn dimension(n:f64)->Bool {return n>0f64 && n<=1048576f64 && floor(n)==n;}
fn bytes(data:List<u32>,n:u32)->Bool {
    return length(data)==n && foldl(data,true,fn(v)=>fn(ok)=>ok && v<=255);
}
fn validImage(a:fx.Image,n:u32)->Bool {
    return dimension(a.width) && dimension(a.height) && n>0 && a.frames==f64_from_u32(n) &&
        a.width*a.height*a.frames<=1048576f64 && (a.channels==3f64 || a.channels==4f64) &&
        a.fps>0f64 && is_finite(a.fps);
}
// Channels are red 0, green 1, blue 2, luminance 3 and alpha 4.
// Color contributions include the texel's opacity before interpolation.
pub fn checkedTexture(t:Texture)->Result<Texture,String> {
    if t.channel>4 || !positive(t.scale) || !validUV(t.offset) {
        return Err("Invalid mask channel or UV transform");
    }
    let a=t.image;
    if !validImage(a,length(t.frames)) {return Err("Expected bounded RGB or RGBA frames");}
    let size=geometry.unsigned(a.width*a.height*a.channels);
    if !foldl(t.frames,true,fn(row)=>fn(ok)=>ok && bytes(row,size)) {return Err("Invalid mask frame bytes");}
    return Ok(t);
}
pub fn texture(t:Texture)->Result<Source,String> {
    let ready=checkedTexture(t)?;
    return Ok(Source.Color(ready));
}
pub fn cel(width:u32,height:u32,slots:List<i32>,alpha:List<u32>)->Indexed {
    return Indexed{width:width,height:height,slots:slots,alpha:alpha,size:uv(1f64,1f64),wrap:false,top:true,projection:xz()};
}
pub fn indexed(t:Indexed)->Result<Source,String> {
    let count=f64_from_u32(t.width)*f64_from_u32(t.height);
    if count<1f64 || count>1048576f64 || !positive(t.size) {return Err("Invalid indexed mask size");}
    let n=geometry.unsigned(count);
    let visible=foldl(t.slots,true,fn(v)=>fn(ok)=>ok && v>= -1 && v<16777214);
    if !visible || length(t.slots)!=n || (length(t.alpha)>0 && !bytes(t.alpha,n)) {
        return Err("Invalid indexed slots or opacity");
    }
    return Ok(Source.Cut(t));
}
pub fn sequence(a:cels.Art,size:fx.UV,wrap:Bool,top:Bool,projection:Projection)->Result<Sequence,String> {
    if !positive(size) {return Err("Invalid indexed mask size");}
    let strip=cels.prepare(a)?;
    return Ok(Sequence{strip:strip,size:size,wrap:wrap,top:top,projection:projection});
}
pub fn animated(a:cels.Art,size:fx.UV,wrap:Bool,top:Bool,projection:Projection)->Result<Source,String> {
    let seq=sequence(a,size,wrap,top,projection)?;
    return Ok(Source.Animated(seq));
}
fn image(seq:Sequence,time:f64)->Indexed {
    let frame=cels.frame(seq.strip,time);
    return Indexed{width:seq.strip.width,height:seq.strip.height,slots:frame.slots,alpha:frame.alpha,
        size:seq.size,wrap:seq.wrap,top:seq.top,projection:seq.projection};
}
// A missing channel uses fallback. A defined field outside the volume
// has value 0, which is still subject to the authored range and invert.
pub fn query(grade:Option<spatial.Grade>,channel:String,fallback:Option<f64>)->Result<Source,String> {
    if channel=="" || !fallback.fold(fn(x)=>is_finite(x),fn(unit)=>true) {return Err("Invalid grade query");}
    return Ok(Source.Grade(Query{context:spatial.context(grade),channel:channel,fallback:fallback}));
}
pub fn boundField(bound:fields.Bound,projection:Projection)->Source {
    return Source.Projected(Field{projection:projection,channel:bound.channel});
}
// Optional projected fields use a frame at the caller's effect time.
// For colorStages.upload pass zero, matching the original rest sample.
pub fn field(c:fields.Context,name:String,channel:String,time:f64,projection:Projection)->Result<Binding,String> {
    let bound=fields.bind(c,name,channel,time)?;
    let s=boundField(bound,projection);
    return Ok(Binding{next:bound.next,source:s,revision:bound.revision,reused:bound.reused});
}

fn color(t:Texture,coords:fx.UV,time:f64)->Option<f64> {
    if !validUV(coords) {return None;}
    let at=fx.texel(t.image,coords,t.offset,t.scale,time);
    if at.offset<0f64 {return Some(0f64);}
    let data=t.frames.at_or(geometry.unsigned(at.frame),[]);
    let k=geometry.unsigned(at.offset);
    let alpha=if t.image.channels==4f64 {data.at_or(k+3,0)} else {255};
    return Some(fx.channel(t.channel,f64_from_u32(data.at_or(k,0)),f64_from_u32(data.at_or(k+1,0)),
        f64_from_u32(data.at_or(k+2,0)),f64_from_u32(alpha)));
}
fn cut(t:Indexed,coords:fx.UV)->Option<f64> {
    if !validUV(coords) {return None;}
    let at=stamp.layout(coords.u,coords.v,t.size.u,t.size.v,f64_from_u32(t.width),f64_from_u32(t.height),t.wrap,t.top);
    if at<0f64 {return Some(0f64);}
    let i=geometry.unsigned(at);
    if t.slots.at_or(i,-1)<0 {return Some(0f64);}
    return Some(f64_from_u32(t.alpha.at_or(i,255))/255f64);
}
pub fn queried(q:queries.Query)->Result<Source,String> {
    if !queries.valid(q) {return Err("Invalid query field, arguments, property path or fallback");}
    return Ok(Source.Queried(q));
}
fn readGrade(q:Query,p:r.Point)->Option<f64> {
    let result=spatial.probe(q.context,spatial.mask(q.channel).field,p).reply;
    if result.status!="ok" {return q.fallback;}
    var value:Option<f64>=q.fallback;
    for v in result.value {if v.name==q.channel {value=Some(v.amount);}}
    return value;
}
fn readField(f:Field,p:r.Point,point:fx.UV)->Option<f64> {
    if !validUV(point) {return None;}
    return Some(fields.sample(f.channel,p,point));
}
fn request(s:Source)->Option<queries.Query> {
    return match s {
        Source.Queried(q)=>Some(q),
        Source.Color(t)=>None,Source.Cut(t)=>None,Source.Animated(t)=>None,Source.Grade(q)=>None,Source.Projected(f)=>None,
    };
}
fn projection(s:Source)->Option<Projection> {
    return match s {
        Source.Color(t)=>Some(t.projection),Source.Cut(t)=>Some(t.projection),
        Source.Animated(t)=>Some(t.projection),Source.Projected(f)=>Some(f.projection),
        Source.Grade(q)=>None,Source.Queried(q)=>None,
    };
}
// Caller-supplied projection result. Invalid or absent UVs have no
// coverage. A valid UV outside a cropped image has coverage zero,
// which can still be inverted after sampling.
pub fn mapped(s:Source,p:r.Point,time:f64,coords:fx.UV)->Option<f64> {
    if !finite(p) {return None;}
    return match s {
        Source.Color(t)=>if is_finite(time) {color(t,coords,time)} else {None},
        Source.Cut(t)=>cut(t,coords),
        Source.Animated(t)=>cut(image(t,time),coords),
        Source.Projected(f)=>readField(f,p,coords),
        Source.Grade(q)=>readGrade(q,p),
        Source.Queried(q)=>q.fallback,
    };
}
pub fn sample(s:Source,p:r.Point,time:f64)->Option<f64> {
    if !finite(p) {return None;}
    let coords=projection(s).fold(fn(m)=>project(m,p),fn(unit)=>uv(0f64,0f64));
    return mapped(s,p,time,coords);
}
