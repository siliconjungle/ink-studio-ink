module Studio.SpriteSurfaceTests;
import "../src/sprite_surface.ink" as s;

// ink-studio ee23e527e767bd90a47edc8a817c6774dbfd7a83:
// update a zero 3x2 atlas with bytes 1..16 then [255,1,2,0].
fn first()->s.Rect {return s.Rect{x:1,y:0,width:2,height:2};}
fn second()->s.Rect {return s.Rect{x:1,y:1,width:1,height:1};}
fn blank()->s.Atlas {
    return s.Atlas{history:s.fresh(),image:s.Raster{width:3,height:2,pixels:[0,0,0,0,0,0]}};
}
fn writes()->Result<s.Atlas,String> {
    let patch=s.Raster{width:2,height:2,pixels:[0x04030201,0x08070605,0x0c0b0a09,0x100f0e0d]};
    let a=s.update(blank(),first(),patch)?;
    return s.update(a,second(),s.Raster{width:1,height:1,pixels:[0x000201ff]});
}
fn test_overlap()->Bool {
    return writes().fold(fn(a)=>a.history.revision==2f64 &&
        a.image.pixels==[0,0x04030201,0x08070605,0,0x000201ff,0x100f0e0d] &&
        s.uploads(a.history,0f64,3,2)==[first(),second()] &&
        s.uploads(a.history,1f64,3,2)==[second()] && s.uploads(a.history,2f64,3,2)==[],fn(e)=>false);
}
fn slowReader()->Result<s.History,String> {
    let a=writes()?;
    var h:s.History=a.history;
    for i in 0..31 {h=s.markDirty(h,3,2,s.whole(3,2)).fold(fn(next)=>next,fn(e)=>s.fresh());}
    return Ok(h);
}
fn test_window()->Bool {
    return slowReader().fold(fn(h)=>s.updatesSince(h,0f64)==None &&
        s.uploads(h,0f64,3,2)==[s.whole(3,2)] && length(s.uploads(h,1f64,3,2))==32 &&
        s.uploads(h,1f64,3,2).take(1)==[second()] && s.updatesSince(h,33f64)==Some([]) &&
        s.updatesSince(h,34f64)==None,fn(e)=>false);
}
fn test_invalid()->Bool {
    let short=s.Raster{width:2,height:2,pixels:[0]};
    let end=s.History{revision:9007199254740991f64,changes:[]};
    return s.update(blank(),first(),short)==Err("A surface update needs a matching top-down RGBA raster") &&
        s.markDirty(s.fresh(),2,2,first())==Err("Invalid atlas update rectangle") &&
        s.markDirty(end,3,2,first())==Err("Invalid atlas revision");
}

// ee23e527e767bd90a47edc8a817c6774dbfd7a83, first touch a half mesh,
// then fork and mark the entire copy without modifying the source.
fn forked()->Result<Bool,String> {
    let words:Buffer<f32>=buffer_fill(30,0.0);
    let verts=words.freeze();
    let h=s.markGeometryDirty(s.freshGeometry(),verts,Some(s.Range{first:3,count:3}))?;
    let pixels=s.markDirty(s.fresh(),2,1,s.whole(2,1))?;
    let atlas=s.Atlas{history:pixels,image:s.Raster{width:2,height:1,pixels:[0,0]}};
    let copy=s.forkGeometry(s.Mesh{atlas:atlas,geometry:h,vertices:verts,normalPixels:[12,34]});
    let moved=s.markGeometryDirty(copy.geometry,copy.vertices,None)?;
    let rect=s.Rect{x:1,y:0,width:1,height:1};
    let next=s.update(copy.atlas,rect,s.Raster{width:1,height:1,pixels:[77]})?;
    return Ok(s.updatesSince(copy.atlas.history,0f64)==None && s.geometryUpdatesSince(copy.geometry,0f64)==None &&
        s.geometryUpdatesSince(moved,1f64)==Some([s.GeometryChange{first:0,count:6,revision:2f64}]) &&
        s.geometryUpdatesSince(h,0f64)==Some([s.GeometryChange{first:3,count:3,revision:1f64}]) &&
        s.updatesSince(next.history,1f64)==Some([s.Change{revision:2f64,rect:rect}]) &&
        next.image.pixels==[0,77] && atlas.image.pixels==[0,0] && copy.normalPixels==[12,34]);
}
fn test_independent_fork()->Bool {return forked()==Ok(true);}
fn test_geometry_validation_and_window()->Bool {
    let data:Buffer<f32>=buffer_fill(30,0.0);
    let vertices=data.set(15,f32_from_bits(0x7fc00000)).freeze();
    let valid:Option<s.Range>=Some(s.Range{first:0,count:3});
    var h:s.GeometryHistory=s.freshGeometry();
    for i in 0..33 {h=s.markGeometryDirty(h,vertices,valid).fold(fn(next)=>next,fn(e)=>s.freshGeometry());}
    let bad:Result<s.GeometryHistory,String>=Err("Invalid surface geometry range");
    return h.revision==33f64 && s.geometryUpdatesSince(h,0f64)==None &&
        s.geometryUpdatesSince(h,1f64).fold(fn(rows)=>length(rows)==32,fn(e)=>false) &&
        s.geometryUpdatesSince(h,33f64)==Some([]) && s.markGeometryDirty(h,vertices,None)==bad &&
        s.markGeometryDirty(h,vertices,Some(s.Range{first:1,count:3}))==bad;
}
