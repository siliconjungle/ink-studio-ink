module Studio.RenderEdgePixels;

import "std:render" as render;
import "edge_antialias.ink" as edge;
import "render_grid.ink" as frames;
import "portimages_core.ink" as filters;
import "rig.ink" as rgb;

// RGBA8 presentation for packed Studio captures. Match edgeColor's
// displayed RGB neighbourhood. Coverage belongs to the source, whereas
// the presented image is opaque. Work inside one pane at a time.
fn unpack(word:u32)->rgb.Point {
    return rgb.point(filters.decode(f64_from_u32(word&255),255f64),
        filters.decode(f64_from_u32(wrapping_shr(word,8)&255),255f64),
        filters.decode(f64_from_u32(wrapping_shr(word,16)&255),255f64));
}
fn byte(v:f64)->u32 {
    return u32_from_f64(filters.quantize(rgb.sat(v),255f64)).fold(fn(q)=>q,fn(unit)=>0);
}
fn packed(p:rgb.Point)->u32 {
    return 4278190080|byte(p.x)|wrapping_shl(byte(p.y),8)|wrapping_shl(byte(p.z),16);
}
fn mix(a:rgb.Point,b:rgb.Point,t:f64)->rgb.Point {
    return rgb.point(filters.mix(a.x,b.x,t),filters.mix(a.y,b.y,t),filters.mix(a.z,b.z,t));
}
record Cross {middle:rgb.Point,n:rgb.Point,s:rgb.Point,e:rgb.Point,w:rgb.Point,}
record Corners {ne:rgb.Point,nw:rgb.Point,se:rgb.Point,sw:rgb.Point,}
record Axis {x:f64,y:f64,power:f64,}
fn spread(a:f64,b:f64,c:f64,d:f64,e:f64)->f64 {
    let hi=rgb.max(a,rgb.max(rgb.max(b,c),rgb.max(d,e)));
    let lo=rgb.min(a,rgb.min(rgb.min(b,c),rgb.min(d,e)));
    return hi-lo;
}
fn contrast(q:Cross)->f64 {
    let r=spread(q.middle.x,q.n.x,q.s.x,q.e.x,q.w.x);
    let g=spread(q.middle.y,q.n.y,q.s.y,q.e.y,q.w.y);
    let b=spread(q.middle.z,q.n.z,q.s.z,q.e.z,q.w.z);
    return rgb.max(r,rgb.max(g,b));
}
fn axis(n:f64,s:f64,e:f64,w:f64,ne:f64,nw:f64,se:f64,sw:f64)->Axis {
    let x=filters.sobel(ne,e,se,nw,w,sw);
    let y=filters.sobel(nw,n,ne,sw,s,se);
    return Axis{x:x,y:y,power:x*x+y*y};
}
fn strongest(q:Cross,c:Corners)->Axis {
    let red=axis(q.n.x,q.s.x,q.e.x,q.w.x,c.ne.x,c.nw.x,c.se.x,c.sw.x);
    let green=axis(q.n.y,q.s.y,q.e.y,q.w.y,c.ne.y,c.nw.y,c.se.y,c.sw.y);
    let blue=axis(q.n.z,q.s.z,q.e.z,q.w.z,c.ne.z,c.nw.z,c.se.z,c.sw.z);
    let first=if red.power>green.power {red} else {green};
    return if blue.power>first.power {blue} else {first};
}
fn magnitude(x:f64)->f64 {return if x<0f64 {-x} else {x};}
// The paired linear reads in rendering/edge-antialias.js stay within
// one texel of the sample. Reuse the symmetric pairs already fetched.
fn across(q:Cross,c:Corners,a:Axis,strength:f64)->rgb.Point {
    let t=0.88f64/strength;
    let x=magnitude(a.x)*t;
    let y=magnitude(a.y)*t;
    let ends=if a.x*a.y<0f64 {mix(c.nw,c.se,0.5f64)} else {mix(c.ne,c.sw,0.5f64)};
    let row=mix(q.middle,mix(q.e,q.w,0.5f64),x);
    let other=mix(mix(q.n,q.s,0.5f64),ends,x);
    return mix(row,other,y);
}
fn resolve(q:Cross,c:Corners,delta:f64,opaque:u32)->u32 {
    let normal=strongest(q,c);
    let strength=sqrt(normal.power);
    if strength<0.15f64 {return opaque;}
    let coverage=rgb.smooth((delta-0.045f64)/(0.15f64-0.045f64));
    let weight=filters.diagonal(normal.x,normal.y,0.83f64)*coverage;
    if weight<0.025f64 {return opaque;}
    return packed(mix(q.middle,across(q,c,normal,strength),weight));
}
fn texel(data:List<u32>,index:u32)->rgb.Point {return unpack(data.at_or(index,0));}
fn pixel(data:List<u32>,i:u32,left:u32,right:u32,above:u32,below:u32)->u32 {
    let word=data.at_or(i,0);
    let q=Cross{middle:unpack(word),n:texel(data,i+above),s:texel(data,i-below),
        e:texel(data,i+right),w:texel(data,i-left)};
    let delta=contrast(q);
    let opaque=word|4278190080;
    if delta<0.045f64 {return opaque;}
    let corners=Corners{ne:texel(data,i+above+right),nw:texel(data,i+above-left),
        se:texel(data,i-below+right),sw:texel(data,i-below-left)};
    return resolve(q,corners,delta,opaque);
}

