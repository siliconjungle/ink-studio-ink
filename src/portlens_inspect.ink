module StudioLensInspect;
import "js_math.ink" as m;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_number.ink" as n;

pub fn color(v:f64)->r.Point {
    return g.divide(r.point(n.right(v,16f64),n.bit_and(n.right(v,8f64),255f64),n.bit_and(v,255f64)),255f64);
}
fn bound(x:f64,a:f64,b:f64)->f64 {return m.max(a,m.min(b,x));}
fn clamp(x:f64)->f64 {return bound(x,0f64,1f64);}
fn unit(x:f64)->Bool {return x>=0f64 && x<=1f64;}
fn extent(row:r.Point,half:r.Point)->f64 {return m.abs(row.x)*half.x+m.abs(row.y)*half.y+m.abs(row.z)*half.z;}
pub fn halfSize(matrix:r.Matrix,half:r.Point)->r.Point {
    return r.point(extent(matrix.x,half),extent(matrix.y,half),extent(matrix.z,half));
}
pub fn transform(matrix:r.Matrix,p:r.Point,offset:r.Point)->r.Point {return r.add(r.apply(matrix,p),offset);}
record Anchor {at:r.Point,half:r.Point,}
pub fn anchor(points:List<r.Point>)->Anchor {
    let inf=f64_from_bits(9218868437227405312);
    var lo:r.Point=r.point(inf,inf,inf);
    var hi:r.Point=r.point(-inf,-inf,-inf);
    for p in points {
        lo=r.point(m.min(lo.x,p.x),m.min(lo.y,p.y),m.min(lo.z,p.z));
        hi=r.point(m.max(hi.x,p.x),m.max(hi.y,p.y),m.max(hi.z,p.z));
    }
    let d=r.scale(r.sub(hi,lo),0.5f64);
    return Anchor{at:r.scale(r.add(lo,hi),0.5f64),half:r.point(m.max(0.02f64,d.x),m.max(0.02f64,d.y),m.max(0.02f64,d.z))};
}
record Camera {matrix:r.Matrix,offset:r.Point,tangent:f64,aspect:f64,ortho:Bool,near:f64,far:f64,start:f64,end:f64,}
pub fn project(c:Camera,p:r.Point)->List<f64> {
    let v=transform(c.matrix,p,c.offset);
    let z=-v.z;
    if z<c.near || z>c.far {return [];}
    let f=if c.ortho {c.tangent} else {c.tangent*z};
    return [0.5f64+v.x/(2f64*f*c.aspect),0.5f64-v.y/(2f64*f),(z-c.start)/(c.end-c.start),z];
}
pub fn back(normal:r.Point,eye:r.Point,p:r.Point,ortho:Bool)->Bool {
    return r.dot(normal,if ortho {eye} else {r.sub(eye,p)})<=0f64;
}
fn corner(x:f64,h:f64,positive:Bool)->f64 {return x+if positive {h} else {-h};}
pub fn corners(at:r.Point,half:r.Point)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    for i in 0..8 {
        out=out.push(r.point(corner(at.x,half.x,(i&1)!=0),corner(at.y,half.y,(i&2)!=0),corner(at.z,half.z,(i&4)!=0)));
    }
    return out.freeze();
}
record Bounds {x:f64,y:f64,right:f64,bottom:f64,depth:f64,off:Bool,}
pub fn bounds(points:List<r.Point>,p:r.Point)->Bounds {
    let inf=f64_from_bits(9218868437227405312);
    var x:f64=inf;
    var y:f64=inf;
    var right:f64=-inf;
    var bottom:f64=-inf;
    var depth:f64=inf;
    for q in points {
        x=m.min(x,q.x);
        y=m.min(y,q.y);
        right=m.max(right,q.x);
        bottom=m.max(bottom,q.y);
        depth=m.min(depth,q.z);
    }
    return Bounds{x:x,y:y,right:right,bottom:bottom,depth:depth,off:right<0f64 || x>1f64 || bottom<0f64 || y>1f64 || !unit(p.x) || !unit(p.y)};
}
record Rect {x:f64,y:f64,w:f64,h:f64,}
pub fn box(b:Bounds,w:f64,h:f64,pad:f64)->Rect {
    return Rect{x:clamp(b.x)*w-pad,y:clamp(b.y)*h-pad,w:m.max(12f64,(clamp(b.right)-clamp(b.x))*w+pad*2f64),
        h:m.max(12f64,(clamp(b.bottom)-clamp(b.y))*h+pad*2f64)};
}
pub fn screen(p:r.Point,w:f64,h:f64)->List<f64> {return [p.x*w,p.y*h];}
pub fn bias(depth:f64,a:f64,b:f64)->f64 {return depth/(b-a);}
pub fn within(x:f64,y:f64)->Bool {return unit(x) && unit(y);}
pub fn probes(b:Bounds,p:r.Point,bias:f64)->List<List<f64>> {
    var out:Buffer<List<f64>>=Buffer.empty();
    out=out.push([clamp(p.x),clamp(p.y),b.depth,bias]);
    for y in [0.3f64,0.7f64] {
        for x in [0.3f64,0.7f64] {
            out=out.push([clamp(b.x+(b.right-b.x)*x),clamp(b.y+(b.bottom-b.y)*y),b.depth,bias]);
        }
    }
    return out.freeze();
}
pub fn label(b:Rect,width:f64,height:f64,scale:f64,a:f64,d:f64)->Rect {
    let w=m.min(width,m.min(80f64,m.max(a,d))*6f64*scale+8f64);
    let lines=(if a>0f64 {1f64} else {0f64})+(if d>0f64 {1f64} else {0f64});
    let h=m.min(height,lines*9f64*scale+6f64);
    let x=bound(b.x+b.w+14f64,2f64,m.max(2f64,width-w-2f64));
    let y=bound(b.y-4f64,2f64,m.max(2f64,height-h-2f64));
    return Rect{x:if x<b.x+b.w+8f64 {m.max(2f64,b.x-w-14f64)} else {x},y:y,w:w,h:h};
}
record Lens {pane:Rect,crop:Rect,invalid:Bool,}
pub fn lens(rect:Rect,width:f64,height:f64,x:f64,y:f64,zoom:f64)->Lens {
    let pane=Rect{x:rect.x*width,y:rect.y*height,w:rect.w*width,h:rect.h*height};
    let w=pane.w/zoom;
    let h=pane.h/zoom;
    let crop=Rect{x:bound(x-w/2f64,0f64,m.max(0f64,width-w)),y:bound(y-h/2f64,0f64,m.max(0f64,height-h)),w:w,h:h};
    return Lens{pane:pane,crop:crop,invalid:pane.x<0f64 || pane.y<0f64 || pane.x+pane.w>width || pane.y+pane.h>height};
}
record Probe {sample:f64,bias:f64,z:f64,}
pub fn visibility(rows:List<Probe>,coverage:f64)->f64 {
    var count:f64=0f64;
    for row in rows {if row.sample+row.bias>=row.z {count=count+1f64;}}
    return count/f64_from_u32(length(rows))*coverage;
}
