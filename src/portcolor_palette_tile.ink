module Studio.PaletteTile;

import "portcolor_palette_fields.ink" as fields;
import "portcolor_palette_ramp.ink" as ramps;
import "portcolor_core.ink" as color;
import "render_effect_projection.ink" as projection;
import "rig.ink" as r;

// The projection selects the space and applies warp and scroll. The tile
// maps these coordinates to a compiled field or to one axis of a ramp.
record Layout {width:f64,height:f64,wrap:Bool,across:Bool,polar:Bool,fitU:f64,fitV:f64,}
enum Source {Field(fields.Program),Ramp(ramps.Program),}
record Tile {source:Source,layout:Layout,}
fn layout(size:List<f64>,wrap:Bool,across:Bool,polar:Bool)->Result<Layout,String> {
    let width=size.at_or(0,0f64);
    let height=size.at_or(1,0f64);
    if length(size)!=2 || !is_finite(width) || !is_finite(height) || width<=0f64 || height<=0f64 {
        return Err("A projected palette tile needs two positive finite dimensions");
    }
    let diameter=r.min(width,height);
    let fitU=if polar {width/diameter} else {1f64};
    let fitV=if polar {height/diameter} else {1f64};
    if !is_finite(fitU) || !is_finite(fitV) {return Err("A projected polar aspect ratio must be finite");}
    return Ok(Layout{width:width,height:height,wrap:wrap,across:across,polar:polar,fitU:fitU,fitV:fitV});
}
pub fn panel(program:fields.Program,size:List<f64>,wrap:Bool)->Result<Tile,String> {
    let area=layout(size,wrap,false,program.first.kind=="polar")?;
    return Ok(Tile{source:Source.Field(program),layout:area});
}
pub fn strip(program:ramps.Program,size:List<f64>,wrap:Bool,axis:String)->Result<Tile,String> {
    if axis!="along" && axis!="across" {return Err("Projected ramp axis must be along or across");}
    let area=layout(size,wrap,axis=="across",false)?;
    return Ok(Tile{source:Source.Ramp(program),layout:area});
}
// Seek once per frame. A retained frame keeps its swatches and sampling
// coordinates together, including when an animation is played backwards.
enum Sample {Field(fields.Frame),Ramp(ramps.Frame),}
record Frame {sample:Sample,layout:Layout,time:f64,}
pub fn capture(tile:Tile,seconds:f64)->Result<Frame,String> {
    let selected:Result<Sample,String>=match tile.source {
        Source.Field(program)=>fields.frame(program,seconds).map(fn(f)=>Sample.Field(f)),
        Source.Ramp(program)=>ramps.frame(program,seconds).map(fn(f)=>Sample.Ramp(f)),
    };
    let current=selected?;
    return Ok(Frame{sample:current,layout:tile.layout,time:seconds});
}
pub fn palette(frame:Frame)->List<List<f64>> {
    return match frame.sample {
        Sample.Field(f)=>f.outputPalette,
        Sample.Ramp(f)=>f.outputPalette,
    };
}
record Axes {u:Option<f64>,v:Option<f64>,hsv:fields.Axes,}
pub fn axes()->Axes {return Axes{u:None,v:None,hsv:fields.axes()};}
fn unit(value:Option<f64>)->Bool {return value.fold(fn(x)=>color.unit(x),fn(e)=>true);}
fn hsv(s:Sample)->Bool {
    return match s {
        Sample.Field(f)=>f.kind=="polar" || f.kind=="hueBrightness",
        Sample.Ramp(f)=>false,
    };
}
fn coordinate(raw:f64,override:Option<f64>,wrap:Bool,polar:Bool,fit:f64)->f64 {
    let x=override.fold(fn(value)=>value,fn(e)=>if wrap {color.turn(raw)} else {raw});
    return if polar {0.5f64+(x-0.5f64)*fit} else {x};
}
fn hit(base:projection.Pixel,rgb:List<f64>)->projection.Pixel {
    return projection.Pixel{..base,rgb:r.point(rgb.at_or(0,0f64),rgb.at_or(1,0f64),rgb.at_or(2,0f64)),amount:1f64};
}
// Clip before applying the resolved signal values. The normal projection
// resolve retains coverage, masks and glint.
pub fn paint(frame:Frame,event:projection.Event,a:Axes)->Result<projection.Pixel,String> {
    if frame.time!=event.time {return Err("Palette tile and projected sample must have the same time");}
    if !unit(a.u) || !unit(a.v) || !unit(a.hsv.brightness) || !unit(a.hsv.saturation) ||
        !a.hsv.hue.fold(fn(value)=>is_finite(value),fn(e)=>true) || (a.hsv!=fields.axes() && !hsv(frame.sample)) {
        return Err("Invalid axes for this palette tile");
    }
    let q=frame.layout;
    let x=event.x/q.width;
    let y=event.y/q.height;
    let empty=projection.Pixel{..event.initial,amount:0f64};
    if !is_finite(x) || !is_finite(y) || (!q.wrap && (!color.unit(x) || !color.unit(y))) {return Ok(empty);}
    let u=coordinate(x,a.u,q.wrap,q.polar,q.fitU);
    let v=coordinate(y,a.v,q.wrap,q.polar,q.fitV);
    return match frame.sample {
        Sample.Field(f)=>fields.sampleAxes(f,u,v,a.hsv).map(fn(value)=>value.fold(fn(rgb)=>hit(event.initial,rgb),fn(e)=>empty)),
        Sample.Ramp(f)=>ramps.sample(f,if q.across {v} else {u}).map(fn(rgb)=>hit(event.initial,rgb)),
    };
}
