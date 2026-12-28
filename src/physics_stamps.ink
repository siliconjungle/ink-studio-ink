module StudioPhysicsStamps;
import "rig.ink" as r;
import "portcolor_raised.ink" as transfer;
import "geometry_math.ink" as g;
import "geometry_masks.ink" as masks;
import "portscene_services.ink" as service;

// pa9-surface-state.js. Surface coordinates are at rest, independent of
// rigid transforms, solver displacements and the cloth water ledger.
record UV {u:f64,v:f64,}
record Rect {low:UV,high:UV,}
record Channel {id:String,kind:String,color:Bool,start:f64,lo:f64,hi:f64,units:String,}
record Value {id:String,swatch:String,scalar:f64,color:r.Point,coverage:f64,}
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
    return Channel{id:id,kind:"",color:false,start:start,lo:lo,hi:hi,units:""};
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
fn codeUnits(b:u32)->u32 {
    if b<128 {return 1;}
    if b<192 {return 0;}
    return if b>=240 {2} else {1};
}
fn units(s:String)->u32 {
    return repeat_until(string_byte_len(s),0,fn(n)=>n>256,fn(i)=>fn(n)=>n+codeUnits(byte(s,i)));
}
fn validName(name:String)->Bool {
    return name!="" && name!="__proto__" && name!="constructor" && name!="prototype" && units(name)<=200;
}
fn validChannel(d:Channel)->Bool {
    let name=d.id;
    if !validName(name) || d.kind!="" {return false;}
    if d.color {return d==color(d.id);}
    return is_finite(d.lo) && is_finite(d.hi) && is_finite(d.start) && d.start>=d.lo &&
        d.start<=d.hi && units(d.units)<=64;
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

// The rest material schema is separate from optional world channels.
// Coverage distinguishes an unpainted opacity or roughness from black.
fn token(name:String,maskId:Bool)->Bool {
    let n=string_byte_len(name);
    if n==0 || n>64 || (maskId && (n>48 || !validName(name))) {return false;}
    var i:u32=0;
    var ok:Bool=true;
    while i<n limit 64 {
        let b=byte(name,i);
        let alpha=b>=97 && b<=122;
        if !alpha && (i==0 || !(b==45 || (maskId && b==95) || (b>=48 && b<=57))) {ok=false;}
        i=i+1;
    }
    return ok;
}
fn finishChannels()->List<Channel> {
    return [Channel{..color("pigment"),kind:"indexed"},Channel{..number("roughness",0f64,0f64,1f64),kind:"material"},
        Channel{..color("emission"),kind:"emission"},Channel{..color("normal"),kind:"normal"},
        Channel{..number("opacity",0f64,0f64,1f64),kind:"material"},number("shadow-band",0f64,-1f64,1f64),
        number("hatch",1f64,0f64,1f64),number("outline",1f64,0f64,1f64),number("light-spill",1f64,0f64,1f64)];
}
pub fn materialChannels(names:List<String>)->Result<List<Channel>,String> {
    if length(names)>16 {return Err("Too many rest surface masks");}
    var defs:List<Channel>=defaults().concat(finishChannels());
    var ok:Bool=true;
    for name in names {
        let id=string_concat("mask:",name);
        if !token(name,true) || named(defs,id).id!="" {ok=false;}
        defs=defs.concat([number(id,0f64,0f64,1f64)]);
    }
    if !ok {return Err("Invalid or duplicate rest surface mask");}
    return Ok(defs);
}

// Retained tips hold the already rotated, scaled and tinted raster. A
// separate adapter accepts the Studio pixel brush and supplies this data.
record Tip {ids:List<String>,left:i32,top:i32,width:u32,height:u32,cost:u32,slots:List<i32>,palette:List<r.Point>,}
record Placement {at:r.Point,direction:Option<r.Point>,}
record RasterAxes {x:r.Point,y:r.Point,}
record Brush {
    rest:Option<Placement>,
    kind:String,bounds:Rect,rows:List<String>,points:List<UV>,width:f64,softness:f64,
    tip:Tip,center:UV,pixel:UV,
}
record Stamp {
    swatch:String,channel:String,mode:String,strength:f64,scalar:f64,color:r.Point,colored:Bool,fromTip:Bool,
    brush:Brush,window:Rect,clip:Rect,maxDepth:f64,frontOnly:Bool,
}
pub fn emptyTip()->Tip {return Tip{ids:[],left:0,top:0,width:0,height:0,cost:0,slots:[],palette:[]};}
pub fn rectangle(b:Rect)->Brush {
    return Brush{rest:None,kind:"rect",bounds:b,rows:[],points:[],width:0f64,softness:0f64,
        tip:emptyTip(),center:uv(0f64,0f64),pixel:uv(1f64,1f64)};
}
pub fn bitmap(b:Rect,rows:List<String>)->Brush {return Brush{..rectangle(b),kind:"bitmap",rows:rows};}
pub fn stroke(points:List<UV>,width:f64,softness:f64)->Brush {
    return Brush{..rectangle(full()),kind:"stroke",points:points,width:width,softness:softness};
}
pub fn retained(tip:Tip,at:UV,pixel:UV)->Brush {
    return Brush{..rectangle(full()),kind:"retained",tip:tip,center:at,pixel:pixel};
}
pub fn restBrush(tip:Tip,at:r.Point,direction:Option<r.Point>,pixel:UV)->Brush {
    return Brush{..retained(tip,uv(0f64,0f64),pixel),rest:Some(Placement{at:at,direction:direction})};
}
pub fn scalar(channel:String,amount:f64,brush:Brush)->Stamp {
    return Stamp{swatch:"",channel:channel,mode:"set",strength:1f64,scalar:amount,color:r.zero(),colored:false,fromTip:false,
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
    if b.kind=="retained" {
        let limitSize=if b.rest==None {1f64} else {1000f64};
        return isUv(b.center) && b.pixel.u<=limitSize && b.pixel.v<=limitSize && b.pixel.u>=1e-8f64 && b.pixel.v>=1e-8f64 && validTip(b.tip);
    }
    if b.rest!=None {return false;}
    if b.kind=="stroke" {
        return length(b.points)>0 && length(b.points)<=8192 && b.width>0f64 && b.width<=128f64 &&
            b.softness>=0f64 && b.softness<=32f64 && foldl(b.points,true,fn(p)=>fn(ok)=>ok && isUv(p));
    }
    return window(b.bounds) && (b.kind=="rect" || (b.kind=="bitmap" && validBitmap(b.rows)));
}
pub fn pigment(id:String,word:u32,b:Brush)->Stamp {
    return Stamp{..paint("pigment",rgb(word),b),swatch:if word<=16777215 {id} else {""}};
}
fn exact(x:f64)->Bool {return unit(x) && f64_from_u32(g.unsigned(x*255f64))==x*255f64;}
fn indexed(id:String,v:r.Point)->Bool {return token(id,false) && exact(v.x) && exact(v.y) && exact(v.z);}
fn indexedTip(t:Tip)->Bool {
    var ok:Bool=true;
    for cell in t.slots {
        if cell>=0 {
            let i=g.unsigned(f64_from_i32(cell));
            if !indexed(t.ids.at_or(i,""),t.palette.at_or(i,r.zero())) {ok=false;}
        }
    }
    return ok;
}
fn vectorValue(d:Channel,s:Stamp)->Bool {
    let v=s.color;
    if !s.colored || !finiteVector(v) {return false;}
    if d.kind=="indexed" {return indexed(s.swatch,v);}
    if d.kind=="normal" {return g.abs(v.x)<=1f64 && g.abs(v.y)<=1f64 && unit(v.z) && g.len(v)>1e-8f64;}
    if d.kind=="emission" {return v.x>=0f64 && v.y>=0f64 && v.z>=0f64 && v.x<=64f64 && v.y<=64f64 && v.z<=64f64;}
    return validRgb(v);
}
fn validValue(d:Channel,s:Stamp)->Bool {
    if s.mode=="clear" {return true;}
    if s.mode=="add" {return d.kind=="" && !d.color && !s.colored && !s.fromTip && g.abs(s.scalar)<=1e9f64;}
    if s.mode!="set" {return false;}
    if s.fromTip {
        if s.brush.kind!="retained" || !d.color {return false;}
        return d.kind=="" || (d.kind=="indexed" && indexedTip(s.brush.tip));
    }
    if d.color {return vectorValue(d,s);}
    return !s.colored && is_finite(s.scalar) && s.scalar>=d.lo && s.scalar<=d.hi;
}
pub fn valueOf(d:Channel,s:Stamp)->Result<Stamp,String> {
    if !validValue(d,s) {return Err("Invalid surface stamp value");}
    if d.kind=="normal" && s.mode=="set" {return Ok(Stamp{..s,color:g.norm(s.color,r.zero())});}
    return Ok(s);
}
fn validStamp(d:Channel,s:Stamp)->Bool {
    if d.id=="" || !window(s.window) || !window(s.clip) || !unit(s.strength) || !validBrush(s.brush) {return false;}
    if s.maxDepth!= -1f64 && !(s.maxDepth>0f64 && s.maxDepth<=1e4f64) {return false;}
    return validValue(d,s);
}
record Chart {id:String,size:UV,defs:List<Channel>,stamps:List<Stamp>,}
pub fn chart(id:String,size:UV,defs:List<Channel>,stamps:List<Stamp>)->Chart {
    return Chart{id:id,size:size,defs:defs,stamps:stamps};
}
pub fn blank()->Chart {return chart("",uv(0f64,0f64),[],[]);}
fn ready(c:Chart)->Bool {return readyFor(c,false);}
fn readyFor(c:Chart,rest:Bool)->Bool {
    if c.id=="" || units(c.id)>256 || c.size.u<=0f64 || c.size.v<=0f64 ||
        !(c.size.u<=5e5f64 && c.size.v<=5e5f64) || length(c.stamps)>256 {return false;}
    var points:u32=0;
    var pixels:u32=0;
    var valid:Bool=true;
    for s in c.stamps {
        if (!rest && s.brush.rest!=None) || !validStamp(named(c.defs,s.channel),s) {valid=false;}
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

record Layer {axes:Option<RasterAxes>,stamp:Stamp,bounds:UV,brush:List<masks.Brush>,slot:u32,}
record Sampler {id:String,defs:List<Channel>,layers:List<Layer>,}
fn slot(defs:List<Channel>,id:String)->u32 {
    return repeat_until(length(defs),0,fn(i)=>defs.at_or(i,color("")).id==id,fn(k)=>fn(i)=>i+1);
}
fn layer(c:Chart,raw:Stamp)->Layer {
    let s=valueOf(named(c.defs,raw.channel),raw).fold(fn(q)=>q,fn(err)=>raw);
    let span=size(s.window,c.size);
    let i=slot(c.defs,s.channel);
    if s.brush.kind!="stroke" {return Layer{axes:None,stamp:s,bounds:span,brush:[],slot:i};}
    let b=s.brush;
    let discs=b.points.map(fn(p)=>masks.Disc{x:p.u*span.u,y:p.v*span.v,radius:b.width*0.5f64});
    let path=masks.brush(discs,b.softness,0f64,true);
    return Layer{axes:None,stamp:s,bounds:span,brush:[path],slot:i};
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
fn offset(axes:RasterAxes,p:UV)->UV {
    let x=axes.x;
    let y=axes.y;
    return uv(x.x*p.u+x.y*p.v-x.z,y.z-y.x*p.u-y.y*p.v);
}
fn slotAt(b:Brush,p:UV,axes:Option<RasterAxes>)->i32 {
    let delta=axes.fold(fn(a)=>offset(a,p),fn(u)=>uv(p.u-b.center.u,b.center.v-p.v));
    let t=b.tip;
    let u=floor(delta.u/b.pixel.u+0.5f64)-f64_from_i32(t.left);
    let v=floor(delta.v/b.pixel.v+0.5f64)-f64_from_i32(t.top);
    if u<0f64 || v<0f64 || u>=f64_from_u32(t.width) || v>=f64_from_u32(t.height) {return -1;}
    return t.slots.at_or(g.unsigned(v)*t.width+g.unsigned(u),-1);
}
fn neutral(d:Channel)->Value {return Value{id:d.id,swatch:"",scalar:d.start,color:r.zero(),coverage:0f64};}
fn blend(next:r.Point,prior:r.Point,a:f64,retained:f64,coverage:f64)->r.Point {
    return r.point(service.stampBlend(next.x,prior.x,a,retained,coverage),
        service.stampBlend(next.y,prior.y,a,retained,coverage),service.stampBlend(next.z,prior.z,a,retained,coverage));
}
fn apply(prev:Value,d:Channel,s:Stamp,a:f64,ink:r.Point)->Value {
    if !(a>0f64) {return prev;}
    if d.kind=="indexed" {
        if a<0.5f64 {return prev;}
        if s.mode=="clear" {return neutral(d);}
        return Value{..prev,swatch:s.swatch,color:ink,coverage:1f64};
    }
    if !d.color && d.kind!="material" {
        let value=if s.mode=="clear" {d.start} else {s.scalar};
        return Value{..prev,scalar:service.scalar(s.mode,prev.scalar,value,a,d.lo,d.hi)};
    }
    let left=service.retained(prev.coverage,a);
    if s.mode=="clear" {return if left>0f64 {Value{..prev,coverage:left}} else {neutral(d)};}
    let coverage=a+left;
    if d.kind=="material" {return Value{..prev,scalar:service.stampBlend(s.scalar,prev.scalar,a,left,coverage),coverage:coverage};}
    return Value{..prev,color:blend(ink,prev.color,a,left,coverage),coverage:coverage};
}
fn overlay(prev:Value,d:Channel,l:Layer,p:UV,distance:f64,facing:f64)->Value {
    let s=l.stamp;
    if !inside(p,s.window) || !inside(p,s.clip) || (s.frontOnly && facing<=0f64) {return prev;}
    if s.maxDepth>0f64 && distance>s.maxDepth+1e-8f64 {return prev;}
    if s.brush.kind=="retained" {
        let cell=slotAt(s.brush,p,l.axes);
        if cell<0 {return prev;}
        let ink=if s.fromTip {s.brush.tip.palette.at_or(g.unsigned(f64_from_i32(cell)),r.zero())} else {s.color};
        let id=if s.fromTip {s.brush.tip.ids.at_or(g.unsigned(f64_from_i32(cell)),"")} else {s.swatch};
        return apply(prev,d,Stamp{..s,swatch:id},s.strength,ink);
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

pub fn editBounds(padding:Option<UV>)->Result<Rect,String> {
    let p=padding.fold(fn(v)=>v,fn(u)=>uv(0f64,0f64));
    if !isUv(p) || p.u>=0.5f64 || p.v>=0.5f64 {return Err("Invalid rest chart padding");}
    return Ok(rect(p,uv(1f64-p.u,1f64-p.v)));
}

record Corner {chart:String,uv:UV,}
pub fn corresponding(rows:List<Corner>,weights:List<f64>)->Result<Option<Corner>,String> {
    if length(rows)!=3 || length(weights)!=3 || g.abs(service.total(weights)-1f64)>1e-8f64 ||
        !foldl(weights,true,fn(v)=>fn(ok)=>ok && unit(v)) {return Err("Invalid barycentric weights");}
    let id=rows.at_or(0,Corner{chart:"",uv:uv(0f64,0f64)}).chart;
    if !validName(id) || !foldl(rows,true,fn(q)=>fn(ok)=>ok && q.chart==id && isUv(q.uv)) {return Ok(None);}
    let p=correspondence(rows.map(fn(q)=>q.uv),weights)?;
    return Ok(Some(Corner{chart:id,uv:p}));
}

fn active(s:Sample)->Bool {
    let heat=get(s,"heat");
    return (heat.id!="" && heat.scalar!=20f64) || get(s,"paint").coverage>0f64 || get(s,"wear").scalar!=0f64 ||
        get(s,"scar").scalar!=0f64 || get(s,"grime").scalar!=0f64 || get(s,"wetness").scalar>0f64;
}
fn solid(rgb:r.Point,palette:List<r.Point>)->u32 {
    var best:u32=0;
    var cost:f64=1e100f64;
    var i:u32=0;
    for p in palette {
        let d=r.sub(rgb,p);
        let q=0.3f64*d.x*d.x+0.55f64*d.y*d.y+0.15f64*d.z*d.z;
        if (i>0 || length(palette)==1) && q<cost {cost=q;best=i;}
        i=i+1;
    }
    return best;
}
// Palette entries use display bytes, while stamp paint and material albedo are normalized.
pub fn ramp(indices:List<u32>,palette:List<r.Point>,s:Sample)->List<u32> {
    if !active(s) {return indices;}
    let fallback=palette.at_or(1,palette.at_or(0,r.zero()));
    var out:Buffer<u32>=buffer([]);
    var i:u32=0;
    for index in indices {
        let light=service.light(f64_from_u32(i),f64_from_u32(length(indices)));
        out=out.push(solid(shade(palette.at_or(index,fallback),s,light),palette));
        i=i+1;
    }
    return out.freeze();
}
record Finish {surfaceId:String,indices:List<u32>,albedo:r.Point,roughness:f64,}
fn materialValue(v:Value,base:f64)->f64 {return base+(v.scalar-base)*v.coverage;}
pub fn finish(indices:List<u32>,palette:List<r.Point>,albedo:r.Point,roughness:f64,s:Sample)->Finish {
    let wet=r.sat(get(s,"wetness").scalar);
    let rgb=if active(s) {r.scale(shade(r.scale(albedo,255f64),s,1f64),1f64/255f64)} else {albedo};
    let exact=get(s,"pigment");
    let rough=materialValue(get(s,"roughness"),roughness+(0.25f64-roughness)*wet);
    return Finish{surfaceId:s.chart,indices:ramp(indices,palette,s),albedo:if exact.swatch!="" {exact.color} else {rgb},roughness:rough};
}

// Rest charts need not be orthogonal. Padding bounds the editing area only.
// A two-sided chart can accept a point while a front-only stamp rejects it.
record Plane {
    id:String,origin:r.Point,u:r.Point,v:r.Point,depth:f64,minFacing:f64,twoSided:Bool,
    padding:Option<UV>,stamps:List<Stamp>,
}
record Projector {plane:Plane,axis:r.Point,uu:f64,vv:f64,cross:f64,det:f64,sampler:Sampler,}
record Match {chart:String,uv:UV,distance:f64,facing:f64,}
pub fn plane(id:String,origin:r.Point,u:r.Point,v:r.Point)->Plane {
    return Plane{id:id,origin:origin,u:u,v:v,depth:0.035f64,minFacing:0.5f64,twoSided:false,padding:None,stamps:[]};
}
fn finiteVector(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn rowAxis(p:Plane,delta:r.Point,axis:r.Point)->r.Point {
    return r.point(r.dot(p.u,axis),r.dot(p.v,axis),r.dot(delta,axis));
}
fn onPlane(p:Plane,delta:r.Point,n:r.Point,area:f64)->Bool {
    let u=r.dot(r.cross(delta,p.v),n)/area;
    let v=r.dot(r.cross(p.u,delta),n)/area;
    return g.abs(r.dot(delta,n))<=p.depth && u>= -1e-8f64 && u<=1.00000001f64 && v>= -1e-8f64 && v<=1.00000001f64;
}
// Convert a physical tip into two affine rows once. UV offsets alone
// cannot represent a rotated tip on a skewed rest plane.
fn rasterAxes(p:Plane,placement:Placement)->Option<RasterAxes> {
    let cross=r.cross(p.u,p.v);
    let n=g.norm(cross,r.zero());
    let delta=r.sub(placement.at,p.origin);
    let axis=placement.direction.fold(fn(v)=>v,fn(u)=>p.u);
    let planar=g.mad(axis,n,-r.dot(axis,n));
    if !onPlane(p,delta,n,g.len(cross)) || !finiteVector(planar) || !(g.len(planar)>1e-8f64) {return None;}
    let right=g.norm(planar,r.zero());
    return Some(RasterAxes{x:rowAxis(p,delta,right),y:rowAxis(p,delta,r.cross(n,right))});
}
fn restLayer(c:Chart,p:Plane,s:Stamp)->Layer {
    let axes:Option<RasterAxes>=s.brush.rest.fold(fn(v)=>rasterAxes(p,v),fn(u)=>None);
    return Layer{..layer(c,s),axes:axes};
}
pub fn restSampler(p:Plane,defs:List<Channel>)->Result<Sampler,String> {
    let c=chart(p.id,uv(g.len(p.u),g.len(p.v)),defs,p.stamps);
    if !readyFor(c,true) {return Err("Invalid rest surface chart");}
    let layers=c.stamps.map(fn(s)=>restLayer(c,p,s));
    if !foldl(layers,true,fn(l)=>fn(v)=>v && (l.stamp.brush.rest==None || l.axes!=None)) {
        return Err("A rest brush needs an anchor on the chart and a tangential direction");
    }
    return Ok(Sampler{id:c.id,defs:c.defs,layers:layers});
}
fn projector(p:Plane,defs:List<Channel>,coordinatesOnly:Bool)->Result<Projector,String> {
    if !validName(p.id) || !finiteVector(p.origin) || !finiteVector(p.u) || !finiteVector(p.v) ||
        !unit(p.minFacing) || !(p.depth>0f64 && p.depth<=10000f64) {return Err("Invalid rest chart");}
    let bounds=editBounds(p.padding)?;
    let axis=r.cross(p.u,p.v);
    let det=r.dot(axis,axis);
    let uu=r.dot(p.u,p.u);
    let vv=r.dot(p.v,p.v);
    if det<=1e-12f64 || det<=uu*vv*1e-10f64 {return Err("Degenerate rest chart");}
    let sampler:Result<Sampler,String>=if coordinatesOnly {Ok(Sampler{id:p.id,defs:[],layers:[]})} else {restSampler(p,defs)};
    let prepared=sampler?;
    return Ok(Projector{plane:p,axis:g.norm(axis,r.zero()),uu:uu,vv:vv,cross:r.dot(p.u,p.v),det:det,sampler:prepared});
}
pub fn projection(rows:List<Plane>,defs:List<Channel>,coordinatesOnly:Bool)->Result<List<Projector>,String> {
    if length(rows)<1 || length(rows)>32 {return Err("Expected one to 32 rest charts");}
    var out:List<Projector>=[];
    for p in rows {
        let next=projector(p,defs,coordinatesOnly);
        let duplicate=foldl(out,false,fn(q)=>fn(old)=>old || p.id==q.plane.id);
        if !duplicate {out=out.concat(next.fold(fn(v)=>[v],fn(e)=>[]));}
    }
    if length(out)!=length(rows) {return Err("Invalid or duplicate rest chart");}
    return Ok(out);
}
fn unmatched()->Match {return Match{chart:"",uv:uv(0f64,0f64),distance:0f64,facing:0f64};}
pub fn inspect(q:Projector,point:r.Point,normal:r.Point,eligible:Bool)->Match {
    let p=q.plane;
    let d=r.sub(point,p.origin);
    let depth=g.abs(r.dot(d,q.axis));
    let facing=r.dot(q.axis,normal);
    let cosine=if p.twoSided {g.abs(facing)} else {facing};
    if eligible && (depth>p.depth || cosine<p.minFacing || (!p.twoSided && facing<=0f64)) {return unmatched();}
    let a=r.dot(d,p.u);
    let b=r.dot(d,p.v);
    let u=(q.vv*a-q.cross*b)/q.det;
    let v=(q.uu*b-q.cross*a)/q.det;
    if u< -1e-6f64 || v< -1e-6f64 || u>1.000001f64 || v>1.000001f64 {return unmatched();}
    return Match{chart:p.id,uv:uv(r.sat(u),r.sat(v)),distance:depth,facing:facing};
}
pub fn locate(rows:List<Projector>,point:r.Point,normal:r.Point)->Match {
    var best:Match=unmatched();
    for q in rows {
        let hit=inspect(q,point,normal,true);
        if hit.chart!="" && (best.chart=="" || hit.distance<best.distance) {best=hit;}
    }
    return best;
}
fn readMatch(rows:List<Projector>,hit:Match)->Sample {
    var result:Sample=emptySample();
    for q in rows {
        if hit.chart==q.plane.id {
            result=read(q.sampler,hit.uv,hit.distance,hit.facing).fold(fn(v)=>v,fn(e)=>emptySample());
        }
    }
    return result;
}
pub fn projected(rows:List<Projector>,point:r.Point,normal:r.Point)->Sample {
    return readMatch(rows,locate(rows,point,normal));
}

record Model {normal:r.Point,emission:r.Point,opacity:f64,}
pub fn model(n:r.Point)->Model {return Model{normal:n,emission:r.zero(),opacity:1f64};}
record Appearance {
    finish:Finish,model:Model,linear:r.Point,swatch:String,inkControls:List<f64>,sample:Sample,
}
fn mapped(q:Plane,v:Value,normal:r.Point)->r.Point {
    let n=g.norm(normal,r.zero());
    let u=g.norm(g.mad(q.u,n,-r.dot(q.u,n)),g.perp(n));
    let across=r.cross(n,u);
    let axis=if r.dot(across,q.v)<0f64 {r.scale(across,-1f64)} else {across};
    let local=g.mad(g.mad(r.scale(n,v.color.z),u,v.color.x),axis,v.color.y);
    return g.norm(g.lerp(n,g.norm(local,n),v.coverage),n);
}
fn paintedNormal(rows:List<Projector>,s:Sample,n:r.Point)->r.Point {
    let v=get(s,"normal");
    if v.coverage<=0f64 {return n;}
    return foldl(rows,n,fn(q)=>fn(prev)=>if q.plane.id==s.chart {mapped(q.plane,v,n)} else {prev});
}
fn controls(s:Sample)->List<f64> {
    let hatch=get(s,"hatch");
    if hatch.id=="" {return [];}
    let values=[get(s,"shadow-band").scalar,1f64-hatch.scalar,1f64-get(s,"outline").scalar,1f64-get(s,"light-spill").scalar];
    return if foldl(values,false,fn(x)=>fn(any)=>any || x!=0f64) {values} else {[]};
}
pub fn maskValue(a:Appearance,name:String,prior:f64)->f64 {
    let v=get(a.sample,string_concat("mask:",name));
    return if v.id=="" {prior} else {v.scalar};
}
pub fn appearance(base:Finish,original:Model,palette:List<r.Point>,rows:List<Projector>,s:Sample)->Appearance {
    let f=finish(base.indices,palette,base.albedo,base.roughness,s);
    let e=get(s,"emission");
    let m=Model{normal:paintedNormal(rows,s,original.normal),opacity:materialValue(get(s,"opacity"),original.opacity),
        emission:g.lerp(original.emission,e.color,e.coverage)};
    let v=f.albedo;
    let linear=r.point(transfer.decode(v.x),transfer.decode(v.y),transfer.decode(v.z));
    return Appearance{finish:f,model:m,swatch:get(s,"pigment").swatch,linear:linear,inkControls:controls(s),sample:s};
}
pub fn bind(base:Finish,original:Model,palette:List<r.Point>,rows:List<Projector>,point:r.Point)->Appearance {
    let s=projected(rows,point,original.normal);
    return appearance(base,original,palette,rows,s);
}

// pa9.projection exposes authored chart metadata even when baking only
// coordinate correspondence. Inspection ignores depth and facing. The
// chart reader and the normal sampler both enforce them.
record Rest {
    rows:List<Projector>,maskNames:List<String>,hasOpacity:Bool,hasNormal:Bool,hasInkControls:Bool,
}
fn containsChannel(planes:List<Plane>,name:String)->Bool {
    return foldl(planes,false,fn(p)=>fn(found)=>found || foldl(p.stamps,false,fn(s)=>fn(v)=>v || s.channel==name));
}
pub fn restProjection(planes:List<Plane>,names:List<String>,coordinatesOnly:Bool)->Result<Rest,String> {
    let defs=materialChannels(names)?;
    let rows=projection(planes,defs,coordinatesOnly)?;
    let ink=foldl(["shadow-band","hatch","outline","light-spill"],false,fn(id)=>fn(v)=>v || containsChannel(planes,id));
    return Ok(Rest{rows:rows,maskNames:names,hasOpacity:containsChannel(planes,"opacity"),
        hasNormal:containsChannel(planes,"normal"),hasInkControls:ink});
}
pub fn inspectChart(rest:Rest,id:String,p:r.Point,n:r.Point,eligible:Bool)->Match {
    return foldl(rest.rows,unmatched(),fn(q)=>fn(old)=>if q.plane.id==id {inspect(q,p,n,eligible)} else {old});
}
