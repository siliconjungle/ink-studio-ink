module StudioPhysicsStamps;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_masks.ink" as masks;
import "portscene_services.ink" as service;

// pa9-surface-state.js. Surface coordinates are at rest, independent of
// rigid transforms, solver displacements and the cloth water ledger.
record UV {u:f64,v:f64,}
record Rect {low:UV,high:UV,}
record Channel {id:String,color:Bool,start:f64,lo:f64,hi:f64,units:String,}
record Value {id:String,scalar:f64,color:r.Point,coverage:f64,}
record Sample {chart:String,uv:UV,values:List<Value>,}
pub fn uv(u:f64,v:f64)->UV {return UV{u:u,v:v};}
pub fn rect(a:UV,b:UV)->Rect {return Rect{low:a,high:b};}
pub fn full()->Rect {return rect(uv(0f64,0f64),uv(1f64,1f64));}
fn unit(x:f64)->Bool {return is_finite(x) && x>=0f64 && x<=1f64;}
pub fn isUv(p:UV)->Bool {return unit(p.u) && unit(p.v);}
pub fn window(b:Rect)->Bool {
    return isUv(b.low) && isUv(b.high) && b.high.u>b.low.u && b.high.v>b.low.v;
}
pub fn into(p:UV,b:Rect)->UV {
    return uv(service.into(p.u,b.low.u,b.high.u),service.into(p.v,b.low.v,b.high.v));
}
fn inside(p:UV,b:Rect)->Bool {
    return service.within(p.u,b.low.u,b.high.u) && service.within(p.v,b.low.v,b.high.v);
}
fn relative(p:UV,b:Rect)->UV {
    return uv(r.sat(service.uvPosition(p.u,b.low.u,b.high.u)),r.sat(service.uvPosition(p.v,b.low.v,b.high.v)));
}
fn size(b:Rect,s:UV)->UV {return uv((b.high.u-b.low.u)*s.u,(b.high.v-b.low.v)*s.v);}
fn validRgb(p:r.Point)->Bool {return unit(p.x) && unit(p.y) && unit(p.z);}
pub fn rgb(word:u32)->r.Point {
    let red=rem_or(quot_or(word,65536,0),256,0);
    let green=rem_or(quot_or(word,256,0),256,0);
    return r.point(f64_from_u32(red)/255f64,f64_from_u32(green)/255f64,f64_from_u32(rem_or(word,256,0))/255f64);
}
pub fn number(id:String,start:f64,lo:f64,hi:f64)->Channel {
    return Channel{id:id,color:false,start:start,lo:lo,hi:hi,units:""};
}
pub fn color(id:String)->Channel {return Channel{..number(id,0f64,0f64,0f64),color:true};}
pub fn defaults()->List<Channel> {
    let heat=Channel{..number("heat",20f64,-273.15f64,10000f64),units:"degC"};
    return [color("paint"),heat,number("grime",0f64,0f64,1f64),number("scar",0f64,0f64,1f64),
        number("wear",0f64,0f64,1f64),number("wetness",0f64,0f64,1f64)];
}
fn named(defs:List<Channel>,id:String)->Channel {
    return foldl(defs,color(""),fn(d)=>fn(found)=>if d.id==id {d} else {found});
}
fn validChannel(d:Channel)->Bool {
    let name=d.id;
    if name=="" || name=="__proto__" || name=="constructor" || name=="prototype" || string_byte_len(name)>200 {return false;}
    if d.color {return d==color(d.id);}
    return is_finite(d.lo) && is_finite(d.hi) && is_finite(d.start) && d.start>=d.lo &&
        d.start<=d.hi && string_byte_len(d.units)<=64;
}
// KIT.procedural.surfaceState.channels
pub fn channels(extra:List<Channel>)->Result<List<Channel>,String> {
    if length(extra)>16 {return Err("Too many surface channels");}
    var defs:List<Channel>=defaults();
    var wet:Bool=false;
    var ok:Bool=true;
    for d in extra {
        if !validChannel(d) {ok=false;}
        if d.id=="wetness" {
            if wet {ok=false;}
            wet=true;
            defs=defs.map(fn(x)=>if x.id=="wetness" {d} else {x});
        } else {
            if named(defs,d.id).id!="" {ok=false;}
            defs=defs.concat([d]);
        }
    }
    if !ok {return Err("Invalid or duplicate surface channel");}
    return Ok(defs);
}

