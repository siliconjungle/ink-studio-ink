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
