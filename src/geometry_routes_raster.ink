module Studio.GeometryRoutesRaster;
import "geometry_routes.ink" as r;
import "geometry_routes_paint.ink" as paint;
import "geometry_routes_projected.ink" as model;
import "geometry_routes_camera.ink" as camera;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "portcurve_transport.ink" as kernel;
import "js_math.ink" as js;
import "rig.ink" as v;

record Placement {id:String,cel:u32,projectedPixels:f64,rect:List<f64>,visiblePixels:u32,}
record Canvas {rgba:Buffer<u32>,depth:Buffer<f64>,ids:Buffer<u32>,uv:Buffer<f64>,placements:Buffer<Placement>,
    writes:u32,candidates:u32,issue:String,}
record Rect {left:u32,top:u32,right:u32,bottom:u32,}
record Surface {texture:paint.Image,owner:u32,shift:f64,}
fn blank(size:u32)->Canvas {
    return Canvas{rgba:buffer_fill(size,0),depth:buffer_fill(size,js.infinity()),ids:buffer_fill(size,0),
        uv:buffer_fill(size*2,0f64),placements:Buffer.empty(),writes:0,candidates:0,issue:""};
}
fn failed(state:Canvas,message:String)->Canvas {return Canvas{..state,issue:model.issue(message)};}
fn charge(state:Canvas,box:Rect)->Canvas {
    let n=state.candidates+(box.right-box.left)*(box.bottom-box.top);
    if n>50331648 {return failed(state,"frame exceeds the raster work budget");}
    return Canvas{..state,candidates:n};
}
fn scan(w:u32,box:Rect,texture:paint.Image)->kernel.Scan {
    return kernel.Scan{first:box.left,end:box.right,width:w,w:f64_from_u32(texture.width),h:f64_from_u32(texture.height)};
}
// The scanline kernel returns byte offsets. Accepted texels overwrite
// all planes together. Equal depths retain the first writer.
fn write(state:Canvas,line:List<kernel.Pixel>,surface:Surface,zOverride:f64)->Canvas {
    var rgba:Buffer<u32>=state.rgba;
    var depth:Buffer<f64>=state.depth;
    var ids:Buffer<u32>=state.ids;
    var uv:Buffer<f64>=state.uv;
    var writes:u32=state.writes;
    for pixel in line {
        let z=if zOverride==0f64 {pixel.z} else {zOverride};
        let index=pixel.p;
        if z<depth.at_or(index,0f64) {
            let color=surface.texture.pixels.at_or(m.unsigned(pixel.texel/4f64),0);
            if color>=2147483648 {
                rgba=rgba.set(index,color|4278190080);
                depth=depth.set(index,z);
                ids=ids.set(index,surface.owner);
                uv=uv.set(index*2,pixel.u).set(index*2+1,pixel.v);
                writes=writes+1;
            }
        }
    }
    return Canvas{..state,rgba:rgba,depth:depth,ids:ids,uv:uv,writes:writes};
}
fn lower(a:f64,b:f64,c:f64,limit:u32)->u32 {
    return m.unsigned(js.min(f64_from_u32(limit),js.max(0f64,ceil(js.min(a,js.min(b,c))-0.5f64))));
}
fn upper(a:f64,b:f64,c:f64,limit:u32)->u32 {
    return m.unsigned(js.min(f64_from_u32(limit),floor(js.max(a,js.max(b,c))-0.5f64)+1f64));
}
fn bounds(view:camera.View,tri:kernel.Triangle)->Rect {
    let ax=tri.a.at_or(0,0f64);
    let ay=tri.a.at_or(1,0f64);
    let bx=tri.b.at_or(0,0f64);
    let by=tri.b.at_or(1,0f64);
    let cx=tri.c.at_or(0,0f64);
    let cy=tri.c.at_or(1,0f64);
    return Rect{left:lower(ax,bx,cx,view.width),right:upper(ax,bx,cx,view.width),top:lower(ay,by,cy,view.height),bottom:upper(ay,by,cy,view.height)};
}
fn triangle(a:List<f64>,b:List<f64>,c:List<f64>,shift:f64)->kernel.Triangle {
    let bx=b.at_or(0,0f64)-a.at_or(0,0f64);
    let by=b.at_or(1,0f64)-a.at_or(1,0f64);
    let cx=c.at_or(0,0f64)-a.at_or(0,0f64);
    let cy=c.at_or(1,0f64)-a.at_or(1,0f64);
    return kernel.Triangle{a:a,b:b,c:c,bx:bx,by:by,cx:cx,cy:cy,area:bx*cy-by*cx,shift:shift};
}
fn draw(view:camera.View,tri:kernel.Triangle,surface:Surface,state:Canvas)->Canvas {
    let box=bounds(view,tri);
    if box.right<=box.left || box.bottom<=box.top {return state;}
    if !is_finite(tri.area) {return failed(state,"geometry exceeds the finite screen range");}
    if m.abs(tri.area)<1e-9f64 {return state;}
    var frame:Canvas=charge(state,box);
    if frame.issue!="" || frame.ids.len()==0 {return frame;}
    let info=scan(view.width,box,surface.texture);
    for i in p.indices(box.bottom-box.top) {
        let line=kernel.scanline(tri,info,box.top+i);
        frame=write(frame,line,surface,0f64);
    }
    return frame;
}
fn drawFace(view:camera.View,face:List<model.Vertex>,surface:Surface,state:Canvas)->Canvas {
    if state.issue!="" {return state;}
    let polygon=camera.polygon(view,face);
    if length(polygon)<3 {return state;}
    let a=polygon.at_or(0,[]);
    var b:List<f64>=polygon.at_or(1,[]);
    var frame:Canvas=state;
    for c in polygon.drop(2) {
        if frame.issue=="" {frame=draw(view,triangle(a,b,c,surface.shift),surface,frame);}
        b=c;
    }
    return frame;
}
fn edge(view:camera.View,row:model.Pair)->model.Pair {
    return model.Pair{left:camera.transform(view.camera,row.left),right:camera.transform(view.camera,row.right)};
}
fn emptyPair()->model.Pair {
    let vertex=model.Vertex{point:v.zero(),u:0f64,v:0f64};
    return model.Pair{left:vertex,right:vertex};
}
fn strip(view:camera.View,row:model.Ribbon,texture:paint.Image,state:Canvas)->Canvas {
    let shift=view.time*row.scroll;
    if !(m.abs(shift)<=9007199254740991f64) {return failed(state,"strip scroll exceeds the finite texture range");}
    let surface=Surface{texture:texture,owner:row.owner,shift:shift};
    let edges=row.edges.map(fn(pair)=>edge(view,pair));
    if !foldl(edges,true,fn(pair)=>fn(ok)=>ok && r.finite(pair.left.point) && r.finite(pair.right.point)) {
        return failed(state,"geometry exceeds the finite camera range");
    }
    var prev:model.Pair=edges.at_or(0,emptyPair());
    var frame:Canvas=state;
    for next in edges.drop(1) {
        if frame.issue=="" {
            frame=drawFace(view,[prev.left,prev.right,next.left],surface,frame);
            frame=drawFace(view,[prev.right,next.right,next.left],surface,frame);
        }
        prev=next;
    }
    return frame;
}
