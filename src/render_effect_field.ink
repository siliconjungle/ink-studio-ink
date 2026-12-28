module Studio.RenderEffectField;
import "splats_stamps.ink" as decal;
import "geometry_domain.ink" as domain;
import "geometry_math.ink" as g;
import "js_math.ink" as math;
import "rig.ink" as r;

// KIT.splatEffects.field, kit/pam-splat-effects.js. These optional
// surface effects use the planar motion grid, not the deposition solver.
// A ready frame is immutable. Retain next after each call to frame so
// an unchanged time and revision can reuse its channel arrays.
record Channel {name:String,decay:f64,sum:Bool,}
record Value {name:String,amount:f64,}
record Footprint {width:u32,height:u32,data:List<f64>,size:decal.Pair,direction:decal.Pair,}
record Brush {
    radius:f64,ring:Bool,width:Option<f64>,speed:f64,velocity:decal.Pair,
    lifetime:Option<f64>,values:List<Value>,source:Option<String>,mask:Option<Footprint>,
}
record Event {at:decal.Pair,time:f64,brush:Brush,}
record Stroke {keys:List<r.Point>,spacing:f64,brush:Brush,}
record Layer {grid:decal.Grid,open:List<u32>,names:List<String>,}
record Frame {
    layer:Layer,time:f64,revision:u32,active:List<decal.Active>,work:f64,
    sources:List<Option<String>>,cells:List<f64>,
}
record Field {
    layer:Layer,channels:List<Channel>,events:List<decal.Stamp>,sources:List<Option<String>>,
    revision:u32,previous:Option<Frame>,
}
record Render {next:Field,image:Frame,reused:Bool,}
record Trace {value:f64,uv:decal.Pair,contributors:u32,source:Option<String>,}