fn fits(frame:frames.Frame,v:render.Viewport)->Bool {
    return v.width>0 && v.height>0 && v.width<=frame.w && v.height<=frame.h &&
        v.x<=frame.w-v.width && v.y<=frame.h-v.height;
}
fn paint(out:Buffer<u32>,f:frames.Frame,v:render.Viewport,k:u32)->Buffer<u32> {
    let x=rem_or(k,v.width,0);
    let y=quot_or(k,v.width,0);
    let index=(y+v.y)*f.w+x+v.x;
    let left:u32=choose(x>0,1,0);
    let right:u32=choose(x+1<v.width,1,0);
    let above=choose(y+1<v.height,f.w,0);
    let below=choose(y>0,f.w,0);
    return out.set(index,pixel(f.pixels,index,left,right,above,below));
}
fn pane(out:Buffer<u32>,f:frames.Frame,v:render.Viewport)->Buffer<u32> {
    return repeat_until(v.width*v.height,out,fn(b)=>false,fn(i)=>fn(b)=>paint(b,f,v,i));
}
// Empty panes means a full-frame resolve. Explicit regions clamp at
// each local border. All reads use the original capture, including when
// a region overlaps one already drawn. Untouched pixels retain coverage.
pub fn present(t:edge.Target,f:frames.Frame,panes:List<render.Viewport>)->Result<frames.Frame,String> {
    if !t.attachment.fold(fn(a)=>true,fn(unit)=>false) {return Ok(f);}
    if f.w!=t.next.width || f.h!=t.next.height ||
        f64_from_u32(f.w)*f64_from_u32(f.h)!=f64_from_u32(length(f.pixels)) {
        return Err("Edge source does not match the selected target");
    }
    if !foldl(panes,true,fn(v)=>fn(ok)=>ok && fits(f,v)) {return Err("Edge pane exceeds the source image");}
    if length(panes)==0 {
        let full=render.Viewport{x:0,y:0,width:f.w,height:f.h};
        let data=pane(buffer_fill(length(f.pixels),0),f,full);
        return Ok(frames.Frame{..f,pixels:data.freeze(),alpha:true});
    }
    var out:Buffer<u32>=buffer(f.pixels);
    for v in panes {out=pane(out,f,v);}
    return Ok(frames.Frame{..f,pixels:out.freeze(),alpha:true});
}
