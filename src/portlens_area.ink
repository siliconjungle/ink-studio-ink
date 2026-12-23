module StudioLensArea;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;
import "rig.ink" as r;
pub fn sub(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn magnitude(a:r.Point)->f64 {return m.hypot_all([a.x,a.y,a.z]);}
pub fn unit(a:r.Point)->r.Point {return g.divide(a,magnitude(a));}
fn normalize(v:r.Point)->r.Point {
    if magnitude(v)>1e-9f64 {return unit(v);}
    return r.point(0f64,1f64,0f64);
}
record Line {at:r.Point,axis:r.Point,len:f64,normal:r.Point,}
pub fn line(a:r.Point,b:r.Point)->Line {
    let delta=r.sub(b,a);
    let len=magnitude(delta);
    let axis=r.scale(delta,1f64/len);
    let refAxis=if g.abs(axis.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    return Line{at:r.add(a,r.scale(delta,0.5f64)),len:len,axis:axis,normal:normalize(r.cross(refAxis,axis))};
}
pub fn perpendicular(normal:r.Point,axis:r.Point)->Bool {return g.abs(r.dot(normalize(normal),axis))<=1e-6f64;}
pub fn inverse(x:r.Point,y:r.Point,z:r.Point)->r.Transform {
    let rows=r.transpose(r.axes(x,y,z));
    let det=rows.x.x*(rows.y.y*rows.z.z-rows.y.z*rows.z.y)-rows.x.y*(rows.y.x*rows.z.z-rows.y.z*rows.z.x)+rows.x.z*(rows.y.x*rows.z.y-rows.y.y*rows.z.x);
    let d=if det==0f64 {1e-12f64} else {det};
    let inv=r.axes(g.divide(r.cross(y,z),d),g.divide(r.cross(z,x),d),g.divide(r.cross(x,y),d));
    return r.Transform{axes:r.transpose(inv),offset:r.point(det,0f64,0f64)};
}
pub fn transform(matrix:r.Matrix,p:r.Point)->r.Point {return r.apply(matrix,p);}
fn disk(x:f64,y:f64)->r.Point {
    if x==0f64 && y==0f64 {return r.zero();}
    let wide=g.abs(x)>g.abs(y);
    let radius=if wide {x} else {y};
    let angle=0.7853981633974483f64*(if wide {y/x} else {2f64-x/y});
    return r.point(radius*m.cos(angle),radius*m.sin(angle),0f64);
}
pub fn grid(at:r.Point,u:r.Point,v:r.Point,w:f64,h:f64,size:f64,isLine:Bool,isDisk:Bool)->List<r.Point> {
    var points:Buffer<r.Point>=Buffer.empty();
    let width=if isLine {m.max(0f64,w-h)} else {w};
    for j in 0..8 {
        let y=f64_from_u32(j);
        if y<size && (!isLine || j==0) {
            for i in 0..8 {
                let x=f64_from_u32(i);
                if x<size {
                    let a=2f64*(x+0.5f64)/size-1f64;
                    let b=if isLine {0f64} else {2f64*(y+0.5f64)/size-1f64};
                    let q=if isDisk {disk(a,b)} else {r.point(a,b,0f64)};
                    points=points.push(r.add(r.add(at,r.scale(u,q.x*width)),r.scale(v,q.y*h)));
                }
            }
        }
    }
    return points.freeze();
}
record Ray {direction:r.Point,dist:f64,}
pub fn ray(at:r.Point,p:r.Point)->Ray {
    let d=r.sub(at,p);
    let len=magnitude(d);
    return Ray{direction:g.divide(d,len),dist:len};
}
pub fn transmit(at:r.Point,p:r.Point,axis:r.Point)->Ray {
    let d=r.sub(at,p);
    let len=magnitude(d);
    let scale=if len==0f64 {1f64} else {len};
    return Ray{direction:g.divide(d,scale),dist:-r.dot(d,axis)/scale};
}
pub fn position(at:r.Point,d:r.Point,t:f64)->r.Point {return r.add(at,r.scale(d,t));}
pub fn outside(at:r.Point,p:r.Point,radius:f64,x:f64,y:f64)->Bool {
    return magnitude(r.sub(p,at))>=radius+m.hypot_all([x,y]);
}
pub fn amount(dir:r.Point,norm:r.Point,receive:f64,d:f64,radius:f64,lineLight:Bool,two:Bool,phase:f64)->f64 {
    let facing=-r.dot(dir,norm);
    let side=if two {g.abs(facing)} else {facing};
    let strength=if lineLight {1f64} else {m.max(0f64,side)};
    let decay=1f64-d/radius;
    return m.max(0f64,receive)*strength*(decay*decay)*phase;
}
pub fn specular(dir:r.Point,eye:r.Point,norm:r.Point,value:f64,strength:f64,gloss:f64)->f64 {
    let half=r.add(dir,eye);
    let cosine=m.max(0f64,r.dot(norm,half)/m.max(1e-8f64,magnitude(half)));
    return value*strength*gloss*m.pow(cosine,4f64+96f64*(gloss*gloss));
}
pub fn visibility(lit:f64,total:f64,steps:f64)->f64 {
    if steps==0f64 {return lit/total;}
    return n.round(steps*lit/total)/steps;
}
pub fn level(total:f64,vis:f64,intensity:f64,count:f64)->f64 {return total*vis*intensity/count;}
pub fn diffuse(base:r.Point,color:r.Point,trans:r.Point,level:f64)->r.Point {
    let c=r.scale(color,level);
    return r.add(base,r.point(c.x*trans.x,c.y*trans.y,c.z*trans.z));
}
pub fn highlight(base:r.Point,c:r.Point,t:r.Point,shine:f64,level:f64,lit:f64)->r.Point {
    let rgb=r.point(c.x*t.x,c.y*t.y,c.z*t.z);
    return r.add(base,g.divide(r.scale(r.scale(rgb,shine),level),lit));
}
pub fn current(a:r.Point,b:r.Point,alpha:f64,flags:f64,excluded:Bool)->Bool {
    return !excluded && a.x==b.x && a.y==b.y && a.z==b.z && alpha>=1f64 && (n.uint32(n.round(flags)) & 33295)==0;
}
record Span {lo:f64,hi:f64,hit:Bool,}
fn clip(s:Span,p:f64,d:f64,min:f64,max:f64)->Span {
    if g.abs(d)<1e-12f64 {return Span{lo:s.lo,hi:s.hi,hit:s.hit && !(p<min || p>max)};}
    let a=(min-p)/d;
    let b=(max-p)/d;
    return Span{lo:m.max(s.lo,m.min(a,b)),hi:m.min(s.hi,m.max(a,b)),hit:s.hit};
}
pub fn intersection(p:r.Point,d:r.Point,a:r.Point,b:r.Point,stop:f64)->Span {
    let x=clip(Span{lo:0f64,hi:stop,hit:true},p.x,d.x,a.x,b.x);
    let y=clip(x,p.y,d.y,a.y,b.y);
    return clip(y,p.z,d.z,a.z,b.z);
}
pub fn march(depth:f64,d:f64)->f64 {return depth+m.max(0.004f64,d*0.8f64);}
record Box {min:r.Point,max:r.Point,}
record Field {min:r.Point,size:r.Point,step:f64,}
fn extent(d:f64,s:f64)->f64 {return m.max(3f64,ceil(d/s-1e-9f64)+1f64);}
pub fn field(boxes:List<Box>,res:f64)->Field {
    let inf=f64_from_bits(9218868437227405312);
    var a:r.Point=r.point(inf,inf,inf);
    var b:r.Point=r.point(-inf,-inf,-inf);
    for box in boxes {
        a=r.point(m.min(a.x,box.min.x),m.min(a.y,box.min.y),m.min(a.z,box.min.z));
        b=r.point(m.max(b.x,box.max.x),m.max(b.y,box.max.y),m.max(b.z,box.max.z));
    }
    let d=r.sub(b,a);
    let s=m.max(d.x,m.max(d.y,d.z))/(res-3f64);
    let pad=r.point(s,s,s);
    let lo=r.sub(a,pad);
    let size=r.sub(r.add(b,pad),lo);
    return Field{min:lo,size:r.point(extent(size.x,s),extent(size.y,s),extent(size.z,s)),step:s};
}
