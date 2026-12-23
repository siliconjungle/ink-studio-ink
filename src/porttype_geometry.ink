module StudioTextGeometry;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

record XY {x:f64,y:f64,}
record Edge {x:f64,y:f64,dx:f64,dy:f64,len:f64,start:f64,}
record Path {edges:List<Edge>,total:f64,}
record Rect {x:f64,y:f64,width:f64,height:f64,}
record Bounds {x0:f64,y0:f64,x1:f64,y1:f64,}
pub fn origin(x:f64,y:f64,p:r.Point)->r.Point {return r.point(x+p.x,y+p.y,p.z);}
pub fn depth(size:f64)->f64 {return size*0.18f64;}
pub fn resolution(size:f64)->f64 {return size/38f64;}
pub fn scale(loops:List<List<XY>>,s:f64)->List<List<XY>> {
    return loops.map(fn(loop)=>loop.map(fn(p)=>XY{x:p.x*s,y:p.y*s}));
}
pub fn edges(loops:List<List<XY>>)->Path {
    var result:Buffer<Edge>=Buffer.empty();
    var total:f64=0f64;
    for points in loops {
        var i:u32=0;
        for a in points {
            let b=points.at_or(rem_or(i+1,length(points),0),a);
            let dx=b.x-a.x;
            let dy=b.y-a.y;
            let len=m.hypot(dx,dy);
            result=result.push(Edge{x:a.x,y:a.y,dx:dx,dy:dy,len:len,start:total});
            total=total+len;
            i=i+1;
        }
    }
    return Path{edges:result.freeze(),total:total};
}
fn project(path:Path,origin:r.Point,p:XY)->f64 {
    let x=p.x-origin.x;
    let y=p.y-origin.y;
    var best:f64=f64_from_bits(9218868437227405312);
    var at:f64=0f64;
    for e in path.edges {
        let denom=if e.len==0f64 {1f64} else {e.len*e.len};
        let u=m.max(0f64,m.min(1f64,((x-e.x)*e.dx+(y-e.y)*e.dy)/denom));
        let a=x-e.x-u*e.dx;
        let b=y-e.y-u*e.dy;
        let d=a*a+b*b;
        if d<best {best=d;at=e.start+u*e.len;}
    }
    return if path.total==0f64 {0f64} else {at/path.total};
}
pub fn coverage(loops:List<List<XY>>,origin:r.Point,samples:List<XY>)->List<f64> {
    let path=edges(loops);
    return samples.map(fn(p)=>project(path,origin,p));
}
pub fn alpha(value:f64,progress:f64,coverage:f64,opacity:f64)->f64 {
    let t=m.min(1f64,m.max(0f64,(progress-coverage)/0.025f64));
    let u=if progress==0f64 || progress==1f64 {progress} else {t*t*(3f64-2f64*t)};
    return value*(u*opacity);
}
pub fn bounds(values:List<f64>,scale:f64)->Bounds {
    return Bounds{x0:values.at_or(0,0f64)*scale,y0:values.at_or(1,0f64)*scale,x1:values.at_or(2,0f64)*scale,y1:values.at_or(3,0f64)*scale};
}
pub fn face(b:Bounds,frame:r.Transform)->r.Matrix {
    let p=r.place(frame,r.point(b.x0,b.y0,0f64));
    let u=r.apply(frame.axes,r.point(b.x1-b.x0,0f64,0f64));
    let v=r.apply(frame.axes,r.point(0f64,b.y1-b.y0,0f64));
    return r.axes(p,u,v);
}
fn corner(b:Bounds,frame:r.Transform,rect:Rect,progress:f64,i:u32)->List<f64> {
    let u=if i==1 || i==4 || i==5 {1f64} else {0f64};
    let v=if i==2 || i==3 || i==5 {1f64} else {0f64};
    let p=r.place(frame,r.point(b.x0+(b.x1-b.x0)*u*progress,b.y1+(b.y0-b.y1)*v,0f64));
    return [p.x,p.y,p.z,rect.x+0.5f64+(rect.width-1f64)*u*progress,rect.y+0.5f64+(rect.height-1f64)*v];
}
record Update {index:u32,value:f64,}
pub fn patch(b:Bounds,frame:r.Transform,rect:Rect,opacity:f64,progress:f64,old:List<f64>)->List<Update> {
    let shown=if opacity>0f64 {progress} else {0f64};
    var out:Buffer<Update>=Buffer.empty();
    var index:u32=0;
    for i in 0..6 {
        for value in corner(b,frame,rect,shown,i) {
            if m.abs(old.at_or(index,0f64)-value)>1e-6f64 {out=out.push(Update{index:index,value:value});}
            index=index+1;
        }
    }
    return out.freeze();
}
pub fn worldLines(lines:List<List<XY>>,frame:r.Transform,scale:f64)->List<List<r.Point>> {
    return lines.map(fn(line)=>line.map(fn(p)=>r.place(frame,r.point(p.x*scale,p.y*scale,0f64))));
}