pub fn grid(w:u32,h:u32)->domain.Grid {
    return domain.Grid{width:w,height:h,dx:0.1f64,dz:0.1f64,ox:0f64,oz:0f64};
}
pub fn channel(name:String)->Channel {return Channel{name:name,decay:0f64,sum:false};}
pub fn value(name:String,amount:f64)->Value {return Value{name:name,amount:amount};}
pub fn pair(u:f64,v:f64)->decal.Pair {return decal.Pair{u:u,v:v};}
pub fn brush(values:List<Value>)->Brush {
    return Brush{radius:0.1f64,ring:false,width:None,speed:0f64,velocity:pair(0f64,0f64),
        lifetime:None,values:values,source:None,mask:None};
}
pub fn event(u:f64,v:f64,time:f64,b:Brush)->Event {return Event{at:pair(u,v),time:time,brush:b};}
fn bounded(n:f64,a:f64,b:f64)->Bool {return n>=a && n<=b;}
fn finite(p:decal.Pair)->Bool {return is_finite(p.u) && is_finite(p.v);}
fn ascii(v:u32)->Bool {
    return v==45 || v==95 || (v>=48 && v<=57) || (v>=65 && v<=90) || (v>=97 && v<=122);
}
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(n)=>n,fn(u)=>0);}
fn identifier(name:String)->Bool {
    let n=string_byte_len(name);
    return n>0 && repeat_until(n,true,fn(ok)=> !ok,fn(i)=>fn(ok)=>ascii(byte(name,i)));
}
fn units(s:String,i:u32)->u32 {
    let b=byte(s,i);
    if b>=240 {return 2;}
    return choose(b>=192 || b<128,1,0);
}
fn sourceName(s:String)->Bool {
    let n=string_byte_len(s);
    if n<1 || n>768 {return false;}
    let start:u32=0;
    return repeat_until(n,start,fn(k)=>k>256,fn(i)=>fn(k)=>k+units(s,i))<=256;
}
fn validNames(channels:List<Channel>)->Bool {
    if length(channels)==0 || length(channels)>12 {return false;}
    var ok:Bool=true;
    for a in channels {
        ok=ok && identifier(a.name) && bounded(a.decay,0f64,1000f64) &&
            length(channels.filter(fn(b)=>b.name==a.name))==1;
    }
    return ok;
}
fn stencil(d:domain.Grid,mask:List<Bool>)->List<u32> {
    if length(mask)>0 {return mask.map(fn(active)=>choose(active,1,0));}
    let open:Buffer<u32>=buffer_fill(d.width*d.height,1);
    return open.freeze();
}
// The domain mask is sampled once at each grid center in row order.
// An empty mask means every cell is open.
pub fn field(d:domain.Grid,mask:List<Bool>,channels:List<Channel>)->Result<Field,String> {
    if !domain.valid(d) || (length(mask)>0 && length(mask)!=d.width*d.height) {
        return Err("Invalid field dimensions, spacing or open cells");
    }
    if !validNames(channels) {return Err("Expected 1 to 12 unique field channels and bounded decay");}
    let q=decal.Grid{width:f64_from_u32(d.width),height:f64_from_u32(d.height),dx:d.dx,dz:d.dz,ox:d.ox,oz:d.oz};
    let layer=Layer{grid:q,open:stencil(d,mask),names:channels.map(fn(c)=>c.name)};
    return Ok(Field{layer:layer,channels:channels,events:[],sources:[],revision:0,previous:None});
}
fn slot(names:List<String>,name:String)->u32 {
    var index:u32=0;
    var answer:u32=length(names);
    for a in names {
        if a==name {answer=index;}
        index=index+1;
    }
    return answer;
}
fn validWrites(values:List<Value>,names:List<String>)->Bool {
    if length(values)==0 || length(values)>length(names) {return false;}
    var ok:Bool=true;
    for a in values {
        ok=ok && bounded(a.amount,-10000f64,10000f64) && slot(names,a.name)<length(names) &&
            length(values.filter(fn(b)=>b.name==a.name))==1;
    }
    return ok;
}
fn write(f:Field,v:Value)->decal.Write {
    let i=slot(f.layer.names,v.name);
    let q=f.channels.at_or(i,channel(""));
    return decal.Write{channel:i,value:v.amount,decay:q.decay,sum:q.sum};
}
fn blank()->decal.Mask {
    return decal.Mask{w:0f64,h:0f64,data:[],sx:0f64,sy:0f64,u:0f64,v:0f64,radius:0f64};
}
fn validShape(m:Footprint)->Bool {
    if m.width==0 || m.height==0 || m.width>32 || m.height>32 || length(m.data)!=m.width*m.height {
        return false;
    }
    let dir=g.len(r.point(m.direction.u,m.direction.v,0f64));
    return dir>1e-8f64 && is_finite(dir) && bounded(m.size.u,1e-5f64,100f64) && bounded(m.size.v,1e-5f64,100f64) &&
        foldl(m.data,true,fn(v)=>fn(ok)=>ok && bounded(v,0f64,1f64));
}
fn shape(m:Footprint)->decal.Mask {
    let data=m.data.map(fn(a)=>math.fround(a));
    return decal.mask(f64_from_u32(m.width),f64_from_u32(m.height),data,m.size.u,m.size.v,m.direction.u,m.direction.v);
}
fn validBrush(b:Brush)->Bool {
    let width=b.width.fold(fn(w)=>w,fn(unit)=>b.radius);
    let durations=b.lifetime.fold(fn(v)=>bounded(v,1e-6f64,1e6f64),fn(unit)=>true);
    return bounded(b.radius,1e-6f64,1e5f64) && bounded(width,1e-6f64,1e5f64) &&
        bounded(b.speed,0f64,1e5f64) && finite(b.velocity) && durations &&
        b.source.fold(fn(s)=>sourceName(s),fn(unit)=>true) &&
        b.mask.fold(fn(m)=> !b.ring && b.speed==0f64 && validShape(m),fn(unit)=>true);
}
fn prepared(f:Field,b:Brush)->decal.Stamp {
    let body=b.mask.fold(fn(m)=>shape(m),fn(unit)=>blank());
    let lifetime=b.lifetime.fold(fn(v)=>v,fn(unit)=>f64_from_bits(9218868437227405312));
    let width=b.width.fold(fn(v)=>v,fn(unit)=>b.radius);
    return decal.Stamp{at:pair(0f64,0f64),time:0f64,radius:if body.w>0f64 {body.radius} else {b.radius},
        lifetime:lifetime,ring:b.ring,speed:b.speed,width:width,velocity:b.velocity,
        writes:b.values.map(fn(v)=>write(f,v)),mask:body};
}
fn append(f:Field,rows:List<decal.Stamp>,sources:List<Option<String>>)->Field {
    return Field{..f,events:f.events.concat(rows),sources:f.sources.concat(sources),revision:f.revision+1,previous:None};
}

