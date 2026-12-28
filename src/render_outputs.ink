module Studio.RenderOutputs;

import "portlens_frames.ink" as lens;
import "render_grid.ink" as grid;
import "pixel_labels.ink" as labels;
import "rig.ink" as rig;
import "js_math.ink" as math;

// KIT.renderOutputs, render-outputs.js. Storage is row-major starting at
// the top left. One RGBA8 word per pixel, red in the low byte, and two
// interleaved UV values per pixel. ID zero is reserved for the background.
record Owner {id:String,kind:String,}
record Inputs {
    width:u32,height:u32,rgba:List<u32>,depth:List<f64>,ids:List<u32>,uv:List<f64>,
    owners:List<Option<Owner>>,camera:Option<lens.Camera>,
}
record Frame {source:Inputs,names:List<String>,}
pub fn surface(id:String)->Owner {return Owner{id:id,kind:"surface"};}

fn names(rows:List<Option<Owner>>)->Result<List<String>,String> {
    if length(rows)<1 || length(rows)>65536 || rows.at_or(0,None).fold(fn(o)=>true,fn(unit)=>false) {
        return Err("Render outputs: owner table must start with a null entry for ID zero");
    }
    var out:Buffer<String>=Buffer.empty();
    var seen:Map<u64,List<String>>=Map.empty();
    var valid:Bool=true;
    var i:u32=0;
    for row in rows {
        let o=row.fold(fn(value)=>value,fn(unit)=>surface(""));
        if i>0 {
            let hash=labels.id_hash(o.id);
            let prior=seen.get_or(hash,[]);
            var fresh:Bool=true;
            for id in prior {if id==o.id {fresh=false;}}
            valid=valid && fresh && labels.present(o.id) && labels.present(o.kind);
            seen=seen.set(hash,prior.concat([o.id]));
        }
        out=out.push(o.id);
        i=i+1;
    }
    if !valid {return Err("Render outputs: owners need distinct names and a kind");}
    return Ok(out.freeze());
}

