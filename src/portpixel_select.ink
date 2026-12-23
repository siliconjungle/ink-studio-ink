module StudioPortPixelSelect;
import "pixel_mask.ink" as m;
import "js_number.ink" as n;
import "portpixel_paint.ink" as p;

pub fn grid(w:f64,h:f64,large:Bool)->f64 {
    return if p.dimensions(w,h,large) { w*h } else { 0f64 };
}
pub fn contains(w:f64,h:f64,x:f64,y:f64)->Bool {
    return floor(x)==x && floor(y)==y && x>=0f64 && y>=0f64 && x<=w-1f64 && y<=h-1f64;
}
pub fn index(w:f64,x:f64,y:f64)->f64 { return y*w+x; }
pub fn visible(slot:f64,alpha:f64)->f64 { return if slot>=0f64 && alpha>0f64 { slot } else { -1f64 }; }
pub fn wand(value:f64,seed:f64,tolerance:u32)->Bool {
    let a=n.uint32(value);
    let b=n.uint32(seed);
    if tolerance==0 && (a&255)>0 && (b&255)>0 { return value==seed; }
    return m.color_matches(a,b,tolerance);
}
pub fn literal(g:m.Grid,points:List<List<f64>>)->List<u32> {
    var mask:Buffer<u32>=buffer_fill(m.size(g),0);
    var issue:u32=0;
    for point in points {
        let x=point.at_or(0,-1f64);
        let y=point.at_or(1,-1f64);
        if issue==0 {
            if !contains(f64_from_u32(g.width),f64_from_u32(g.height),x,y) { issue=2; } else {
                let pos=n.uint32(index(f64_from_u32(g.width),x,y));
                if mask.at_or(pos,0)>0 { issue=3; }
                mask=mask.set(pos,1);
            }
        }
    }
    if issue>0 { return [issue]; }
    return mask.freeze();
}
pub fn pixels(width:f64,values:List<u32>,start:u32)->List<List<f64>> {
    var out:Buffer<List<f64>>=Buffer.empty();
    var i:u32=start;
    for v in values {
        if v!=0 { out=out.push([n.remainder(f64_from_u32(i),width),floor(f64_from_u32(i)/width)]); }
        i=i+1;
    }
    return out.freeze();
}
fn pack(g:m.Grid,values:List<u32>)->List<u32> {
    return repeat_until(length(values),m.blank(g),fn(out)=>false,fn(i)=>fn(out)=>
        if values.at_or(i,0)==0 { out } else { m.mark(out,i) }).freeze();
}
fn bytes(g:m.Grid,words:List<u32>)->List<u32> {
    let empty:Buffer<u32>=buffer_fill(m.size(g),0);
    return empty.freeze().map_indexed(fn(i)=>fn(v)=>if m.selected(words,i) { 1 } else { 0 });
}
pub fn merge(a:List<u32>,b:List<u32>,op:String)->List<u32> {
    let g=m.Grid{width:length(a),height:1};
    return bytes(g,m.merge(pack(g,a),pack(g,b),op));
}
pub fn modify(g:m.Grid,values:List<u32>,op:String,amount:u32,side:String)->List<u32> {
    return bytes(g,m.modifier(g,pack(g,values),op,amount,side));
}
pub fn cluster(g:m.Grid,values:List<u32>,x:u32,y:u32,diagonal:Bool)->List<u32> {
    return bytes(g,m.cluster(g,pack(g,values),vec2(x,y),diagonal));
}
pub fn marquee(g:m.Grid,x:u32,y:u32,w:u32,h:u32,oval:Bool)->List<u32> {
    return bytes(g,m.marquee(g,m.Rect{x:x,y:y,w:w,h:h},oval));
}
pub fn lasso(g:m.Grid,points:List<List<u32>>)->List<u32> {
    return bytes(g,m.lasso(g,points.map(fn(pt)=>vec2(pt.at_or(0,0),pt.at_or(1,0)))));
}
pub fn sites(count:u32,positions:List<u32>)->List<u32> {
    let initial:Buffer<u32>=buffer_fill(count,0);
    return foldl(positions,initial,fn(pos)=>fn(out)=>out.set(pos,1)).freeze();
}
