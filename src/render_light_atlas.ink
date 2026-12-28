module Studio.RenderLightAtlas;

import "render_light_map.ink" as light;
import "rig.ink" as rig;

// SPILL_MAP in rendering/light-map.js. A sheet is fetched by integer
// texel and its light strip is filtered at the right edge of the atlas.
// Stable keys identify the independent sources even if their dimensions
// and revision numbers happen to coincide. A patch is in sheet pixels.
record Stamp {key:u64,width:u32,height:u32,version:u32,}
record Region {x:u32,y:u32,width:u32,height:u32,}
record Sheet {stamp:Stamp,pixels:List<u32>,patch:Option<Region>,}
record Spill {key:u64,map:light.LightMap,}
record Atlas {width:u32,height:u32,pixels:List<u32>,sheet:Option<Stamp>,spill:Option<Stamp>,}
// Destination rectangle, source pitch and first source pixel. All offsets
// and lengths are in RGBA8 words, including non-contiguous brush columns.
record Write {x:u32,y:u32,width:u32,height:u32,stride:u32,first:u32,}
record Binding {next:Atlas,replaced:Bool,paint:Option<Write>,glow:Option<Write>,map:Option<light.LightMap>,}

pub fn empty()->Atlas {return Atlas{width:0,height:0,pixels:[],sheet:None,spill:None};}
pub fn sheet(key:u64,version:u32,width:u32,height:u32,pixels:List<u32>)->Sheet {
    let stamp=Stamp{key:key,width:width,height:height,version:version};
    return Sheet{stamp:stamp,pixels:pixels,patch:None};
}
pub fn spill(key:u64,m:light.LightMap)->Option<Spill> {
    if !m.active {return None;}
    return Some(Spill{key:key,map:m});
}
fn identityOf(s:Spill)->Stamp {
    return Stamp{key:s.key,width:s.map.width,height:s.map.height,version:s.map.version};
}
fn matches(a:Stamp,b:Stamp)->Bool {
    return a.key==b.key && a.width==b.width && a.height==b.height;
}
fn same(a:Option<Stamp>,b:Option<Stamp>)->Bool {
    return a.fold(fn(x)=>b.fold(fn(y)=>matches(x,y),fn(unit)=>false),fn(u)=>b.fold(fn(y)=>false,fn(v)=>true));
}
fn aligned(s:Stamp,pixels:List<u32>)->Bool {
    return s.width>0 && s.height>0 && f64_from_u32(s.width)*f64_from_u32(s.height)==f64_from_u32(length(pixels));
}
fn target(previous:Atlas,base:Sheet,lights:Option<Spill>)->Result<Atlas,String> {
    if !aligned(base.stamp,base.pixels) {return Err("Invalid sheet dimensions");}
    if !lights.fold(fn(v)=>v.map.active && aligned(identityOf(v),v.map.pixels),fn(unit)=>true) {
        return Err("Invalid light strip");
    }
    let extra=lights.fold(fn(v)=>v.map.width,fn(unit)=>0);
    let rows=lights.fold(fn(v)=>v.map.height,fn(unit)=>0);
    let h=choose(rows>base.stamp.height,rows,base.stamp.height);
    let width=f64_from_u32(base.stamp.width)+f64_from_u32(extra);
    if width*f64_from_u32(h)>4294967295f64 {return Err("Light atlas exceeds addressable size");}
    let key:Option<Stamp>=lights.fold(fn(v)=>Some(identityOf(v)),fn(unit)=>None);
    return Ok(Atlas{width:base.stamp.width+extra,height:h,pixels:previous.pixels,sheet:Some(base.stamp),spill:key});
}

