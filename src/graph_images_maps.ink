module Studio.GraphImageMaps;
import "graph_images.ink" as g;
import "graph_images_flow.ink" as flow;
import "portimages_core.ink" as k;
import "js_math.ink" as m;
import "rig.ink" as r;

// Map destination UV centers to source coordinates. An invalid center is
// outside the clipped image. Derivative probes use the unclipped map.
record Projection {inverse:r.Matrix,clip:Bool,}
record Fold {x:Bool,y:Bool,sign:f64,pivot:g.Pair,}
record Arc {center:g.Pair,scale:g.Pair,radius:f64,phase:f64,forward:Bool,}
enum Path {Displace(flow.Path),Project(Projection),Reflect(Fold),Circular(Arc),}
record Geometry {paths:List<Path>,angular:Bool,combine:u32,}
fn one(path:Path)->Geometry {return Geometry{paths:[path],angular:false,combine:0};}
fn bounded(x:f64)->Bool {return is_finite(x) && m.abs(x)<=1e9f64;}
fn pair(p:g.Pair)->Bool {return bounded(p.x) && bounded(p.y);}
fn row(p:r.Point)->Bool {return bounded(p.x) && bounded(p.y) && bounded(p.z);}
fn unit(x:f64)->Bool {return x>= -1e-12f64 && x<=1.000000000001f64;}
fn valid(p:k.UV)->Bool {return bounded(p.x) && bounded(p.y);}
fn outside()->k.UV {return k.uv(1e10f64,1e10f64);}
fn dimension(w:u32,h:u32)->g.Pair {return g.pair(f64_from_u32(w),f64_from_u32(h));}
fn units(name:String,w:u32,h:u32)->Result<g.Pair,String> {
    if name=="pixels" {return Ok(dimension(w,h));}
    if name=="normalized" {return Ok(g.pair(1f64,1f64));}
    return Err("Image coordinates need pixels or normalized units");
}
fn projection(matrix:r.Matrix,clip:Bool)->Result<Geometry,String> {
    let inverse=k.inverse(matrix);
    if k.singular(matrix.x,inverse) {return Err("Image transform matrix must be invertible");}
    return Ok(one(Path.Project(Projection{inverse:inverse,clip:clip})));
}
fn projected(map:Projection,u:f64,v:f64,inside:Bool)->k.UV {
    let p=k.project(map.inverse,u,v);
    if !inside || !map.clip {return p;}
    if !unit(p.x) || !unit(p.y) {return outside();}
    return k.uv(k.unit(p.x),k.unit(p.y));
}
fn fold(map:Fold,u:f64,v:f64)->k.UV {
    let x=if map.x {k.symmetry(u,map.pivot.x,map.sign)} else {u};
    let y=if map.y {k.symmetry(v,map.pivot.y,map.sign)} else {v};
    return k.uv(x,y);
}
fn arc(map:Arc,u:f64,v:f64,inside:Bool)->k.UV {
    let p=k.polar(u,v,map.center.x,map.center.y,map.scale.x,map.scale.y,map.radius,map.phase,map.forward);
    return if !map.forward && inside && p.y>1f64 {outside()} else {p};
}
fn strict(path:Path)->Bool {
    return match path {
        Path.Project(matrix)=>false,
        Path.Reflect(mirror)=>false,
        Path.Circular(ring)=>false,
        Path.Displace(warp)=>true,
    };
}
fn mapped(path:Path,u:f64,v:f64,inside:Bool)->k.UV {
    return match path {
        Path.Displace(warp)=>flow.mapped(warp,k.uv(u,v)),
        Path.Project(matrix)=>projected(matrix,u,v,inside),
        Path.Reflect(mirror)=>fold(mirror,u,v),
        Path.Circular(ring)=>arc(ring,u,v,inside),
    };
}
record Affine {units:String,x:r.Point,y:r.Point,rotation:f64,scale:g.Pair,offset:g.Pair,pivot:Option<g.Pair>,}
pub fn transform()->Affine {
    return Affine{units:"pixels",x:r.point(1f64,0f64,0f64),y:r.point(0f64,1f64,0f64),rotation:0f64,
        scale:g.pair(1f64,1f64),offset:g.pair(0f64,0f64),pivot:None};
}
fn naturalPivot(grid:g.Raster,s:g.Pair)->g.Pair {
    return grid.pivot.fold(fn(p)=>g.pair(p.x*s.x/f64_from_u32(grid.width),p.y*s.y/f64_from_u32(grid.height)),
        fn(u)=>g.pair(s.x/2f64,s.y/2f64));
}
fn forward(grid:g.Raster,o:Affine)->Result<r.Matrix,String> {
    let s=units(o.units,grid.width,grid.height)?;
    let pivot=o.pivot.fold(fn(p)=>p,fn(u)=>naturalPivot(grid,s));
    if !row(o.x) || !row(o.y) || !bounded(o.rotation) || !pair(o.scale) ||
        m.abs(o.scale.x)<1e-9f64 || m.abs(o.scale.y)<1e-9f64 || !pair(pivot) || !pair(o.offset) {
        return Err("Image transform needs a 2 by 3 affine matrix, finite rotation, nonzero scale, pivot and offset");
    }
    return Ok(k.affine(o.x,o.y,o.scale.x,o.scale.y,pivot.x,pivot.y,o.offset.x,o.offset.y,s.x,s.y,o.rotation));
}
fn affineMap(grid:g.Raster,o:Affine)->Result<Geometry,String> {
    let matrix=forward(grid,o)?;
    return projection(matrix,false);
}

