module StudioPortPixelStamp;
import "pixel_raster.ink" as r;
import "pixel_mask.ink" as mask;
import "js_number.ink" as n;
import "js_math.ink" as m;

record Stroke {
    kind:String,slot:i32,rect:List<f64>,rings:List<List<r.Position>>,weights:List<f64>,
    width:f64,closed:Bool,fill:Bool,outline:Bool,stroke:i32,style:r.Fade,border:r.Fade,
}
record Render { slots:List<i32>,issue:String, }
fn draw(g:mask.Grid,s:Stroke,paint:r.Paint)->r.Paint {
    if paint.issue!="" { return paint; }
    if s.kind=="rect" {
        let area=r.rect(s.rect.at_or(0,0f64),s.rect.at_or(1,0f64),s.rect.at_or(2,0f64),s.rect.at_or(3,0f64));
        return r.draw_rect(g,area,s.slot,s.style,paint);
    }
    let radius=s.width*0.5f64;
    if s.kind=="path" {
        let lines=r.polyline(g,s.rings.at_or(0,[]),s.weights,radius,s.closed,r.line_buffer(g,paint.drawing));
        return r.finish_lines(g,lines,s.slot,s.style,paint);
    }
    let filled=if s.fill { r.draw_polygon(g,s.rings,s.slot,s.style,paint) } else { paint };
    if !s.outline || filled.issue!="" { return filled; }
    return r.outline_polygon(g,s.rings,radius,r.Ink{id:s.stroke,alpha:s.border.ink,issue:""},s.border,filled);
}
pub fn fade(mode:String,origin:r.Position,end:r.Position,lo:f64,hi:f64,smooth:Bool,alpha:f64)->r.Fade {
    let dx=end.x-origin.x;
    let dy=end.y-origin.y;
    let linear=mode=="linear";
    let scale=if linear { dx*dx+dy*dy } else { end.y-end.x };
    return r.Fade{mode:mode,origin:origin,direction:if linear { r.Position{x:dx,y:dy} } else { end },
        scale:scale,begin:lo,end:hi,ink:alpha/255f64,smooth:smooth,issue:""};
}
fn decode(code:u32)->i32 {
    if code==46 { return -1; }
    if code<=57 { return r.signed_slot(code-48); }
    if code<=90 { return r.signed_slot(code-55); }
    return r.signed_slot(code-61);
}
pub fn paint(w:u32,h:u32,slots:List<i32>,rows:List<String>,strokes:List<Stroke>)->Render {
    let grid=mask.Grid{width:w,height:h};
    let empty:Buffer<i32>=buffer_fill(w*h,-1);
    let initial=if length(slots)>0 { buffer(slots) } else { if length(rows)==0 { empty } else {
        repeat_until(w*h,empty,fn(out)=>false,fn(p)=>fn(out)=>
            out.set(p,decode(string_byte_at(rows.at_or(quot_or(p,w,0),""),rem_or(p,w,0)).fold(fn(b)=>b,fn(unit)=>46))))
    }};
    let raw=r.Paint{slots:initial,alpha:Buffer.empty(),work:r.untouched(),drawing:0,issue:""};
    let out=foldl(strokes,raw,fn(stroke)=>fn(old)=>draw(grid,stroke,old));
    return Render{slots:out.slots.freeze(),issue:out.issue};
}
pub fn visible(slots:List<i32>,alpha:List<u32>)->List<i32> {
    return slots.map_indexed(fn(i)=>fn(value)=>if alpha.at_or(i,255)==0 { -1 } else { value });
}
pub fn layout(u:f64,v:f64,sx:f64,sy:f64,width:f64,height:f64,wrap:Bool,top:Bool)->f64 {
    let a=u/sx;
    let b=v/sy;
    if !is_finite(a) || !is_finite(b) || (!wrap && (a<0f64 || b<0f64 || a>=1f64 || b>=1f64)) { return -1f64; }
    let x=m.min(width-1f64,floor((a-floor(a))*width));
    let y=m.min(height-1f64,floor((b-floor(b))*height));
    return (if top { height-1f64-y } else { y })*width+x;
}
pub fn rgba(colors:List<i32>,alpha:List<u32>)->List<u32> {
    var pixels:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for color in colors {
        let value=if color<0 { 0 } else { n.uint32(f64_from_i32(color)) };
        pixels=pixels.push(wrapping_shr(value,16));
        pixels=pixels.push(wrapping_shr(value,8)&255);
        pixels=pixels.push(value&255);
        pixels=pixels.push(if color<0 { 0 } else { alpha.at_or(i,255) });
        i=i+1;
    }
    return pixels.freeze();
}
