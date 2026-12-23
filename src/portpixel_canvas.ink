module StudioPortPixelCanvas;
import "pixel_canvas.ink" as c;
import "pixel_frame.ink" as f;
import "pixel_mask.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portpixel_raised.ink" as k;

record Transform { width:u32,height:u32,w:u32,h:u32,x:i32,y:i32,sx:f64,sy:f64, }
fn canvas(t:Transform,index:List<i32>,filter:String)->c.Canvas {
    return c.Canvas{before:g.Grid{width:t.width,height:t.height},grid:g.Grid{width:t.w,height:t.h},
        offset:vec2(t.x,t.y),sx:t.sx,sy:t.sy,index:index,filter:filter};
}
pub fn indices(t:Transform,start:u32,count:u32)->List<i32> {
    let plan=canvas(t,[],"nearest");
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(z)=>c.locate(plan,start+i));
}
pub fn raster(t:Transform,index:List<i32>,slots:List<i32>,alpha:List<u32>,protected:List<i32>,filter:String)->c.Raster {
    let raw=f.Captured{found:true,slots:slots,alpha:alpha,clipping:[]};
    // The JS definition multiplies by height before the last division.
    // Grouping this as sx*sy changes opacity at half-byte boundaries.
    let area=c.ratio(t.width,t.w)*f64_from_u32(t.height)/f64_from_u32(t.h);
    let sample=c.sampling(canvas(Transform{..t,sx:area,sy:1f64},index,filter));
    return c.raster(sample,raw,protected);
}

record Bounds { left:f64,top:f64,right:f64,bottom:f64, }
pub fn include(b:Bounds,x:f64,y:f64)->Bounds {
    return Bounds{left:m.min(b.left,x),top:m.min(b.top,y),right:m.max(b.right,x),bottom:m.max(b.bottom,y)};
}
pub fn rect(b:Bounds,w:f64,h:f64)->List<f64> {
    if b.right<b.left { return [0f64,0f64,w,h]; }
    return [b.left,b.top,b.right-b.left+1f64,b.bottom-b.top+1f64];
}
pub fn transform(width:u32,height:u32,kind:String,values:List<u32>,anchor:String)->Transform {
    let a=values.at_or(0,0);
    let b=values.at_or(1,0);
    let u=values.at_or(2,0);
    let v=values.at_or(3,0);
    let t=Transform{width:width,height:height,w:a,h:b,x:0,y:0,sx:1f64,sy:1f64};
    if kind=="crop" || kind=="trim" {
        return Transform{..t,w:u,h:v,x:c.anchor_offset(a,0,2),y:c.anchor_offset(b,0,2)};
    }
    if kind=="pad" {
        return Transform{..t,w:width+a+u,h:height+b+v,x:c.anchor_offset(0,a,2),y:c.anchor_offset(0,b,2)};
    }
    if kind=="resize" {
        let at=c.anchor(anchor).fold(fn(p)=>p,fn(error)=>vec2(0,0));
        return Transform{..t,x:c.anchor_offset(width,a,at.x),y:c.anchor_offset(height,b,at.y)};
    }
    return Transform{..t,sx:c.ratio(width,a),sy:c.ratio(height,b)};
}
record Selection { pixels:List<List<u32>>,discarded:u32, }
pub fn region(width:f64,w:u32,points:List<List<f64>>,index:List<i32>)->Selection {
    var source:Map<i32,Bool>=Map.empty();
    for point in points {
        let key=n.int32(point.at_or(1,0f64)*width+point.at_or(0,0f64));
        source=source.set(key,true);
    }
    var result:Buffer<List<u32>>=Buffer.empty();
    var kept:Map<i32,Bool>=Map.empty();
    var p:u32=0;
    for key in index {
        if source.get_or(key,false) {
            result=result.push([rem_or(p,w,0),quot_or(p,w,0)]);
            kept=kept.set(key,true);
        }
        p=p+1;
    }
    return Selection{pixels:result.freeze(),discarded:length(source.keys())-length(kept.keys())};
}
fn clean(v:f64)->f64 { return if n.truthy(v) { v } else { 0f64 }; }
pub fn coordinate(value:f64,offset:f64,scale:f64)->f64 { return k.coordinate(k.Shape_coordinate_0{offset:offset,scale:scale},value); }
pub fn guide(values:List<f64>,offset:List<f64>,scale:List<f64>,kind:String,start:u32)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=start;
    for value in values {
        let o=offset.at_or(i,m.nan());
        let k=scale.at_or(i,m.nan());
        let x=if kind=="step" { m.max(1f64,m.min(8192f64,n.round(value/k))) } else {
            if kind=="grid" { clean(n.round((value-o)/k)) } else { clean(n.round(coordinate(value,o,k)*2f64)/2f64) }
        };
        out=out.push(x);
        i=i+1;
    }
    return out.freeze();
}
pub fn valid(w:f64,h:f64,x:f64,y:f64,a:f64,b:f64)->Bool {
    return w>=1f64 && w<=512f64 && h>=1f64 && h<=512f64 && floor(w)==w && floor(h)==h &&
        is_finite(x) && is_finite(y) && is_finite(a) && is_finite(b) && a>0f64 && b>0f64;
}
record Registration { size:List<f64>,offset:List<f64>,scale:List<f64>, }
pub fn preserve(prior:Registration,offset:List<f64>,scale:List<f64>)->Registration {
    return Registration{size:prior.size,offset:prior.offset.map_indexed(fn(i)=>fn(x)=>
        x+offset.at_or(i,m.nan())*prior.scale.at_or(i,m.nan())),
        scale:prior.scale.map_indexed(fn(i)=>fn(x)=>x*scale.at_or(i,m.nan()))};
}
pub fn identity(r:Registration,size:List<f64>)->Bool {
    return size==r.size && r.offset==[0f64,0f64] && r.scale==[1f64,1f64];
}
record Mapped { inside:Bool,values:List<f64>, }
pub fn source(reg:Registration,point:List<f64>,uv:Bool)->Mapped {
    let values=point.map_indexed(fn(i)=>fn(x)=>reg.offset.at_or(i,m.nan())+(x+0.5f64)*reg.scale.at_or(i,m.nan()));
    let checks=values.map_indexed(fn(i)=>fn(x)=>x>=0f64 && x<reg.size.at_or(i,m.nan()));
    let ok=foldl(checks,true,fn(value)=>fn(prev)=>prev && value);
    let coords=if uv { [values.at_or(0,m.nan())/reg.size.at_or(0,m.nan()),1f64-values.at_or(1,m.nan())/reg.size.at_or(1,m.nan())] } else { values };
    return Mapped{inside:ok,values:coords};
}
