module Studio.RenderRipple;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "portlens_media.ink" as media;
import "render_ring_sampler.ink" as rings;

// ripple-field.js field(). IDs stay stable when a source is removed or the
// field is cleared. Keep the insertion order, including coincident fronts.
record Settings {
    axis:r.Point,cross:r.Point,amplitude:f64,scale:f64,speed:f64,width:Option<f64>,
    damping:f64,capacity:u32,drops:List<rings.Drop>,
}
record Field {normal:rings.Normal,capacity:u32,serial:u64,}
record Removed {field:Field,removed:u32,}
record Frame {axes:rings.Axes,shape:rings.Shape,drops:List<f32>,count:u32,}
pub fn defaults()->Settings {
    return Settings{axis:r.identity().x,cross:r.identity().z,amplitude:0.3f64,scale:0.3f64,
        speed:1f64,width:None,damping:0.3f64,capacity:64,drops:[]};
}
fn unit(axis:r.Point)->Result<r.Point,String> {
    let n=media.magnitude(axis);
    if !rings.finite(axis) || !(n>1e-9f64) {return Err("Ripple axes must be nonzero and finite");}
    return Ok(media.divide(axis,n));
}
fn positive(x:f64)->Bool {return is_finite(x) && x>0f64;}
fn kernel(o:Settings)->Result<rings.Normal,String> {
    let along=unit(o.axis)?;
    let across=unit(o.cross)?;
    if g.abs(r.dot(along,across))>1e-5f64 {return Err("Ripple axes must be perpendicular");}
    let width=o.width.fold(fn(x)=>x,fn(e)=>o.scale*2.5f64);
    if !media.density(o.amplitude) || !media.density(o.damping) {return Err("Expected nonnegative amplitude and damping");}
    if !positive(o.scale) || !positive(width) || !positive(o.speed) {return Err("Expected positive wavelength, width and speed");}
    let axes=rings.Axes{along:along,across:across};
    let shape=rings.Shape{amplitude:o.amplitude,scale:o.scale,width:width,damping:o.damping};
    return Ok(rings.Normal{axes:axes,shape:shape,speed:o.speed,sources:[]});
}
pub fn size(f:Field)->u32 {return length(f.normal.sources);}
fn sources(f:Field,drops:List<rings.Pulse>)->Field {
    return Field{..f,normal:rings.Normal{..f.normal,sources:drops}};
}
// The returned field's serial is the handle of this addition.
pub fn add(f:Field,d:rings.Drop)->Result<Field,String> {
    if size(f)>=f.capacity {return Err("Ripple drops exceed the field capacity");}
    if !rings.valid(d) {return Err("Expected finite ripple parameters and a positive repeat");}
    let id=f.serial+1;
    let pulse=rings.project(f.normal.axes,d,id);
    return Ok(sources(Field{..f,serial:id},f.normal.sources.concat([pulse])));
}
// KIT.ripple.field
// toolkit.SceneOptics.ripple
pub fn field(o:Settings)->Result<Field,String> {
    let normal=kernel(o)?;
    if o.capacity<1 || o.capacity>64 {return Err("Ripple capacity must be in 1..64");}
    if length(o.drops)>o.capacity {return Err("Ripple drops exceed the field capacity");}
    var result:Result<Field,String>=Ok(Field{normal:normal,capacity:o.capacity,serial:0});
    for d in o.drops {
        result=match result {Ok(f)=>add(f,d),Err(reason)=>Err(reason),};
    }
    return result;
}
fn retained(f:Field,keep:List<rings.Pulse>)->Removed {
    return Removed{field:sources(f,keep),removed:size(f)-length(keep)};
}
pub fn remove(f:Field,id:u64)->Removed {
    return retained(f,f.normal.sources.filter(fn(d)=>d.id!=id));
}
pub fn clear(f:Field)->Field {return sources(f,[]);}
pub fn prune(f:Field,time:f64,reach:f64)->Result<Removed,String> {
    if !is_finite(time) || !media.density(reach) {return Err("Expected finite time and nonnegative ripple reach");}
    let n=f.normal;
    let keep=n.sources.filter(fn(d)=>d.period>0f64 || !media.expired(time,d.start,n.speed,reach,n.shape.width));
    return Ok(retained(f,keep));
}
pub fn sample(f:Field,p:r.Point,time:f64,footprint:f64)->r.Point {
    return rings.ringSampler(f.normal,p,time,footprint);
}

// A reusable Float32 frame writes only active fronts. Leave the tail as
// supplied. Consumers must honor count when a short frame follows a long one.
fn write(out:Buffer<f32>,i:u32,d:rings.Pulse,radius:f64)->Buffer<f32> {
    return out.set(i,f32_from_f64(d.u)).set(i+1,f32_from_f64(d.v))
        .set(i+2,f32_from_f64(radius)).set(i+3,f32_from_f64(d.strength));
}
pub fn frameInto(f:Field,time:f64,storage:Buffer<f32>)->Result<Frame,String> {
    if !is_finite(time) {return Err("Ripple time must be finite");}
    let n=f.normal;
    var rows:Buffer<f32>=storage;
    var active:u32=0;
    if n.shape.amplitude!=0f64 {
        for d in n.sources {
            let radius=rings.front(d,n.speed,time);
            if radius>0f64 && d.strength!=0f64 {
                if active*4+4<=rows.len() {rows=write(rows,active*4,d,radius);}
                active=active+1;
            }
        }
    }
    if active*4>rows.len() {return Err("Ripple frame storage is too small");}
    return Ok(Frame{axes:n.axes,shape:n.shape,drops:rows.freeze(),count:active});
}
pub fn frame(f:Field,time:f64)->Result<Frame,String> {
    let rows:Buffer<f32>=buffer_fill(size(f)*4,0.0);
    return frameInto(f,time,rows);
}
fn value(q:Frame,i:u32)->f64 {return f64_from_f32(q.drops.at_or(i,0.0));}
fn contribution(q:Frame,p:rings.Slope,sum:rings.Slope,i:u32)->rings.Slope {
    return rings.addSlope(sum,q.shape,p.du-value(q,i),p.dv-value(q,i+1),value(q,i+2),value(q,i+3));
}
// KIT.ripple.sampleFrame
pub fn sampleFrame(q:Frame,at:r.Point,footprint:f64)->r.Point {
    let amount=media.amplitude(q.shape.amplitude,footprint,q.shape.scale);
    if amount==0f64 || q.count==0 {return r.zero();}
    let p=rings.offset(q.axes,at);
    let zero=rings.Slope{du:0f64,dv:0f64};
    let sum=repeat_until(q.count,zero,fn(s)=>false,fn(i)=>fn(s)=>contribution(q,p,s,i*4));
    return rings.gradient(q.axes,sum,amount);
}

// The optional destination of KIT.ripple.sampleFrame writes the three
// components and preserves other caller data, including on a zero frame.
pub fn sampleInto(q:Frame,at:r.Point,footprint:f64,out:Buffer<f64>)->Result<List<f64>,String> {
    if out.len()<3 {return Err("A ripple slope needs three output components");}
    let p=sampleFrame(q,at,footprint);
    return Ok(out.set(0,p.x).set(1,p.y).set(2,p.z).freeze());
}