// Retained tips hold the already rotated, scaled and tinted raster. A
// separate adapter accepts the Studio pixel brush and supplies this data.
record Tip {left:i32,top:i32,width:u32,height:u32,cost:u32,slots:List<i32>,palette:List<r.Point>,}
record Brush {
    kind:String,bounds:Rect,rows:List<String>,points:List<UV>,width:f64,softness:f64,
    tip:Tip,center:UV,pixel:UV,
}
record Stamp {
    channel:String,mode:String,strength:f64,scalar:f64,color:r.Point,colored:Bool,fromTip:Bool,
    brush:Brush,window:Rect,clip:Rect,maxDepth:f64,frontOnly:Bool,
}
pub fn emptyTip()->Tip {return Tip{left:0,top:0,width:0,height:0,cost:0,slots:[],palette:[]};}
pub fn rectangle(b:Rect)->Brush {
    return Brush{kind:"rect",bounds:b,rows:[],points:[],width:0f64,softness:0f64,
        tip:emptyTip(),center:uv(0f64,0f64),pixel:uv(1f64,1f64)};
}
pub fn bitmap(b:Rect,rows:List<String>)->Brush {return Brush{..rectangle(b),kind:"bitmap",rows:rows};}
pub fn stroke(points:List<UV>,width:f64,softness:f64)->Brush {
    return Brush{..rectangle(full()),kind:"stroke",points:points,width:width,softness:softness};
}
pub fn retained(tip:Tip,at:UV,pixel:UV)->Brush {
    return Brush{..rectangle(full()),kind:"retained",tip:tip,center:at,pixel:pixel};
}
pub fn scalar(channel:String,amount:f64,brush:Brush)->Stamp {
    return Stamp{channel:channel,mode:"set",strength:1f64,scalar:amount,color:r.zero(),colored:false,fromTip:false,
        brush:brush,window:full(),clip:full(),maxDepth:-1f64,frontOnly:false};
}
pub fn paint(channel:String,ink:r.Point,brush:Brush)->Stamp {
    return Stamp{..scalar(channel,0f64,brush),colored:true,color:ink};
}
pub fn wipe(channel:String,brush:Brush)->Stamp {return Stamp{..scalar(channel,0f64,brush),mode:"clear"};}
fn byte(s:String,k:u32)->u32 {return string_byte_at(s,k).fold(fn(v)=>v,fn(u)=>0);}
fn validBitmap(rows:List<String>)->Bool {
    let width=string_byte_len(rows.at_or(0,""));
    if width<1 || width>256 || length(rows)>128 {return false;}
    var valid:Bool=true;
    for row in rows {
        if string_byte_len(row)!=width {valid=false;}
        let ok=repeat_until(width,true,fn(q)=>!q,fn(i)=>fn(q)=>byte(row,i)==35 || byte(row,i)==46);
        if !ok {valid=false;}
    }
    return valid;
}
fn validTip(t:Tip)->Bool {
    if t.cost==0 || t.cost>262144 || t.width==0 || t.height==0 || t.width>256 || t.height>256 {return false;}
    let count=length(t.palette);
    if count==0 || count>255 || length(t.slots)!=t.width*t.height {return false;}
    var ink:Bool=false;
    var valid:Bool=true;
    for slot in t.slots {
        if slot< -1 || f64_from_i32(slot)>=f64_from_u32(count) {valid=false;}
        if slot>=0 {ink=true;}
    }
    return valid && ink && foldl(t.palette,true,fn(p)=>fn(ok)=>ok && validRgb(p));
}
fn validBrush(b:Brush)->Bool {
    if b.kind=="retained" {return isUv(b.center) && isUv(b.pixel) && b.pixel.u>=1e-8f64 && b.pixel.v>=1e-8f64 && validTip(b.tip);}
    if b.kind=="stroke" {
        return length(b.points)>0 && length(b.points)<=8192 && b.width>0f64 && b.width<=128f64 &&
            b.softness>=0f64 && b.softness<=32f64 && foldl(b.points,true,fn(p)=>fn(ok)=>ok && isUv(p));
    }
    return window(b.bounds) && (b.kind=="rect" || (b.kind=="bitmap" && validBitmap(b.rows)));
}
fn validStamp(d:Channel,s:Stamp)->Bool {
    if d.id=="" || !window(s.window) || !window(s.clip) || !unit(s.strength) || !validBrush(s.brush) {return false;}
    if s.maxDepth!= -1f64 && !(s.maxDepth>0f64 && s.maxDepth<=1e4f64) {return false;}
    if s.mode=="clear" {return true;}
    if s.mode=="add" {return !d.color && !s.colored && !s.fromTip && g.abs(s.scalar)<=1e9f64;}
    if s.mode!="set" {return false;}
    if s.fromTip {return s.brush.kind=="retained" && d.color;}
    if d.color {return s.colored && validRgb(s.color);}
    return !s.colored && is_finite(s.scalar) && s.scalar>=d.lo && s.scalar<=d.hi;
}
record Chart {id:String,size:UV,defs:List<Channel>,stamps:List<Stamp>,}
pub fn chart(id:String,size:UV,defs:List<Channel>,stamps:List<Stamp>)->Chart {
    return Chart{id:id,size:size,defs:defs,stamps:stamps};
}
pub fn blank()->Chart {return chart("",uv(0f64,0f64),[],[]);}
fn ready(c:Chart)->Bool {
    if c.id=="" || string_byte_len(c.id)>256 || c.size.u<=0f64 || c.size.v<=0f64 ||
        !(c.size.u<=5e5f64 && c.size.v<=5e5f64) || length(c.stamps)>256 {return false;}
    var points:u32=0;
    var pixels:u32=0;
    var valid:Bool=true;
    for s in c.stamps {
        if !validStamp(named(c.defs,s.channel),s) {valid=false;}
        if length(s.brush.points)>8192 || s.brush.tip.cost>262144 {valid=false;}
        else {
            points=points+length(s.brush.points);
            pixels=pixels+s.brush.tip.cost;
        }
    }
    return valid && points<=8192 && pixels<=262144;
}
pub fn append(c:Chart,s:Stamp)->Result<Chart,String> {
    let next=Chart{..c,stamps:c.stamps.concat([s])};
    if !ready(next) {return Err("Invalid surface stamp or chart budget exceeded");}
    return Ok(next);
}