record Rect {x:f64,y:f64,width:f64,height:f64,}
record Crop {units:String,rect:Option<Rect>,}
record Bounds {origin:g.Pair,span:g.Pair,}
pub fn crop()->Crop {return Crop{units:"pixels",rect:None};}
pub fn rect(x:f64,y:f64,width:f64,height:f64)->Rect {return Rect{x:x,y:y,width:width,height:height};}
fn full()->Bounds {return Bounds{origin:g.pair(0f64,0f64),span:g.pair(1f64,1f64)};}
fn bounds(grid:g.Raster,o:Crop)->Result<Bounds,String> {
    let s=units(o.units,grid.width,grid.height)?;
    let box=o.rect.fold(fn(p)=>p,fn(u)=>rect(0f64,0f64,s.x,s.y));
    if !bounded(box.x) || !bounded(box.y) || !bounded(box.width) || !bounded(box.height) ||
        box.width<=0f64 || box.height<=0f64 {
        return Err("Image crop needs [x, y, width, height] with positive sides");
    }
    return Ok(Bounds{origin:g.pair(box.x/s.x,box.y/s.y),span:g.pair(box.width/s.x,box.height/s.y)});
}
fn cropMap(b:Bounds)->Geometry {
    let matrix=r.axes(r.point(b.span.x,0f64,b.origin.x),r.point(0f64,b.span.y,b.origin.y),r.point(0f64,0f64,1f64));
    return one(Path.Project(Projection{inverse:matrix,clip:false}));
}
record Symmetry {axis:String,side:String,pivot:g.Pair,}
pub fn symmetry()->Symmetry {return Symmetry{axis:"x",side:"low",pivot:g.pair(0.5f64,0.5f64)};}
fn symmetryMap(o:Symmetry)->Result<Geometry,String> {
    if (o.axis!="x" && o.axis!="y" && o.axis!="both") || (o.side!="low" && o.side!="high") ||
        !g.unit(o.pivot.x) || !g.unit(o.pivot.y) {
        return Err("Image symmetry needs x, y or both, a low or high side and a normalized pivot");
    }
    let sign=if o.side=="low" {-1f64} else {1f64};
    return Ok(one(Path.Reflect(Fold{x:o.axis!="y",y:o.axis!="x",sign:sign,pivot:o.pivot})));
}
record Polar {mode:String,center:g.Pair,radius:f64,rotation:f64,}
pub fn polar()->Polar {return Polar{mode:"toPolar",center:g.pair(0.5f64,0.5f64),radius:0.5f64,rotation:0f64};}
fn polarMap(grid:g.Raster,output:g.Extent,o:Polar)->Result<Geometry,String> {
    if (o.mode!="toPolar" && o.mode!="fromPolar") || !pair(o.center) || !bounded(o.radius) ||
        o.radius<=0f64 || !bounded(o.rotation) {
        return Err("Image polar mapping needs a direction, center, positive radius and finite rotation");
    }
    let direct=o.mode=="toPolar";
    let s=if direct {dimension(grid.width,grid.height)} else {dimension(output.width,output.height)};
    let short=m.min(s.x,s.y);
    let scale=g.pair(short/s.x,short/s.y);
    let ring=Arc{center:o.center,scale:scale,radius:o.radius,phase:k.phase(o.rotation),forward:direct};
    return Ok(Geometry{paths:[Path.Circular(ring)],angular:!direct,combine:0});
}

record Quad {a:g.Pair,b:g.Pair,c:g.Pair,d:g.Pair,}
record Perspective {units:String,corners:Quad,clip:Bool,}
pub fn quad(a:g.Pair,b:g.Pair,c:g.Pair,d:g.Pair)->Quad {return Quad{a:a,b:b,c:c,d:d};}
pub fn perspective()->Perspective {
    let square=quad(g.pair(0f64,0f64),g.pair(1f64,0f64),g.pair(1f64,1f64),g.pair(0f64,1f64));
    return Perspective{units:"normalized",corners:square,clip:true};
}
fn convex(a:k.UV,b:k.UV,c:k.UV)->Bool {return k.convex(b.x-a.x,b.y-a.y,c.x-b.x,c.y-b.y);}
fn relative(p:g.Pair,s:g.Pair)->k.UV {return k.uv(p.x/s.x,p.y/s.y);}
fn perspectiveMap(output:g.Extent,o:Perspective)->Result<Geometry,String> {
    let s=units(o.units,output.width,output.height)?;
    let q=o.corners;
    if !pair(q.a) || !pair(q.b) || !pair(q.c) || !pair(q.d) {
        return Err("Image perspective needs four destination corners and a clip switch");
    }
    let a=relative(q.a,s);
    let b=relative(q.b,s);
    let c=relative(q.c,s);
    let d=relative(q.d,s);
    if !convex(a,b,c) || !convex(b,c,d) || !convex(c,d,a) || !convex(d,a,b) {
        return Err("Perspective corners must be convex and ordered top-left, top-right, bottom-right, bottom-left");
    }
    return projection(k.quad(a,b,c,d),o.clip);
}
fn unchanged()->Projection {
    return Projection{inverse:r.axes(r.point(1f64,0f64,0f64),r.point(0f64,1f64,0f64),r.point(0f64,0f64,1f64)),clip:false};
}