fn full(s:Stamp,x:u32)->Write {
    return Write{x:x,y:0,width:s.width,height:s.height,stride:s.width,first:0};
}
fn region(s:Stamp,r:Region)->Result<Option<Write>,String> {
    if r.width==0 || r.height==0 || r.width>s.width || r.height>s.height ||
            r.x>s.width-r.width || r.y>s.height-r.height {return Err("Patch exceeds the sheet");}
    return Ok(Some(Write{x:r.x,y:r.y,width:r.width,height:r.height,stride:s.width,first:r.y*s.width+r.x}));
}
fn edits(base:Sheet,prior:Option<Stamp>,replaced:Bool)->Result<Option<Write>,String> {
    if replaced {return Ok(Some(full(base.stamp,0)));}
    let old=prior.fold(fn(s)=>s.version,fn(unit)=>0);
    if old==base.stamp.version {return Ok(None);}
    if old<4294967295 && base.stamp.version==old+1 {
        return match base.patch {Some(r)=>region(base.stamp,r),None=>Ok(Some(full(base.stamp,0))),};
    }
    // A single patch can only bridge one version.
    return Ok(Some(full(base.stamp,0)));
}
fn lighting(x:u32,prior:Option<Stamp>,current:Option<Stamp>,replaced:Bool)->Option<Write> {
    if !replaced && current==prior {return None;}
    return current.fold(fn(s)=>Some(full(s,x)),fn(unit)=>None);
}

fn texel(out:Buffer<u32>,stride:u32,source:List<u32>,q:Write,i:u32)->Buffer<u32> {
    let row=quot_or(i,q.width,0);
    let col=rem_or(i,q.width,0);
    let value=source.at_or(q.first+row*q.stride+col,0);
    return out.set((q.y+row)*stride+q.x+col,value);
}
fn copy(out:Buffer<u32>,stride:u32,source:List<u32>,q:Write)->Buffer<u32> {
    return repeat_until(q.width*q.height,out,fn(b)=>false,fn(i)=>fn(b)=>texel(b,stride,source,q,i));
}
fn update(out:Buffer<u32>,stride:u32,source:List<u32>,q:Option<Write>)->Buffer<u32> {
    return match q {Some(v)=>copy(out,stride,source,v),None=>out,};
}
fn storage(next:Atlas,replaced:Bool)->Buffer<u32> {
    if replaced {return buffer_fill(next.width*next.height,0);}
    return buffer(next.pixels);
}
fn packed(next:Atlas,replaced:Bool,paint:Option<Write>,glow:Option<Write>,
    base:Sheet,map:Option<light.LightMap>)->List<u32> {
    if !replaced && paint==None && glow==None {return next.pixels;}
    if replaced && next.spill==None {return base.pixels;}
    let first=update(storage(next,replaced),next.width,base.pixels,paint);
    let source:List<u32>=map.fold(fn(m)=>m.pixels,fn(unit)=>[]);
    return update(first,next.width,source,glow).freeze();
}
// Keep the packed image across frames. Reallocation clears the padding.
// A single paint revision may update just the selected rectangle, while
// a light switch rewrites only the occupied part of the light strip.
pub fn bind(prior:Atlas,base:Sheet,lights:Option<Spill>)->Result<Binding,String> {
    let next=target(prior,base,lights)?;
    let replaced= !same(prior.sheet,next.sheet) || !same(prior.spill,next.spill) ||
        prior.width!=next.width || prior.height!=next.height || length(prior.pixels)!=next.width*next.height;
    let paint=edits(base,prior.sheet,replaced)?;
    let glow=lighting(base.stamp.width,prior.spill,next.spill,replaced);
    let map:Option<light.LightMap>=lights.fold(fn(s)=>Some(s.map),fn(unit)=>None);
    let words=packed(next,replaced,paint,glow,base,map);
    return Ok(Binding{next:Atlas{..next,pixels:words},map:map,paint:paint,glow:glow,replaced:replaced});
}
pub fn sample(view:Binding,local:Bool,p:rig.Point,n:rig.Point,time:f64)->rig.Point {
    let image=view.next;
    return view.map.fold(fn(m)=>light.evaluateAtlas(m,local,p,n,time,image.pixels,image.width,image.height),
        fn(unit)=>rig.point(0f64,0f64,0f64));
}
