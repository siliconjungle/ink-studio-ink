module Studio.RenderFrameSplats;

import "rig.ink" as r;
import "particle_stage.ink" as pool;
import "splat_builder.ink" as builder;
import "animation_frames.ink" as shape;
import "marks.ink" as marks;

// KIT.frameSplats, src/kit/kn-frame-splats.js. Reserve before baking, then
// bind each span once on the live stage. The drawing callback receives only
// its own writable frame. A physics-owned destination still consumes a slot.
record Binding {span:pool.Pool,previous:u32,}
record Frame {stage:pool.Stage,systems:List<Binding>,effectParticles:List<pool.Pool>,}
record Draw {
    span:pool.Pool,owned:List<Bool>,palette:List<f32>,target:pool.Surface,
    used:u32,accepted:Bool,issue:Option<String>,
}
record Style {width:f64,color:u32,rgb:Option<r.Point>,density:f64,emissive:Bool,depth:Bool,}

fn rejected(b:builder.Builder,why:String)->pool.Reservation {
    let span=pool.Pool{first:b.count,n:0};
    let reason:Option<String>=if b.issue!=None {b.issue} else {Some(why)};
    return pool.Reservation{pool:span,next:builder.Builder{..b,issue:reason}};
}
pub fn frameSplats(b:builder.Builder,capacity:u32)->pool.Reservation {
    if capacity==0 {return rejected(b,"Frame splats need a positive capacity");}
    return pool.pool(b,capacity);
}
pub fn frame(stage:pool.Stage)->Frame {
    return Frame{stage:stage,systems:[],effectParticles:[]};
}
pub fn bind(f:Frame,p:pool.Pool,effect:Bool)->Result<Frame,String> {
    let n=wrapping_shr(length(f.stage.scene.data),4);
    if p.n==0 || p.first>n || p.n>n-p.first {return Err("Allocate frame splats before finishing the world");}
    let overlap=foldl(f.systems,false,fn(b)=>fn(found)=>found ||
        (p.first<b.span.first+b.span.n && b.span.first<p.first+p.n));
    if overlap {return Err("A frame splat system can only be attached once");}
    let ranges=if effect {f.effectParticles.concat([p])} else {f.effectParticles};
    return Ok(Frame{..f,systems:f.systems.concat([Binding{span:p,previous:0}]),effectParticles:ranges});
}
pub fn defaults()->Style {
    return Style{width:0.04f64,color:1,rgb:None,density:2f64,emissive:true,depth:false};
}
fn valid(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn channel(x:f64)->Bool {return x>=0f64 && x<=1f64;}
fn pigment(rgb:r.Point)->Bool {return channel(rgb.x) && channel(rgb.y) && channel(rgb.z);}
fn packed(palette:List<f32>,s:Style)->f64 {
    return match s.rgb {
        Some(rgb)=>if pigment(rgb) {shape.rgb(rgb)} else {-1f64},
        None=>f64_from_f32(palette.at_or(s.color,-1.0)),
    };
}
fn paint(palette:List<f32>,s:Style)->Result<shape.Paint,String> {
    let col=packed(palette,s);
    if !(s.width>0f64) || !is_finite(s.width) || s.density<0f64 || !is_finite(s.density) || col<0f64 {
        return Err("A stroke needs positive width, a valid color and a nonnegative density");
    }
    return Ok(shape.Paint{width:s.width,packed:col,density:s.density,flags:shape.flags(s.depth,s.emissive)});
}
fn failed(d:Draw,why:String)->Draw {return Draw{..d,issue:Some(why),accepted:false};}
fn write(w:pool.Surface,i:u32,q:shape.Row)->pool.Surface {
    let e=pool.Emission{..pool.particle(q.center),alpha:q.alpha};
    let c=marks.Covariance{first:q.low,rest:q.high};
    let out=pool.put(w,i,e,c,f32_from_f64(q.color));
    return pool.Surface{data:out.data.set(i*16+11,f32_from_f64(q.flags)),rows:out.rows,base:out.base};
}
fn push(d:Draw,q:shape.Row)->Draw {
    let i=d.span.first+d.used;
    let w=if d.owned.at_or(i,false) {d.target} else {write(d.target,i,q)};
    return Draw{..d,target:w,used:d.used+1,accepted:true};
}
fn stroke(d:Draw,a:r.Point,b:r.Point,p:shape.Paint)->Draw {
    if p.density==0f64 {return Draw{..d,accepted:true};}
    if d.used==d.span.n {return Draw{..d,accepted:false};}
    return push(d,shape.streak(a,b,p));
}
pub fn streak(d:Draw,a:r.Point,b:r.Point,style:Style)->Draw {
    if d.issue!=None {return d;}
    if !valid(a) || !valid(b) {return failed(d,"A streak needs two finite endpoints");}
    return match paint(d.palette,style) {
        Ok(p)=>stroke(d,a,b,p),
        Err(why)=>failed(d,why),
    };
}
pub fn point(d:Draw,p:r.Point,style:Style)->Draw {return streak(d,p,p,style);}
fn start(stage:pool.Stage,span:pool.Pool)->Draw {
    return Draw{target:pool.surface(stage),span:span,owned:stage.physicsOwned,palette:stage.colors,used:0,accepted:true,issue:None};
}
fn hide(w:pool.Surface,i:u32,owned:List<Bool>)->pool.Surface {
    if owned.at_or(i,false) {return w;}
    return pool.hide(w,i);
}
fn finish(f:Frame,b:Binding,d:Draw)->Result<Frame,String> {
    if d.issue!=None {return Err(d.issue.fold(fn(reason)=>reason,fn(unit)=>"Invalid frame splats"));}
    let startIndex=b.span.first+d.used;
    let n=if d.used<b.previous {b.previous-d.used} else {0};
    let owned=d.owned;
    let next=Binding{span:b.span,previous:d.used};
    let rows=repeat_until(n,d.target,fn(w)=>false,fn(i)=>fn(w)=>hide(w,startIndex+i,owned));
    let systems=f.systems.map(fn(a)=>if a.span==b.span {next} else {a});
    return Ok(Frame{..f,stage:pool.publish(f.stage,rows),systems:systems});
}
fn binding(f:Frame,span:pool.Pool)->Result<Binding,String> {
    var active:Option<Binding>=None;
    for system in f.systems {if system.span==span {active=Some(system);}}
    return match active {
        Some(b)=>Ok(b),
        None=>Err("Attach the frame splat system to a stage before drawing"),
    };
}
pub fn update(f:Frame,span:pool.Pool,dt:f64,time:f64,render:fn(f64,f64,Draw)->Draw)->Result<Frame,String> {
    let b=binding(f,span)?;
    return finish(f,b,render(dt,time,start(f.stage,span)));
}