fn finite(p:rig.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn unitAxis(axis:rig.Point)->Bool {return math.abs(rig.dot(axis,axis)-1f64)<0.00001f64;}
fn perpendicular(a:rig.Point,b:rig.Point)->Bool {return math.abs(rig.dot(a,b))<0.00001f64;}
fn calibration(c:lens.Camera)->Bool {
    return finite(c.origin) && is_finite(c.cx) && is_finite(c.cy) && is_finite(c.sx) && is_finite(c.sy) &&
        c.sx>0f64 && c.sy>0f64 && unitAxis(c.right) && unitAxis(c.up) && unitAxis(c.forward) &&
        perpendicular(c.right,c.up) && perpendicular(c.right,c.forward) && perpendicular(c.up,c.forward);
}
fn aligned(d:Inputs)->Bool {
    if d.width==0 || d.height==0 || d.width>quot_or(1048576,d.height,0) {return false;}
    let n=d.width*d.height;
    return length(d.rgba)==n && length(d.depth)==n && length(d.ids)==n && length(d.uv)==2*n;
}
fn consistent(d:Inputs,i:u32)->Bool {
    let id=d.ids.at_or(i,0);
    let z=d.depth.at_or(i,0f64);
    if id>=length(d.owners) || !is_finite(d.uv.at_or(2*i,0f64)) || !is_finite(d.uv.at_or(2*i+1,0f64)) {
        return false;
    }
    if id==0 {return z==f64_from_bits(9218868437227405312);}
    return z>=0f64 && is_finite(z) && wrapping_shr(d.rgba.at_or(i,0),24)>0;
}
pub fn create(d:Inputs)->Result<Frame,String> {
    if !aligned(d) {return Err("Render outputs: expected aligned RGBA, depth, ID, and UV buffers");}
    let table=names(d.owners)?;
    if !repeat_until(length(d.ids),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>consistent(d,i)) {
        return Err("Render outputs: surface IDs, depth, UVs, and alpha must agree per pixel");
    }
    if !d.camera.fold(fn(c)=>calibration(c),fn(unit)=>true) {
        return Err("Render outputs: invalid camera calibration or orthonormal basis");
    }
    return Ok(Frame{source:d,names:table});
}

// The resolved image can feed RenderGrid directly. The source lists
// remain immutable, including while a view or a later frame reuses them.
pub fn image(f:Frame)->grid.Frame {
    return grid.Frame{w:f.source.width,h:f.source.height,pixels:f.source.rgba,alpha:true};
}

record Pick {
    x:u32,y:u32,id:u32,owner:Owner,depth:f64,u:f64,v:f64,rgba:u32,position:Option<rig.Point>,
}
fn uint(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
fn pixel(d:Inputs,p:lens.Pixel)->Result<Option<Pick>,String> {
    let i=uint(p.index);
    let id=d.ids.at_or(i,0);
    if id==0 {return Ok(None);}
    let z=d.depth.at_or(i,0f64);
    let point:Option<rig.Point>=d.camera.fold(fn(c)=>Some(lens.position(c,p.px,p.py,z)),fn(unit)=>None);
    if !point.fold(fn(q)=>finite(q),fn(unit)=>true) {
        return Err("Render outputs: surface position exceeds the finite world range");
    }
    let owner=d.owners.at_or(id,None).fold(fn(o)=>o,fn(unit)=>surface(""));
    return Ok(Some(Pick{x:uint(p.px),y:uint(p.py),id:id,owner:owner,depth:z,u:d.uv.at_or(2*i,0f64),
        v:d.uv.at_or(2*i+1,0f64),rgba:d.rgba.at_or(i,0),position:point}));
}
pub fn pick(f:Frame,x:f64,y:f64)->Result<Option<Pick>,String> {
    let w=f64_from_u32(f.source.width);
    if !(x>=0f64 && y>=0f64 && x<w && y<f64_from_u32(f.source.height)) {return Ok(None);}
    return pixel(f.source,lens.pixel(x,y,w));
}
pub fn pickUV(f:Frame,u:f64,v:f64,onSurface:Bool)->Result<Option<Pick>,String> {
    if !(u>=0f64 && u<=1f64 && v>=0f64 && v<=1f64) {return Ok(None);}
    let x=lens.coordinate(u,f64_from_u32(f.source.width),onSurface);
    let y=lens.coordinate(v,f64_from_u32(f.source.height),onSurface);
    return pick(f,x,y);
}

// Color words and ID words stay resident. Derived single-channel masks
// use the same word storage. Floating planes are tightly interleaved.
enum Data {Words(List<u32>),Values(List<f64>),}
record Plane {width:u32,height:u32,channels:u32,data:Data,}
fn plane(f:Frame,channels:u32,data:Data)->Plane {
    return Plane{width:f.source.width,height:f.source.height,channels:channels,data:data};
}
pub fn mask(f:Frame,owner:Option<String>)->Result<Plane,String> {
    let id=owner.fold(fn(name)=>if name=="" { -1f64 } else {lens.ownerId(f.names,name)},fn(unit)=>0f64);
    if id<0f64 {return Err("Render outputs: unknown surface owner");}
    let words=f.source.ids.map(fn(n)=>lens.maskValue(f64_from_u32(n),id));
    return Ok(plane(f,1,Data.Words(words)));
}
fn unusedCamera()->lens.Camera {
    return lens.Camera{origin:rig.zero(),right:rig.zero(),up:rig.zero(),forward:rig.zero(),
        cx:0f64,cy:0f64,sx:1f64,sy:1f64,perspective:false};
}
fn sample(d:Inputs,i:u32,id:u32)->lens.Sample {
    return lens.Sample{id:f64_from_u32(id),z:d.depth.at_or(i,0f64),
        u:d.uv.at_or(2*i,0f64),v:d.uv.at_or(2*i+1,0f64)};
}
fn values(d:Inputs,layout:lens.Layout,miss:f64)->Result<Data,String> {
    if layout.mode==0 && !is_finite(miss) {return Err("Render outputs: a depth raster needs a finite miss value");}
    if layout.mode==2 && (!is_finite(miss) || !d.camera.fold(fn(c)=>true,fn(unit)=>false)) {
        return Err("Render outputs: a position raster needs camera calibration and a finite miss value");
    }
    let c=d.camera.fold(fn(camera)=>camera,fn(unit)=>unusedCamera());
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var valid:Bool=true;
    for id in d.ids {
        let p=lens.rasterValue(sample(d,i,id),f64_from_u32(i),layout.w,layout.mode,c,miss);
        if layout.mode==2 {valid=valid && finite(p);}
        out=lens.writeValue(out,p,layout.mode);
        i=i+1;
    }
    if !valid {return Err("Render outputs: surface position exceeds the finite world range");}
    return Ok(Data.Values(out.freeze()));
}
pub fn raster(f:Frame,channel:String,miss:f64)->Result<Plane,String> {
    let d=f.source;
    let layout=lens.layout(f64_from_u32(d.width),f64_from_u32(d.height),channel);
    if layout.mode==3 {return Ok(plane(f,4,Data.Words(d.rgba)));}
    if layout.mode==4 {return Ok(plane(f,1,Data.Words(d.ids)));}
    if layout.mode>4 {return Err("Render outputs: unknown render output channel");}
    let data=values(d,layout,miss)?;
    return Ok(plane(f,layout.channels,data));
}