// Each successful transaction invalidates the snapshot once. Failed
// writes leave all earlier events and their source ids untouched.
fn validEvent(f:Field,e:Event)->Bool {
    return finite(e.at) && bounded(e.time,-1e6f64,1e6f64) && validBrush(e.brush) &&
        validWrites(e.brush.values,f.layer.names);
}
fn place(f:Field,e:Event)->decal.Stamp {
    return decal.Stamp{..prepared(f,e.brush),at:e.at,time:e.time};
}
pub fn stampMany(f:Field,items:List<Event>)->Result<Field,String> {
    if length(items)==0 {return Ok(f);}
    if length(items)>4096-length(f.events) {return Err("Effect field exceeds its stamp budget");}
    if !foldl(items,true,fn(e)=>fn(ok)=>ok && validEvent(f,e)) {return Err("Invalid field stamp");}
    return Ok(append(f,items.map(fn(e)=>place(f,e)),items.map(fn(e)=>e.brush.source)));
}
pub fn stamp(f:Field,e:Event)->Result<Field,String> {return stampMany(f,[e]);}
pub fn clear(f:Field)->Field {return Field{..f,events:[],sources:[],revision:f.revision+1,previous:None};}
fn validKeys(keys:List<r.Point>)->Bool {
    if length(keys)<2 || length(keys)>1024 {return false;}
    var valid:Bool=true;
    var time:f64= -1000001f64;
    for p in keys {
        valid=valid && bounded(p.x,-1e6f64,1e6f64) && p.x>time && is_finite(p.y) && is_finite(p.z);
        time=p.x;
    }
    return valid;
}
// Keys are (time,u,v). Each segment emits its leading endpoint exactly
// once. The final key is shared by neither segment and needs its own cell.
fn path(keys:List<r.Point>,spacing:f64,used:u32)->Result<List<r.Point>,String> {
    var points:Buffer<r.Point>=Buffer.empty();
    var a:r.Point=keys.at_or(0,r.zero());
    var valid:Bool=true;
    for b in keys.drop(1) {
        if valid {
            let steps=decal.stroke(a,b,spacing,f64_from_u32(used+points.len()));
            valid=length(steps)>0;
            for q in steps {points=points.push(q);}
        }
        a=b;
    }
    if !valid {return Err("Effect stroke exceeds its stamp budget");}
    return Ok(points.push(a).freeze());
}
pub fn stroke(f:Field,s:Stroke)->Result<Field,String> {
    if !bounded(s.spacing,0.001f64,1e5f64) || !validKeys(s.keys) {return Err("Invalid effect stroke keys or spacing");}
    if !validBrush(s.brush) || !validWrites(s.brush.values,f.layer.names) {return Err("Invalid stroke brush");}
    let points=path(s.keys,s.spacing,length(f.events))?;
    let base=prepared(f,s.brush);
    let rows=points.map(fn(p)=>decal.Stamp{..base,time:p.x,at:pair(p.y,p.z)});
    return Ok(append(f,rows,points.map(fn(p)=>s.brush.source)));
}
pub fn populate(f:Field,stamps:List<Event>,strokes:List<Stroke>)->Result<Field,String> {
    if length(strokes)>4096 {return Err("Too many field strokes");}
    let first=stampMany(f,stamps)?;
    let start:Result<Field,String>=Ok(first);
    return foldl(strokes,start,fn(s)=>fn(prior)=>prior.fold(fn(q)=>stroke(q,s),fn(e)=>Err(e)));
}
fn draw(f:Field,time:f64)->Result<Render,String> {
    let q=decal.plan(f.layer.grid,f.events,time);
    if q.work>16000000f64 {return Err("Effect frame exceeds its sampling budget");}
    let cells=decal.render(f.layer.grid,f.layer.open,q.active,length(f.channels));
    let image=Frame{layer:f.layer,time:time,revision:f.revision,active:q.active,work:q.work,sources:f.sources,cells:cells};
    let next=Field{..f,previous:Some(image)};
    return Ok(Render{next:next,image:image,reused:false});
}
pub fn frame(f:Field,time:f64)->Result<Render,String> {
    if !bounded(time,-1e6f64,1e6f64) {return Err("Invalid effect field time");}
    return match f.previous {
        Some(p)=>if p.time==time {Ok(Render{next:f,image:p,reused:true})} else {draw(f,time)},
        None=>draw(f,time),
    };
}
pub fn data(f:Frame,name:String)->Option<List<f64>> {
    let i=slot(f.layer.names,name);
    if i==length(f.layer.names) {return None;}
    let count=length(f.layer.open);
    return Some(f.cells.drop(i*count).take(count));
}
pub fn sample(f:Frame,name:String,u:f64,v:f64)->f64 {
    let i=slot(f.layer.names,name);
    if i==length(f.layer.names) {return 0f64;}
    return decal.sampleChannel(f.layer.grid,f.layer.open,f.cells,i,u,v);
}
pub fn traceCell(f:Frame,name:String,x:u32,y:u32)->Result<Trace,String> {
    let i=slot(f.layer.names,name);
    let a=f.layer.grid;
    if i==length(f.layer.names) || f64_from_u32(x)>=a.width || f64_from_u32(y)>=a.height {
        return Err("Field trace needs a named channel and a cell inside the field");
    }
    let hit=decal.trace(a,f.active,f.layer.open,i,f64_from_u32(x),f64_from_u32(y));
    let source:Option<String>=if hit.source==0 {None} else {f.sources.at_or(hit.source-1,None)};
    let amount=f.cells.at_or(i*length(f.layer.open)+hit.cell,0f64);
    return Ok(Trace{value:amount,uv:hit.p,contributors:hit.count,source:source});
}