record Layer {stamp:Stamp,bounds:UV,brush:List<masks.Brush>,slot:u32,}
record Sampler {id:String,defs:List<Channel>,layers:List<Layer>,}
fn slot(defs:List<Channel>,id:String)->u32 {
    return repeat_until(length(defs),0,fn(i)=>defs.at_or(i,color("")).id==id,fn(k)=>fn(i)=>i+1);
}
fn layer(c:Chart,s:Stamp)->Layer {
    let span=size(s.window,c.size);
    let i=slot(c.defs,s.channel);
    if s.brush.kind!="stroke" {return Layer{stamp:s,bounds:span,brush:[],slot:i};}
    let b=s.brush;
    let discs=b.points.map(fn(p)=>masks.Disc{x:p.u*span.u,y:p.v*span.v,radius:b.width*0.5f64});
    let path=masks.brush(discs,b.softness,0f64,true);
    return Layer{stamp:s,bounds:span,brush:[path],slot:i};
}
// KIT.procedural.surfaceState.prepare
pub fn prepare(c:Chart)->Result<Sampler,String> {
    if !ready(c) {return Err("Invalid surface chart");}
    return Ok(Sampler{id:c.id,defs:c.defs,layers:c.stamps.map(fn(s)=>layer(c,s))});
}
fn atPixel(v:f64,n:u32,flip:Bool)->u32 {return g.unsigned(service.bitmap(v,f64_from_u32(n),flip));}
fn mask(layer:Layer,p:UV)->f64 {
    let b=layer.stamp.brush;
    if b.kind=="stroke" {
        let x=p.u*layer.bounds.u;
        let y=p.v*layer.bounds.v;
        return foldl(layer.brush,0f64,fn(path)=>fn(previous)=>masks.sweep(path,x,y).weight);
    }
    if !inside(p,b.bounds) {return 0f64;}
    if b.kind=="rect" {return 1f64;}
    let q=relative(p,b.bounds);
    let row=b.rows.at_or(atPixel(q.v,length(b.rows),true),"");
    return if byte(row,atPixel(q.u,string_byte_len(row),false))==35 {1f64} else {0f64};
}
fn slotAt(b:Brush,p:UV)->i32 {
    let t=b.tip;
    let u=floor((p.u-b.center.u)/b.pixel.u+0.5f64)-f64_from_i32(t.left);
    let v=floor((b.center.v-p.v)/b.pixel.v+0.5f64)-f64_from_i32(t.top);
    if u<0f64 || v<0f64 || u>=f64_from_u32(t.width) || v>=f64_from_u32(t.height) {return -1;}
    return t.slots.at_or(g.unsigned(v)*t.width+g.unsigned(u),-1);
}
fn neutral(d:Channel)->Value {return Value{id:d.id,scalar:d.start,color:r.zero(),coverage:0f64};}
fn blend(next:r.Point,prior:r.Point,a:f64,retained:f64,coverage:f64)->r.Point {
    return r.point(service.stampBlend(next.x,prior.x,a,retained,coverage),
        service.stampBlend(next.y,prior.y,a,retained,coverage),service.stampBlend(next.z,prior.z,a,retained,coverage));
}
fn apply(prev:Value,d:Channel,s:Stamp,a:f64,ink:r.Point)->Value {
    if !(a>0f64) {return prev;}
    if !d.color {
        let value=if s.mode=="clear" {d.start} else {s.scalar};
        return Value{..prev,scalar:service.scalar(s.mode,prev.scalar,value,a,d.lo,d.hi)};
    }
    let left=service.retained(prev.coverage,a);
    if s.mode=="clear" {return if left>0f64 {Value{..prev,coverage:left}} else {neutral(d)};}
    let coverage=a+left;
    return Value{..prev,color:blend(ink,prev.color,a,left,coverage),coverage:coverage};
}
fn overlay(prev:Value,d:Channel,l:Layer,p:UV,distance:f64,facing:f64)->Value {
    let s=l.stamp;
    if !inside(p,s.window) || !inside(p,s.clip) || (s.frontOnly && facing<=0f64) {return prev;}
    if s.maxDepth>0f64 && distance>s.maxDepth+1e-8f64 {return prev;}
    if s.brush.kind=="retained" {
        let cell=slotAt(s.brush,p);
        if cell<0 {return prev;}
        let ink=if s.fromTip {s.brush.tip.palette.at_or(g.unsigned(f64_from_i32(cell)),r.zero())} else {s.color};
        return apply(prev,d,s,s.strength,ink);
    }
    return apply(prev,d,s,s.strength*mask(l,relative(p,s.window)),s.color);
}
pub fn read(s:Sampler,p:UV,distance:f64,facing:f64)->Result<Sample,String> {
    if !isUv(p) {return Err("Surface sampling needs unit UV coordinates");}
    var values:Buffer<Value>=buffer(s.defs.map(fn(d)=>neutral(d)));
    for l in s.layers {
        let d=s.defs.at_or(l.slot,color(""));
        let prev=values.at_or(l.slot,neutral(d));
        values=values.set(l.slot,overlay(prev,d,l,p,distance,facing));
    }
    return Ok(Sample{chart:s.id,uv:p,values:values.freeze()});
}
pub fn sample(c:Chart,p:UV)->Result<Sample,String> {
    let prepared=prepare(c)?;
    return read(prepared,p,0f64,1f64);
}
pub fn get(s:Sample,id:String)->Value {
    return foldl(s.values,neutral(color("")),fn(row)=>fn(prev)=>if row.id==id {row} else {prev});
}
pub fn emptySample()->Sample {return Sample{chart:"",uv:uv(0f64,0f64),values:[]};}
pub fn gridPoint(nu:u32,nv:u32,i:u32)->UV {
    return uv(f64_from_u32(rem_or(i,nu,0))/f64_from_u32(nu-1),f64_from_u32(quot_or(i,nu,0))/f64_from_u32(nv-1));
}
pub fn correspondence(points:List<UV>,weights:List<f64>)->Result<UV,String> {
    let total=service.total(weights);
    if length(points)!=3 || length(weights)!=3 || g.abs(total-1f64)>1e-8f64 ||
        !foldl(weights,true,fn(v)=>fn(ok)=>ok && unit(v)) || !foldl(points,true,fn(v)=>fn(ok)=>ok && isUv(v)) {
        return Err("Surface correspondence needs three barycentric weights");
    }
    let x=service.correspondence(points.map(fn(p)=>p.u),weights,total);
    let y=service.correspondence(points.map(fn(p)=>p.v),weights,total);
    return Ok(uv(x,y));
}
// Internal shading stage shared by pa9's appearance and ramp paths.
pub fn shade(rgb:r.Point,s:Sample,light:f64)->r.Point {
    let ink=get(s,"paint");
    let wear=get(s,"wear").scalar;
    let heat=get(s,"heat").scalar;
    let grime=get(s,"grime").scalar;
    let scar=get(s,"scar").scalar;
    let wet=r.sat(get(s,"wetness").scalar);
    return r.point(service.stain(rgb.x,ink.color.x,light,ink.coverage,wear,heat,grime,scar,wet,0),
        service.stain(rgb.y,ink.color.y,light,ink.coverage,wear,heat,grime,scar,wet,1),
        service.stain(rgb.z,ink.color.z,light,ink.coverage,wear,heat,grime,scar,wet,2));
}
